from datetime import date
from decimal import Decimal
from unittest.mock import patch

import pytest
from django.conf import settings
from django.contrib.staticfiles import finders
from django.core.files.base import ContentFile
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import connection
from django.test import Client, override_settings
from django.urls import reverse
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta, Procedimento
from apps.glosas.models import Glosa, MotivoGlosa
from apps.importacao.models import ArquivoImportacao, StatusImportacao
from apps.pagamentos.models import Pagamento, PrevisaoPagamento
from apps.relatorios.models import RelatorioExportacao
from apps.relatorios.tasks import gerar_relatorio_exportacao
from apps.unidades.models import Convenio, Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}")
    return client


@pytest.fixture
def unidades_par(db):
    u1 = Unidade.objects.create(
        nome="Hospital Unidade 1",
        cnpj="11111111000101",
        codigo_sus="100001",
    )
    u2 = Unidade.objects.create(
        nome="Hospital Unidade 2",
        cnpj="22222222000102",
        codigo_sus="200002",
    )
    return u1, u2


@pytest.fixture
def convenio_padrao(db):
    return Convenio.objects.create(
        nome="Operadora Sintética",
        registro_ans="900001",
        tipo="operadora",
    )


@pytest.fixture
def usuarios_rbac(unidades_par):
    u1, _ = unidades_par
    admin_user = Usuario.objects.create_user(
        username="admin_sec",
        email="admin_sec@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.ADMINISTRADOR,
        is_staff=True,
        is_superuser=True,
    )
    faturamento_u1 = Usuario.objects.create_user(
        username="fat_u1",
        email="fat_u1@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    faturamento_u1.unidades.add(u1)

    consulta_u1 = Usuario.objects.create_user(
        username="consulta_u1",
        email="consulta_u1@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.CONSULTA,
    )
    consulta_u1.unidades.add(u1)

    inativo = Usuario.objects.create_user(
        username="inativo_user",
        email="inativo@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.CONSULTA,
        ativo=False,
    )
    return {
        "admin": admin_user,
        "faturamento_u1": faturamento_u1,
        "consulta_u1": consulta_u1,
        "inativo": inativo,
    }


@pytest.mark.django_db
class TestInfraHealthAndAdminStatic:
    """AC-01 & AC-08: PostgreSQL test engine, Django 6 STORAGES, Admin change views e /health/."""

    def test_suite_executa_contra_postgresql_real(self):
        assert connection.vendor == "postgresql", (
            f"Testes devem rodar contra PostgreSQL 16 real (encontrado: {connection.vendor})"
        )

    def test_django6_storages_e_admin_css_disponivel(self):
        assert hasattr(settings, "STORAGES"), "Django 6.x exige configuração STORAGES"
        assert "staticfiles" in settings.STORAGES
        assert not hasattr(settings, "STATICFILES_STORAGE"), (
            "STATICFILES_STORAGE foi removido no Django 6.x; configure STORAGES['staticfiles']"
        )
        css_path = finders.find("admin/css/base.css")
        assert css_path is not None, "admin/css/base.css deve ser localizável pelo staticfiles"

        client = Client()
        resp = client.get("/admin/login/")
        assert resp.status_code == status.HTTP_200_OK
        assert "text/html" in resp["Content-Type"]

    def test_admin_change_views_abrem_sem_field_error(
        self, unidades_par, convenio_padrao, usuarios_rbac
    ):
        u1, _ = unidades_par
        admin_user = usuarios_rbac["admin"]

        importacao = ArquivoImportacao.objects.create(
            unidade=u1,
            convenio=convenio_padrao,
            tipo_arquivo="xlsx",
            nome_original="sintetico.xlsx",
            hash_sha256="a" * 64,
            tamanho_bytes=1024,
            status=StatusImportacao.CONCLUIDO,
            usuario=admin_user,
        )
        conta = ContaMedica.objects.create(
            unidade=u1,
            convenio=convenio_padrao,
            arquivo_importacao=importacao,
            numero_conta="ADM001",
            numero_guia="GADM001",
            paciente_ref="b" * 64,
            valor_apresentado=Decimal("100.00"),
            valor_glosado=Decimal("20.00"),
        )
        item = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_item="88888883",
            descricao="OPME SINTETICO",
            descricao_normalizada="OPME SINTETICO",
            tipo_item="agregado_mat_med_opme",
            valor_total=Decimal("100.00"),
            valor_liberado=Decimal("80.00"),
            valor_glosado=Decimal("20.00"),
        )
        motivo = MotivoGlosa.objects.create(codigo="2003", descricao="Material não coberto")
        glosa = Glosa.objects.create(
            item=item,
            conta=conta,
            motivo=motivo,
            codigo_motivo="2003",
            descricao_motivo="Material não coberto",
            valor_glosado=Decimal("20.00"),
        )
        relatorio = RelatorioExportacao.objects.create(
            tipo="contas_medicas",
            formato="pdf",
            unidade=u1,
            solicitado_por=admin_user,
        )

        client = Client()
        client.force_login(admin_user)

        urls = [
            reverse("admin:contas_contamedica_change", args=[conta.id]),
            reverse("admin:contas_itemconta_change", args=[item.id]),
            reverse("admin:glosas_glosa_change", args=[glosa.id]),
            reverse("admin:importacao_arquivoimportacao_change", args=[importacao.id]),
            reverse("admin:relatorios_relatorioexportacao_change", args=[relatorio.id]),
        ]
        for url in urls:
            resp = client.get(url)
            assert resp.status_code == status.HTTP_200_OK, f"Falha ao abrir {url}: {resp.status_code}"

    def test_health_endpoints_publicos_validam_postgres_e_redis(self):
        client = APIClient()
        for endpoint in ("/health/", "/api/v1/health/"):
            resp = client.get(endpoint)
            assert resp.status_code == status.HTTP_200_OK, f"{endpoint} retornou {resp.status_code}"
            data = resp.json()
            assert data["status"] == "ok"
            assert data["database"] == "ok"
            assert data["redis"] == "ok"


