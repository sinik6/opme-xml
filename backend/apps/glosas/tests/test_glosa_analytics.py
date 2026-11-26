from datetime import date
from decimal import Decimal

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.contas.models import ContaMedica, ItemConta, StatusConta, TipoItem
from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
from apps.unidades.models import Convenio


@pytest.mark.django_db
class TestGlosaAnalyticsPassiveIntelligence:
    def test_glosas_analytics_endpoint_retorna_kpis_agregados(
        self, usuario_admin, unidade_hospital
    ):
        client = APIClient()
        client.force_authenticate(user=usuario_admin)
        convenio = Convenio.objects.create(nome="Unimed Palmas", registro_ans="347361")
        motivo1705 = MotivoGlosa.objects.create(
            codigo="1705", descricao="Valor cobrado superior ao acordado"
        )
        motivo1801 = MotivoGlosa.objects.create(
            codigo="1801", descricao="Procedimento sem autorizacao previa"
        )

        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            convenio=convenio,
            numero_conta="GLO-01",
            numero_guia="GUIA-GLO-01",
            paciente_ref="hash_glo",
            valor_apresentado=Decimal("10000.00"),
            valor_glosado=Decimal("3000.00"),
            valor_recuperado=Decimal("500.00"),
            status_conta=StatusConta.COM_GLOSA,
        )

        item_opme = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_item="31001001",
            descricao="STENT CORONARIO FARMACOLOGICO",
            tipo_item=TipoItem.OPME.value,
            valor_total=Decimal("6000.00"),
            valor_glosado=Decimal("2000.00"),
        )
        item_mat = ItemConta.objects.create(
            conta=conta,
            linha_origem=2,
            codigo_item="0000123456",
            descricao="SERINGA DESCARTAVEL",
            tipo_item=TipoItem.MATERIAL_COMUM.value,
            valor_total=Decimal("1000.00"),
            valor_glosado=Decimal("1000.00"),
        )

        Glosa.objects.create(
            item=item_opme,
            conta=conta,
            valor_glosado=Decimal("2000.00"),
            motivo=motivo1705,
            codigo_motivo="1705",
            descricao_motivo="Valor cobrado superior ao acordado",
            status=StatusGlosa.APLICADA,
            data_glosa=date(2026, 5, 10),
            valor_recuperado=Decimal("0.00"),
        )
        Glosa.objects.create(
            item=item_mat,
            conta=conta,
            valor_glosado=Decimal("1000.00"),
            motivo=motivo1801,
            codigo_motivo="1801",
            descricao_motivo="Procedimento sem autorizacao previa",
            status=StatusGlosa.RECUPERADA_PARCIAL,
            data_glosa=date(2026, 5, 12),
            valor_recuperado=Decimal("500.00"),
        )

        response = client.get(f"/api/v1/glosas/analytics/?unidade={unidade_hospital.id}")
        assert response.status_code == status.HTTP_200_OK
        data = response.json()

        assert "kpis" in data
        assert Decimal(str(data["kpis"]["total_glosado"])) == Decimal("3000.00")
        assert Decimal(str(data["kpis"]["total_recuperado"])) == Decimal("500.00")
        assert Decimal(str(data["kpis"]["perda_liquida"])) == Decimal("2500.00")

        # Pareto de motivos TISS
        assert "motivos_pareto" in data
        assert len(data["motivos_pareto"]) == 2
        assert data["motivos_pareto"][0]["codigo_motivo"] == "1705"
        assert Decimal(str(data["motivos_pareto"][0]["total_glosado"])) == Decimal("2000.00")

        # Ranking de itens OPME mais glosados
        assert "opme_ranking" in data
        assert any(it["codigo_item"] == "31001001" for it in data["opme_ranking"])

    def test_descontinuacao_de_peticionamento_manual_de_recurso_retorna_405(
        self, usuario_admin, unidade_hospital
    ):
        """Endpoints de abertura transacional de recurso de glosa externa estão descontinuados."""
        client = APIClient()
        client.force_authenticate(user=usuario_admin)
        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            numero_conta="GLO-02",
            numero_guia="GUIA-GLO-02",
            paciente_ref="hash_glo2",
        )
        motivo = MotivoGlosa.objects.create(codigo="9999", descricao="Outros")
        glosa = Glosa.objects.create(
            conta=conta,
            valor_glosado=Decimal("500.00"),
            motivo=motivo,
            codigo_motivo="9999",
            descricao_motivo="Outros",
        )

        resp = client.post(f"/api/v1/glosas/{glosa.id}/recurso/")
        assert resp.status_code in (status.HTTP_404_NOT_FOUND, status.HTTP_405_METHOD_NOT_ALLOWED)
