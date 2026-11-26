import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Usuario, Perfil
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


@pytest.fixture
def unidade(db):
    return Unidade.objects.create(
        nome="Hospital Pagamentos Serpram Test",
        cnpj="30303030000100",
        codigo_sus="303030",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_serpram",
        email="serpram@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestMatrizCompetenciasSerpram:
    """AC-20: GET /api/v1/pagamentos/matriz-competencias/ retorna linha do tempo de competências."""

    def test_matriz_competencias_serpram_timeline(self, usuario, unidade):
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/pagamentos/matriz-competencias/?convenio=serpram&unidade_id={unidade.id}")
        assert resp.status_code == 200
        assert isinstance(resp.data, list) or "results" in resp.data
