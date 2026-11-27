"""Critérios de aceite da Feature 012 — Contas Médicas: TISS, busca temporal e KPIs reativos.

Testes RED (TDD): devem FALHAR até o backend ser implementado.
Não implementar modelos, views, serviços ou permissões aqui — apenas testes de aceitação.

Cobertura:
- AC-012-01: Fórmula TISS V_pago = (apresentado - glosado) + recuperado
- AC-012-02: KPIs reativos ao filtro de competência (MM/AAAA)
- AC-012-03: Parser temporal GET /api/v1/contas/parser-competencia/?texto=
- AC-012-04: Deep lookup por número da conta (conta completa + itens + eh_opme + totais)
- AC-012-05: Filtro categoria opme / demais
- AC-012-06: Sem filtro "Não Recebida"; em_recurso espelha itens glosados
- AC-012-07: Isolamento por hospital (unidade_id)
"""

from decimal import Decimal

import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta, StatusConta, TipoItem
from apps.unidades.models import Unidade


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


def _totais(resp) -> dict:
    """Extrai o bloco de totais agregados da resposta (chave 'totais', exigida pelo AC-012)."""
    data = resp.data
    if isinstance(data, dict) and "totais" in data and isinstance(data["totais"], dict):
        return data["totais"]
    return {}


def _results(resp) -> list:
    data = resp.data
    if isinstance(data, dict):
        return data.get("results", data) if isinstance(data.get("results"), list) else []
    return data if isinstance(data, list) else []


# ---------------------------------------------------------------------------
# Fixtures (dados anonimizados — paciente_ref hash, CNPJs fictícios)
# ---------------------------------------------------------------------------

@pytest.fixture
def unidade_a(db):
    return Unidade.objects.create(
        nome="Hospital Santa Thereza (AC)",
        cnpj="11111111000191",
        codigo_sus="AC0001",
    )


@pytest.fixture
def unidade_b(db):
    return Unidade.objects.create(
        nome="Palmas Medical (AC)",
        cnpj="22222222000192",
        codigo_sus="AC0002",
    )


