import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Usuario, Perfil
from apps.catalogo.models import RegraClassificacao
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


@pytest.fixture
def unidade(db):
    return Unidade.objects.create(
        nome="Hospital Catalogo Hibrido Test",
        cnpj="20202020000100",
        codigo_sus="202020",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_catalogo",
        email="catalogo@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestDicionarioDinamicoHibridoOPME:
    """AC-17, AC-18: Motor híbrido OPME com dicionário dinâmico persistente de aprendizado contínuo."""

    def test_cadastro_manual_dicionario_termo_opme(self, usuario, unidade):
        """AC-18: POST /api/v1/catalogo/dicionario/ cria regra dinâmica com origem dicionario_usuario."""
        client = _auth_client(usuario)
        payload = {
            "codigo_item": "OPM-DYNAMIC-01",
            "descricao_normalizada": "PARAFUSO PEDICULAR TITANIO MODIFICADO",
            "tipo_item": "opme",
            "scope": "codigo",
        }
        resp = client.post("/api/v1/catalogo/dicionario/", payload, format="json")
        assert resp.status_code == 201

        # Tentativa duplicada conflitante -> 409 Conflict
        resp_conflict = client.post("/api/v1/catalogo/dicionario/", payload, format="json")
        assert resp_conflict.status_code == 409

    def test_listagem_dicionario_dinamico(self, usuario, unidade):
        client = _auth_client(usuario)
        resp = client.get("/api/v1/catalogo/dicionario/")
        assert resp.status_code == 200
