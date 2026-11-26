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
        nome="Hospital Deep Lookup Test",
        cnpj="44556677000166",
        codigo_sus="445566",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_deeplookup",
        email="deeplookup@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestDeepLookupContaMedica:
    """AC-07: Deep lookup por número da conta retorna imediatamente conta com itens e totais."""

    def test_deep_lookup_por_numero_conta_exato(self, usuario, unidade):
        conta = ContaMedica.objects.create(
            unidade=unidade,
            numero_conta="CTA-EXATA-9988",
            numero_guia="GUI-8899",
            paciente_ref="hash_pac_deeplookup",
            valor_apresentado=Decimal("1500.00"),
            valor_glosado=Decimal("100.00"),
            valor_pago=Decimal("1400.00"),
            competencia="02/2026",
            data_atendimento="2026-02-01",
        )
        ItemConta.objects.create(
            conta=conta,
            codigo_item="OPM-99",
            descricao="STENT CORONARIO",
            quantidade=1,
            valor_total=Decimal("1500.00"),
            valor_liberado=Decimal("1400.00"),
            valor_glosado=Decimal("100.00"),
            tipo_item="OPME",
        )

        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/contas/?unidade_id={unidade.id}&numero_conta=CTA-EXATA-9988")
        assert resp.status_code == 200

        results = resp.data.get("results", resp.data)
        assert len(results) == 1
        conta_retornada = results[0]
        assert conta_retornada["numero_conta"] == "CTA-EXATA-9988"
        # Detalhe / itens presentes ou acessíveis
        resp_detalhe = client.get(f"/api/v1/contas/{conta.id}/")
        assert resp_detalhe.status_code == 200
        assert "itens" in resp_detalhe.data
        assert len(resp_detalhe.data["itens"]) == 1
        assert resp_detalhe.data["itens"][0]["eh_opme"] is True
