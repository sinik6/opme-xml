from datetime import date
from decimal import Decimal

import pytest
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta, StatusConta, TipoItem
from apps.glosas.models import Glosa, MotivoGlosa
from apps.importacao.models import (
    ArquivoImportacao,
    LinhaImportacaoErro,
    StatusImportacao,
)
from apps.pagamentos.models import RecebimentoConvenio
from apps.relatorios.models import FiltroSalvo, RelatorioExportacao, TipoRelatorio
from apps.unidades.models import Convenio, Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}")
    return client


@pytest.fixture
def cenario_views(db):
    u1 = Unidade.objects.create(nome="Hospital A", cnpj="77777777000177", codigo_sus="700001")
    u2 = Unidade.objects.create(nome="Hospital B", cnpj="88888888000188", codigo_sus="800002")
    conv = Convenio.objects.create(nome="Convênio Views", registro_ans="112233", tipo="operadora")

    admin = Usuario.objects.create_user(
        username="admin_rel",
        email="admin_rel@test.com",
        password="StrongPassword!123",
        perfil=Perfil.ADMINISTRADOR,
    )
    fat_u1 = Usuario.objects.create_user(
        username="fat_rel_u1",
        email="fat_rel_u1@test.com",
        password="StrongPassword!123",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    fat_u1.unidades.add(u1)

    consulta_u1 = Usuario.objects.create_user(
        username="cons_rel_u1",
        email="cons_rel_u1@test.com",
        password="StrongPassword!123",
        perfil=Perfil.CONSULTA,
    )
    consulta_u1.unidades.add(u1)

    imp = ArquivoImportacao.objects.create(
        unidade=u1,
        convenio=conv,
        tipo_arquivo="xlsx",
        nome_original="arq_views.xlsx",
        hash_sha256="7" * 64,
        tamanho_bytes=512,
        status=StatusImportacao.CONCLUIDO_COM_ERROS,
        usuario=fat_u1,
    )
    LinhaImportacaoErro.objects.create(
        arquivo=imp,
        linha_numero=2,
        coluna="Conta",
        campo_sistema="conta",
        motivo="Ausente",
        valor_encontrado="",
    )
    conta = ContaMedica.objects.create(
        unidade=u1,
        convenio=conv,
        arquivo_importacao=imp,
        numero_conta="VW-001",
        numero_guia="GVW-001",
        paciente_ref="8" * 64,
        data_atendimento=date(2026, 7, 1),
        status_conta=StatusConta.COM_GLOSA,
        valor_apresentado=Decimal("1000.00"),
        valor_glosado=Decimal("250.00"),
    )
    item = ItemConta.objects.create(
        conta=conta,
        linha_origem=1,
        codigo_item="88888883",
        descricao="OPME VIEW",
        descricao_normalizada="OPME VIEW",
        tipo_item=TipoItem.AGREGADO_MAT_MED_OPME,
        valor_total=Decimal("1000.00"),
        valor_liberado=Decimal("750.00"),
        valor_glosado=Decimal("250.00"),
    )
    motivo = MotivoGlosa.objects.create(codigo="2003", descricao="Material não coberto")
    Glosa.objects.create(
        item=item,
        conta=conta,
        motivo=motivo,
        codigo_motivo="2003",
        descricao_motivo="Material não coberto",
        valor_glosado=Decimal("250.00"),
    )
    RecebimentoConvenio.objects.create(
        conta=conta,
        data_recebimento=date(2026, 7, 15),
        valor_recebido=Decimal("750.00"),
        referencia_lote="LOTE-VW",
    )

    return {
        "u1": u1,
        "u2": u2,
        "conv": conv,
        "admin": admin,
        "fat_u1": fat_u1,
        "consulta_u1": consulta_u1,
    }


@pytest.mark.django_db
class TestRelatorioExportacaoViews:
    """AC-02 & AC-06: Geração e download PDF/XLSX/CSV via API, preview sem FieldError e escopo multi-unidade."""

    @pytest.fixture(autouse=True)
    def _eager_celery(self, settings):
        settings.CELERY_TASK_ALWAYS_EAGER = True
        settings.CELERY_TASK_EAGER_PROPAGATES = True

    @pytest.mark.parametrize(
        ("formato", "expected_mime", "expected_ext"),
        [
            ("pdf", "application/pdf", ".pdf"),
            (
                "xlsx",
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                ".xlsx",
            ),
            ("csv", "text/csv", ".csv"),
        ],
    )
    def test_criar_e_baixar_relatorio_nos_3_formatos(
        self, cenario_views, formato, expected_mime, expected_ext
    ):
        client = _auth_client(cenario_views["fat_u1"])
        resp_create = client.post(
            "/api/v1/relatorios/relatorios/",
            {
                "tipo": "itens_glosados",
                "formato": formato,
                "filtros": {},
                "unidade": cenario_views["u1"].id,
            },
            format="json",
        )
        assert resp_create.status_code == status.HTTP_201_CREATED
        rel_id = resp_create.data["id"]

        rel = RelatorioExportacao.objects.get(id=rel_id)
        assert rel.status == "concluido", rel.erro_mensagem

        resp_dl = client.get(f"/api/v1/relatorios/relatorios/{rel_id}/download/")
        assert resp_dl.status_code == status.HTTP_200_OK
        assert expected_mime in resp_dl["Content-Type"]
        assert expected_ext in resp_dl.get("Content-Disposition", "")

    @pytest.mark.parametrize("tipo", [choice for choice, _ in TipoRelatorio.choices])
    def test_preview_funciona_para_todos_9_tipos_sem_field_error(self, cenario_views, tipo):
        rel = RelatorioExportacao.objects.create(
            tipo=tipo,
            formato="pdf",
            filtros={},
            unidade=cenario_views["u1"],
            solicitado_por=cenario_views["fat_u1"],
            status="concluido",
        )
        client = _auth_client(cenario_views["fat_u1"])
        resp = client.get(f"/api/v1/relatorios/relatorios/{rel.id}/preview/")
        assert resp.status_code == status.HTTP_200_OK
        assert "preview" in resp.data

    def test_rbac_consulta_e_bloqueio_multi_unidade_bola(self, cenario_views):
        u1 = cenario_views["u1"]
        u2 = cenario_views["u2"]

        # Perfil consulta não pode disparar geração de relatório (mutação POST)
        client_cons = _auth_client(cenario_views["consulta_u1"])
        assert (
            client_cons.post(
                "/api/v1/relatorios/relatorios/",
                {"tipo": "contas_medicas", "formato": "pdf", "filtros": {}, "unidade": u1.id},
                format="json",
            ).status_code
            == status.HTTP_403_FORBIDDEN
        )

        # Usuário faturamento da Unidade 1 não pode criar relatório para Unidade 2 -> 403
        client_fat_u1 = _auth_client(cenario_views["fat_u1"])
        resp_u2 = client_fat_u1.post(
            "/api/v1/relatorios/relatorios/",
            {"tipo": "contas_medicas", "formato": "pdf", "filtros": {}, "unidade": u2.id},
            format="json",
        )
        assert resp_u2.status_code == status.HTTP_403_FORBIDDEN

        # Relatório existente na Unidade 2 não é visível nem baixável por usuário da Unidade 1
        rel_u2 = RelatorioExportacao.objects.create(
            tipo="contas_medicas",
            formato="pdf",
            filtros={},
            unidade=u2,
            solicitado_por=cenario_views["admin"],
            status="concluido",
        )
        resp_list = client_fat_u1.get("/api/v1/relatorios/relatorios/")
        ids = {r["id"] for r in resp_list.data["results"]}
        assert str(rel_u2.id) not in ids
        assert (
            client_fat_u1.get(f"/api/v1/relatorios/relatorios/{rel_u2.id}/download/").status_code
            in (status.HTTP_403_FORBIDDEN, status.HTTP_404_NOT_FOUND)
        )

    def test_filtros_salvos_crud_e_isolamento_de_edicao(self, cenario_views):
        client_fat = _auth_client(cenario_views["fat_u1"])
        r_create = client_fat.post(
            "/api/v1/relatorios/filtros/",
            {
                "nome": "Filtro OPME",
                "descricao": "Itens com glosa",
                "endpoint": "/api/v1/relatorios/relatorios/",
                "parametros": {"tipo": "itens_glosados"},
                "compartilhado": True,
            },
            format="json",
        )
        assert r_create.status_code == status.HTTP_201_CREATED
        filtro_id = r_create.data["id"]

        # Outro usuário não-admin não pode alterar/excluir filtro compartilhado de terceiro
        outro = Usuario.objects.create_user(
            username="outro_fat",
            email="outro_fat@test.com",
            password="StrongPassword!123",
            perfil=Perfil.FATURAMENTO_GLOSA,
        )
        outro.unidades.add(cenario_views["u1"])
        client_outro = _auth_client(outro)

        r_hack = client_outro.patch(
            f"/api/v1/relatorios/filtros/{filtro_id}/",
            {"nome": "Adulterado"},
            format="json",
        )
        assert r_hack.status_code in (status.HTTP_403_FORBIDDEN, status.HTTP_404_NOT_FOUND)
        assert FiltroSalvo.objects.get(id=filtro_id).nome == "Filtro OPME"
