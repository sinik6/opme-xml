import pytest
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.importacao.models import MapeamentoColuna
from apps.unidades.models import Convenio, Unidade


def _client_for(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}")
    return client


MAPEAMENTO_VALIDO = {
    "Conta": "conta",
    "Senha": "senha",
    "Código Item": "codigo_item",
    "Descrição": "descricao",
    "Valor Processado Item": "valor_total",
}


@pytest.fixture
def unidades_map(db):
    u1 = Unidade.objects.create(
        nome="Kora Hub Norte — Hospital Palmas Medical",
        cnpj="11111111111111",
        codigo_sus="000002",
    )
    u2 = Unidade.objects.create(
        nome="Kora Hub Norte — Hospital Santa Thereza",
        cnpj="22222222222222",
        codigo_sus="000003",
    )
    return u1, u2


@pytest.fixture
def convenio_teste(db):
    return Convenio.objects.create(
        nome="Convênio Teste",
        registro_ans="123456",
        tipo="operadora",
    )


@pytest.fixture
def usuarios_map(unidades_map):
    u1, _ = unidades_map
    admin = Usuario.objects.create_user(
        username="admin_map",
        email="admin_map@test.com",
        password="StrongPassword!123",
        perfil=Perfil.ADMINISTRADOR,
    )
    fat_u1 = Usuario.objects.create_user(
        username="fat_map_u1",
        email="fat_map_u1@test.com",
        password="StrongPassword!123",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    fat_u1.unidades.add(u1)

    consulta_u1 = Usuario.objects.create_user(
        username="cons_map_u1",
        email="cons_map_u1@test.com",
        password="StrongPassword!123",
        perfil=Perfil.CONSULTA,
    )
    consulta_u1.unidades.add(u1)
    return {"admin": admin, "fat_u1": fat_u1, "consulta_u1": consulta_u1}


@pytest.mark.django_db
class TestMapeamentoColunaCRUDAndSecurity:
    """AC-02: CRUD de MapeamentoColuna, /detectar/, escopo multi-unidade e RBAC."""

    def test_criar_listar_atualizar_deletar_mapeamento(self, unidades_map, usuarios_map):
        u1, _ = unidades_map
        client = _client_for(usuarios_map["fat_u1"])

        resp_create = client.post(
            "/api/v1/importacoes/mapeamentos/",
            {
                "unidade": u1.id,
                "tipo_arquivo": "xlsx",
                "nome": "Layout Operadora A",
                "ativo": True,
                "mapeamento": MAPEAMENTO_VALIDO,
            },
            format="json",
        )
        assert resp_create.status_code == status.HTTP_201_CREATED
        map_id = resp_create.data["id"]
        assert resp_create.data["ativo"] is True

        resp_patch = client.patch(
            f"/api/v1/importacoes/mapeamentos/{map_id}/",
            {"nome": "Layout Operadora A v2"},
            format="json",
        )
        assert resp_patch.status_code == status.HTTP_200_OK
        assert resp_patch.data["nome"] == "Layout Operadora A v2"

        resp_del = client.delete(f"/api/v1/importacoes/mapeamentos/{map_id}/")
        assert resp_del.status_code == status.HTTP_204_NO_CONTENT

    def test_mapeamento_campos_obrigatorios_faltando_retorna_400(
        self, unidades_map, usuarios_map
    ):
        u1, _ = unidades_map
        client = _client_for(usuarios_map["fat_u1"])
        resp = client.post(
            "/api/v1/importacoes/mapeamentos/",
            {
                "unidade": u1.id,
                "tipo_arquivo": "xlsx",
                "nome": "Incompleto",
                "ativo": True,
                "mapeamento": {"Conta": "conta"},
            },
            format="json",
        )
        assert resp.status_code == status.HTTP_400_BAD_REQUEST

    def test_apenas_um_mapeamento_ativo_por_combinacao(self, unidades_map, usuarios_map):
        u1, _ = unidades_map
        client = _client_for(usuarios_map["admin"])

        r1 = client.post(
            "/api/v1/importacoes/mapeamentos/",
            {
                "unidade": u1.id,
                "tipo_arquivo": "xlsx",
                "nome": "Primeiro",
                "ativo": True,
                "mapeamento": MAPEAMENTO_VALIDO,
            },
            format="json",
        )
        r2 = client.post(
            "/api/v1/importacoes/mapeamentos/",
            {
                "unidade": u1.id,
                "tipo_arquivo": "xlsx",
                "nome": "Segundo",
                "ativo": True,
                "mapeamento": MAPEAMENTO_VALIDO,
            },
            format="json",
        )
        assert r1.status_code == status.HTTP_201_CREATED
        assert r2.status_code == status.HTTP_201_CREATED

        m1 = MapeamentoColuna.objects.get(id=r1.data["id"])
        m2 = MapeamentoColuna.objects.get(id=r2.data["id"])
        assert m1.ativo is False
        assert m2.ativo is True

        # Reativar m1 desativa m2
        r_activate = client.patch(
            f"/api/v1/importacoes/mapeamentos/{m1.id}/",
            {"ativo": True},
            format="json",
        )
        assert r_activate.status_code == status.HTTP_200_OK
        m1.refresh_from_db()
        m2.refresh_from_db()
        assert m1.ativo is True
        assert m2.ativo is False

    def test_detectar_xlsx_novo_existente_fallback_e_xml_tiss(
        self, unidades_map, convenio_teste, usuarios_map
    ):
        u1, _ = unidades_map
        client = _client_for(usuarios_map["fat_u1"])

        # 1. Detectar automático sem mapeamento prévio
        r_novo = client.post(
            "/api/v1/importacoes/mapeamentos/detectar/",
            {
                "headers": [
                    "Número Conta",
                    "Senha",
                    "Cód. Procedimento",
                    "Desc. Procedimento",
                    "Valor Processado Item",
                ],
                "tipo_arquivo": "xlsx",
                "unidade_id": u1.id,
            },
            format="json",
        )
        assert r_novo.status_code == status.HTTP_200_OK
        assert r_novo.data["existe"] is False
        assert "mapeamento_sugerido" in r_novo.data

        # 2. Cria fallback sem convênio e específico com convênio
        MapeamentoColuna.objects.create(
            unidade=u1,
            convenio=None,
            tipo_arquivo="xlsx",
            nome="Fallback Unidade 1",
            ativo=True,
            mapeamento=MAPEAMENTO_VALIDO,
        )
        MapeamentoColuna.objects.create(
            unidade=u1,
            convenio=convenio_teste,
            tipo_arquivo="xlsx",
            nome="Específico Convênio",
            ativo=True,
            mapeamento=MAPEAMENTO_VALIDO,
        )

        r_esp = client.post(
            "/api/v1/importacoes/mapeamentos/detectar/",
            {
                "headers": list(MAPEAMENTO_VALIDO.keys()),
                "tipo_arquivo": "xlsx",
                "unidade_id": u1.id,
                "convenio_id": convenio_teste.id,
            },
            format="json",
        )
        assert r_esp.status_code == status.HTTP_200_OK
        assert r_esp.data["existe"] is True
        assert r_esp.data["nome"] == "Específico Convênio"

        r_fb = client.post(
            "/api/v1/importacoes/mapeamentos/detectar/",
            {
                "headers": list(MAPEAMENTO_VALIDO.keys()),
                "tipo_arquivo": "xlsx",
                "unidade_id": u1.id,
                "convenio_id": 999999,
            },
            format="json",
        )
        assert r_fb.status_code == status.HTTP_200_OK
        assert r_fb.data["existe"] is True
        assert r_fb.data["nome"] == "Fallback Unidade 1"

        # 3. XML TISS fixo
        r_xml = client.post(
            "/api/v1/importacoes/mapeamentos/detectar/",
            {"tipo_arquivo": "xml", "unidade_id": u1.id},
            format="json",
        )
        assert r_xml.status_code == status.HTTP_200_OK
        assert r_xml.data["score"] == 1.0
        assert "numeroGuiaPrestador" in r_xml.data["mapeamento_sugerido"]

    def test_rbac_consulta_403_e_escopo_multi_unidade_anti_bola(
        self, unidades_map, usuarios_map
    ):
        u1, u2 = unidades_map
        m_u1 = MapeamentoColuna.objects.create(
            unidade=u1,
            tipo_arquivo="xlsx",
            nome="Map U1",
            ativo=True,
            mapeamento=MAPEAMENTO_VALIDO,
        )
        m_u2 = MapeamentoColuna.objects.create(
            unidade=u2,
            tipo_arquivo="xlsx",
            nome="Map U2",
            ativo=True,
            mapeamento=MAPEAMENTO_VALIDO,
        )

        # Perfil consulta: pode listar da sua unidade, mas recebe 403 em POST/PATCH/DELETE
        client_cons = _client_for(usuarios_map["consulta_u1"])
        resp_list_cons = client_cons.get("/api/v1/importacoes/mapeamentos/")
        assert resp_list_cons.status_code == status.HTTP_200_OK
        ids_cons = {item["id"] for item in resp_list_cons.data["results"]}
        assert str(m_u1.id) in ids_cons
        assert str(m_u2.id) not in ids_cons

        assert (
            client_cons.post(
                "/api/v1/importacoes/mapeamentos/",
                {
                    "unidade": u1.id,
                    "tipo_arquivo": "xlsx",
                    "nome": "Tentativa Consulta",
                    "ativo": False,
                    "mapeamento": MAPEAMENTO_VALIDO,
                },
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )
        assert (
            client_cons.delete(f"/api/v1/importacoes/mapeamentos/{m_u1.id}/").status_code
            == status.HTTP_403_FORBIDDEN
        )

        # Perfil faturamento_glosa da Unidade 1 tentando acessar/criar/detectar na Unidade 2 -> 403/404
        client_fat_u1 = _client_for(usuarios_map["fat_u1"])
        resp_list_fat = client_fat_u1.get("/api/v1/importacoes/mapeamentos/")
        ids_fat = {item["id"] for item in resp_list_fat.data["results"]}
        assert str(m_u1.id) in ids_fat
        assert str(m_u2.id) not in ids_fat

        resp_create_u2 = client_fat_u1.post(
            "/api/v1/importacoes/mapeamentos/",
            {
                "unidade": u2.id,
                "tipo_arquivo": "xlsx",
                "nome": "Invasao U2",
                "ativo": True,
                "mapeamento": MAPEAMENTO_VALIDO,
            },
            format="json",
        )
        assert resp_create_u2.status_code == status.HTTP_403_FORBIDDEN

        resp_detectar_u2 = client_fat_u1.post(
            "/api/v1/importacoes/mapeamentos/detectar/",
            {
                "headers": list(MAPEAMENTO_VALIDO.keys()),
                "tipo_arquivo": "xlsx",
                "unidade_id": u2.id,
            },
            format="json",
        )
        assert resp_detectar_u2.status_code == status.HTTP_403_FORBIDDEN

        resp_patch_u2 = client_fat_u1.patch(
            f"/api/v1/importacoes/mapeamentos/{m_u2.id}/",
            {"nome": "Alterado U2"},
            format="json",
        )
        assert resp_patch_u2.status_code in (status.HTTP_403_FORBIDDEN, status.HTTP_404_NOT_FOUND)
