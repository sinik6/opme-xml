import sys
from datetime import date
from decimal import Decimal

import pytest
from django.db import IntegrityError, transaction
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.catalogo.models import CatalogoItem, CatalogoOPME, ClassificacaoRevisao
from apps.catalogo.services.classificador import ClassificadorAvancado
from apps.catalogo.services.regex_engine import RegexEngine
from apps.catalogo.services.similarity_engine import SimilarityEngine
from apps.contas.models import ContaMedica, ItemConta, StatusConta, TipoItem
from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
from apps.pagamentos.models import Pagamento
from apps.unidades.models import Convenio, Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}")
    return client


@pytest.fixture
def setup_dominio(db):
    u1 = Unidade.objects.create(
        nome="Palmas Medical",
        cnpj="44444444000144",
        codigo_sus="400001",
    )
    u2 = Unidade.objects.create(
        nome="Santa Thereza",
        cnpj="55555555000155",
        codigo_sus="500002",
    )
    conv = Convenio.objects.create(
        nome="SERVIR",
        registro_ans="778899",
        tipo="operadora",
    )
    admin = Usuario.objects.create_user(
        username="admin_dom",
        email="admin_dom@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.ADMINISTRADOR,
    )
    fat_u1 = Usuario.objects.create_user(
        username="fat_dom_u1",
        email="fat_dom_u1@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.FATURAMENTO_GLOSA,
        first_name="Ana",
        last_name="Silva",
    )
    fat_u1.unidades.add(u1)

    return {"u1": u1, "u2": u2, "conv": conv, "admin": admin, "fat_u1": fat_u1}


@pytest.mark.django_db
class TestConstraintsConvenioAndContaMedica:
    """AC-06: Convenio.registro_ans múltiplos vazios/NULL e ContaMedica UniqueConstraint(nulls_distinct=False)."""

    def test_convenio_multiplos_registro_ans_vazios_normalizados_para_none(self, setup_dominio):
        client = _auth_client(setup_dominio["admin"])

        r1 = client.post(
            "/api/v1/unidades/convenios/",
            {"nome": "Particular Sem ANS 1", "registro_ans": "", "tipo": "particular"},
            format="json",
        )
        r2 = client.post(
            "/api/v1/unidades/convenios/",
            {"nome": "Particular Sem ANS 2", "registro_ans": "", "tipo": "particular"},
            format="json",
        )
        assert r1.status_code == status.HTTP_201_CREATED
        assert r2.status_code == status.HTTP_201_CREATED

        c1 = Convenio.objects.get(id=r1.data["id"])
        c2 = Convenio.objects.get(id=r2.data["id"])
        assert c1.registro_ans is None
        assert c2.registro_ans is None

    def test_contamedica_unique_constraint_nulls_distinct_false_quando_convenio_none(
        self, setup_dominio
    ):
        u1 = setup_dominio["u1"]
        ContaMedica.objects.create(
            unidade=u1,
            convenio=None,
            numero_conta="NULLCONV-01",
            numero_guia="G-01",
            paciente_ref="a" * 64,
        )
        with pytest.raises(IntegrityError), transaction.atomic():
            ContaMedica.objects.create(
                unidade=u1,
                convenio=None,
                numero_conta="NULLCONV-01",
                numero_guia="G-01",
                paciente_ref="a" * 64,
            )


