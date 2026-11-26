from decimal import Decimal
import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Usuario, Perfil
from apps.contas.models import ContaMedica
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


@pytest.fixture
def unidade(db):
    return Unidade.objects.create(
        nome="Hospital Santa Thereza - KPIs",
        cnpj="22334455000188",
        codigo_sus="654321",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="faturista_kpi",
        email="kpi@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestKPIsTISSEquationAndReactivity:
    """AC-04 e AC-05: Validação da equação TISS (V_pago) e reatividade dos KPIs ao filtro temporal."""

    def test_formula_tiss_kpis_contas(self, usuario, unidade):
        """AC-04: total_pago = (total_apresentado - total_glosado) + total_recuperado."""
        ContaMedica.objects.create(
            unidade=unidade,
            numero_conta="CTA-TISS-01",
            numero_guia="GUI-TISS-01",
            paciente_ref="hash_tiss_01",
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("50.00"),
            valor_pago=Decimal("850.00"),
            competencia="01/2026",
            data_atendimento="2026-01-15",
        )

        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/contas/?unidade_id={unidade.id}")
        assert resp.status_code == 200

        # O payload deve conter o bloco de totais/KPIs consolidados do recorte
        totais = resp.data.get("totais", resp.data.get("kpis", {}))
        assert Decimal(str(totais.get("total_apresentado"))) == Decimal("1000.00")
        assert Decimal(str(totais.get("total_glosado"))) == Decimal("200.00")
        assert Decimal(str(totais.get("total_recuperado"))) == Decimal("50.00")
        assert Decimal(str(totais.get("total_pago"))) == Decimal("850.00")

    def test_kpis_reativos_ao_filtro_competencia(self, usuario, unidade):
        """AC-05: Ao filtrar competencia=01/2026, os KPIs refletem estritamente as contas de 01/2026."""
        # Conta Janeiro/2026
        ContaMedica.objects.create(
            unidade=unidade,
            numero_conta="CTA-JAN",
            numero_guia="GUI-JAN",
            paciente_ref="hash_jan",
            valor_apresentado=Decimal("2000.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("0.00"),
            valor_pago=Decimal("1700.00"),
            competencia="01/2026",
            data_atendimento="2026-01-10",
        )
        # Conta Fevereiro/2026
        ContaMedica.objects.create(
            unidade=unidade,
            numero_conta="CTA-FEV",
            numero_guia="GUI-FEV",
            paciente_ref="hash_fev",
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("1000.00"),
            valor_recuperado=Decimal("200.00"),
            valor_pago=Decimal("4200.00"),
            competencia="02/2026",
            data_atendimento="2026-02-12",
        )

        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/contas/?unidade_id={unidade.id}&competencia=01/2026")
        assert resp.status_code == 200

        totais = resp.data.get("totais", resp.data.get("kpis", {}))
        assert Decimal(str(totais.get("total_apresentado"))) == Decimal("2000.00")
        assert Decimal(str(totais.get("total_glosado"))) == Decimal("300.00")
        assert Decimal(str(totais.get("total_pago"))) == Decimal("1700.00")