@pytest.fixture
def usuario_a(db, unidade_a):
    """Usuário com acesso à unidade A."""
    user = Usuario.objects.create_user(
        username="user_a_kpis",
        email="user_a_kpis@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def usuario_multi(db, unidade_a, unidade_b):
    """Usuário com acesso a ambas as unidades (isolamento hospitalar)."""
    user = Usuario.objects.create_user(
        username="user_multi_kpis",
        email="user_multi_kpis@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a, unidade_b)
    return user


def _criar_conta(unidade, numero_conta, data_atendimento, **kwargs):
    defaults = dict(
        unidade=unidade,
        numero_conta=numero_conta,
        numero_guia=f"GUI-{numero_conta}",
        paciente_ref=f"hash_{numero_conta.lower()}",
        valor_apresentado=Decimal("1000.00"),
        valor_glosado=Decimal("200.00"),
        valor_recuperado=Decimal("50.00"),
        valor_pago=Decimal("850.00"),
        status_conta=StatusConta.COM_GLOSA,
        data_atendimento=data_atendimento,
    )
    defaults.update(kwargs)
    return ContaMedica.objects.create(**defaults)


def _criar_item(conta, linha, tipo_item, descricao, valor_total, valor_glosado=Decimal("0.00"),
                valor_recuperado=Decimal("0.00")):
    return ItemConta.objects.create(
        conta=conta,
        linha_origem=linha,
        codigo_item=f"COD-{linha:03d}",
        descricao=descricao,
        quantidade=Decimal("1"),
        valor_unitario=valor_total,
        valor_total=valor_total,
        valor_liberado=valor_total - valor_glosado,
        valor_glosado=valor_glosado,
        valor_recuperado=valor_recuperado,
        tipo_item=tipo_item,
    )


# ---------------------------------------------------------------------------
# AC-012-01 — Fórmula TISS V_pago
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestFormulaTiss:
    """AC-012-01: V_pago = (V_apresentado - V_glosado) + V_recuperado."""

    def test_kpis_totais_aplicam_formula_tiss(self, usuario_a, unidade_a):
        _criar_conta(
            unidade_a,
            numero_conta="CTA-TISS-001",
            data_atendimento="2026-01-10",
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("50.00"),
            valor_pago=Decimal("850.00"),
        )

        client = _auth_client(usuario_a)
        resp = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}")
        assert resp.status_code == 200

        totais = _totais(resp)
        assert totais, "resposta deve expor bloco de totais (chave 'totais' ou 'agregado')"

        assert Decimal(str(totais["total_apresentado"])) == Decimal("1000.00")
        assert Decimal(str(totais["total_glosado"])) == Decimal("200.00")
        assert Decimal(str(totais["total_recuperado"])) == Decimal("50.00")
        # Fórmula TISS: (1000 - 200) + 50 = 850
        assert Decimal(str(totais["total_pago"])) == Decimal("850.00")


# ---------------------------------------------------------------------------
# AC-012-02 — KPIs reativos ao filtro de competência
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestKpisReativosCompetencia:
    """AC-012-02: filtro competencia=MM/AAAA recalcula os cards apenas para o recorte."""

    def test_kpis_refletem_apenas_competencia_filtrada(self, usuario_a, unidade_a):
        # Contas em competências diferentes
        _criar_conta(
            unidade_a,
            numero_conta="CTA-JAN-001",
            data_atendimento="2026-01-10",
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("50.00"),
            valor_pago=Decimal("850.00"),
        )
        _criar_conta(
            unidade_a,
            numero_conta="CTA-FEV-001",
            data_atendimento="2026-02-10",
            valor_apresentado=Decimal("2000.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("100.00"),
            valor_pago=Decimal("1800.00"),
        )

        client = _auth_client(usuario_a)

        resp = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}&competencia=01/2026")
        assert resp.status_code == 200

        totais = _totais(resp)
        assert totais, "resposta deve expor bloco de totais"

        # Apenas contas de 01/2026 devem compor os totais
        assert Decimal(str(totais["total_apresentado"])) == Decimal("1000.00")
        assert Decimal(str(totais["total_glosado"])) == Decimal("200.00")
        assert Decimal(str(totais["total_recuperado"])) == Decimal("50.00")
        assert Decimal(str(totais["total_pago"])) == Decimal("850.00")

        resultados = _results(resp)
        numeros = [c["numero_conta"] for c in resultados]
        assert "CTA-JAN-001" in numeros
        assert "CTA-FEV-001" not in numeros

        # Sem filtro: ambos aparecem e totais consolidam tudo
        resp_sem = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}")
        assert resp_sem.status_code == 200
        totais_sem = _totais(resp_sem)
        assert Decimal(str(totais_sem["total_apresentado"])) == Decimal("3000.00")


# ---------------------------------------------------------------------------
# AC-012-03 — Parser temporal
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestParserCompetencia:
    """AC-012-03: parser normaliza várias entradas para MM/AAAA; inválido → 422."""

    def test_parser_normaliza_entradas_validas(self, usuario_a, unidade_a):
        client = _auth_client(usuario_a)
        entradas_validas = ["01/2026", "01/26", "1/2026", "15/01/2026", "31/01/26"]
        for texto in entradas_validas:
            resp = client.get(
                f"/api/v1/contas/parser-competencia/?texto={texto}",
                HTTP_HOST="localhost",
            )
            assert resp.status_code == 200, f"falhou para texto={texto}: {resp.data}"
            assert resp.data.get("competencia") == "01/2026", f"texto={texto} → {resp.data}"
            assert "inicio" in resp.data
            assert "fim" in resp.data

    def test_parser_entrada_invalida_retorna_422(self, usuario_a, unidade_a):
        client = _auth_client(usuario_a)
        resp = client.get(
            "/api/v1/contas/parser-competencia/?texto=13/2026",
            HTTP_HOST="localhost",
        )
        assert resp.status_code == 422, f"esperado 422, obteve {resp.status_code}: {resp.data}"


