from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from .models import Glosa, MotivoGlosa, StatusGlosa


class MotivoGlosaSerializer(serializers.ModelSerializer):
    categoria_display = serializers.CharField(source="get_categoria_display", read_only=True)

    class Meta:
        model = MotivoGlosa
        fields = (
            "id",
            "codigo",
            "descricao",
            "categoria",
            "categoria_display",
            "ativo",
            "modelo_justificativa",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em")


class GlosaSerializer(serializers.ModelSerializer):
    """
    Glosa read-only - sem campos de ação (justificativa, recurso, anexos, usuario_responsavel).
    Apenas para consulta e relatórios (INV-01).
    """
    item_codigo = serializers.CharField(source="item.codigo_item", read_only=True, default="")
    item_descricao = serializers.CharField(source="item.descricao", read_only=True, default="")
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True, default="")
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True, default="")
    convenio_nome = serializers.CharField(
        source="conta.convenio.nome", read_only=True, allow_null=True, default=None
    )
    motivo_codigo = serializers.CharField(source="motivo.codigo", read_only=True)
    motivo_descricao = serializers.CharField(source="motivo.descricao", read_only=True)
    status_display = serializers.CharField(source="get_status_display", read_only=True)
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    percentual_recuperacao = serializers.FloatField(read_only=True)

    class Meta:
        model = Glosa
        fields = (
            "id",
            "item",
            "item_codigo",
            "item_descricao",
            "conta",
            "conta_numero",
            "unidade_nome",
            "convenio_nome",
            "data_glosa",
            "valor_glosado",
            "motivo",
            "motivo_codigo",
            "motivo_descricao",
            "codigo_motivo",
            "descricao_motivo",
            "status",
            "status_display",
            "valor_recuperado",
            "glosa_liquida",
            "percentual_recuperacao",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = (
            "id",
            "criado_em",
            "atualizado_em",
            "glosa_liquida",
            "percentual_recuperacao",
        )


class GlosaListSerializer(serializers.ModelSerializer):
    item_codigo = serializers.CharField(source="item.codigo_item", read_only=True, default="")
    item_descricao = serializers.CharField(source="item.descricao", read_only=True, default="")
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True, default="")
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True, default="")
    convenio_nome = serializers.CharField(
        source="conta.convenio.nome", read_only=True, allow_null=True, default=None
    )
    status_display = serializers.CharField(source="get_status_display", read_only=True)
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = Glosa
        fields = (
            "id",
            "item",
            "item_codigo",
            "item_descricao",
            "conta",
            "conta_numero",
            "unidade_nome",
            "convenio_nome",
            "data_glosa",
            "valor_glosado",
            "motivo",
            "codigo_motivo",
            "descricao_motivo",
            "status",
            "status_display",
            "valor_recuperado",
            "glosa_liquida",
            "criado_em",
        )
        read_only_fields = ("id", "glosa_liquida", "criado_em")


# GlosaUpdateSerializer, AcaoEmLoteSerializer REMOVIDOS - Glosa é read-only (INV-01)
# Não há endpoints para atualizar status, justificativa, valor_recuperado manualmente


# ---------------------------------------------------------------------------
# Controle Passivo de Materiais & Glosas - contrato estrito de 5 campos
# (SPEC controle-passivo-materiais-glosas) - APENAS CONSULTA
# ---------------------------------------------------------------------------


class MaterialGlosaSerializer(serializers.Serializer):
    """Contrato estrito de 5 campos por item, sem campos de auditoria."""

    codigo_item = serializers.CharField(read_only=True)
    nome_item = serializers.CharField(read_only=True)
    valor = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    codigo_glosa = serializers.CharField(read_only=True, allow_null=True)
    valor_glosa = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)


class MateriaisTotaisSerializer(serializers.Serializer):
    valor = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    valor_glosa = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    valor_liquido = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)


class GlosaHistoricoSerializer(serializers.Serializer):
    history_id = serializers.IntegerField(read_only=True)
    history_date = serializers.DateTimeField(read_only=True)
    history_type = serializers.CharField(read_only=True)
    history_user = serializers.IntegerField(
        source="history_user_id", read_only=True, allow_null=True
    )
    history_user_nome = serializers.SerializerMethodField()
    status = serializers.CharField(read_only=True)
    valor_recuperado = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    @extend_schema_field(serializers.CharField())
    def get_history_user_nome(self, obj: Any) -> str:
        user = getattr(obj, "history_user", None)
        if user is None:
            return ""
        return user.get_full_name() or getattr(user, "email", "") or getattr(user, "username", "")


# ---------------------------------------------------------------------------
# Serializers de Gestão de Glosas (Feature 013) - APENAS CONSULTA
# ---------------------------------------------------------------------------


class GestaoKpisSerializer(serializers.Serializer):
    total_glosado_bruto = serializers.CharField(read_only=True)
    total_recuperado = serializers.CharField(read_only=True)
    glosa_liquida = serializers.CharField(read_only=True)
    qtd_glosas = serializers.IntegerField(read_only=True)
    qtd_recuperadas = serializers.IntegerField(read_only=True)
    percentual_recuperacao = serializers.FloatField(read_only=True)


class ParetoMotivoSerializer(serializers.Serializer):
    codigo_motivo = serializers.CharField(read_only=True)
    descricao_motivo = serializers.CharField(read_only=True)
    qtd_ocorrencias = serializers.IntegerField(read_only=True)
    valor_acumulado_glosado = serializers.CharField(read_only=True)
    valor_acumulado_recuperado = serializers.CharField(read_only=True)
    representatividade_percentual = serializers.FloatField(read_only=True)
    indice_recuperabilidade_historica = serializers.FloatField(read_only=True)


class ItemContaMotivoSerializer(serializers.Serializer):
    id = serializers.CharField(read_only=True)
    codigo_item = serializers.CharField(read_only=True)
    descricao = serializers.CharField(read_only=True)
    tipo_item = serializers.CharField(read_only=True)
    valor_total = serializers.CharField(read_only=True)
    valor_glosado = serializers.CharField(read_only=True)
    valor_recuperado = serializers.CharField(read_only=True)


class ContaPorMotivoSerializer(serializers.Serializer):
    id = serializers.CharField(read_only=True)
    numero_conta = serializers.CharField(read_only=True)
    numero_guia = serializers.CharField(read_only=True)
    unidade = serializers.CharField(read_only=True)
    unidade_nome = serializers.CharField(read_only=True)
    convenio = serializers.CharField(read_only=True, allow_null=True)
    convenio_nome = serializers.CharField(read_only=True, allow_null=True)
    valor_apresentado = serializers.CharField(read_only=True)
    valor_glosado = serializers.CharField(read_only=True)
    valor_recuperado = serializers.CharField(read_only=True)
    valor_pago = serializers.CharField(read_only=True)
    status_conta = serializers.CharField(read_only=True)
    competencia = serializers.CharField(read_only=True)
    itens = ItemContaMotivoSerializer(many=True, read_only=True)