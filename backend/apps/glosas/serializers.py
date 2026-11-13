from rest_framework import serializers

from .models import AnexosGlosa, Glosa, MotivoGlosa, StatusGlosa


class MotivoGlosaSerializer(serializers.ModelSerializer):
    categoria_display = serializers.CharField(source='get_categoria_display', read_only=True)

    class Meta:
        model = MotivoGlosa
        fields = ['id', 'codigo', 'descricao', 'categoria', 'categoria_display', 'ativo', 'modelo_justificativa', 'criado_em', 'atualizado_em']
        read_only_fields = ['id', 'criado_em', 'atualizado_em']

class AnexosGlosaSerializer(serializers.ModelSerializer):
    class Meta:
        model = AnexosGlosa
        fields = ['id', 'arquivo', 'nome_original', 'tipo', 'enviado_por', 'criado_em']
        read_only_fields = ['id', 'criado_em']

class GlosaSerializer(serializers.ModelSerializer):
    item_codigo = serializers.CharField(source='item.codigo_item', read_only=True)
    item_descricao = serializers.CharField(source='item.descricao', read_only=True)
    conta_numero = serializers.CharField(source='conta.numero_conta', read_only=True)
    motivo_codigo = serializers.CharField(source='motivo.codigo', read_only=True)
    motivo_descricao = serializers.CharField(source='motivo.descricao', read_only=True)
    status_display = serializers.CharField(source='get_status_display', read_only=True)
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    percentual_recuperacao = serializers.FloatField(read_only=True)
    anexos = AnexosGlosaSerializer(many=True, read_only=True)
    usuario_responsavel_nome = serializers.CharField(source='usuario_responsavel.get_full_name', read_only=True)

    class Meta:
        model = Glosa
        fields = [
            'id', 'item', 'item_codigo', 'item_descricao', 'conta', 'conta_numero',
            'data_glosa', 'valor_glosado', 'motivo', 'motivo_codigo', 'motivo_descricao',
            'codigo_motivo', 'descricao_motivo', 'status', 'status_display',
            'justificativa', 'justificativa_operadora', 'valor_recuperado',
            'glosa_liquida', 'percentual_recuperacao',
            'data_recurso', 'data_resposta', 'usuario_responsavel', 'usuario_responsavel_nome',
            'anexos', 'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em', 'glosa_liquida', 'percentual_recuperacao']

class GlosaListSerializer(serializers.ModelSerializer):
    status_display = serializers.CharField(source='get_status_display', read_only=True)
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = Glosa
        fields = [
            'id', 'item', 'conta', 'data_glosa', 'valor_glosado',
            'codigo_motivo', 'descricao_motivo', 'status', 'status_display',
            'valor_recuperado', 'glosa_liquida',
            'data_recurso', 'data_resposta',
            'criado_em',
        ]

class GlosaUpdateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Glosa
        fields = ['status', 'justificativa', 'valor_recuperado', 'data_recurso', 'data_resposta', 'usuario_responsavel', 'anexos']

    def validate(self, data):
        status = data.get('status')
        if status in [StatusGlosa.NAO_ACEITA, StatusGlosa.EM_RECURSO] and not data.get('justificativa'):
            raise serializers.ValidationError({'justificativa': 'Justificativa é obrigatória para status "Não Aceita" ou "Em Recurso".'})
        if status in [StatusGlosa.ACEITA] and not data.get('justificativa'):
            raise serializers.ValidationError({'justificativa': 'Justificativa é obrigatória ao aceitar a glosa.'})
        return data

class AcaoEmLoteSerializer(serializers.Serializer):
    ids = serializers.ListField(child=serializers.UUIDField(), min_length=1)
    status = serializers.ChoiceField(choices=StatusGlosa.choices)
    justificativa = serializers.CharField(required=False, allow_blank=True)
    usuario_responsavel = serializers.UUIDField(required=False, allow_null=True)

    def validate(self, data):
        if data['status'] in [StatusGlosa.NAO_ACEITA, StatusGlosa.EM_RECURSO, StatusGlosa.ACEITA] and not data.get('justificativa'):
            raise serializers.ValidationError({'justificativa': 'Justificativa é obrigatória para este status.'})
        return data