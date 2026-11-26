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
        nome="Hospital Relatórios Analíticos Test",
        cnpj="99001122000111",
        codigo_sus="990011",
    )


@pytest.fixture
def usuario(db, unidade):
    user = Usuario.objects.create_user(
        username="user_bi",
        email="bi@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestRelatoriosAnaliticosBI:
    """AC-10, AC-11, AC-12, AC-13: BI operacional, ofensores, contas glosadas, métricas e relatório mestre."""

    def test_ranking_ofensores_volume_e_valor(self, usuario, unidade):
        """AC-10: GET /api/v1/relatorios/analiticos/rank-ofensores/ ordenado por volume e valor."""
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/relatorios/analiticos/rank-ofensores/?unidade_id={unidade.id}")
        assert resp.status_code == 200
        assert isinstance(resp.data, list) or "results" in resp.data

    def test_relatorio_contas_glosadas(self, usuario, unidade):
        """AC-11: GET /api/v1/relatorios/analiticos/contas-glosadas/ retorna apenas contas com glosa."""
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/relatorios/analiticos/contas-glosadas/?unidade_id={unidade.id}")
        assert resp.status_code == 200

    def test_metricas_estatisticas(self, usuario, unidade):
        """AC-12: GET /api/v1/relatorios/analiticos/metricas/ com ticket médio, % glosa e taxa recuperação."""
        client = _auth_client(usuario)
        resp = client.get(f"/api/v1/relatorios/analiticos/metricas/?unidade_id={unidade.id}")
        assert resp.status_code == 200
        for campo in ["ticket_medio_glosa_conta", "percentual_glosa_faturamento", "taxa_recuperacao_financeira"]:
            assert campo in resp.data

    def test_relatorio_mestre_exportar(self, usuario, unidade):
        """AC-13: POST /api/v1/relatorios/analiticos/mestre/exportar/ gera relatório assíncrono."""
        client = _auth_client(usuario)
        payload = {
            "formato": "xlsx",
            "filtros": {
                "unidade_id": str(unidade.id),
                "competencia": "01/2026",
            },
        }
        resp = client.post("/api/v1/relatorios/analiticos/mestre/exportar/", payload, format="json")
        assert resp.status_code == 201
        assert "relatorio_id" in resp.data
