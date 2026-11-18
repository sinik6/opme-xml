from typing import ClassVar

from rest_framework import serializers

from .models import FiltroSalvo, RelatorioExportacao


class RelatorioExportacaoSerializer(serializers.ModelSerializer):
    tipo_display = serializers.CharField(source="get_tipo_display", read_only=True)
    formato_display = serializers.CharField(source="get_formato_display", read_only=True)
    unidade_nome = serializers.CharField(source="unidade.nome", read_only=True, default="Todas")
    solicitado_por_nome = serializers.CharField(
        source="solicitado_por.get_full_name", read_only=True, default=""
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

    class Meta:
        model = FiltroSalvo
        fields: ClassVar[list[str]] = [
            "id",
            "nome",
            "descricao",
            "endpoint",
            "parametros",
            "usuario",
            "usuario_nome",
            "compartilhado",
            "criado_em",
            "atualizado_em",
        ]
        read_only_fields: ClassVar[list[str]] = ["id", "usuario", "criado_em", "atualizado_em"]
