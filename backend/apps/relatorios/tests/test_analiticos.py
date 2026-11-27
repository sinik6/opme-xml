"""Critérios de aceite da Feature 014 — BI Operacional / Relatórios Analíticos.

Testes RED (TDD): devem FALHAR até o backend ser implementado.
Não implementar modelos, views, serviços ou permissões aqui — apenas testes de aceitação.

Cobre AC-014-01 a AC-014-05 (SPEC.md §3.3) e isolamento por unidade (CONST-012).
"""

from datetime import date, timedelta
from decimal import Decimal
import uuid

import pytest
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta, StatusConta, TipoItem
from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
from apps.relatorios.models import RelatorioExportacao
from apps.unidades.models import Convenio, Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(
        HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}",
        HTTP_HOST="localhost",
    )
    return client


# ============================================================================
# Fixtures — dados anonimizados (LGPD): paciente_ref é hash, CNPJs fictícios
# ============================================================================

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
    user = Usuario.objects.create_user(
        username="bi_a_ac",
        email="bi_a_ac@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def usuario_multi(db, unidade_a, unidade_b):
    user = Usuario.objects.create_user(
        username="bi_multi_ac",
        email="bi_multi_ac@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a, unidade_b)
    return user


@pytest.fixture
def convenio_serpram(db):
    return Convenio.objects.create(
        nome="Convênio Serpram (AC)",
        registro_ans="123456",
        tipo="operadora",
    )


def _motivo(codigo="2003", descricao="Material não coberto (AC)"):
    return MotivoGlosa.objects.create(codigo=codigo, descricao=descricao)


def _criar_conta_com_itens_e_glosa(
    *,
    unidade,
    convenio,
    numero_conta,
    numero_guia,
    paciente_ref,
    competencia,
    data_atendimento,
    valor_apresentado,
    valor_glosado,
    valor_recuperado,
    itens,
    motivo,
    status_conta=StatusConta.COM_GLOSA,
    status_glosa=StatusGlosa.APLICADA,
    data_glosa=None,
):
    """Cria conta + itens + glosa vinculados (dados anonimizados)."""
    conta = ContaMedica.objects.create(
        unidade=unidade,
        convenio=convenio,
        numero_conta=numero_conta,
        numero_guia=numero_guia,
        paciente_ref=paciente_ref,
        data_atendimento=data_atendimento,
        competencia=competencia,
        status_conta=status_conta,
        valor_apresentado=valor_apresentado,
        valor_glosado=valor_glosado,
        valor_recuperado=valor_recuperado,
        valor_pago=valor_apresentado - valor_glosado + valor_recuperado,
    )
    itens_criados = []
    for dados in itens:
        item = ItemConta.objects.create(
            conta=conta,
            linha_origem=dados.get("linha_origem", 1),
            codigo_item=dados["codigo_item"],
            descricao=dados["descricao"],
            descricao_normalizada=dados.get("descricao_normalizada", dados["descricao"]),
            tipo_item=dados.get("tipo_item", TipoItem.OUTRO),
            quantidade=dados.get("quantidade", Decimal("1")),
            valor_unitario=dados.get("valor_unitario", Decimal("0")),
            valor_total=dados.get("valor_total", Decimal("0")),
            valor_liberado=dados.get("valor_liberado", Decimal("0")),
            valor_glosado=dados.get("valor_glosado", Decimal("0")),
            motivo_glosa=dados.get("motivo_glosa", motivo.codigo),
        )
        itens_criados.append(item)

    # Uma glosa por item com valor_glosado > 0
    for item in itens_criados:
        if item.valor_glosado > 0:
            Glosa.objects.create(
                item=item,
                conta=conta,
                motivo=motivo,
                codigo_motivo=motivo.codigo,
                descricao_motivo=motivo.descricao,
                valor_glosado=item.valor_glosado,
                valor_recuperado=Decimal("0.00"),
                status=status_glosa,
                data_glosa=data_glosa or date(2026, 1, 15),
            )
    return conta


# ============================================================================
# AC-014-01 — Rank de ofensores (itens/OPMEs mais glosados)
# ============================================================================

@pytest.mark.django_db
class TestRankOfensores:
    """AC-014-01: GET /api/v1/relatorios/analiticos/rank-ofensores/

    Retorna itens/OPMEs mais glosados no período ordenados por volume (freq.)
    e por valor (R$), com qtd, valor_total_glosado, representatividade_percentual.
    """

    BASE_URL = "/api/v1/relatorios/analiticos/rank-ofensores/"

    def _cenario(self, usuario_a, unidade_a, convenio_serpram):
        motivo = _motivo(codigo="2003", descricao="Material não coberto (AC)")

        # Item OPME com alta frequência e alto valor (ofensor #1)
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-OPME-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-OPME-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_paciente_opme_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("1000.00"),
            valor_recuperado=Decimal("100.00"),
            itens=[
                {
                    "codigo_item": "OPM-0001",
                    "descricao": "Prótese de Quadril (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("5000.00"),
                    "valor_glosado": Decimal("1000.00"),
                }
            ],
            motivo=motivo,
        )
        # Mesmo item em outra conta (aumenta frequência)
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-OPME2-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-OPME2-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_paciente_opme_002",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 12),
            valor_apresentado=Decimal("3000.00"),
            valor_glosado=Decimal("600.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "OPM-0001",
                    "descricao": "Prótese de Quadril (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("3000.00"),
                    "valor_glosado": Decimal("600.00"),
                }
            ],
            motivo=motivo,
        )
        # Item não-OPME com menor volume
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-MED-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-MED-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_paciente_med_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 13),
            valor_apresentado=Decimal("800.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "MED-0002",
                    "descricao": "Medicamento Genérico (AC)",
                    "tipo_item": TipoItem.MEDICAMENTO,
                    "valor_total": Decimal("800.00"),
                    "valor_glosado": Decimal("200.00"),
                }
            ],
            motivo=motivo,
        )
        # Conta SEM glosa não deve aparecer
        ContaMedica.objects.create(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-SEM-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-SEM-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_paciente_sem_001",
            data_atendimento=date(2026, 1, 14),
            competencia="01/2026",
            status_conta=StatusConta.PROCESSADA,
            valor_apresentado=Decimal("2000.00"),
            valor_glosado=Decimal("0.00"),
            valor_recuperado=Decimal("0.00"),
            valor_pago=Decimal("2000.00"),
        )
        return motivo

    def test_retorna_200_e_lista_ordenada_por_volume(
        self, usuario_a, unidade_a, convenio_serpram
    ):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        assert isinstance(data, list)
        assert len(data) >= 2

        # Primeiro item deve ser o de maior volume/frequência (OPM-0001 aparece 2x)
        primeiro = data[0]
        assert primeiro["codigo_item"] == "OPM-0001"
        assert primeiro["qtd"] == 2
        assert primeiro["valor_total_glosado"] == Decimal("1600.00")
        assert "representatividade_percentual" in primeiro

        # Ordenação decrescente por volume
        volumes = [item["qtd"] for item in data]
        assert volumes == sorted(volumes, reverse=True)

    def test_campos_obrigatorios_por_item(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        for item in data:
            for campo in (
                "codigo_item",
                "descricao",
                "tipo_item",
                "eh_opme",
                "qtd",
                "valor_total_glosado",
                "representatividade_percentual",
            ):
                assert campo in item, f"Campo {campo} ausente em {item}"

    def test_ordenacao_por_valor(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026&ordenar_por=valor"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        valores = [
            Decimal(str(item["valor_total_glosado"])) for item in data
        ]
        assert valores == sorted(valores, reverse=True)

    def test_exclui_itens_sem_glosa(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        codigos = [item["codigo_item"] for item in data]
        # A conta sem glosa não contribui com itens; todos os itens listados têm glosa
        assert all(Decimal(str(item["valor_total_glosado"])) > 0 for item in data)

    def test_filtro_por_competencia(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        # Cria glosa em outra competência
        motivo = _motivo(codigo="2004", descricao="Outro motivo (AC)")
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-COMP2-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-COMP2-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_paciente_comp2",
            competencia="02/2026",
            data_atendimento=date(2026, 2, 10),
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("500.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "OPM-0003",
                    "descricao": "Item Fevereiro (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("1000.00"),
                    "valor_glosado": Decimal("500.00"),
                }
            ],
            motivo=motivo,
        )
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        # Não deve conter o item de 02/2026
        assert not any(item["codigo_item"] == "OPM-0003" for item in data)


# ============================================================================
# AC-014-02 — Rank de motivos de glosa por competência
# ============================================================================

@pytest.mark.django_db
class TestRankMotivos:
    """AC-014-02: GET /api/v1/relatorios/analiticos/rank-motivos/

    Retorna principais motivos de glosa por competência (mês/competência),
    ordenados por volume/valor.
    """

    BASE_URL = "/api/v1/relatorios/analiticos/rank-motivos/"

    def _cenario(self, usuario_a, unidade_a, convenio_serpram):
        motivo_a = _motivo(codigo="2003", descricao="Material não coberto (AC)")
        motivo_b = _motivo(codigo="2004", descricao="Falta de autorização (AC)")

        # motivo_a com maior volume em 01/2026
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-MA-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-MA-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_motivo_a_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 5),
            valor_apresentado=Decimal("4000.00"),
            valor_glosado=Decimal("800.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-MA-01",
                    "descricao": "Item Motivo A (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("4000.00"),
                    "valor_glosado": Decimal("800.00"),
                }
            ],
            motivo=motivo_a,
        )
        # motivo_b com menor volume em 01/2026
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-MB-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-MB-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_motivo_b_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 7),
            valor_apresentado=Decimal("1500.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-MB-01",
                    "descricao": "Item Motivo B (AC)",
                    "tipo_item": TipoItem.MEDICAMENTO,
                    "valor_total": Decimal("1500.00"),
                    "valor_glosado": Decimal("300.00"),
                }
            ],
            motivo=motivo_b,
        )
        return motivo_a, motivo_b

    def test_retorna_200_e_lista_ordenada_por_impacto(
        self, usuario_a, unidade_a, convenio_serpram
    ):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        assert isinstance(data, list)
        assert len(data) >= 2

        primeiro = data[0]
        assert primeiro["codigo_motivo"] == "2003"
        assert primeiro["descricao_motivo"] == "Material não coberto (AC)"
        assert primeiro["qtd_ocorrencias"] >= 1
        assert Decimal(str(primeiro["valor_acumulado_glosado"])) == Decimal("800.00")
        assert "representatividade_percentual" in primeiro

        valores = [Decimal(str(i["valor_acumulado_glosado"])) for i in data]
        assert valores == sorted(valores, reverse=True)

    def test_agrupa_por_competencia(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        # Mesmo motivo em outra competência
        motivo = _motivo(codigo="2005", descricao="Motivo Competência (AC)")
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-COMP-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-COMP-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_comp_001",
            competencia="02/2026",
            data_atendimento=date(2026, 2, 1),
            valor_apresentado=Decimal("2000.00"),
            valor_glosado=Decimal("400.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-COMP-01",
                    "descricao": "Item Competência (AC)",
                    "tipo_item": TipoItem.OUTRO,
                    "valor_total": Decimal("2000.00"),
                    "valor_glosado": Decimal("400.00"),
                }
            ],
            motivo=motivo,
        )
        client = _auth_client(usuario_a)
        resp_01 = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026"
        )
        assert resp_01.status_code == status.HTTP_200_OK, resp_01.content
        dados_01 = resp_01.data.get("results", resp_01.data)
        assert not any(i["codigo_motivo"] == "2005" for i in dados_01)

        resp_02 = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=02/2026"
        )
        assert resp_02.status_code == status.HTTP_200_OK, resp_02.content
        dados_02 = resp_02.data.get("results", resp_02.data)
        assert any(i["codigo_motivo"] == "2005" for i in dados_02)


