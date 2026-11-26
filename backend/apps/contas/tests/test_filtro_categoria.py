from decimal import Decimal
import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Usuario, Perfil
from apps.contas.models import ContaMedica, ItemConta
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


@pytest.fixture
def unidade(db):
    return Unidade.objects.create(
        nome="Hospital Filtro Categoria Test",
        cnpj="55667788000155",
        codigo_sus="556677",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_categoria",
        email="categoria@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestFiltroCategoriaOPME:
    """AC-08: Filtro categoria=opme vs categoria=demais isola corretamente itens OPME."""

    def test_filtro_categoria_opme_e_demais(self, usuario, unidade):
        conta_opme = ContaMedica.objects.create(
            unidade=unidade,
            numero_conta="CTA-OPME-ONLY",
            numero_guia="GUI-OPME",
            paciente_ref="hash_opme",
            valor_apresentado=Decimal("3000.00"),
            valor_pago=Decimal("3000.00"),
            competencia="01/2026",
            data_atendimento="2026-01-05",
        )
        ItemConta.objects.create(
            conta=conta_opme,
            codigo_item="OPM-01",
            descricao="PROTESE DE QUADRIL",
            quantidade=1,
            valor_total=Decimal("3000.00"),
            tipo_item="OPME",
        )

        conta_demais = ContaMedica.objects.create(
            unidade=unidade,
            numero_conta="CTA-DEMAIS-ONLY",
            numero_guia="GUI-DEMAIS",
            paciente_ref="hash_demais",
            valor_apresentado=Decimal("50.00"),
            valor_pago=Decimal("50.00"),
            competencia="01/2026",
            data_atendimento="2026-01-06",
        )
        ItemConta.objects.create(
            conta=conta_demais,
            codigo_item="MED-01",
            descricao="DIPIRONA 500MG",
            quantidade=2,
            valor_total=Decimal("50.00"),
            tipo_item="MEDICAMENTO",
        )

        client = _auth_client(usuario)

        # 1. Filtro categoria=opme
        resp_opme = client.get(f"/api/v1/contas/?unidade_id={unidade.id}&categoria=opme")
        assert resp_opme.status_code == 200
        results_opme = resp_opme.data.get("results", resp_opme.data)
        numeros_opme = [c["numero_conta"] for c in results_opme]
        assert "CTA-OPME-ONLY" in numeros_opme
        assert "CTA-DEMAIS-ONLY" not in numeros_opme

        # 2. Filtro categoria=demais
        resp_demais = client.get(f"/api/v1/contas/?unidade_id={unidade.id}&categoria=demais")
        assert resp_demais.status_code == 200
        results_demais = resp_demais.data.get("results", resp_demais.data)
        numeros_demais = [c["numero_conta"] for c in results_demais]
        assert "CTA-DEMAIS-ONLY" in numeros_demais
        assert "CTA-OPME-ONLY" not in numeros_demais
