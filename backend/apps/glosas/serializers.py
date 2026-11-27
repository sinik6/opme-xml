from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from .models import AnexosGlosa, Glosa, MotivoGlosa, StatusGlosa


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


class AnexosGlosaSerializer(serializers.ModelSerializer):
    class Meta:
        model = AnexosGlosa
        fields = ("id", "arquivo", "nome_original", "tipo", "enviado_por", "criado_em")
        read_only_fields = ("id", "criado_em")


class GlosaSerializer(serializers.ModelSerializer):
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
    anexos = serializers.SerializerMethodField()
    anexos_arquivos = AnexosGlosaSerializer(many=True, read_only=True)
    usuario_responsavel_nome = serializers.CharField(
        source="usuario_responsavel.get_full_name", read_only=True, default=""
    )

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
            "justificativa",
            "justificativa_operadora",
            "valor_recuperado",
            "glosa_liquida",
            "percentual_recuperacao",
            "data_recurso",
            "data_resposta",
            "usuario_responsavel",
            "usuario_responsavel_nome",
            "anexos",
            "anexos_arquivos",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = (
            "id",
            "anexos",
            "anexos_arquivos",
            "criado_em",
            "atualizado_em",
            "glosa_liquida",
            "percentual_recuperacao",
        )

    @extend_schema_field(serializers.ListField(child=serializers.DictField()))
    def get_anexos(self, obj: Glosa) -> list[Any]:
        arquivos = list(obj.anexos_arquivos.all())
        if arquivos:
            return list(AnexosGlosaSerializer(arquivos, many=True, context=self.context).data)
        return obj.anexos if isinstance(obj.anexos, list) else []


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
            "justificativa",
            "valor_recuperado",
            "glosa_liquida",
            "data_recurso",
            "data_resposta",
            "usuario_responsavel",
            "criado_em",
        )
        read_only_fields = ("id", "glosa_liquida", "criado_em")


class GlosaUpdateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Glosa
        fields = (
            "status",
            "justificativa",
            "valor_recuperado",
            "data_recurso",
            "data_resposta",
            "usuario_responsavel",
            "anexos",
        )

    def validate(self, data):
        novo_status = data.get("status")
        justificativa = data.get(
            "justificativa",
            self.instance.justificativa if self.instance is not None else "",
        )
        if (
            novo_status in [StatusGlosa.NAO_ACEITA, StatusGlosa.EM_RECURSO]
            and not (justificativa or "").strip()
        ):
            raise serializers.ValidationError(
                {
                    "justificativa": 'Justificativa é obrigatória para status "Não Aceita" ou "Em Recurso".'
                }
            )
        if novo_status in [StatusGlosa.ACEITA] and not (justificativa or "").strip():
            raise serializers.ValidationError(
                {"justificativa": "Justificativa é obrigatória ao aceitar a glosa."}
            )
        return data


class AcaoEmLoteSerializer(serializers.Serializer):
    ids = serializers.ListField(child=serializers.UUIDField(), min_length=1)
    status = serializers.ChoiceField(choices=StatusGlosa.choices)
    justificativa = serializers.CharField(required=False, allow_blank=True, default="")
    usuario_responsavel = serializers.IntegerField(required=False, allow_null=True)

    def validate(self, data):
        if (
            data["status"]
            in [
                StatusGlosa.NAO_ACEITA,
                StatusGlosa.EM_RECURSO,
                StatusGlosa.ACEITA,
            ]
            and not (data.get("justificativa") or "").strip()
        ):
            raise serializers.ValidationError(
                {"justificativa": "Justificativa é obrigatória para este status."}
            )
        return data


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
    justificativa = serializers.CharField(read_only=True, default="")

    @extend_schema_field(serializers.CharField())
    def get_history_user_nome(self, obj: Any) -> str:
        user = getattr(obj, "history_user", None)
        if user is None:
            return ""
        return user.get_full_name() or getattr(user, "email", "") or getattr(user, "username", "")


# ---------------------------------------------------------------------------
# Serializers de Gestão de Glosas (Feature 013)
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