# ---------------------------------------------------------------------------
# AC-012-04 — Deep lookup por número da conta
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestDeepLookup:
    """AC-012-04: busca por numero_conta retorna conta completa com itens, status, eh_opme, totais."""

    def test_deep_lookup_numero_conta_retorna_conta_completa(self, usuario_a, unidade_a):
        conta = _criar_conta(
            unidade_a,
            numero_conta="CTA-DEEP-001",
            data_atendimento="2026-01-15",
            valor_apresentado=Decimal("1500.00"),
            valor_glosado=Decimal("400.00"),
            valor_recuperado=Decimal("100.00"),
            valor_pago=Decimal("1200.00"),
        )
        _criar_item(conta, 1, TipoItem.OPME, "ITEM OPME ANONIMIZADO", Decimal("600.00"),
                    valor_glosado=Decimal("200.00"), valor_recuperado=Decimal("50.00"))
        _criar_item(conta, 2, TipoItem.MATERIAL_COMUM, "ITEM MATERIAL ANONIMIZADO", Decimal("900.00"),
                    valor_glosado=Decimal("200.00"), valor_recuperado=Decimal("50.00"))

        client = _auth_client(usuario_a)
        resp = client.get(
            f"/api/v1/contas/?unidade_id={unidade_a.id}&numero_conta={conta.numero_conta}"
        )
        assert resp.status_code == 200

        resultados = _results(resp)
        assert len(resultados) >= 1
        conta_encontrada = next((c for c in resultados if c["numero_conta"] == conta.numero_conta), None)
        assert conta_encontrada is not None, f"conta {conta.numero_conta} não encontrada no recorte"

        # Campos esperados da conta completa
        for campo in ("id", "numero_conta", "numero_guia", "paciente_ref", "status_conta",
                      "valor_apresentado", "valor_glosado", "valor_recuperado", "valor_pago"):
            assert campo in conta_encontrada, f"campo '{campo}' ausente na conta profunda"

        # Itens devem vir com status individual e eh_opme
        itens = conta_encontrada.get("itens", [])
        assert itens, "conta profunda deve retornar itens"
        tipos_item = {i.get("tipo_item") for i in itens}
        assert TipoItem.OPME in tipos_item
        assert TipoItem.MATERIAL_COMUM in tipos_item

        # todo item deve trazer tipo_item (eh_opme derivado)
        for item in itens:
            assert "tipo_item" in item
            assert "valor_total" in item
            assert "valor_glosado" in item
            assert "valor_recuperado" in item


# ---------------------------------------------------------------------------
# AC-012-05 — Filtro categoria opme / demais
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestFiltroCategoria:
    """AC-012-05: categoria=opme retorna só OPME; categoria=demais retorna só não-OPME."""

    def test_categoria_opme_filtra_apenas_itens_opme(self, usuario_a, unidade_a):
        conta = _criar_conta(
            unidade_a,
            numero_conta="CTA-CAT-001",
            data_atendimento="2026-01-20",
        )
        _criar_item(conta, 1, TipoItem.OPME, "ITEM OPME A", Decimal("500.00"))
        _criar_item(conta, 2, TipoItem.OPME, "ITEM OPME B", Decimal("300.00"))
        _criar_item(conta, 3, TipoItem.MATERIAL_COMUM, "ITEM COMUM A", Decimal("200.00"))
        _criar_item(conta, 4, TipoItem.TAXA_DIARIA, "ITEM COMUM B", Decimal("100.00"))

        client = _auth_client(usuario_a)

        resp_opme = client.get(
            f"/api/v1/contas/?unidade_id={unidade_a.id}&numero_conta={conta.numero_conta}&categoria=opme"
        )
        assert resp_opme.status_code == 200
        resultados = _results(resp_opme)
        assert resultados, "deve retornar a conta"
        itens_opme = resultados[0].get("itens", [])
        assert itens_opme, "categoria=opme deve retornar itens"
        assert all(i.get("tipo_item") == TipoItem.OPME for i in itens_opme)
        assert len(itens_opme) == 2

        resp_demais = client.get(
            f"/api/v1/contas/?unidade_id={unidade_a.id}&numero_conta={conta.numero_conta}&categoria=demais"
        )
        assert resp_demais.status_code == 200
        resultados_d = _results(resp_demais)
        assert resultados_d
        itens_demais = resultados_d[0].get("itens", [])
        assert itens_demais, "categoria=demais deve retornar itens"
        assert all(i.get("tipo_item") != TipoItem.OPME for i in itens_demais)
        assert len(itens_demais) == 2


