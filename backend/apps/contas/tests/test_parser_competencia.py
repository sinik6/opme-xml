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
        nome="Hospital Parser Test",
        cnpj="33445566000177",
        codigo_sus="334455",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_parser",
        email="parser@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestParserCompetenciaNormalizacao:
    """AC-06: Parser temporal normalizado aceita diversos formatos e rejeita datas inválidas com 422."""

    @pytest.mark.parametrize("entrada", ["01/2026", "01/26", "1/2026", "15/01/2026", "31/01/26"])
    def test_parser_normaliza_variacoes_para_mm_aaaa(self, usuario, entrada):
        """Variações aceitas devem todas normalizar para '01/2026'."""
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/contas/parser-competencia/?texto={entrada}")
        assert resp.status_code == 200
        assert resp.data.get("competencia") == "01/2026"

    def test_parser_rejeita_mes_invalido_com_422(self, usuario):
        """Mês inexistente (13/2026) deve retornar HTTP 422 UNPROCESSABLE_ENTITY."""
        client = _auth_client(usuario)
        resp = client.get("/api/v1/contas/parser-competencia/?texto=13/2026")
        assert resp.status_code == 422
