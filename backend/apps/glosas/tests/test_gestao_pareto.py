"""Critérios de aceite da Feature 013 — Gestão de Glosas: KPIs + Pareto.

Testes RED (TDD): devem FALHAR até o backend ser implementado (T013-04 a T013-06).
Não implementar modelos, views ou serializers aqui — apenas testes de aceitação.

Caminhos: GET /api/v1/glosas/gestao/... com `unidade_id` no query param.
Auth: JWT via RefreshToken.for_user (mesmo padrão da Feature 015/012).
Isolamento: estrito por unidade_id.
LGPD: paciente_ref como hash, CNPJs fictícios, nenhum dado real de paciente.
"""

from decimal import Decimal
import uuid

import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
from apps.unidades.models import Unidade


# ---------------------------------------------------------------------------
# Helpers / auth
# ---------------------------------------------------------------------------

def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


# ---------------------------------------------------------------------------
# Fixtures (dados anonimizados / LGPD)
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
def usuario_operador_a(db, unidade_a):
    user = Usuario.objects.create_user(
        username=f"oper_pareto_a_{uuid.uuid4().hex[:6]}",
        email=f"oper_pareto_a_{uuid.uuid4().hex[:6]}@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def usuario_operador_b(db, unidade_b):
    user = Usuario.objects.create_user(
        username=f"oper_pareto_b_{uuid.uuid4().hex[:6]}",
        email=f"oper_pareto_b_{uuid.uuid4().hex[:6]}@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_b)
    return user


@pytest.fixture
def motivo_tecnico(db):
    return MotivoGlosa.objects.create(
        codigo="T001",
        descricao="Falha de codificação técnica",
        categoria="tecnica",
        ativo=True,
    )


@pytest.fixture
def motivo_documentacao(db):
    return MotivoGlosa.objects.create(
        codigo="D002",
        descricao="Documentação insuficiente",
        categoria="documentacao",
        ativo=True,
    )


@pytest.fixture
def motivo_administrativa(db):
    return MotivoGlosa.objects.create(
        codigo="A003",
        descricao="Excesso de material",
        categoria="administrativa",
        ativo=True,
    )


def _criar_conta(unidade, numero_conta, numero_guia, paciente_ref, competencia="01/2026"):
    return ContaMedica.objects.create(
        unidade=unidade,
        numero_conta=numero_conta,
        numero_guia=numero_guia,
        paciente_ref=paciente_ref,
        competencia=competencia,
        valor_apresentado=Decimal("0.00"),
        valor_glosado=Decimal("0.00"),
        valor_recuperado=Decimal("0.00"),
        valor_pago=Decimal("0.00"),
        status_conta="com_glosa",
        data_atendimento="2026-01-10",
    )


def _criar_item(conta, codigo_item, descricao, tipo_item="opme"):
    return ItemConta.objects.create(
        conta=conta,
        linha_origem=1,
        codigo_item=codigo_item,
        descricao=descricao,
        descricao_normalizada=descricao.upper(),
        tipo_item=tipo_item,
        quantidade=1,
        valor_unitario=Decimal("1000.00"),
        valor_total=Decimal("1000.00"),
        valor_glosado=Decimal("0.00"),
        valor_recuperado=Decimal("0.00"),
    )


def _criar_glosa(conta, item, motivo, valor_glosado, valor_recuperado, status, data_glosa):
    return Glosa.objects.create(
        conta=conta,
        item=item,
        data_glosa=data_glosa,
        valor_glosado=valor_glosado,
        motivo=motivo,
        codigo_motivo=motivo.codigo,
        descricao_motivo=motivo.descricao,
        status=status,
        valor_recuperado=valor_recuperado,
        justificativa="justificativa anonimizada",
    )


# ---------------------------------------------------------------------------
# AC-013-01 — GET /api/v1/glosas/gestao/  (KPIs macro)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestKpisMacroGestao:
    """AC-013-01: KPIs macro da aba Gestão de Glosas."""

    def test_kpis_macro_com_dados(self, usuario_operador_a, unidade_a, motivo_tecnico):
        conta = _criar_conta(
            unidade_a, f"CTA-K1-{uuid.uuid4().hex[:6]}",
            f"GUI-K1-{uuid.uuid4().hex[:6]}", "hash_paciente_k1",
        )
        item = _criar_item(conta, f"ITM-K1-{uuid.uuid4().hex[:6]}", "ITEM OPME ANONIMIZADO K1")

        _criar_glosa(conta, item, motivo_tecnico, Decimal("500.00"), Decimal("200.00"),
                     StatusGlosa.RECUPERADA_PARCIAL, "2026-01-10")
        _criar_glosa(conta, item, motivo_tecnico, Decimal("300.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-11")

        client = _auth_client(usuario_operador_a)
        resp = client.get(f"/api/v1/glosas/gestao/?unidade_id={unidade_a.id}")
        assert resp.status_code == 200, resp.data

        data = resp.data
        # total_glosado_bruto = 500 + 300 = 800
        assert Decimal(str(data["total_glosado_bruto"])) == Decimal("800.00")
        # total_recuperado = 200 + 0 = 200
        assert Decimal(str(data["total_recuperado"])) == Decimal("200.00")
        # glosa_liquida = 800 - 200 = 600 (INV-07)
        assert Decimal(str(data["glosa_liquida"])) == Decimal("600.00")
        # qtd_glosas = 2
        assert data["qtd_glosas"] == 2
        # qtd_recuperadas = 1 (apenas a primeira tem recuperado > 0)
        assert data["qtd_recuperadas"] == 1
        # percentual_recuperacao = 200/800 * 100 = 25.0
        assert data["percentual_recuperacao"] == 25.0

    def test_kpis_macro_estado_vazio_nao_retorna_nan(self, usuario_operador_a, unidade_a):
        """EC-07: tela vazia → cards zerados (0.00), nunca NaN/nulo."""
        client = _auth_client(usuario_operador_a)
        resp = client.get(f"/api/v1/glosas/gestao/?unidade_id={unidade_a.id}")
        assert resp.status_code == 200, resp.data
        data = resp.data
        assert Decimal(str(data["total_glosado_bruto"])) == Decimal("0.00")
        assert Decimal(str(data["total_recuperado"])) == Decimal("0.00")
        assert Decimal(str(data["glosa_liquida"])) == Decimal("0.00")
        assert data["qtd_glosas"] == 0
        assert data["qtd_recuperadas"] == 0
        assert data["percentual_recuperacao"] == 0.0

    def test_kpis_macro_filtro_por_unidade_isolado(self, usuario_operador_a, usuario_operador_b,
                                                    unidade_a, unidade_b, motivo_tecnico):
        """AC-21 / isolamento: unidade A não vaza para B."""
        conta_a = _criar_conta(unidade_a, f"CTA-ISO-A-{uuid.uuid4().hex[:6]}",
                               f"GUI-ISO-A-{uuid.uuid4().hex[:6]}", "hash_iso_a")
        item_a = _criar_item(conta_a, f"ITM-ISO-A-{uuid.uuid4().hex[:6]}", "ITEM ISO A")
        _criar_glosa(conta_a, item_a, motivo_tecnico, Decimal("1000.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-10")

        conta_b = _criar_conta(unidade_b, f"CTA-ISO-B-{uuid.uuid4().hex[:6]}",
                               f"GUI-ISO-B-{uuid.uuid4().hex[:6]}", "hash_iso_b")
        item_b = _criar_item(conta_b, f"ITM-ISO-B-{uuid.uuid4().hex[:6]}", "ITEM ISO B")
        _criar_glosa(conta_b, item_b, motivo_tecnico, Decimal("2000.00"), Decimal("500.00"),
                     StatusGlosa.RECUPERADA_TOTAL, "2026-01-10")

        client_a = _auth_client(usuario_operador_a)
        resp_a = client_a.get(f"/api/v1/glosas/gestao/?unidade_id={unidade_a.id}")
        assert resp_a.status_code == 200
        assert Decimal(str(resp_a.data["total_glosado_bruto"])) == Decimal("1000.00")
        assert resp_a.data["qtd_glosas"] == 1

        client_b = _auth_client(usuario_operador_b)
        resp_b = client_b.get(f"/api/v1/glosas/gestao/?unidade_id={unidade_b.id}")
        assert resp_b.status_code == 200
        assert Decimal(str(resp_b.data["total_glosado_bruto"])) == Decimal("2000.00")
        assert resp_b.data["qtd_glosas"] == 1

    def test_kpis_macro_sem_unidade_id(self, usuario_operador_a):
        """unidade_id é obrigatório (CONST-012)."""
        client = _auth_client(usuario_operador_a)
        resp = client.get("/api/v1/glosas/gestao/")
        assert resp.status_code in (400, 422), resp.data

    def test_kpis_macro_sem_autenticacao(self, unidade_a):
        client = APIClient()
        resp = client.get(f"/api/v1/glosas/gestao/?unidade_id={unidade_a.id}")
        assert resp.status_code == 401, resp.data


# ---------------------------------------------------------------------------
# AC-013-02 — GET /api/v1/glosas/gestao/pareto/  (drill-down Pareto)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestParetoMotivos:
    """AC-013-02: Pareto agrupado por código+motivo, ordenado por impacto."""

    def test_pareto_agrupado_e_ordenado(self, usuario_tecnico, unidade_a,
                                        motivo_tecnico, motivo_documentacao, motivo_administrativa):
        conta = _criar_conta(unidade_a, f"CTA-P1-{uuid.uuid4().hex[:6]}",
                             f"GUI-P1-{uuid.uuid4().hex[:6]}", "hash_pareto_1")
        item = _criar_item(conta, f"ITM-P1-{uuid.uuid4().hex[:6]}", "ITEM PARETO 1")

        # motivo_tecnico: 2 ocorrências, 500 + 300 = 800 (maior impacto → primeiro)
        _criar_glosa(conta, item, motivo_tecnico, Decimal("500.00"), Decimal("200.00"),
                     StatusGlosa.RECUPERADA_PARCIAL, "2026-01-10")
        _criar_glosa(conta, item, motivo_tecnico, Decimal("300.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-11")
        # motivo_documentacao: 1 ocorrência, 150
        _criar_glosa(conta, item, motivo_documentacao, Decimal("150.00"), Decimal("50.00"),
                     StatusGlosa.RECUPERADA_PARCIAL, "2026-01-12")
        # motivo_administrativa: 1 ocorrência, 100
        _criar_glosa(conta, item, motivo_administrativa, Decimal("100.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-13")

        client = _auth_client(usuario_tecnico)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/?unidade_id={unidade_a.id}")
        assert resp.status_code == 200, resp.data
        items = resp.data.get("results", resp.data)
        assert isinstance(items, list)
        assert len(items) == 3

        # Ordenado por maior impacto (valor_glosado desc): tecnico(800) > documentacao(150) > administrativa(100)
        assert items[0]["codigo_motivo"] == "T001"
        assert items[0]["descricao_motivo"] == "Falha de codificação técnica"
        assert items[0]["qtd_ocorrencias"] == 2
        assert Decimal(str(items[0]["valor_acumulado_glosado"])) == Decimal("800.00")
        assert Decimal(str(items[0]["valor_acumulado_recuperado"])) == Decimal("200.00")
        # representatividade_percentual = 800 / 1050 * 100
        assert abs(items[0]["representatividade_percentual"] - (800 / 1050 * 100)) < 0.01
        # indice_recuperabilidade_historica = 200/800 * 100 = 25.0
        assert items[0]["indice_recuperabilidade_historica"] == 25.0

        assert items[1]["codigo_motivo"] == "D002"
        assert items[1]["qtd_ocorrencias"] == 1
        assert Decimal(str(items[1]["valor_acumulado_glosado"])) == Decimal("150.00")

        assert items[2]["codigo_motivo"] == "A003"
        assert items[2]["qtd_ocorrencias"] == 1
        assert Decimal(str(items[2]["valor_acumulado_glosado"])) == Decimal("100.00")

    def test_pareto_valores_acumulados_crescentes(self, usuario_tecnico, unidade_a,
                                                  motivo_tecnico, motivo_documentacao):
        conta = _criar_conta(unidade_a, f"CTA-P2-{uuid.uuid4().hex[:6]}",
                             f"GUI-P2-{uuid.uuid4().hex[:6]}", "hash_pareto_2")
        item = _criar_item(conta, f"ITM-P2-{uuid.uuid4().hex[:6]}", "ITEM PARETO 2")

        _criar_glosa(conta, item, motivo_tecnico, Decimal("400.00"), Decimal("100.00"),
                     StatusGlosa.RECUPERADA_PARCIAL, "2026-01-10")
        _criar_glosa(conta, item, motivo_documentacao, Decimal("200.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-11")

        client = _auth_client(usuario_tecnico)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/?unidade_id={unidade_a.id}")
        assert resp.status_code == 200
        items = resp.data.get("results", resp.data)

        # Primeiro item: acumulado = seu próprio valor
        assert Decimal(str(items[0]["valor_acumulado_glosado"])) == Decimal("400.00")
        assert Decimal(str(items[0]["valor_acumulado_recuperado"])) == Decimal("100.00")
        # Segundo item: acumulado soma o anterior
        assert Decimal(str(items[1]["valor_acumulado_glosado"])) == Decimal("600.00")
        assert Decimal(str(items[1]["valor_acumulado_recuperado"])) == Decimal("100.00")

    def test_pareto_estado_vazio(self, usuario_tecnico, unidade_a):
        client = _auth_client(usuario_tecnico)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/?unidade_id={unidade_a.id}")
        assert resp.status_code == 200
        items = resp.data.get("results", resp.data)
        assert items == []

    def test_pareto_isolamento_por_unidade(self, usuario_operador_a, usuario_operador_b,
                                           unidade_a, unidade_b, motivo_tecnico):
        conta_a = _criar_conta(unidade_a, f"CTA-PA-{uuid.uuid4().hex[:6]}",
                               f"GUI-PA-{uuid.uuid4().hex[:6]}", "hash_pa")
        item_a = _criar_item(conta_a, f"ITM-PA-{uuid.uuid4().hex[:6]}", "ITEM PA A")
        _criar_glosa(conta_a, item_a, motivo_tecnico, Decimal("700.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-10")

        conta_b = _criar_conta(unidade_b, f"CTA-PB-{uuid.uuid4().hex[:6]}",
                               f"GUI-PB-{uuid.uuid4().hex[:6]}", "hash_pb")
        item_b = _criar_item(conta_b, f"ITM-PB-{uuid.uuid4().hex[:6]}", "ITEM PA B")
        _criar_glosa(conta_b, item_b, motivo_tecnico, Decimal("900.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-10")

        client_a = _auth_client(usuario_operador_a)
        resp_a = client_a.get(f"/api/v1/glosas/gestao/pareto/?unidade_id={unidade_a.id}")
        assert resp_a.status_code == 200
        items_a = resp_a.data.get("results", resp_a.data)
        assert len(items_a) == 1
        assert Decimal(str(items_a[0]["valor_acumulado_glosado"])) == Decimal("700.00")

        client_b = _auth_client(usuario_operador_b)
        resp_b = client_b.get(f"/api/v1/glosas/gestao/pareto/?unidade_id={unidade_b.id}")
        assert resp_b.status_code == 200
        items_b = resp_b.data.get("results", resp_b.data)
        assert len(items_b) == 1
        assert Decimal(str(items_b[0]["valor_acumulado_glosado"])) == Decimal("900.00")


# ---------------------------------------------------------------------------
# AC-013-03 — GET /api/v1/glosas/gestao/pareto/{codigo_motivo}/contas/  (drill-down)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestContasPorMotivo:
    """AC-013-03: listagem vinculada de contas/itens por causa-raiz (código do motivo)."""

    def test_contas_vinculadas_por_causa_raiz(self, usuario_operador_a, unidade_a,
                                              motivo_tecnico, motivo_documentacao):
        conta_alvo = _criar_conta(unidade_a, f"CTA-CR-{uuid.uuid4().hex[:6]}",
                                  f"GUI-CR-{uuid.uuid4().hex[:6]}", "hash_cr_alvo")
        item_alvo = _criar_item(conta_alvo, f"ITM-CR-{uuid.uuid4().hex[:6]}", "ITEM CAUSA RAIZ")
        _criar_glosa(conta_alvo, item_alvo, motivo_tecnico, Decimal("400.00"), Decimal("100.00"),
                     StatusGlosa.RECUPERADA_PARCIAL, "2026-01-10")

        # outra conta com mesmo motivo (deve aparecer também)
        conta_outra = _criar_conta(unidade_a, f"CTA-CR2-{uuid.uuid4().hex[:6]}",
                                   f"GUI-CR2-{uuid.uuid4().hex[:6]}", "hash_cr_outra")
        item_outra = _criar_item(conta_outra, f"ITM-CR2-{uuid.uuid4().hex[:6]}", "ITEM CAUSA RAIZ 2")
        _criar_glosa(conta_outra, item_outra, motivo_tecnico, Decimal("250.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-11")

        # conta com motivo DIFERENTE (não deve aparecer)
        conta_diferente = _criar_conta(unidade_a, f"CTA-CD-{uuid.uuid4().hex[:6]}",
                                       f"GUI-CD-{uuid.uuid4().hex[:6]}", "hash_cd")
        item_diferente = _criar_item(conta_diferente, f"ITM-CD-{uuid.uuid4().hex[:6]}", "ITEM OUTRO")
        _criar_glosa(conta_diferente, item_diferente, motivo_documentacao, Decimal("300.00"),
                     Decimal("50.00"), StatusGlosa.RECUPERADA_PARCIAL, "2026-01-12")

        client = _auth_client(usuario_operador_a)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/{motivo_tecnico.codigo}/contas/"
                          f"?unidade_id={unidade_a.id}")
        assert resp.status_code == 200, resp.data
        results = resp.data.get("results", resp.data)
        assert isinstance(results, list)
        assert len(results) == 2

        numeros = [c["numero_conta"] for c in results]
        assert conta_alvo.numero_conta in numeros
        assert conta_outra.numero_conta in numeros
        assert conta_diferente.numero_conta not in numeros

        # Cada entrada deve trazer a conta e seus itens vinculados
        entrada_alvo = next(c for c in results if c["numero_conta"] == conta_alvo.numero_conta)
        assert "itens" in entrada_alvo
        assert any(i["codigo_item"] == item_alvo.codigo_item for i in entrada_alvo["itens"])

    def test_contas_por_motivo_inexistente(self, usuario_operador_a, unidade_a):
        """Código de motivo sem glosas → lista vazia, 200."""
        client = _auth_client(usuario_operador_a)
        resp = client.get("/api/v1/glosas/gestao/pareto/ZZZ99/contas/?unidade_id={}".format(unidade_a.id))
        assert resp.status_code == 200, resp.data
        results = resp.data.get("results", resp.data)
        assert results == []

    def test_contas_por_motivo_isolamento_unidade(self, usuario_operador_a, usuario_operador_b,
                                                  unidade_a, unidade_b, motivo_tecnico):
        conta_a = _criar_conta(unidade_a, f"CTA-ISOPA-{uuid.uuid4().hex[:6]}",
                               f"GUI-ISOPA-{uuid.uuid4().hex[:6]}", "hash_isopa")
        item_a = _criar_item(conta_a, f"ITM-ISOPA-{uuid.uuid4().hex[:6]}", "ITEM ISOP A")
        _criar_glosa(conta_a, item_a, motivo_tecnico, Decimal("500.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-10")

        conta_b = _criar_conta(unidade_b, f"CTA-ISOPB-{uuid.uuid4().hex[:6]}",
                               f"GUI-ISOPB-{uuid.uuid4().hex[:6]}", "hash_isopb")
        item_b = _criar_item(conta_b, f"ITM-ISOPB-{uuid.uuid4().hex[:6]}", "ITEM ISOP B")
        _criar_glosa(conta_b, item_b, motivo_tecnico, Decimal("800.00"), Decimal("0.00"),
                     StatusGlosa.APLICADA, "2026-01-10")

        client_a = _auth_client(usuario_operador_a)
        resp_a = client_a.get(f"/api/v1/glosas/gestao/pareto/{motivo_tecnico.codigo}/contas/"
                              f"?unidade_id={unidade_a.id}")
        assert resp_a.status_code == 200
        results_a = resp_a.data.get("results", resp_a.data)
        assert len(results_a) == 1
        assert results_a[0]["numero_conta"] == conta_a.numero_conta

        client_b = _auth_client(usuario_operador_b)
        resp_b = client_b.get(f"/api/v1/glosas/gestao/pareto/{motivo_tecnico.codigo}/contas/"
                              f"?unidade_id={unidade_b.id}")
        assert resp_b.status_code == 200
        results_b = resp_b.data.get("results", resp_b.data)
        assert len(results_b) == 1
        assert results_b[0]["numero_conta"] == conta_b.numero_conta

    def test_contas_por_motivo_paginacao_cursor(self, usuario_operador_a, unidade_a, motivo_tecnico):
        """Drill-down paginado por cursor (CONST-011)."""
        for i in range(5):
            conta = _criar_conta(unidade_a, f"CTA-PAG-{i}-{uuid.uuid4().hex[:6]}",
                                 f"GUI-PAG-{i}-{uuid.uuid4().hex[:6]}", f"hash_pag_{i}")
            item = _criar_item(conta, f"ITM-PAG-{i}-{uuid.uuid4().hex[:6]}", f"ITEM PAG {i}")
            _criar_glosa(conta, item, motivo_tecnico, Decimal("100.00"), Decimal("0.00"),
                         StatusGlosa.APLICADA, "2026-01-10")

        client = _auth_client(usuario_operador_a)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/{motivo_tecnico.codigo}/contas/"
                          f"?unidade_id={unidade_a.id}&page_size=2")
        assert resp.status_code == 200, resp.data
        results = resp.data.get("results", resp.data)
        assert len(results) == 2
        # Deve haver indicação de próxima página (cursor)
        assert "next" in resp.data or "next_cursor" in resp.data or "page" in resp.data

    def test_contas_por_motivo_sem_unidade_id(self, usuario_operador_a, motivo_tecnico):
        client = _auth_client(usuario_operador_a)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/{motivo_tecnico.codigo}/contas/")
        assert resp.status_code in (400, 422), resp.data

    def test_contas_por_motivo_sem_autenticacao(self, unidade_a, motivo_tecnico):
        client = APIClient()
        resp = client.get(f"/api/v1/glosas/gestao/pareto/{motivo_tecnico.codigo}/contas/"
                          f"?unidade_id={unidade_a.id}")
        assert resp.status_code == 401, resp.data


# ---------------------------------------------------------------------------
# Fixture auxiliar para usuário de teste de pareto (usado nas classes acima)
# ---------------------------------------------------------------------------

@pytest.fixture
def usuario_tecnico(db, unidade_a):
    user = Usuario.objects.create_user(
        username=f"tecnico_pareto_{uuid.uuid4().hex[:6]}",
        email=f"tecnico_pareto_{uuid.uuid4().hex[:6]}@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a)
    return user
