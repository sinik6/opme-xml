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
def duas_unidades(db):
    u1 = Unidade.objects.create(
        nome="Hospital Santa Thereza - Isolamento",
        cnpj="77889900000133",
        codigo_sus="778899",
    )
    u2 = Unidade.objects.create(
        nome="Palmas Medical - Isolamento",
        cnpj="88990011000122",
        codigo_sus="889900",
    )
    return u1, u2


@pytest.fixture
def usuario_multi(db, duas_unidades):
    u1, u2 = duas_unidades
    user = Usuario.objects.create_user(
        username="user_multi",
        email="multi@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(u1, u2)
    return user


@pytest.mark.django_db
class TestIsolamentoHospitalarContas:
    """AC-21: Selecionar unidade_id reflete estritamente aquele hospital sem vazamento cruzado."""

    def test_isolamento_estrito_por_hospital(self, usuario_multi, duas_unidades):
        u1, u2 = duas_unidades

        ContaMedica.objects.create(
            unidade=u1,
            numero_conta="CTA-HOSP-01",
            numero_guia="GUI-HOSP-01",
            paciente_ref="hash_u1",
            valor_apresentado=Decimal("1000.00"),
            valor_pago=Decimal("1000.00"),
            competencia="01/2026",
            data_atendimento="2026-01-01",
        )
        ContaMedica.objects.create(
            unidade=u2,
            numero_conta="CTA-HOSP-02",
            numero_guia="GUI-HOSP-02",
            paciente_ref="hash_u2",
            valor_apresentado=Decimal("2000.00"),
            valor_pago=Decimal("2000.00"),
            competencia="01/2026",
            data_atendimento="2026-01-02",
        )

        client = _auth_client(usuario_multi)

        # 1. Filtro hospital U1
        resp_u1 = client.get(f"/api/v1/contas/?unidade_id={u1.id}")
        assert resp_u1.status_code == 200
        results_u1 = resp_u1.data.get("results", resp_u1.data)
        contas_u1 = [c["numero_conta"] for c in results_u1]
        assert "CTA-HOSP-01" in contas_u1
        assert "CTA-HOSP-02" not in contas_u1

        # 2. Filtro hospital U2
        resp_u2 = client.get(f"/api/v1/contas/?unidade_id={u2.id}")
        assert resp_u2.status_code == 200
        results_u2 = resp_u2.data.get("results", resp_u2.data)
        contas_u2 = [c["numero_conta"] for c in results_u2]
        assert "CTA-HOSP-02" in contas_u2
        assert "CTA-HOSP-01" not in contas_u2