@pytest.mark.django_db
class TestGlosasAcaoEmLoteAndHistorico:
    """AC-02 & AC-06: acao_em_lote com usuario_responsavel int, isolamento de unidade e /historico/."""

    def test_acao_em_lote_aceita_usuario_int_bloqueia_outra_unidade_e_expoe_historico(
        self, setup_dominio
    ):
        u1 = setup_dominio["u1"]
        u2 = setup_dominio["u2"]
        conv = setup_dominio["conv"]
        fat_u1 = setup_dominio["fat_u1"]

        conta_u1 = ContaMedica.objects.create(
            unidade=u1, convenio=conv, numero_conta="GL-U1", numero_guia="GG-1", paciente_ref="1" * 64
        )
        item_u1 = ItemConta.objects.create(
            conta=conta_u1,
            linha_origem=1,
            codigo_item="88888883",
            descricao="OPME GLOSA U1",
            descricao_normalizada="OPME GLOSA U1",
            tipo_item=TipoItem.AGREGADO_MAT_MED_OPME,
            valor_total=Decimal("1000.00"),
            valor_glosado=Decimal("1000.00"),
        )
        motivo = MotivoGlosa.objects.create(codigo="2003", descricao="Material não coberto")
        glosa_u1 = Glosa.objects.create(
            item=item_u1,
            conta=conta_u1,
            motivo=motivo,
            codigo_motivo="2003",
            descricao_motivo="Material não coberto",
            valor_glosado=Decimal("1000.00"),
            status=StatusGlosa.APLICADA,
        )

        conta_u2 = ContaMedica.objects.create(
            unidade=u2, convenio=conv, numero_conta="GL-U2", numero_guia="GG-2", paciente_ref="2" * 64
        )
        item_u2 = ItemConta.objects.create(
            conta=conta_u2,
            linha_origem=1,
            codigo_item="88888883",
            descricao="OPME GLOSA U2",
            descricao_normalizada="OPME GLOSA U2",
            tipo_item=TipoItem.AGREGADO_MAT_MED_OPME,
            valor_total=Decimal("2000.00"),
            valor_glosado=Decimal("2000.00"),
        )
        glosa_u2 = Glosa.objects.create(
            item=item_u2,
            conta=conta_u2,
            motivo=motivo,
            codigo_motivo="2003",
            descricao_motivo="Material não coberto",
            valor_glosado=Decimal("2000.00"),
            status=StatusGlosa.APLICADA,
        )

        client = _auth_client(fat_u1)

        # Tentar incluir glosa de outra unidade no lote deve retornar 403 ou 404
        resp_cross = client.post(
            "/api/v1/glosas/acao_em_lote/",
            {
                "ids": [str(glosa_u1.id), str(glosa_u2.id)],
                "status": StatusGlosa.EM_RECURSO,
                "justificativa": "Recurso técnico anexado",
                "usuario_responsavel": fat_u1.id,
            },
            format="json",
        )
        assert resp_cross.status_code in (status.HTTP_403_FORBIDDEN, status.HTTP_404_NOT_FOUND)
        glosa_u2.refresh_from_db()
        assert glosa_u2.status == StatusGlosa.APLICADA

        # Lote válido apenas na Unidade 1 com usuario_responsavel int (BigAutoField)
        resp_ok = client.post(
            "/api/v1/glosas/acao_em_lote/",
            {
                "ids": [str(glosa_u1.id)],
                "status": StatusGlosa.EM_RECURSO,
                "justificativa": "Recurso técnico anexado",
                "usuario_responsavel": fat_u1.id,
            },
            format="json",
        )
        assert resp_ok.status_code == status.HTTP_200_OK
        glosa_u1.refresh_from_db()
        assert glosa_u1.status == StatusGlosa.EM_RECURSO
        assert glosa_u1.usuario_responsavel_id == fat_u1.id

        # Endpoint /historico/
        resp_hist = client.get(f"/api/v1/glosas/{glosa_u1.id}/historico/")
        assert resp_hist.status_code == status.HTTP_200_OK
        hist_list = resp_hist.data if isinstance(resp_hist.data, list) else resp_hist.data.get("results", [])
        assert len(hist_list) >= 2
        assert "history_date" in hist_list[0]
        assert "status" in hist_list[0]