@pytest.mark.django_db
class TestPrivilegeEscalationAndAuthSecurity:
    """AC-02: Bloqueio de escalada em /me/, sincronismo ativo/is_active, M2M create e JWT blacklist."""

    def test_patch_me_permite_dados_pessoais_mas_bloqueia_escalada(
        self, unidades_par, usuarios_rbac
    ):
        _, u2 = unidades_par
        consulta = usuarios_rbac["consulta_u1"]
        client = _auth_client(consulta)

        # Atualização legítima de dados cadastrais próprios
        resp_ok = client.patch(
            "/api/v1/auth/usuarios/me/",
            {"first_name": "Analista", "last_name": "Consulta", "telefone": "(63) 99999-1111"},
            format="json",
        )
        assert resp_ok.status_code == status.HTTP_200_OK
        assert resp_ok.data["first_name"] == "Analista"
        assert resp_ok.data["perfil"] == Perfil.CONSULTA

        # Tentativas de escalada de privilégio devem retornar 403 Forbidden
        payloads_proibidos = [
            {"perfil": Perfil.ADMINISTRADOR},
            {"unidades": [u2.id]},
            {"ativo": True},
            {"is_staff": True},
            {"is_superuser": True},
        ]
        for payload in payloads_proibidos:
            resp_forbidden = client.patch("/api/v1/auth/usuarios/me/", payload, format="json")
            assert resp_forbidden.status_code == status.HTTP_403_FORBIDDEN, (
                f"Escalada com {payload} deveria retornar 403, retornou {resp_forbidden.status_code}"
            )

        consulta.refresh_from_db()
        assert consulta.perfil == Perfil.CONSULTA
        assert not consulta.is_staff
        assert not consulta.is_superuser
        assert not consulta.unidades.filter(id=u2.id).exists()

    def test_usuario_inativo_sincroniza_is_active_e_bloqueia_login_e_refresh(
        self, usuarios_rbac
    ):
        inativo = usuarios_rbac["inativo"]
        inativo.refresh_from_db()
        assert inativo.ativo is False
        assert inativo.is_active is False

        anon = APIClient()
        resp_login = anon.post(
            "/api/v1/auth/login/",
            {"email": inativo.email, "password": "StrongPassword!123"},
            format="json",
        )
        assert resp_login.status_code == status.HTTP_401_UNAUTHORIZED

        # Usuário ativo gera token e depois é desativado via toggle_ativo
        fat = usuarios_rbac["faturamento_u1"]
        refresh = RefreshToken.for_user(fat)

        admin_client = _auth_client(usuarios_rbac["admin"])
        resp_toggle = admin_client.post(f"/api/v1/auth/usuarios/{fat.id}/toggle_ativo/")
        assert resp_toggle.status_code == status.HTTP_200_OK

        fat.refresh_from_db()
        assert fat.ativo is False
        assert fat.is_active is False

        resp_refresh = anon.post(
            "/api/v1/auth/refresh/",
            {"refresh": str(refresh)},
            format="json",
        )
        assert resp_refresh.status_code == status.HTTP_401_UNAUTHORIZED

    def test_admin_cria_usuario_com_unidades_m2m_e_nao_admin_recebe_403(
        self, unidades_par, usuarios_rbac
    ):
        u1, u2 = unidades_par
        admin_client = _auth_client(usuarios_rbac["admin"])

        resp = admin_client.post(
            "/api/v1/auth/usuarios/",
            {
                "username": "novo_faturista",
                "email": "novo_fat@hospital.test",
                "first_name": "Novo",
                "last_name": "Faturista",
                "perfil": Perfil.FATURAMENTO_GLOSA,
                "unidades": [u1.id, u2.id],
                "telefone": "63988887777",
                "password": "ComplexPassword!2026",
                "password_confirm": "ComplexPassword!2026",
            },
            format="json",
        )
        assert resp.status_code == status.HTTP_201_CREATED
        criado = Usuario.objects.get(email="novo_fat@hospital.test")
        assert set(criado.unidades.values_list("id", flat=True)) == {u1.id, u2.id}
        assert criado.check_password("ComplexPassword!2026")

        # Não-admins (faturamento_glosa e consulta) não podem criar nem listar/gerir usuários
        for key in ("faturamento_u1", "consulta_u1"):
            non_admin_client = _auth_client(usuarios_rbac[key])
            r_create = non_admin_client.post(
                "/api/v1/auth/usuarios/",
                {
                    "username": f"hack_{key}",
                    "email": f"hack_{key}@hospital.test",
                    "perfil": Perfil.ADMINISTRADOR,
                    "password": "ComplexPassword!2026",
                    "password_confirm": "ComplexPassword!2026",
                },
                format="json",
            )
            assert r_create.status_code == status.HTTP_403_FORBIDDEN
            r_toggle = non_admin_client.post(f"/api/v1/auth/usuarios/{criado.id}/toggle_ativo/")
            assert r_toggle.status_code == status.HTTP_403_FORBIDDEN

    def test_logout_revoga_refresh_token_na_blacklist(self, usuarios_rbac):
        user = usuarios_rbac["faturamento_u1"]
        anon = APIClient()
        login_resp = anon.post(
            "/api/v1/auth/login/",
            {"email": user.email, "password": "StrongPassword!123"},
            format="json",
        )
        assert login_resp.status_code == status.HTTP_200_OK
        access_token = login_resp.data["access"]
        refresh_token = login_resp.data["refresh"]

        authed = APIClient()
        authed.credentials(HTTP_AUTHORIZATION=f"Bearer {access_token}")

        # Token inválido retorna 400
        bad_logout = authed.post(
            "/api/v1/auth/logout/",
            {"refresh": "token-invalido"},
            format="json",
        )
        assert bad_logout.status_code == status.HTTP_400_BAD_REQUEST
        assert bad_logout.data["error"]["code"] == 400

        # Logout válido retorna 204 e invalida refresh subsequente
        ok_logout = authed.post(
            "/api/v1/auth/logout/",
            {"refresh": refresh_token},
            format="json",
        )
        assert ok_logout.status_code == status.HTTP_204_NO_CONTENT

        reuse_resp = anon.post(
            "/api/v1/auth/refresh/",
            {"refresh": refresh_token},
            format="json",
        )
        assert reuse_resp.status_code in (status.HTTP_401_UNAUTHORIZED, status.HTTP_400_BAD_REQUEST)


