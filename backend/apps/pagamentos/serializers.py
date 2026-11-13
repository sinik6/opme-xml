from rest_framework import serializers

from .models import Pagamento, PrevisaoPagamento


class PagamentoSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source='conta.numero_conta', read_only=True)
    unidade_nome = serializers.CharField(source='conta.unidade.nome', read_only=True)

    class Meta:
        model = Pagamento
        fields = [
            'id', 'conta', 'conta_numero', 'unidade_nome',
            'data_pagamento', 'valor_pago', 'referencia_lote',
            'observacao', 'usuario', 'criado_em',
        ]
        read_only_fields = ['id', 'criado_em']

class PagamentoCreateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Pagamento
        fields = ['conta', 'data_pagamento', 'valor_pago', 'referencia_lote', 'observacao']

class PrevisaoPagamentoSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source='conta.numero_conta', read_only=True)

    class Meta:
        model = PrevisaoPagamento
        fields = [
            'id', 'conta', 'conta_numero', 'data_prevista',
            'valor_previsto', 'descricao', 'realizada',
            'pagamento_realizado', 'criado_em',
        ]
        read_only_fields = ['id', 'criado_em']