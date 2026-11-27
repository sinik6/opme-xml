"""Critérios de aceite da Feature 017 — Pagamentos: Matriz de Competências Serpram.

Testes RED (TDD): devem FALHAR até o backend ser implementado.
Não implementar backend ainda.
"""

from datetime import date
from decimal import Decimal
import uuid

import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica
from apps.unidades.models import Convenio, Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


def _matriz_results(resp):
    """Extrai a lista de resultados da resposta (paginada ou não)."""
    data = resp.data
    if isinstance(data, dict):
        return data.get("results", data)
    return data


def _dec(valor) -> Decimal:
    return Decimal(str(valor))


# ---------------------------------------------------------------------------
# Fixtures (dados anonimizados — nenhum CPF/nome real de paciente)
# ---------------------------------------------------------------------------

@pytest.fixture
def unidade_santa_thereza(db):
    return Unidade.objects.create(
        nome="Hospital Santa Thereza (AC)",
        cnpj="11111111000191",
        codigo_sus="AC0001",
    )


@pytest.fixture
def convenio_serpram(db):
    return Convenio.objects.create(
        nome="Serpram",
        registro_ans="111222",
        tipo="operadora",
    )


@pytest.fixture
def convenio_outro(db):
    return Convenio.objects.create(
        nome="Outra Operadora (AC)",
        registro_ans="333444",
        tipo="operadora",
    )


