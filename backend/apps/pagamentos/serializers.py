from rest_framework import serializers

from .models import Pagamento, PrevisaoPagamento


class PagamentoSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    conta_guia = serializers.CharField(source="conta.numero_guia", read_only=True)
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(
        source="conta.convenio.nome", read_only=True, allow_null=True, default=None
    )
    usuario_nome = serializers.CharField(source="usuario.get_full_name", read_only=True, default="")

    class Meta:
        model = Pagamento
        fields = (
            "id",
            "conta",
            "conta_numero",
            "conta_guia",
            "unidade_nome",
            "convenio_nome",
            "data_pagamento",
            "valor_pago",
            "referencia_lote",
            "observacao",
            "usuario",
            "usuario_nome",
            "criado_em",
        )
        read_only_fields = ("id", "usuario", "criado_em")


class PagamentoCreateSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    conta_guia = serializers.CharField(source="conta.numero_guia", read_only=True)
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(
        source="conta.convenio.nome", read_only=True, allow_null=True, default=None
    )
    usuario_nome = serializers.CharField(source="usuario.get_full_name", read_only=True, default="")

    class Meta:
        model = Pagamento
        fields = (
            "id",
            "conta",
            "conta_numero",
            "conta_guia",
            "unidade_nome",
            "convenio_nome",
            "data_pagamento",
            "valor_pago",
            "referencia_lote",
            "observacao",
            "usuario",
            "usuario_nome",
            "criado_em",
        )
        read_only_fields = ("id", "usuario", "criado_em")


class MatrizCompetenciasSerializer(serializers.Serializer):
    """Serializer de resposta da Matriz de Competências Serpram (Feature 017).

    Cada linha representa uma competência (MM/AAAA) consolidada no convênio
    Serpram de uma unidade.
    """

    competencia = serializers.CharField()
    volume_faturado = serializers.DecimalField(max_digits=18, decimal_places=2)
    volume_pago = serializers.DecimalField(max_digits=18, decimal_places=2)
    qtd_glosas = serializers.IntegerField()
    valor_glosas = serializers.DecimalField(max_digits=18, decimal_places=2)


class PrevisaoPagamentoSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    conta_guia = serializers.CharField(source="conta.numero_guia", read_only=True)
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(
        source="conta.convenio.nome", read_only=True, allow_null=True, default=None
    )

    class Meta:
        model = PrevisaoPagamento
        fields = (
            "id",
            "conta",
            "conta_numero",
            "conta_guia",
            "unidade_nome",
            "convenio_nome",
            "data_prevista",
            "valor_previsto",
            "descricao",
            "realizada",
            "pagamento_realizado",
            "criado_em",
        )
        read_only_fields = ("id", "criado_em")