@pytest.mark.django_db
class TestCatalogoRegexSimilarityAndClassificador:
    """AC-06: RegexEngine retorna 'material_comum', SimilarityEngine sem PyTorch, CatalogoItemViewSet create."""

    def test_regex_engine_retorna_material_comum_e_opme_sem_termos_duplicados(self):
        engine = RegexEngine()

        score_mat, matches_mat = engine.analisar("GAZE ESTERIL COMPRESSA ALGODAO SERINGA")
        assert score_mat > 0
        assert engine.mapear_tipo(matches_mat) == TipoItem.MATERIAL_COMUM

        score_opme, matches_opme = engine.analisar("PARAFUSO PEDICULAR TITANIO CAGE LOMBAR STENT")
        assert score_opme > 0
        assert engine.mapear_tipo(matches_opme) == TipoItem.OPME

        score_med, matches_med = engine.analisar("ENOXAPARINA SODICA 40MG HEPARINA")
        assert score_med > 0
        assert engine.mapear_tipo(matches_med) == TipoItem.MEDICAMENTO

    def test_classificador_avancado_usa_pg_trgm_rapidfuzz_sem_sentence_transformers(
        self, setup_dominio
    ):
        CatalogoOPME.objects.create(
            codigo_tuss="70099111",
            descricao="PROTESE TOTAL DE QUADRIL NAO CIMENTADA EM TITANIO",
            tipo=TipoItem.OPME,
            ativo=True,
        )
        CatalogoOPME.objects.create(
            codigo_tuss="70099222",
            descricao="CURATIVO COMPRESSA DE GAZE HIDROFILA ESTERIL",
            tipo=TipoItem.MATERIAL_COMUM,
            ativo=True,
        )

        conta = ContaMedica.objects.create(
            unidade=setup_dominio["u1"],
            convenio=setup_dominio["conv"],
            numero_conta="CLS-01",
            numero_guia="GCLS-01",
            paciente_ref="c" * 64,
        )
        item_exato = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_item="70099111",
            descricao="ITEM QUALQUER CODIGO EXATO",
            descricao_normalizada="ITEM QUALQUER CODIGO EXATO",
        )
        item_similar = ItemConta.objects.create(
            conta=conta,
            linha_origem=2,
            codigo_item="99999001",
            descricao="PROTESE DE QUADRIL NAO CIMENTADA TITANIO",
            descricao_normalizada="PROTESE DE QUADRIL NAO CIMENTADA TITANIO",
        )
        item_desconhecido = ItemConta.objects.create(
            conta=conta,
            linha_origem=3,
            codigo_item="99999002",
            descricao="XYZK WRTB ALFA",
            descricao_normalizada="XYZK WRTB ALFA",
        )

        sim_engine = SimilarityEngine()
        sim_score, sim_matches = sim_engine.comparar("PROTESE QUADRIL NAO CIMENTADA TITANIO", top_k=3)
        assert sim_score > 50
        assert sim_matches[0]["tipo"] == TipoItem.OPME
        assert "sentence_transformers" not in sys.modules

        classificador = ClassificadorAvancado()
        res_exato = classificador.classificar(item_exato)
        assert res_exato.score == 100
        assert res_exato.tipo == TipoItem.OPME
        assert res_exato.precisa_revisao is False

        res_similar = classificador.classificar(item_similar)
        assert res_similar.tipo == TipoItem.OPME
        assert res_similar.score >= 50

        res_desc = classificador.classificar(item_desconhecido)
        assert res_desc.precisa_revisao is True
        revisao = classificador.criar_ou_atualizar_revisao(item_desconhecido, res_desc)
        assert ClassificacaoRevisao.objects.filter(id=revisao.id, status="pendente").exists()

    def test_catalogo_item_viewset_create_popula_descricao_normalizada_sem_attribute_error(
        self, setup_dominio
    ):
        client = _auth_client(setup_dominio["fat_u1"])
        resp = client.post(
            "/api/v1/catalogo/itens/",
            {
                "codigo": "OPME-8801",
                "descricao_padrao": "Prótese Cardíaca Válvula Mitral!",
                "tipo_item": TipoItem.OPME,
                "eh_opme": True,
                "fabricante": "Fabricante Sintético",
            },
            format="json",
        )
        assert resp.status_code == status.HTTP_201_CREATED
        item = CatalogoItem.objects.get(codigo="OPME-8801")
        assert item.descricao_normalizada == "PROTESE CARDIACA VALVULA MITRAL"


