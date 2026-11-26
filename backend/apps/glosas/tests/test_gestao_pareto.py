from decimal import Decimal
import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Usuario, Perfil
from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


@pytest.fixture
def unidade(db):
    return Unidade.objects.create(
        nome="Hospital Gestão Glosas Test",
        cnpj="10101010000100",
        codigo_sus="101010",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_pareto",
        email="pareto@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestGestaoGlosasPareto:
    """AC-14, AC-15, AC-16: Aba Gestão de Glosas (KPIs macro, Pareto drill-down e listagem vinculada)."""

    def test_kpis_macro_gestao_glosas(self, usuario, unidade):
        """AC-14: GET /api/v1/glosas/gestao/ retorna KPIs consolidadas de glosa bruta, líquida e recuperação."""
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/glosas/gestao/?unidade_id={unidade.id}")
        assert resp.status_code == 200
        for campo in ["total_glosado_bruto", "total_recuperado", "glosa_liquida", "qtd_glosas", "percentual_recuperacao"]:
            assert campo in resp.data

    def test_drill_down_pareto_motivos(self, usuario, unidade):
        """AC-15: GET /api/v1/glosas/gestao/pareto/ ordenado por maior impacto e taxa de recuperabilidade."""
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/?unidade_id={unidade.id}")
        assert resp.status_code == 200
        assert isinstance(resp.data, list) or "results" in resp.data

    def test_listagem_vinculada_por_codigo_glosa(self, usuario, unidade):
        """AC-16: GET /api/v1/glosas/gestao/pareto/{codigo_motivo}/contas/ retorna contas por causa-raiz."""
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/glosas/gestao/pareto/1705/contas/?unidade_id={unidade.id}")
        assert resp.status_code == 200
