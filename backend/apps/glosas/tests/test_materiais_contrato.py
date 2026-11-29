from decimal import Decimal

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.contas.models import ContaMedica, ItemConta, TipoItem
from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
from apps.unidades.models import Convenio, Unidade


@pytest.mark.django_db
class TestMateriaisContrato:
    """TDD para GET /api/v1/glosas/materiais/ e .../materiais/exportar/ (SPEC controle-passivo-materiais-glosas)."""

    def _montar_cenario(self, unidade):
        convenio = Convenio.objects.create(nome="Unimed Palmas", registro_ans="347361")
        conta = ContaMedica.objects.create(
            unidade=unidade,
            convenio=convenio,
            numero_conta="MAT-01",
            numero_guia="GUIA-MAT-01",
            paciente_ref="hash_mat",
            valor_apresentado=Decimal("18500.00"),
            valor_glosado=Decimal("1200.00"),
            valor_recuperado=Decimal("0.00"),
        )
        item_glosado = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_item="70201054",
            descricao="PROTESE DE QUADRIL NAO CIMENTADA",
            tipo_item=TipoItem.OPME.value,
            valor_total=Decimal("15000.00"),
            valor_glosado=Decimal("1200.00"),
        )
        item_sem_glosa = ItemConta.objects.create(
            conta=conta,
            linha_origem=2,
            codigo_item="70200910",
            descricao="PARAFUSO CORTICAL TITANIO",
            tipo_item=TipoItem.OPME.value,
            valor_total=Decimal("3500.00"),
            valor_glosado=Decimal("0.00"),
        )
        motivo = MotivoGlosa.objects.create(codigo="1702", descricao="Valor acima do acordado")
        Glosa.objects.create(
            conta=conta,
            item=item_glosado,
            valor_glosado=Decimal("1200.00"),
            motivo=motivo,
            codigo_motivo="1702",
            descricao_motivo="Valor acima do acordado",
            status=StatusGlosa.APLICADA,
            justificativa="justificativa sensivel de auditoria",
            valor_recuperado=Decimal("100.00"),
            data_recurso="2026-01-10",
            data_resposta="2026-02-10",
        )
        return conta, item_glosado, item_sem_glosa

    # AC-01 — contrato estrito de 5 campos + totais
    def test_contrato_5_campos_e_totais(self, usuario_admin, unidade_hospital):
        self._montar_cenario(unidade_hospital)
        client = APIClient()
        client.force_authenticate(user=usuario_admin)

        resp = client.get("/api/v1/glosas/materiais/")

        assert resp.status_code == status.HTTP_200_OK
        data = resp.json()
        assert "totais" in data
        assert "items" in data
        assert data["totais"]["valor"] == "18500.00"
        assert data["totais"]["valor_glosa"] == "1200.00"
        assert data["totais"]["valor_liquido"] == "17300.00"

        by_codigo = {i["codigo_item"]: i for i in data["items"]}
        # item glosado
        assert set(by_codigo["70201054"].keys()) == {
            "codigo_item", "nome_item", "valor", "codigo_glosa", "valor_glosa"
        }
        assert by_codigo["70201054"]["nome_item"] == "PROTESE DE QUADRIL NAO CIMENTADA"
        assert by_codigo["70201054"]["valor"] == "15000.00"
        assert by_codigo["70201054"]["codigo_glosa"] == "1702"
        assert by_codigo["70201054"]["valor_glosa"] == "1200.00"
        # item sem glosa
        assert by_codigo["70200910"]["codigo_glosa"] is None
        assert by_codigo["70200910"]["valor_glosa"] == "0.00"
        assert by_codigo["70200910"]["valor"] == "3500.00"

    # AC-02 — ausência total de campos de auditoria na serialização
    def test_ausencia_campos_auditoria(self, usuario_admin, unidade_hospital):
        self._montar_cenario(unidade_hospital)
        client = APIClient()
        client.force_authenticate(user=usuario_admin)

        resp = client.get("/api/v1/glosas/materiais/")
        assert resp.status_code == status.HTTP_200_OK
        payload = resp.json()

        campos_proibidos = {
            "justificativa", "justificativa_operadora", "valor_recuperado",
            "data_recurso", "data_resposta", "usuario_responsavel", "anexos", "history",
            "status", "status_display", "motivo", "descricao_motivo",
        }
        for item in payload["items"]:
            assert campos_proibidos.isdisjoint(item.keys()), f"campo auditoria em {item.keys()}"

    # AC-03 — filtros material, glosa e status financeiro
    def test_filtros_q_codigo_glosa_status(self, usuario_admin, unidade_hospital):
        self._montar_cenario(unidade_hospital)
        client = APIClient()
        client.force_authenticate(user=usuario_admin)

        # status_glosa=com_glosa
        resp = client.get("/api/v1/glosas/materiais/?status_glosa=com_glosa")
        cods = {i["codigo_item"] for i in resp.json()["items"]}
        assert cods == {"70201054"}

        # status_glosa=sem_glosa
        resp = client.get("/api/v1/glosas/materiais/?status_glosa=sem_glosa")
        cods = {i["codigo_item"] for i in resp.json()["items"]}
        assert cods == {"70200910"}

        # q por codigo_item
        resp = client.get("/api/v1/glosas/materiais/?q=70201054")
        cods = {i["codigo_item"] for i in resp.json()["items"]}
        assert cods == {"70201054"}

        # q por descricao/nome
        resp = client.get("/api/v1/glosas/materiais/?q=PARAFUSO")
        cods = {i["codigo_item"] for i in resp.json()["items"]}
        assert cods == {"70200910"}

        # codigo_glosa específico
        resp = client.get("/api/v1/glosas/materiais/?codigo_glosa=1702")
        cods = {i["codigo_item"] for i in resp.json()["items"]}
        assert cods == {"70201054"}

    # AC-03b — anti-BOLA: usuário de outra unidade não vê itens
    def test_anti_bola_outra_unidade(self, usuario_admin, unidade_hospital):
        from apps.accounts.models import Perfil, Usuario

        outra = Unidade.objects.create(nome="Outra", cnpj="00000000000191", codigo_sus="000001")
        self._montar_cenario(outra)

        user_b = Usuario.objects.create_user(
            username="user_b", email="user_b@hospital.com",
            password="Password123!", perfil=Perfil.FATURAMENTO_GLOSA,
        )
        user_b.unidades.add(unidade_hospital)

        client = APIClient()
        client.force_authenticate(user=user_b)

        resp = client.get("/api/v1/glosas/materiais/")
        assert resp.status_code == status.HTTP_200_OK
        assert resp.json()["items"] == []

    # AC-04 — exportação xlsx e csv com 5 colunas + totais
    def test_exportacao_csv_colunas_e_totais(self, usuario_admin, unidade_hospital):
        self._montar_cenario(unidade_hospital)
        client = APIClient()
        client.force_authenticate(user=usuario_admin)

        resp = client.get("/api/v1/glosas/materiais/exportar/?formato=csv")
        assert resp.status_code == status.HTTP_200_OK
        assert resp["Content-Type"].startswith("text/csv")
        conteudo = resp.content.decode("utf-8-sig")
        cabecalho = conteudo.splitlines()[0]
        for col in ("Código do Item", "Nome do Item", "Valor", "Código da Glosa", "Valor Glosa"):
            assert col in cabecalho
        assert "18500.00" in conteudo or "18500" in conteudo  # totais de valor
        assert "1200.00" in conteudo or "1200" in conteudo  # totais de valor_glosa

    def test_exportacao_xlsx_retorna_arquivo(self, usuario_admin, unidade_hospital):
        self._montar_cenario(unidade_hospital)
        client = APIClient()
        client.force_authenticate(user=usuario_admin)

        resp = client.get("/api/v1/glosas/materiais/exportar/?formato=xlsx")
        assert resp.status_code == status.HTTP_200_OK
        assert "spreadsheetml" in resp["Content-Type"]