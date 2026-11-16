from rest_framework import serializers

from .models import FiltroSalvo, RelatorioExportacao


class RelatorioExportacaoSerializer(serializers.ModelSerializer):
    tipo_display = serializers.CharField(source='get_tipo_display', read_only=True)
    formato_display = serializers.CharField(source='get_formato_display', read_only=True)
    unidade_nome = serializers.CharField(source='unidade.nome', read_only=True)
    solicitado_por_nome = serializers.CharField(source='solicitado_por.get_full_name', read_only=True)

    class Meta:
        model = RelatorioExportacao
        fields = [  # noqa: RUF012
            'id', 'tipo', 'tipo_display', 'formato', 'formato_display',
            'filtros', 'unidade', 'unidade_nome',
            'arquivo', 'status', 'erro_mensagem', 'total_registros',
            'solicitado_por', 'solicitado_por_nome',
            'criado_em', 'concluido_em',
        ]
        read_only_fields = ['id', 'arquivo', 'status', 'erro_mensagem', 'total_registros', 'solicitado_por', 'criado_em', 'concluido_em']  # noqa: RUF012

class RelatorioExportacaoCreateSerializer(serializers.ModelSerializer):
    class Meta:
        model = RelatorioExportacao
        fields = ['tipo', 'formato', 'filtros', 'unidade']  # noqa: RUF012
        extra_kwargs = {  # noqa: RUF012
            'unidade': {'required': True},
        }

class FiltroSalvoSerializer(serializers.ModelSerializer):
    usuario_nome = serializers.CharField(source='usuario.get_full_name', read_only=True)

    class Meta:
        model = FiltroSalvo
        fields = [  # noqa: RUF012
            'id', 'nome', 'descricao', 'endpoint', 'parametros', 'usuario', 'usuario_nome', 'compartilhado', 'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'usuario', 'criado_em', 'atualizado_em']  # noqa: RUF012