@pytest.fixture
def usuario_admin(db, unidade_santa_thereza):
    user = Usuario.objects.create_user(
        username="admin_serpram_ac",
        email="admin_serpram_ac@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_santa_thereza)
    return user


# ---------------------------------------------------------------------------
# Helper de criação de conta Serpram
# ---------------------------------------------------------------------------

def _criar_conta_serpram(
    unidade,
    convenio,
    data_atendimento,
    valor_apresentado,
    valor_glosado=Decimal("0.00"),
    valor_pago=None,
    status="processada",
):
    """Cria ContaMedica do convênio Serpram.

    No escopo Serpram, volume faturado = volume pago (demonstrativos já
    processados/pagos), portanto valor_pago default = valor_apresentado.
    """
    if isinstance(data_atendimento, str):
        data_atendimento = date.fromisoformat(data_atendimento)
    if valor_pago is None:
        valor_pago = valor_apresentado
    return ContaMedica.objects.create(
        unidade=unidade,
        convenio=convenio,
        numero_conta=f"CTA-{uuid.uuid4().hex[:8]}",
        numero_guia=f"GUI-{uuid.uuid4().hex[:8]}",
        paciente_ref="hash_paciente_anonimizado",
        data_atendimento=data_atendimento,
        competencia=data_atendimento.strftime("%m/%Y"),
        status_conta=status,
        valor_apresentado=valor_apresentado,
        valor_glosado=valor_glosado,
        valor_recuperado=Decimal("0.00"),
        valor_pago=valor_pago,
    )


# ---------------------------------------------------------------------------
# AC-017-01 — linha do tempo contínua crescente (Mês 1, Mês 2, ...)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestMatrizLinhaTempoCrescente:
    """AC-017-01: GET retorna competências em ordem contínua crescente."""

    def test_retorna_competencias_ordenadas_crescente(
        self, usuario_admin, unidade_santa_thereza, convenio_serpram
    ):
        # Cria contas em competências intencionalmente desordenadas.
        _criar_conta_serpram(
            unidade_santa_thereza, convenio_serpram, "2026-03-10", Decimal("1000.00")
        )
        _criar_conta_serpram(
            unidade_santa_thereza, convenio_serpram, "2026-01-10", Decimal("500.00")
        )
        _criar_conta_serpram(
            unidade_santa_thereza, convenio_serpram, "2026-02-10", Decimal("800.00")
        )

        client = _auth_client(usuario_admin)
        resp = client.get(
            f"/api/v1/pagamentos/matriz-competencias/"
            f"?convenio=serpram&unidade_id={unidade_santa_thereza.id}"
        )
        assert resp.status_code == 200

        results = _matriz_results(resp)
        competencias = [item["competencia"] for item in results]

        assert competencias == sorted(competencias)
        assert competencias == ["01/2026", "02/2026", "03/2026"]

    def test_retorna_vazio_sem_contas(self, usuario_admin, unidade_santa_thereza, convenio_serpram):
        client = _auth_client(usuario_admin)
        resp = client.get(
            f"/api/v1/pagamentos/matriz-competencias/"
            f"?convenio=serpram&unidade_id={unidade_santa_thereza.id}"
        )
        assert resp.status_code == 200
        assert _matriz_results(resp) == []


# ---------------------------------------------------------------------------
# AC-017-02 — cada referência exibe campos da competência
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestMatrizReferenciaCampos:
    """AC-017-02: cada referência exibe competencia, volumes, qtd e valor de glosas."""

    def test_campos_por_referencia(self, usuario_admin, unidade_santa_thereza, convenio_serpram):
        # Duas contas na mesma competência, uma com glosa.
        _criar_conta_serpram(
            unidade_santa_thereza,
            convenio_serpram,
            "2026-01-10",
            Decimal("2000.00"),
            valor_glosado=Decimal("300.00"),
            valor_pago=Decimal("2000.00"),
        )
        _criar_conta_serpram(
            unidade_santa_thereza,
            convenio_serpram,
            "2026-01-15",
            Decimal("1000.00"),
            valor_glosado=Decimal("0.00"),
            valor_pago=Decimal("1000.00"),
        )

        client = _auth_client(usuario_admin)
        resp = client.get(
            f"/api/v1/pagamentos/matriz-competencias/"
            f"?convenio=serpram&unidade_id={unidade_santa_thereza.id}"
        )
        assert resp.status_code == 200

        results = _matriz_results(resp)
        ref_jan = next(item for item in results if item["competencia"] == "01/2026")

        assert _dec(ref_jan["volume_faturado"]) == Decimal("3000.00")
        assert _dec(ref_jan["volume_pago"]) == Decimal("3000.00")
        assert ref_jan["qtd_glosas"] == 1
        assert _dec(ref_jan["valor_glosas"]) == Decimal("300.00")

    def test_volume_faturado_igual_volume_pago_escopo_serpram(
        self, usuario_admin, unidade_santa_thereza, convenio_serpram
    ):
        _criar_conta_serpram(
            unidade_santa_thereza,
            convenio_serpram,
            "2026-02-05",
            Decimal("1500.00"),
            valor_glosado=Decimal("0.00"),
        )

        client = _auth_client(usuario_admin)
        resp = client.get(
            f"/api/v1/pagamentos/matriz-competencias/"
            f"?convenio=serpram&unidade_id={unidade_santa_thereza.id}"
        )
        assert resp.status_code == 200

        results = _matriz_results(resp)
        ref_fev = next(item for item in results if item["competencia"] == "02/2026")
        assert _dec(ref_fev["volume_faturado"]) == _dec(ref_fev["volume_pago"])
        assert _dec(ref_fev["volume_faturado"]) == Decimal("1500.00")


# ---------------------------------------------------------------------------
# AC-017-03 — escopo convênio único Serpram (sem vazar outros convênios/unidades)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestMatrizEscopoSerpram:
    """AC-017-03: filtra apenas contas do convênio Serpram."""

    def test_nao_inclui_contas_de_outro_convenio_mesma_unidade(
        self, usuario_admin, unidade_santa_thereza, convenio_serpram, convenio_outro
    ):
        _criar_conta_serpram(
            unidade_santa_thereza, convenio_serpram, "2026-01-10", Decimal("1000.00")
        )
        # Conta de outro convênio na mesma unidade — não deve aparecer.
        ContaMedica.objects.create(
            unidade=unidade_santa_thereza,
            convenio=convenio_outro,
            numero_conta=f"CTA-OUTRO-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-OUTRO-{uuid.uuid4().hex[:8]}",
            paciente_ref="hash_outro_convenio",
            data_atendimento="2026-01-10",
            competencia="01/2026",
            status_conta="processada",
            valor_apresentado=Decimal("9999.00"),
            valor_glosado=Decimal("999.00"),
            valor_pago=Decimal("9999.00"),
        )

        client = _auth_client(usuario_admin)
        resp = client.get(
            f"/api/v1/pagamentos/matriz-competencias/"
            f"?convenio=serpram&unidade_id={unidade_santa_thereza.id}"
        )
        assert resp.status_code == 200

        results = _matriz_results(resp)
        assert len(results) == 1
        assert results[0]["competencia"] == "01/2026"
        assert _dec(results[0]["volume_faturado"]) == Decimal("1000.00")
        assert _dec(results[0]["volume_pago"]) == Decimal("1000.00")

    def test_nao_inclui_contas_de_outra_unidade(
        self, usuario_admin, unidade_santa_thereza, convenio_serpram
    ):
        outra_unidade = Unidade.objects.create(
            nome="Outra Unidade (AC)",
            cnpj="22222222000192",
            codigo_sus="AC0002",
        )
        _criar_conta_serpram(
            unidade_santa_thereza, convenio_serpram, "2026-01-10", Decimal("1000.00")
        )
        # Conta Serpram de outra unidade — não deve aparecer para esta unidade.
        _criar_conta_serpram(
            outra_unidade, convenio_serpram, "2026-01-10", Decimal("7777.00")
        )

        client = _auth_client(usuario_admin)
        resp = client.get(
            f"/api/v1/pagamentos/matriz-competencias/"
            f"?convenio=serpram&unidade_id={unidade_santa_thereza.id}"
        )
        assert resp.status_code == 200

        results = _matriz_results(resp)
        assert len(results) == 1
        assert _dec(results[0]["volume_faturado"]) == Decimal("1000.00")

    def test_parametro_unidade_id_obrigatorio_retorna_400(
        self, usuario_admin, convenio_serpram
    ):
        client = _auth_client(usuario_admin)
        resp = client.get("/api/v1/pagamentos/matriz-competencias/?convenio=serpram")
        assert resp.status_code == 400