@pytest.mark.django_db
class TestRBACConsultaAndMultiUnidadeBola:
    """AC-02 & AC-03: Perfil consulta somente-leitura, isolamento multi-unidade e /api/v1/media/."""

    def _seed_recursos(self, u1, u2, convenio, admin_user):
        conta_u1 = ContaMedica.objects.create(
            unidade=u1,
            convenio=convenio,
            numero_conta="C1001",
            numero_guia="G1001",
            paciente_ref="1" * 64,
            valor_apresentado=Decimal("500.00"),
            valor_glosado=Decimal("100.00"),
        )
        conta_u2 = ContaMedica.objects.create(
            unidade=u2,
            convenio=convenio,
            numero_conta="C2002",
            numero_guia="G2002",
            paciente_ref="2" * 64,
            valor_apresentado=Decimal("800.00"),
            valor_glosado=Decimal("200.00"),
        )
        proc_u1 = Procedimento.objects.create(
            conta=conta_u1, codigo_tuss="30715016", descricao="PROC U1"
        )
        proc_u2 = Procedimento.objects.create(
            conta=conta_u2, codigo_tuss="30715016", descricao="PROC U2"
        )
        item_u1 = ItemConta.objects.create(
            conta=conta_u1,
            procedimento=proc_u1,
            linha_origem=1,
            codigo_item="88888883",
            descricao="OPME U1",
            descricao_normalizada="OPME U1",
            tipo_item="agregado_mat_med_opme",
            valor_total=Decimal("500.00"),
            valor_glosado=Decimal("100.00"),
        )
        motivo = MotivoGlosa.objects.create(codigo="2003", descricao="Material não coberto")
        glosa_u1 = Glosa.objects.create(
            item=item_u1,
            conta=conta_u1,
            motivo=motivo,
            codigo_motivo="2003",
            descricao_motivo="Material não coberto",
            valor_glosado=Decimal("100.00"),
        )
        prev_u1 = PrevisaoPagamento.objects.create(
            conta=conta_u1, data_prevista=date(2026, 8, 1), valor_previsto=Decimal("400.00")
        )
        prev_u2 = PrevisaoPagamento.objects.create(
            conta=conta_u2, data_prevista=date(2026, 8, 1), valor_previsto=Decimal("600.00")
        )
        return {
            "conta_u1": conta_u1,
            "conta_u2": conta_u2,
            "proc_u1": proc_u1,
            "proc_u2": proc_u2,
            "item_u1": item_u1,
            "glosa_u1": glosa_u1,
            "prev_u1": prev_u1,
            "prev_u2": prev_u2,
        }

    def test_perfil_consulta_bloqueado_em_todas_mutacoes_operacionais(
        self, unidades_par, convenio_padrao, usuarios_rbac
    ):
        u1, _ = unidades_par
        dados = self._seed_recursos(u1, unidades_par[1], convenio_padrao, usuarios_rbac["admin"])
        client = _auth_client(usuarios_rbac["consulta_u1"])

        # Leituras permitidas (200)
        assert client.get("/api/v1/contas/").status_code == status.HTTP_200_OK
        assert client.get("/api/v1/glosas/").status_code == status.HTTP_200_OK

        # Escritas bloqueadas (403)
        dummy_xlsx = SimpleUploadedFile(
            "t.xlsx",
            b"PK\x03\x04dummy",
            content_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        )
        assert (
            client.post(
                "/api/v1/importacoes/upload/",
                {"file": dummy_xlsx, "unidade_id": u1.id},
                format="multipart",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )
        assert (
            client.patch(
                f"/api/v1/contas/itens/{dados['item_u1'].id}/reclassificar/",
                {"tipo_item": "opme", "motivo": "Tentativa"},
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )
        assert (
            client.patch(
                f"/api/v1/glosas/{dados['glosa_u1'].id}/",
                {"status": "em_recurso", "justificativa": "Tentativa"},
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )
        assert (
            client.post(
                "/api/v1/glosas/acao_em_lote/",
                {
                    "ids": [str(dados["glosa_u1"].id)],
                    "status": "em_recurso",
                    "justificativa": "Tentativa",
                },
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )
        assert (
            client.post(
                "/api/v1/pagamentos/",
                {
                    "conta": str(dados["conta_u1"].id),
                    "data_pagamento": "2026-08-10",
                    "valor_pago": "100.00",
                },
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )
        assert (
            client.post(
                "/api/v1/catalogo/itens/",
                {"codigo": "CAT001", "descricao_padrao": "ITEM TESTE", "tipo_item": "opme"},
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )
        assert (
            client.post(
                "/api/v1/relatorios/relatorios/",
                {"tipo": "contas_medicas", "formato": "pdf", "filtros": {}, "unidade": u1.id},
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )

    def test_isolamento_multi_unidade_anti_bola_idor(
        self, unidades_par, convenio_padrao, usuarios_rbac
    ):
        u1, u2 = unidades_par
        dados = self._seed_recursos(u1, u2, convenio_padrao, usuarios_rbac["admin"])
        client_u1 = _auth_client(usuarios_rbac["faturamento_u1"])

        # Upload para Unidade 2 deve retornar 403
        dummy_xlsx = SimpleUploadedFile(
            "u2.xlsx",
            b"PK\x03\x04dummy",
            content_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        )
        resp_upload = client_u1.post(
            "/api/v1/importacoes/upload/",
            {"file": dummy_xlsx, "unidade_id": u2.id},
            format="multipart",
        )
        assert resp_upload.status_code == status.HTTP_403_FORBIDDEN

        # ProcedimentoViewSet e PrevisaoPagamentoViewSet filtram estritamente por user.unidades
        resp_procs = client_u1.get("/api/v1/contas/procedimentos/")
        assert resp_procs.status_code == status.HTTP_200_OK
        proc_ids = {p["id"] for p in resp_procs.data["results"]}
        assert str(dados["proc_u1"].id) in proc_ids
        assert str(dados["proc_u2"].id) not in proc_ids
        assert (
            client_u1.get(f"/api/v1/contas/procedimentos/{dados['proc_u2'].id}/").status_code
            == status.HTTP_404_NOT_FOUND
        )

        resp_prevs = client_u1.get("/api/v1/pagamentos/previsoes/")
        assert resp_prevs.status_code == status.HTTP_200_OK
        prev_ids = {p["id"] for p in resp_prevs.data["results"]}
        assert str(dados["prev_u1"].id) in prev_ids
        assert str(dados["prev_u2"].id) not in prev_ids

        # Criar pagamento ou previsão em conta da Unidade 2 deve retornar 403
        resp_pag_u2 = client_u1.post(
            "/api/v1/pagamentos/",
            {
                "conta": str(dados["conta_u2"].id),
                "data_pagamento": "2026-08-10",
                "valor_pago": "200.00",
            },
            format="json",
        )
        assert resp_pag_u2.status_code == status.HTTP_403_FORBIDDEN

        resp_prev_u2 = client_u1.post(
            "/api/v1/pagamentos/previsoes/",
            {
                "conta": str(dados["conta_u2"].id),
                "data_prevista": "2026-08-15",
                "valor_previsto": "200.00",
            },
            format="json",
        )
        assert resp_prev_u2.status_code == status.HTTP_403_FORBIDDEN

    def test_protected_media_endpoint_autenticacao_unidade_e_x_accel_redirect(
        self, unidades_par, usuarios_rbac
    ):
        u1, u2 = unidades_par
        rel_u1 = RelatorioExportacao.objects.create(
            tipo="contas_medicas",
            formato="pdf",
            unidade=u1,
            solicitado_por=usuarios_rbac["faturamento_u1"],
            status="concluido",
        )
        rel_u1.arquivo.save("rel_u1_sec.pdf", ContentFile(b"%PDF-1.4 u1"), save=True)

        rel_u2 = RelatorioExportacao.objects.create(
            tipo="contas_medicas",
            formato="pdf",
            unidade=u2,
            solicitado_por=usuarios_rbac["admin"],
            status="concluido",
        )
        rel_u2.arquivo.save("rel_u2_sec.pdf", ContentFile(b"%PDF-1.4 u2"), save=True)

        # Não autenticado -> 401
        anon = APIClient()
        assert (
            anon.get(f"/api/v1/media/{rel_u1.arquivo.name}").status_code
            == status.HTTP_401_UNAUTHORIZED
        )

        client_u1 = _auth_client(usuarios_rbac["faturamento_u1"])

        # Arquivo de outra unidade -> 403
        resp_cross = client_u1.get(f"/api/v1/media/{rel_u2.arquivo.name}")
        assert resp_cross.status_code == status.HTTP_403_FORBIDDEN

        # Arquivo da própria unidade com X-Accel-Redirect habilitado
        with override_settings(USE_X_ACCEL_REDIRECT=True):
            resp_accel = client_u1.get(f"/api/v1/media/{rel_u1.arquivo.name}")
            assert resp_accel.status_code == status.HTTP_200_OK
            assert resp_accel["X-Accel-Redirect"] == f"/_protected_media/{rel_u1.arquivo.name}"

        # Tentativa de path traversal -> nunca 200
        resp_traversal = client_u1.get("/api/v1/media/../../.env")
        assert resp_traversal.status_code in (
            status.HTTP_400_BAD_REQUEST,
            status.HTTP_403_FORBIDDEN,
            status.HTTP_404_NOT_FOUND,
        )

    def test_glosa_create_bloqueia_item_de_outra_unidade_anti_bola(
        self, unidades_par, convenio_padrao, usuarios_rbac
    ):
        u1, u2 = unidades_par
        dados = self._seed_recursos(u1, u2, convenio_padrao, usuarios_rbac["admin"])
        item_u2 = ItemConta.objects.create(
            conta=dados["conta_u2"],
            procedimento=dados["proc_u2"],
            linha_origem=1,
            codigo_item="88888883",
            descricao="OPME U2 PROTEGIDO",
            descricao_normalizada="OPME U2 PROTEGIDO",
            tipo_item="agregado_mat_med_opme",
            valor_total=Decimal("800.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("0.00"),
        )
        motivo = MotivoGlosa.objects.first()
        client_u1 = _auth_client(usuarios_rbac["faturamento_u1"])

        resp = client_u1.post(
            "/api/v1/glosas/",
            {
                "conta": str(dados["conta_u1"].id),
                "item": str(item_u2.id),
                "motivo": motivo.id,
                "codigo_motivo": motivo.codigo,
                "descricao_motivo": motivo.descricao,
                "valor_glosado": "100.00",
                "valor_recuperado": "50.00",
            },
            format="json",
        )
        assert resp.status_code == status.HTTP_403_FORBIDDEN
        item_u2.refresh_from_db()
        assert item_u2.valor_recuperado == Decimal("0.00")

    def test_previsao_pagamento_bloqueia_pagamento_realizado_de_outra_unidade(
        self, unidades_par, convenio_padrao, usuarios_rbac
    ):
        u1, u2 = unidades_par
        dados = self._seed_recursos(u1, u2, convenio_padrao, usuarios_rbac["admin"])
        pag_u2 = Pagamento.objects.create(
            conta=dados["conta_u2"],
            data_pagamento=date(2026, 8, 12),
            valor_pago=Decimal("300.00"),
            referencia_lote="LOTE-U2",
        )
        client_u1 = _auth_client(usuarios_rbac["faturamento_u1"])

        resp_post = client_u1.post(
            "/api/v1/pagamentos/previsoes/",
            {
                "conta": str(dados["conta_u1"].id),
                "data_prevista": "2026-08-20",
                "valor_previsto": "300.00",
                "realizada": True,
                "pagamento_realizado": str(pag_u2.id),
            },
            format="json",
        )
        assert resp_post.status_code == status.HTTP_403_FORBIDDEN

        resp_patch = client_u1.patch(
            f"/api/v1/pagamentos/previsoes/{dados['prev_u1'].id}/",
            {"pagamento_realizado": str(pag_u2.id)},
            format="json",
        )
        assert resp_patch.status_code == status.HTTP_403_FORBIDDEN

    def test_relatorio_patch_bloqueia_reatribuicao_para_unidade_nao_autorizada_e_filtro_cruzado(
        self, unidades_par, usuarios_rbac
    ):
        u1, u2 = unidades_par
        client_u1 = _auth_client(usuarios_rbac["faturamento_u1"])

        # POST com unidade=None tentando filtrar Unidade 2 em filtros -> 403
        resp_create_cross_filter = client_u1.post(
            "/api/v1/relatorios/relatorios/",
            {
                "tipo": "contas_medicas",
                "formato": "pdf",
                "filtros": {"unidade_id": u2.id},
                "unidade": None,
            },
            format="json",
        )
        assert resp_create_cross_filter.status_code == status.HTTP_403_FORBIDDEN

        # PATCH tentando reatribuir relatório da Unidade 1 para Unidade 2 -> 403
        rel_u1 = RelatorioExportacao.objects.create(
            tipo="contas_medicas",
            formato="pdf",
            unidade=u1,
            solicitado_por=usuarios_rbac["faturamento_u1"],
            status="concluido",
        )
        resp_patch_u2 = client_u1.patch(
            f"/api/v1/relatorios/relatorios/{rel_u1.id}/",
            {"unidade": u2.id},
            format="json",
        )
        assert resp_patch_u2.status_code == status.HTTP_403_FORBIDDEN
        rel_u1.refresh_from_db()
        assert rel_u1.unidade_id == u1.id

    def test_relatorio_task_sanitiza_erro_inesperado_sem_vazar_detalhes_internos(
        self, unidades_par, usuarios_rbac
    ):
        u1, _ = unidades_par
        rel = RelatorioExportacao.objects.create(
            tipo="contas_medicas",
            formato="pdf",
            unidade=u1,
            solicitado_por=usuarios_rbac["faturamento_u1"],
            status="pendente",
        )
        with (
            patch(
                "apps.relatorios.pdf_renderer.PDFRenderer.render",
                side_effect=RuntimeError("psycopg2 internal path /var/lib/postgresql/secret"),
            ),
            pytest.raises(RuntimeError),
        ):
            gerar_relatorio_exportacao(str(rel.id))

        rel.refresh_from_db()
        assert rel.status == "erro"
        assert "/var/lib/postgresql/secret" not in rel.erro_mensagem
        assert "psycopg2" not in rel.erro_mensagem