@pytest.mark.django_db
class TestDashboardResumoAndBusca:
    """AC-06 & AC-02: /api/v1/dashboard/resumo/ e /api/v1/busca/ com SearchVectorField + paginação cursor."""

    def _popular_dados_financeiros(self, setup_dominio):
        u1 = setup_dominio["u1"]
        u2 = setup_dominio["u2"]
        conv = setup_dominio["conv"]

        c1 = ContaMedica.objects.create(
            unidade=u1,
            convenio=conv,
            numero_conta="3754204",
            numero_guia="003754204",
            paciente_ref="d" * 64,
            data_atendimento=date(2026, 7, 6),
            status_conta=StatusConta.COM_GLOSA,
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("400.00"),
            valor_recuperado=Decimal("100.00"),
            valor_pago=Decimal("600.00"),
        )
        i1 = ItemConta.objects.create(
            conta=c1,
            linha_origem=1,
            codigo_item="88888883",
            descricao="ARTROPLASTIA PROTESE TITANIO OPME",
            descricao_normalizada="ARTROPLASTIA PROTESE TITANIO OPME",
            tipo_item=TipoItem.AGREGADO_MAT_MED_OPME,
            quantidade=Decimal("2.000"),
            valor_total=Decimal("1000.00"),
            valor_liberado=Decimal("600.00"),
            valor_glosado=Decimal("400.00"),
            valor_recuperado=Decimal("100.00"),
            data_utilizacao=date(2026, 7, 6),
        )
        motivo = MotivoGlosa.objects.create(codigo="2003", descricao="Material não coberto")
        Glosa.objects.create(
            item=i1,
            conta=c1,
            data_glosa=date(2026, 7, 10),
            motivo=motivo,
            codigo_motivo="2003",
            descricao_motivo="Material não coberto",
            valor_glosado=Decimal("400.00"),
            valor_recuperado=Decimal("100.00"),
            status=StatusGlosa.RECUPERADA_PARCIAL,
        )
        Pagamento.objects.create(
            conta=c1,
            data_pagamento=date(2026, 7, 20),
            valor_pago=Decimal("600.00"),
            referencia_lote="LOTE-DASH",
        )

        # Conta na Unidade 2 (não deve entrar no resumo nem na busca de fat_u1)
        c2 = ContaMedica.objects.create(
            unidade=u2,
            convenio=conv,
            numero_conta="9999999",
            numero_guia="009999999",
            paciente_ref="e" * 64,
            data_atendimento=date(2026, 7, 6),
            status_conta=StatusConta.COM_GLOSA,
            valor_apresentado=Decimal("9000.00"),
            valor_glosado=Decimal("9000.00"),
        )
        ItemConta.objects.create(
            conta=c2,
            linha_origem=1,
            codigo_item="88888883",
            descricao="ARTROPLASTIA SECRETA UNIDADE 2",
            descricao_normalizada="ARTROPLASTIA SECRETA UNIDADE 2",
            tipo_item=TipoItem.AGREGADO_MAT_MED_OPME,
            valor_total=Decimal("9000.00"),
            valor_glosado=Decimal("9000.00"),
        )

    def test_dashboard_resumo_contrato_completo_e_isolamento_unidade(self, setup_dominio):
        self._popular_dados_financeiros(setup_dominio)
        client_u1 = _auth_client(setup_dominio["fat_u1"])

        resp = client_u1.get("/api/v1/dashboard/resumo/")
        assert resp.status_code == status.HTTP_200_OK
        data = resp.data

        expected_keys = {
            "valor_apresentado",
            "valor_glosado",
            "valor_recuperado",
            "valor_pago",
            "percentual_glosa",
            "percentual_recuperacao",
            "total_contas",
            "total_glosas",
            "glosa_por_mes",
            "glosa_por_motivo",
            "glosa_por_convenio",
            "glosa_por_unidade",
        }
        assert expected_keys.issubset(set(data.keys()))
        assert Decimal(str(data["valor_apresentado"])) == Decimal("1000.00")
        assert Decimal(str(data["valor_glosado"])) == Decimal("400.00")
        assert Decimal(str(data["valor_recuperado"])) == Decimal("100.00")
        assert Decimal(str(data["valor_pago"])) == Decimal("600.00")
        assert data["total_contas"] == 1
        assert data["total_glosas"] == 1

        # Acesso não autorizado a outra unidade retorna 403
        resp_forbidden = client_u1.get(f"/api/v1/dashboard/resumo/?unidade={setup_dominio['u2'].id}")
        assert resp_forbidden.status_code == status.HTTP_403_FORBIDDEN

    def test_busca_unificada_cursor_pagination_codigo_prefixo_e_fulltext(self, setup_dominio):
        self._popular_dados_financeiros(setup_dominio)
        client_u1 = _auth_client(setup_dominio["fat_u1"])

        # 1. Busca por código exato
        r_cod = client_u1.get("/api/v1/busca/?q=88888883")
        assert r_cod.status_code == status.HTTP_200_OK
        assert "results" in r_cod.data
        assert isinstance(r_cod.data["results"], list)
        assert r_cod.data["total"] == 1
        assert r_cod.data["results"][0]["conta_numero"] == "3754204"
        assert r_cod.data["results"][0]["unidade_nome"] == "Palmas Medical"

        # 2. Busca full-text / trigram
        r_ft = client_u1.get("/api/v1/busca/?q=artroplastia")
        assert r_ft.status_code == status.HTTP_200_OK
        assert isinstance(r_ft.data["results"], list)
        assert len(r_ft.data["results"]) == 1
        assert "SECRETA UNIDADE 2" not in r_ft.data["results"][0]["descricao"]
