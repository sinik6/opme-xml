from typing import ClassVar

from rest_framework import serializers

from .models import FiltroSalvo, RelatorioExportacao


class RankOfensoresSerializer(serializers.Serializer):
    codigo_item = serializers.CharField()
    descricao = serializers.CharField()
    tipo_item = serializers.CharField()
    eh_opme = serializers.BooleanField()
    qtd = serializers.IntegerField()
    valor_total_glosado = serializers.DecimalField(
        max_digits=18, decimal_places=2, coerce_to_string=False
    )
    representatividade_percentual = serializers.DecimalField(
        max_digits=5, decimal_places=2, coerce_to_string=False
    )


class RankMotivosSerializer(serializers.Serializer):
    codigo_motivo = serializers.CharField()
    descricao_motivo = serializers.CharField()
    qtd_ocorrencias = serializers.IntegerField()
    valor_acumulado_glosado = serializers.DecimalField(
        max_digits=18, decimal_places=2, coerce_to_string=False
    )
    representatividade_percentual = serializers.DecimalField(
        max_digits=5, decimal_places=2, coerce_to_string=False
    )


class ContaGlosadaSerializer(serializers.Serializer):
    numero_conta = serializers.CharField()
    numero_guia = serializers.CharField()
    paciente_ref = serializers.CharField()
    competencia = serializers.CharField()
    data_atendimento = serializers.DateField()
    valor_apresentado = serializers.DecimalField(max_digits=18, decimal_places=2)
    valor_glosado = serializers.DecimalField(max_digits=18, decimal_places=2)
    valor_recuperado = serializers.DecimalField(max_digits=18, decimal_places=2)
    status_recuperacao = serializers.CharField()


class MetricasSerializer(serializers.Serializer):
    ticket_medio_glosa_conta = serializers.DecimalField(max_digits=18, decimal_places=2)
    ticket_medio_glosa_item = serializers.DecimalField(max_digits=18, decimal_places=2)
    percentual_glosa_faturamento = serializers.DecimalField(max_digits=5, decimal_places=2)
    taxa_recuperacao_financeira = serializers.DecimalField(max_digits=5, decimal_places=2)


class RelatorioMestreExportarSerializer(serializers.Serializer):
    formato = serializers.ChoiceField(choices=["xlsx", "csv"])
    filtros = serializers.DictField(required=False, default=dict)



class RelatorioExportacaoSerializer(serializers.ModelSerializer):
    tipo_display = serializers.CharField(source="get_tipo_display", read_only=True)
    formato_display = serializers.CharField(source="get_formato_display", read_only=True)
    unidade_nome = serializers.CharField(source="unidade.nome", read_only=True, default="Todas")
    solicitado_por_nome = serializers.CharField(
        source="solicitado_por.get_full_name", read_only=True, default=""
    )
    owner_nome = serializers.CharField(
        source="owner.get_full_name", read_only=True, default=""
    )

    class Meta:
        model = RelatorioExportacao
        fields: ClassVar[list[str]] = [
            "id",
            "tipo",
            "tipo_display",
            "formato",
            "formato_display",
            "filtros",
            "unidade",
            "unidade_nome",
            "arquivo",
            "status",
            "erro_mensagem",
            "total_registros",
            "solicitado_por",
            "solicitado_por_nome",
            "owner",
            "owner_nome",
            "criado_em",
            "concluido_em",
        ]
        read_only_fields: ClassVar[list[str]] = [
            "id",
            "arquivo",
            "status",
            "erro_mensagem",
            "total_registros",
            "solicitado_por",
            "owner",
            "criado_em",
            "concluido_em",
        ]


class RelatorioExportacaoCreateSerializer(serializers.ModelSerializer):
    class Meta:
        model = RelatorioExportacao
        fields: ClassVar[list[str]] = ["id", "tipo", "formato", "filtros", "unidade"]
        read_only_fields: ClassVar[list[str]] = ["id"]
        extra_kwargs: ClassVar[dict] = {
            "unidade": {"required": False, "allow_null": True},
            "filtros": {"required": False},
        }


class FiltroSalvoSerializer(serializers.ModelSerializer):
    usuario_nome = serializers.CharField(
        source="usuario.get_full_name", read_only=True, default=""
    )
    owner_nome = serializers.CharField(
        source="owner.get_full_name", read_only=True, default=""
    )

    class Meta:
        model = FiltroSalvo
        fields: ClassVar[list[str]] = [
            "id",
            "nome",
            "descricao",
            "endpoint",
            "parametros",
            "usuario",
            "owner",
            "usuario_nome",
            "owner_nome",
            "compartilhado",
            "criado_em",
            "atualizado_em",
        ]
        read_only_fields: ClassVar[list[str]] = ["id", "usuario", "owner", "criado_em", "atualizado_em"]