# ---------------------------------------------------------------------------
# AC-012-06 — Sem filtro "Não Recebida"
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestSemNaoRecebida:
    """AC-012-06: não existe opção 'Não Recebida'; em_recurso espelha itens glosados."""

    def test_nao_existe_opcao_nao_recebida_e_em_recurso_espelha_glosados(self, usuario_a, unidade_a):
        conta = _criar_conta(
            unidade_a,
            numero_conta="CTA-REC-001",
            data_atendimento="2026-01-25",
            status_conta=StatusConta.EM_RECURSO,
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("100.00"),
            valor_pago=Decimal("800.00"),
        )
        _criar_item(conta, 1, TipoItem.OPME, "ITEM EM RECURSO", Decimal("1000.00"),
                    valor_glosado=Decimal("300.00"), valor_recuperado=Decimal("100.00"))

        client = _auth_client(usuario_a)
        resp = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}&numero_conta={conta.numero_conta}")
        assert resp.status_code == 200

        resultados = _results(resp)
        assert resultados
        conta_encontrada = resultados[0]
        assert conta_encontrada["status_conta"] == StatusConta.EM_RECURSO

        # em_recurso espelha itens glosados (itens com valor_glosado > 0)
        itens = conta_encontrada.get("itens", [])
        assert itens
        itens_glosados = [i for i in itens if Decimal(str(i.get("valor_glosado", "0"))) > 0]
        assert itens_glosados, "em_recurso deve espelhar itens com glosa"

        # O parâmetro status=nao_recebida não deve ser uma opção válida (422 ou ignorado sem erro 500)
        resp_invalido = client.get(
            f"/api/v1/contas/?unidade_id={unidade_a.id}&status=nao_recebida"
        )
        assert resp_invalido.status_code in (400, 422), (
            f"status 'nao_recebida' deve ser rejeitado, obteve {resp_invalido.status_code}"
        )


# ---------------------------------------------------------------------------
# AC-012-07 — Isolamento por hospital
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestIsolamentoHospital:
    """AC-012-07: selecionar unidade A vs B não vaza dados entre hospitais."""

    def test_unidade_a_nao_vaza_para_unidade_b(self, usuario_multi, unidade_a, unidade_b):
        conta_a = _criar_conta(
            unidade_a,
            numero_conta="CTA-ISO-A-001",
            data_atendimento="2026-01-01",
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("100.00"),
            valor_recuperado=Decimal("20.00"),
            valor_pago=Decimal("920.00"),
        )
        conta_b = _criar_conta(
            unidade_b,
            numero_conta="CTA-ISO-B-001",
            data_atendimento="2026-01-02",
            valor_apresentado=Decimal("2000.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("40.00"),
            valor_pago=Decimal("1840.00"),
        )

        client = _auth_client(usuario_multi)

        resp_a = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}")
        assert resp_a.status_code == 200
        numeros_a = [c["numero_conta"] for c in _results(resp_a)]
        assert conta_a.numero_conta in numeros_a
        assert conta_b.numero_conta not in numeros_a

        resp_b = client.get(f"/api/v1/contas/?unidade_id={unidade_b.id}")
        assert resp_b.status_code == 200
        numeros_b = [c["numero_conta"] for c in _results(resp_b)]
        assert conta_b.numero_conta in numeros_b
        assert conta_a.numero_conta not in numeros_b

    def test_agregacao_kpis_isolada_por_unidade(self, usuario_multi, unidade_a, unidade_b):
        _criar_conta(
            unidade_a,
            numero_conta="CTA-KPI-ISO-A",
            data_atendimento="2026-02-01",
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("500.00"),
            valor_recuperado=Decimal("100.00"),
            valor_pago=Decimal("4600.00"),
        )
        _criar_conta(
            unidade_b,
            numero_conta="CTA-KPI-ISO-B",
            data_atendimento="2026-02-02",
            valor_apresentado=Decimal("3000.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("60.00"),
            valor_pago=Decimal("2760.00"),
        )

        client = _auth_client(usuario_multi)

        resp_a = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}")
        assert resp_a.status_code == 200
        totais_a = _totais(resp_a)
        assert Decimal(str(totais_a["total_apresentado"])) == Decimal("5000.00")

        resp_b = client.get(f"/api/v1/contas/?unidade_id={unidade_b.id}")
        assert resp_b.status_code == 200
        totais_b = _totais(resp_b)
        assert Decimal(str(totais_b["total_apresentado"])) == Decimal("3000.00")

        # Sem vazamento cruzado: os totais diferem entre unidades
        assert Decimal(str(totais_a["total_apresentado"])) != Decimal(str(totais_b["total_apresentado"]))
