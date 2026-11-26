import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Usuario, Perfil
from apps.contas.models import ContaMedica, ItemConta
from apps.importacao.models import ArquivoImportacao
from apps.relatorios.models import RelatorioExportacao
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


@pytest.fixture
def unidade(db):
    return Unidade.objects.create(
        nome="Hospital Teste Santa Thereza",
        cnpj="11223344000199",
        codigo_sus="987654",
    )


@pytest.fixture
def usuario_raiz(db, unidade):
    user = Usuario.objects.create_user(
        username="admin_raiz",
        email="raiz@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.eh_raiz = True
    user.save()
    user.unidades.add(unidade)
    return user


@pytest.fixture
def usuario_operador_a(db, unidade):
    user = Usuario.objects.create_user(
        username="operador_a",
        email="operador_a@hospital.com",
        password="Password123!",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    user.unidades.add(unidade)
    return user


@pytest.fixture
def usuario_operador_b(db, unidade):
    user = Usuario.objects.create_user(
        username="operador_b",
        email="operador_b@hospital.com",
        password="Password123!",
        perfil=Perfil.CONSULTA,
    )
    user.unidades.add(unidade)
    return user


@pytest.mark.django_db
class TestWorkspaceFlatAccessAndOwnerIsolation:
    """AC-01, AC-02, AC-03: Acesso pleno igualitário, gate do raiz e isolamento por owner."""

    def test_acesso_pleno_operacional_antigo_perfil_sem_403(self, usuario_operador_a, unidade):
        """AC-01: Usuário não-admin tem acesso pleno a leitura e escrita operacional."""
        conta = ContaMedica.objects.create(
            unidade=unidade,
            numero_conta="CTA-1001",
            numero_guia="GUI-1001",
            paciente_ref="hash_pac_001",
            valor_apresentado="500.00",
            valor_glosado="0.00",
            valor_pago="500.00",
            data_atendimento="2026-01-10",
        )
        item = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_item="OPM-01",
            descricao="PARAFUSO TITANIO PEDICULAR",
            quantidade=1,
            valor_total="500.00",
            valor_liberado="500.00",
            tipo_item="OPME",
        )

        client = _auth_client(usuario_operador_a)
        # 1. Leitura de contas
        resp_list = client.get(f"/api/v1/contas/?unidade_id={unidade.id}")
        assert resp_list.status_code == 200

        # 2. Mutação de categoria de item
        resp_item = client.post(
            f"/api/v1/contas/{conta.id}/itens/{item.id}/categoria/",
            {"tipo_item": "nao_opme"},
            format="json",
        )
        assert resp_item.status_code == 200

    def test_somente_raiz_cria_e_lista_usuarios(self, usuario_raiz, usuario_operador_a, unidade):
        """AC-02: Não-raiz recebe 403 em /auth/usuarios/; somente eh_raiz=True obtém sucesso."""
        client_nao_raiz = _auth_client(usuario_operador_a)
        client_raiz = _auth_client(usuario_raiz)

        payload_novo = {
            "email": "novo_user@hospital.com",
            "username": "novo_user",
            "first_name": "Novo",
            "last_name": "Colaborador",
            "password": "SenhaForte123!",
            "password_confirm": "SenhaForte123!",
            "unidades": [str(unidade.id)],
        }

        # 1. Não-raiz tenta criar -> 403
        resp_post_fail = client_nao_raiz.post("/api/v1/auth/usuarios/", payload_novo, format="json")
        assert resp_post_fail.status_code == 403

        # 2. Não-raiz tenta listar -> 403
        resp_get_fail = client_nao_raiz.get("/api/v1/auth/usuarios/")
        assert resp_get_fail.status_code == 403

        # 3. Raiz cria -> 201
        resp_post_ok = client_raiz.post("/api/v1/auth/usuarios/", payload_novo, format="json")
        assert resp_post_ok.status_code == 201

        # 4. Raiz lista -> 200
        resp_get_ok = client_raiz.get("/api/v1/auth/usuarios/")
        assert resp_get_ok.status_code == 200

    def test_isolamento_por_owner_anti_idor_bola(self, usuario_operador_a, usuario_operador_b, unidade):
        """AC-03: Artefatos criados pelo usuário A não são visíveis nem acessíveis pelo usuário B."""
        # A cria um relatório
        relatorio_a = RelatorioExportacao.objects.create(
            owner=usuario_operador_a,
            unidade=unidade,
            tipo="contas_medicas",
            formato="xlsx",
            status="concluido",
            solicitado_por=usuario_operador_a,
        )

        # B tenta listar relatórios
        client_b = _auth_client(usuario_operador_b)
        resp_b_list = client_b.get("/api/v1/relatorios/")
        assert resp_b_list.status_code == 200
        raw_results = resp_b_list.data.get("results") if isinstance(resp_b_list.data, dict) else resp_b_list.data
        ids_visiveis = [r["id"] for r in (raw_results or []) if isinstance(r, dict)]
        assert str(relatorio_a.id) not in [str(i) for i in ids_visiveis]

        # B tenta acessar via GET direto no id de A -> 404 (Anti-IDOR)
        resp_b_get = client_b.get(f"/api/v1/relatorios/{relatorio_a.id}/")
        assert resp_b_get.status_code == 404
