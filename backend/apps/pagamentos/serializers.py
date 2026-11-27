from rest_framework import serializers

from .models import RecebimentoConvenio


class RecebimentoConvenioSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    conta_guia = serializers.CharField(source="conta.numero_guia", read_only=True)
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(
        source="conta.convenio.nome", read_only=True, allow_null=True, default=None
    )
    usuario_nome = serializers.CharField(source="usuario.get_full_name", read_only=True, default="")

    class Meta:
        model = RecebimentoConvenio
        fields = (
            "id",
            "conta",
            "conta_numero",
            "conta_guia",
            "unidade_nome",
            "convenio_nome",
            "data_recebimento",
            "valor_recebido",
            "referencia_lote",
            "observacao",
            "usuario",
            "usuario_nome",
            "criado_em",
        )
        read_only_fields = ("id", "usuario", "criado_em")


class RecebimentoConvenioCreateSerializer(serializers.ModelSerializer):
    """Serializer para criação (não usado - read-only, mantido para compatibilidade)."""
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    conta_guia = serializers.CharField(source="conta.numero_guia", read_only=True)
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(
        source="conta.convenio.nome", read_only=True, allow_null=True, default=None
    )
    usuario_nome = serializers.CharField(source="usuario.get_full_name", read_only=True, default="")

    class Meta:
        model = RecebimentoConvenio
        fields = (
            "id",
            "conta",
            "conta_numero",
            "conta_guia",
            "unidade_nome",
            "convenio_nome",
            "data_recebimento",
            "valor_recebido",
            "referencia_lote",
            "observacao",
            "usuario",
            "usuario_nome",
            "criado_em",
        )
        read_only_fields = ("id", "usuario", "criado_em")


class MatrizCompetenciasSerializer(serializers.Serializer):
    """Serializer de resposta da Matriz de Competências SERVIR.

    Cada linha representa uma competência (MM/AAAA) consolidada no convênio
    SERVIR de uma unidade, baseada nos dados importados.
    """

    competencia = serializers.CharField()
    contas_importadas = serializers.IntegerField()
    valor_apresentado = serializers.CharField()
    valor_recebido = serializers.CharField()
    valor_pendente = serializers.CharField()
    percentual_recebido = serializers.FloatField()
    recebimentos_count = serializers.IntegerField()