# ============================================================================
# AC-014-03 — Contas glosadas (apenas valor_glosado > 0)
# ============================================================================

@pytest.mark.django_db
class TestContasGlosadas:
    """AC-014-03: GET /api/v1/relatorios/analiticos/contas-glosadas/

    Retorna APENAS contas com glosa (valor_glosado > 0), com filtros por
    competência, data e status de recuperação. Paginação por cursor.
    """

    BASE_URL = "/api/v1/relatorios/analiticos/contas-glosadas/"

    def _cenario(self, usuario_a, unidade_a, convenio_serpram):
        motivo = _motivo(codigo="2003", descricao="Material não coberto (AC)")

        # Conta COM glosa (deve aparecer)
        conta_glosa = _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-G-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-G-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_conta_glosa_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("1000.00"),
            valor_recuperado=Decimal("200.00"),
            itens=[
                {
                    "codigo_item": "ITEM-G-01",
                    "descricao": "Item Conta Glosa (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("5000.00"),
                    "valor_glosado": Decimal("1000.00"),
                }
            ],
            motivo=motivo,
            status_glosa=StatusGlosa.EM_RECURSO,
        )

        # Conta SEM glosa (valor_glosado=0, NÃO deve aparecer)
        ContaMedica.objects.create(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-SG-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-SG-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_conta_sem_glosa_001",
            data_atendimento=date(2026, 1, 11),
            competencia="01/2026",
            status_conta=StatusConta.PROCESSADA,
            valor_apresentado=Decimal("3000.00"),
            valor_glosado=Decimal("0.00"),
            valor_recuperado=Decimal("0.00"),
            valor_pago=Decimal("3000.00"),
        )

        # Conta com glosa em outra competência (para teste de filtro)
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-G2-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-G2-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_conta_glosa_002",
            competencia="02/2026",
            data_atendimento=date(2026, 2, 10),
            valor_apresentado=Decimal("2000.00"),
            valor_glosado=Decimal("500.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-G2-01",
                    "descricao": "Item Conta Glosa 2 (AC)",
                    "tipo_item": TipoItem.MEDICAMENTO,
                    "valor_total": Decimal("2000.00"),
                    "valor_glosado": Decimal("500.00"),
                }
            ],
            motivo=motivo,
        )
        return conta_glosa

    def test_retorna_200_e_apenas_contas_com_glosa(
        self, usuario_a, unidade_a, convenio_serpram
    ):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        assert isinstance(data, list)
        assert len(data) >= 1
        for conta in data:
            assert Decimal(str(conta["valor_glosado"])) > 0

    def test_campos_obrigatorios(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        data = resp.data.get("results", resp.data)
        for conta in data:
            for campo in (
                "numero_conta",
                "numero_guia",
                "paciente_ref",
                "competencia",
                "data_atendimento",
                "valor_apresentado",
                "valor_glosado",
                "valor_recuperado",
                "status_recuperacao",
            ):
                assert campo in conta, f"Campo {campo} ausente em {conta}"

    def test_filtro_por_competencia(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp_01 = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=01/2026"
        )
        assert resp_01.status_code == status.HTTP_200_OK, resp_01.content
        dados_01 = resp_01.data.get("results", resp_01.data)
        assert all(c["competencia"] == "01/2026" for c in dados_01)

        resp_02 = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}&competencia=02/2026"
        )
        assert resp_02.status_code == status.HTTP_200_OK, resp_02.content
        dados_02 = resp_02.data.get("results", resp_02.data)
        assert all(c["competencia"] == "02/2026" for c in dados_02)

    def test_filtro_por_data(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}"
            f"&data_inicio=2026-01-01&data_fim=2026-01-31"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        dados = resp.data.get("results", resp.data)
        for conta in dados:
            data_conta = conta.get("data_atendimento")
            assert data_conta is not None
            assert "2026-01" in str(data_conta)

    def test_filtro_por_status_recuperacao(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(
            f"{self.BASE_URL}?unidade_id={unidade_a.id}"
            f"&status_recuperacao=em_recurso"
        )
        assert resp.status_code == status.HTTP_200_OK, resp.content
        dados = resp.data.get("results", resp.data)
        for conta in dados:
            assert conta.get("status_recuperacao") == "em_recurso"

    def test_paginacao_cursor(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}&page_size=1")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        assert "results" in resp.data or isinstance(resp.data, list)


# ============================================================================
# AC-014-04 — Métricas estatísticas
# ============================================================================

@pytest.mark.django_db
class TestMetricas:
    """AC-014-04: GET /api/v1/relatorios/analiticos/metricas/

    Retorna ticket_medio_glosa_conta, ticket_medio_glosa_item,
    percentual_glosa_faturamento, taxa_recuperacao_financeira (Decimal,
    divisão por zero → 0).
    """

    BASE_URL = "/api/v1/relatorios/analiticos/metricas/"

    def _cenario(self, usuario_a, unidade_a, convenio_serpram):
        motivo = _motivo(codigo="2003", descricao="Material não coberto (AC)")

        # Duas contas com glosa
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-M1-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-M1-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_metrica_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("4000.00"),
            valor_glosado=Decimal("800.00"),
            valor_recuperado=Decimal("200.00"),
            itens=[
                {
                    "codigo_item": "ITEM-M1-01",
                    "descricao": "Item M1 (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("4000.00"),
                    "valor_glosado": Decimal("800.00"),
                }
            ],
            motivo=motivo,
        )
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-M2-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-M2-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_metrica_002",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 12),
            valor_apresentado=Decimal("6000.00"),
            valor_glosado=Decimal("1200.00"),
            valor_recuperado=Decimal("400.00"),
            itens=[
                {
                    "codigo_item": "ITEM-M2-01",
                    "descricao": "Item M2 (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("6000.00"),
                    "valor_glosado": Decimal("1200.00"),
                }
            ],
            motivo=motivo,
        )

    def test_retorna_200_e_todos_campos(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        for campo in (
            "ticket_medio_glosa_conta",
            "ticket_medio_glosa_item",
            "percentual_glosa_faturamento",
            "taxa_recuperacao_financeira",
        ):
            assert campo in resp.data, f"Campo {campo} ausente em {resp.data}"

    def test_valores_sao_decimal(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        for campo in (
            "ticket_medio_glosa_conta",
            "ticket_medio_glosa_item",
            "percentual_glosa_faturamento",
            "taxa_recuperacao_financeira",
        ):
            valor = resp.data[campo]
            # Deve ser número (não NaN/nulo)
            assert valor is not None
            assert isinstance(valor, (int, float, str))

    def test_divisao_por_zero_retorna_zero(self, usuario_a, unidade_a, convenio_serpram):
        """Sem glosas na unidade → todas as métricas zeradas, nunca NaN/nulo."""
        # Cria conta sem glosa apenas
        ContaMedica.objects.create(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-ZERO-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-ZERO-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_zero_001",
            data_atendimento=date(2026, 1, 10),
            competencia="01/2026",
            status_conta=StatusConta.PROCESSADA,
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("0.00"),
            valor_recuperado=Decimal("0.00"),
            valor_pago=Decimal("1000.00"),
        )
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        for campo in (
            "ticket_medio_glosa_conta",
            "ticket_medio_glosa_item",
            "percentual_glosa_faturamento",
            "taxa_recuperacao_financeira",
        ):
            valor = resp.data.get(campo)
            assert valor is not None, f"{campo} não pode ser null"
            assert float(valor or 0) == 0.0, f"{campo} deve ser 0 quando não há glosa"

    def test_calculo_ticket_medio_conta(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        # Conta M1: glosa 800, Conta M2: glosa 1200 → média = 1000
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        ticket = Decimal(str(resp.data["ticket_medio_glosa_conta"]))
        assert ticket == Decimal("1000.00")

    def test_percentual_glosa_faturamento(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        # Faturamento = 4000 + 6000 = 10000; glosa = 800 + 1200 = 2000 → 20%
        client = _auth_client(usuario_a)
        resp = client.get(f"{self.BASE_URL}?unidade_id={unidade_a.id}")
        assert resp.status_code == status.HTTP_200_OK, resp.content
        pct = Decimal(str(resp.data["percentual_glosa_faturamento"]))
        assert pct == Decimal("20.00")


# ============================================================================
# AC-014-05 — Relatório mestre exportável (XLSX/CSV assíncrono)
# ============================================================================

@pytest.mark.django_db
class TestRelatorioMestre:
    """AC-014-05: POST /api/v1/relatorios/analiticos/mestre/exportar/

    Cria RelatorioExportacao assíncrona (Celery) em XLSX/CSV cruzando conta,
    paciente, senha, competência, datas, itens, classificação OPME, valores,
    motivo da glosa, status de recuperação.
    """

    BASE_URL = "/api/v1/relatorios/analiticos/mestre/exportar/"

    @pytest.fixture(autouse=True)
    def _eager_celery(self, settings):
        settings.CELERY_TASK_ALWAYS_EAGER = True
        settings.CELERY_TASK_EAGER_PROPAGATES = True

    def _cenario(self, usuario_a, unidade_a, convenio_serpram):
        motivo = _motivo(codigo="2003", descricao="Material não coberto (AC)")
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-MESTRE-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-MESTRE-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_mestre_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("1000.00"),
            valor_recuperado=Decimal("200.00"),
            itens=[
                {
                    "codigo_item": "ITEM-MESTRE-01",
                    "descricao": "Item Mestre OPME (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("5000.00"),
                    "valor_glosado": Decimal("1000.00"),
                }
            ],
            motivo=motivo,
            status_glosa=StatusGlosa.EM_RECURSO,
        )

    def _payload(self, formato="xlsx", unidade_id=None, competencia="01/2026"):
        return {
            "formato": formato,
            "filtros": {
                "unidade_id": str(unidade_id) if unidade_id is not None else None,
                "competencia": competencia,
                "data_inicio": "2026-01-01",
                "data_fim": "2026-01-31",
            },
        }

    def test_post_retorna_201_com_relatorio_id_e_status(
        self, usuario_a, unidade_a, convenio_serpram
    ):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.post(
            self.BASE_URL,
            self._payload(formato="xlsx", unidade_id=unidade_a.id),
            format="json",
        )
        assert resp.status_code == status.HTTP_201_CREATED, resp.content
        assert "relatorio_id" in resp.data
        assert "status" in resp.data
        assert resp.data["status"] in ("pendente", "processando")

    def test_cria_RelatorioExportacao_com_status_apropriado(
        self, usuario_a, unidade_a, convenio_serpram
    ):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        resp = client.post(
            self.BASE_URL,
            self._payload(formato="csv", unidade_id=unidade_a.id),
            format="json",
        )
        assert resp.status_code == status.HTTP_201_CREATED, resp.content
        rel_id = resp.data["relatorio_id"]
        relatorio = RelatorioExportacao.objects.get(id=rel_id)
        assert relatorio.tipo == "mestre" or relatorio.tipo == "contas_medicas"
        assert relatorio.formato in ("xlsx", "csv")
        assert relatorio.status in ("pendente", "processando", "concluido")
        assert relatorio.unidade_id == unidade_a.id
        assert relatorio.owner_id == usuario_a.id or relatorio.solicitado_por_id == usuario_a.id

    def test_formato_xlsx_e_csv(self, usuario_a, unidade_a, convenio_serpram):
        self._cenario(usuario_a, unidade_a, convenio_serpram)
        client = _auth_client(usuario_a)
        for formato in ("xlsx", "csv"):
            resp = client.post(
                self.BASE_URL,
                self._payload(formato=formato, unidade_id=unidade_a.id),
                format="json",
            )
            assert resp.status_code == status.HTTP_201_CREATED, f"{formato}: {resp.content}"
            assert "relatorio_id" in resp.data

    def test_isolamento_por_unidade_na_exportacao(
        self, usuario_multi, unidade_a, unidade_b, convenio_serpram
    ):
        """Dados da unidade B não vazam na exportação da unidade A (CONST-012)."""
        # Cenário na unidade A
        self._cenario(usuario_multi, unidade_a, convenio_serpram)
        # Cenário na unidade B (outro hospital)
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_b,
            convenio=convenio_serpram,
            numero_conta=f"CTA-B-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-B-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_unidade_b_001",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("9999.00"),
            valor_glosado=Decimal("999.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-UNIDADE-B",
                    "descricao": "Item Unidade B (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("9999.00"),
                    "valor_glosado": Decimal("999.00"),
                }
            ],
            motivo=_motivo(codigo="2006", descricao="Motivo B (AC)"),
        )
        client = _auth_client(usuario_multi)
        resp = client.post(
            self.BASE_URL,
            self._payload(formato="xlsx", unidade_id=unidade_a.id),
            format="json",
        )
        assert resp.status_code == status.HTTP_201_CREATED, resp.content
        relatorio = RelatorioExportacao.objects.get(id=resp.data["relatorio_id"])
        assert relatorio.unidade_id == unidade_a.id


# ============================================================================
# Isolamento por unidade (CONST-012) nos endpoints analíticos
# ============================================================================

@pytest.mark.django_db
class TestIsolamentoUnidadeAnaliticos:
    """CONST-012: alternar unidade não vaza dados entre hospitais."""

    def test_rank_ofensores_isolado_por_unidade(
        self, usuario_multi, unidade_a, unidade_b, convenio_serpram
    ):
        motivo = _motivo(codigo="2003", descricao="Isolamento (AC)")
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-ISO-A-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-ISO-A-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_iso_a",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-ISO-A",
                    "descricao": "Item Unidade A (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("1000.00"),
                    "valor_glosado": Decimal("300.00"),
                }
            ],
            motivo=motivo,
        )
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_b,
            convenio=convenio_serpram,
            numero_conta=f"CTA-ISO-B-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-ISO-B-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_iso_b",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("1500.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-ISO-B",
                    "descricao": "Item Unidade B (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("5000.00"),
                    "valor_glosado": Decimal("1500.00"),
                }
            ],
            motivo=motivo,
        )
        client = _auth_client(usuario_multi)
        resp_a = client.get(
            f"/api/v1/relatorios/analiticos/rank-ofensores/?unidade_id={unidade_a.id}"
        )
        assert resp_a.status_code == status.HTTP_200_OK, resp_a.content
        dados_a = resp_a.data.get("results", resp_a.data)
        codigos_a = [i["codigo_item"] for i in dados_a]
        assert "ITEM-ISO-A" in codigos_a
        assert "ITEM-ISO-B" not in codigos_a

        resp_b = client.get(
            f"/api/v1/relatorios/analiticos/rank-ofensores/?unidade_id={unidade_b.id}"
        )
        assert resp_b.status_code == status.HTTP_200_OK, resp_b.content
        dados_b = resp_b.data.get("results", resp_b.data)
        codigos_b = [i["codigo_item"] for i in dados_b]
        assert "ITEM-ISO-B" in codigos_b
        assert "ITEM-ISO-A" not in codigos_b

    def test_contas_glosadas_isolado_por_unidade(
        self, usuario_multi, unidade_a, unidade_b, convenio_serpram
    ):
        motivo = _motivo(codigo="2003", descricao="Isolamento (AC)")
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_a,
            convenio=convenio_serpram,
            numero_conta=f"CTA-CG-A-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-CG-A-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_cg_a",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-CG-A",
                    "descricao": "Item CG A (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("1000.00"),
                    "valor_glosado": Decimal("300.00"),
                }
            ],
            motivo=motivo,
        )
        _criar_conta_com_itens_e_glosa(
            unidade=unidade_b,
            convenio=convenio_serpram,
            numero_conta=f"CTA-CG-B-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-CG-B-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_cg_b",
            competencia="01/2026",
            data_atendimento=date(2026, 1, 10),
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("1500.00"),
            valor_recuperado=Decimal("0.00"),
            itens=[
                {
                    "codigo_item": "ITEM-CG-B",
                    "descricao": "Item CG B (AC)",
                    "tipo_item": TipoItem.OPME,
                    "valor_total": Decimal("5000.00"),
                    "valor_glosado": Decimal("1500.00"),
                }
            ],
            motivo=motivo,
        )
        client = _auth_client(usuario_multi)
        resp_a = client.get(
            f"/api/v1/relatorios/analiticos/contas-glosadas/?unidade_id={unidade_a.id}"
        )
        assert resp_a.status_code == status.HTTP_200_OK, resp_a.content
        contas_a = resp_a.data.get("results", resp_a.data)
        numeros_a = [c["numero_conta"] for c in contas_a]
        assert any("CTA-CG-A" in n for n in numeros_a)
        assert not any("CTA-CG-B" in n for n in numeros_a)


