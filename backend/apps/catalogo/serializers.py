from rest_framework import serializers

from .models import (
    CatalogoItem,
    ClassificacaoAprendida,
    RegraClassificacao,
)


class CatalogoItemSerializer(serializers.ModelSerializer):
    tipo_item_display = serializers.CharField(source='get_tipo_item_display', read_only=True)

    class Meta:
        model = CatalogoItem
        fields = [
            'id', 'codigo', 'descricao_padrao', 'descricao_normalizada',
            'tipo_item', 'tipo_item_display', 'eh_opme',
            'registro_anvisa', 'fabricante', 'sinonimos',
            'ativo', 'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em', 'descricao_normalizada']

class RegraClassificacaoSerializer(serializers.ModelSerializer):
    tipo_regra_display = serializers.CharField(source='get_tipo_regra_display', read_only=True)
    tipo_resultado_display = serializers.CharField(source='get_tipo_resultado_display', read_only=True)

    class Meta:
        model = RegraClassificacao
        fields = [
            'id', 'tipo_regra', 'tipo_regra_display', 'padrao',
            'tipo_resultado', 'tipo_resultado_display',
            'prioridade', 'ativo', 'descricao',
            'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em']

class ClassificacaoAprendidaSerializer(serializers.ModelSerializer):
    tipo_item_display = serializers.CharField(source='get_tipo_item_display', read_only=True)

    class Meta:
        model = ClassificacaoAprendida
        fields = [
            'id', 'codigo_item', 'descricao_normalizada',
            'tipo_item', 'tipo_item_display', 'origem',
            'contador_usos', 'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em']