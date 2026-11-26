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
        nome="Hospital Status Serpram Test",
        cnpj="66778899000144",
        codigo_sus="667788",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_status",
        email="status@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestFiltroStatusContasSerpram:
    """AC-09: Eliminação da opção 'Não Recebida' e suporte aos status reais do convênio."""

    def test_status_nao_recebida_rejeitado_ou_inexistente(self, usuario, unidade):
        client = _auth_client(usuario)
        # Tentar filtrar por status inválido / depreciado 'nao_recebida'
        resp = client.get(f"/api/v1/contas/?unidade_id={unidade.id}&status=nao_recebida")
        # Deve retornar 400 Bad Request ou lista vazia sem explodir
        assert resp.status_code in (400, 422)

    def test_status_validos_serpram_aceitos(self, usuario, unidade):
        client = _auth_client(usuario)
        for st in ["recebida", "com_glosa", "em_recurso"]:
            resp = client.get(f"/api/v1/contas/?unidade_id={unidade.id}&status={st}")
            assert resp.status_code == 200
