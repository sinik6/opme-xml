from rest_framework import serializers

from .models import ContaMedica, ItemConta, Procedimento


class ProcedimentoSerializer(serializers.ModelSerializer):
    class Meta:
        model = Procedimento
        fields = ['id', 'codigo_tuss', 'descricao', 'data_realizacao', 'medico_ref', 'valor', 'criado_em']

class ItemContaSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source='conta.numero_conta', read_only=True)
    tipo_item_display = serializers.CharField(source='get_tipo_item_display', read_only=True)
    classificacao_origem_display = serializers.CharField(source='get_classificacao_origem_display', read_only=True)
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = ItemConta
        fields = [
            'id', 'conta', 'conta_numero', 'procedimento', 'linha_origem',
            'codigo_tabela', 'codigo_item', 'descricao', 'descricao_normalizada',
            'tipo_item', 'tipo_item_display',
            'classificacao_origem', 'classificacao_origem_display',
            'classificacao_score', 'classificacao_motivo',
            'registro_anvisa', 'lote', 'fabricante',
            'quantidade', 'valor_unitario', 'valor_total',
            'valor_liberado', 'valor_glosado', 'valor_recuperado', 'glosa_liquida',
            'data_utilizacao',
            'possivel_duplicidade', 'ordem_repeticao',
            'valor_rrg', 'valor_mantido', 'codigo_operadora',
            'motivo_glosa', 'justificativa',
            'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em', 'descricao_normalizada', 'glosa_liquida']

class ItemContaListSerializer(serializers.ModelSerializer):
    tipo_item_display = serializers.CharField(source='get_tipo_item_display', read_only=True)
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = ItemConta
        fields = [
            'id', 'conta', 'linha_origem', 'codigo_item', 'descricao',
            'tipo_item', 'tipo_item_display', 'quantidade', 'valor_total',
            'valor_liberado', 'valor_glosado', 'valor_recuperado', 'glosa_liquida',
            'data_utilizacao', 'possivel_duplicidade', 'registro_anvisa',
        ]

class ContaMedicaSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source='unidade.nome', read_only=True)
    convenio_nome = serializers.CharField(source='convenio.nome', read_only=True)
    status_display = serializers.CharField(source='get_status_conta_display', read_only=True)
    saldo = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    itens = ItemContaListSerializer(many=True, read_only=True)
    total_itens = serializers.SerializerMethodField()

    class Meta:
        model = ContaMedica
        fields = [
            'id', 'unidade', 'unidade_nome', 'convenio', 'convenio_nome',
            'arquivo_importacao', 'numero_conta', 'numero_guia', 'paciente_ref',
            'data_atendimento', 'data_internacao', 'data_alta', 'data_envio',
            'status_conta', 'status_display',
            'valor_apresentado', 'valor_glosado', 'valor_recuperado', 'valor_pago', 'saldo',
            'observacoes', 'itens', 'total_itens',
            'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em', 'saldo']

    def get_total_itens(self, obj):
        return obj.itens.count()

class ContaMedicaListSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source='unidade.nome', read_only=True)
    convenio_nome = serializers.CharField(source='convenio.nome', read_only=True)
    status_display = serializers.CharField(source='get_status_conta_display', read_only=True)
    saldo = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = ContaMedica
        fields = [
            'id', 'unidade', 'unidade_nome', 'convenio', 'convenio_nome',
            'numero_conta', 'numero_guia', 'data_atendimento',
            'status_conta', 'status_display',
            'valor_apresentado', 'valor_glosado', 'valor_recuperado', 'valor_pago', 'saldo',
            'criado_em',
        ]