from rest_framework import serializers

from .models import (
    CatalogoItem,
    CatalogoOPME,
    ClassificacaoAprendida,
    ClassificacaoRevisao,
    RegraClassificacao,
    TipoItem,
    StatusRevisao,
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


class CatalogoOPMESerializer(serializers.ModelSerializer):
    tipo_display = serializers.CharField(source='get_tipo_display', read_only=True)
    esta_vigente = serializers.SerializerMethodField()

    class Meta:
        model = CatalogoOPME
        fields = [
            'id', 'codigo_tuss', 'descricao', 'descricao_normalizada',
            'tipo', 'tipo_display', 'eh_opme', 'palavras_chave',
            'embedding', 'vigencia_inicio', 'vigencia_fim',
            'ativo', 'esta_vigente', 'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em', 'descricao_normalizada']

    def get_esta_vigente(self, obj):
        return obj.esta_vigente()


class CatalogoOPMECreateSerializer(serializers.ModelSerializer):
    """Serializer para criação/atualização de itens do catálogo OPME."""

    class Meta:
        model = CatalogoOPME
        fields = [
            'codigo_tuss', 'descricao', 'tipo', 'eh_opme',
            'palavras_chave', 'vigencia_inicio', 'vigencia_fim', 'ativo',
        ]

    def validate_codigo_tuss(self, value):
        """Valida código TUSS único."""
        qs = CatalogoOPME.objects.filter(codigo_tuss=value)
        if self.instance:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise serializers.ValidationError("Código TUSS já cadastrado.")
        return value


class ClassificacaoRevisaoSerializer(serializers.ModelSerializer):
    tipo_sugerido_display = serializers.CharField(source='get_tipo_sugerido_display', read_only=True)
    tipo_confirmado_display = serializers.CharField(source='get_tipo_confirmado_display', read_only=True)
    status_display = serializers.CharField(source='get_status_display', read_only=True)
    classificacao_origem_display = serializers.CharField(source='get_classificacao_origem_display', read_only=True)
    catalogo_match_codigo = serializers.CharField(source='catalogo_match.codigo_tuss', read_only=True)
    catalogo_match_descricao = serializers.CharField(source='catalogo_match.descricao', read_only=True)
    usuario_revisor_nome = serializers.CharField(source='usuario_revisor.get_full_name', read_only=True)
    item_conta_id = serializers.UUIDField(source='item_conta.id', read_only=True)
    conta_numero = serializers.CharField(source='item_conta.conta.numero_conta', read_only=True)
    valor = serializers.DecimalField(source='item_conta.valor_total', max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = ClassificacaoRevisao
        fields = [
            'id', 'item_conta_id', 'conta_numero',
            'codigo_item', 'descricao', 'descricao_normalizada', 'codigo_tabela',
            'catalogo_match', 'catalogo_match_codigo', 'catalogo_match_descricao',
            'regex_matches', 'similaridade_score', 'similaridade_top3',
            'score_final', 'tipo_sugerido', 'tipo_sugerido_display',
            'tipo_confirmado', 'tipo_confirmado_display',
            'status', 'status_display',
            'classificacao_origem', 'classificacao_origem_display',
            'score_breakdown', 'observacao_revisor',
            'usuario_revisor', 'usuario_revisor_nome',
            'criado_em', 'revisado_em',
            'valor',
        ]
        read_only_fields = [
            'id', 'item_conta', 'codigo_item', 'descricao', 'descricao_normalizada',
            'codigo_tabela', 'catalogo_match', 'regex_matches', 'similaridade_score',
            'similaridade_top3', 'score_final', 'tipo_sugerido',
            'classificacao_origem', 'score_breakdown', 'criado_em',
        ]


class ClassificacaoRevisaoConfirmarSerializer(serializers.Serializer):
    """Serializer para confirmar classificação na revisão."""
    tipo_confirmado = serializers.ChoiceField(choices=TipoItem.choices)
    observacao = serializers.CharField(required=False, allow_blank=True)


class ClassificacaoRevisaoRejeitarSerializer(serializers.Serializer):
    """Serializer para rejeitar classificação na revisão."""
    observacao = serializers.CharField(required=False, allow_blank=True)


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