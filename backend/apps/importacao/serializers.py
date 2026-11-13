from rest_framework import serializers

from .models import (
    ArquivoImportacao,
    LinhaImportacaoErro,
    MapeamentoColuna,
)


class ArquivoImportacaoSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source='unidade.nome', read_only=True)
    convenio_nome = serializers.CharField(source='convenio.nome', read_only=True)
    status_display = serializers.CharField(source='get_status_display', read_only=True)
    tipo_arquivo_display = serializers.CharField(source='get_tipo_arquivo_display', read_only=True)
    usuario_nome = serializers.CharField(source='usuario.get_full_name', read_only=True)
    progresso_percentual = serializers.SerializerMethodField()
    conferencia = serializers.SerializerMethodField()

    class Meta:
        model = ArquivoImportacao
        fields = [
            'id', 'unidade', 'unidade_nome', 'convenio', 'convenio_nome',
            'tipo_arquivo', 'tipo_arquivo_display', 'nome_original',
            'hash_sha256', 'tamanho_bytes', 'status', 'status_display',
            'total_linhas', 'linhas_ok', 'linhas_erro',
            'soma_valor_processado', 'soma_valor_liberado', 'soma_valor_glosa',
            'linhas_possivel_duplicidade', 'linhas_agregado_opme', 'valor_agregado_opme_glosa',
            'divergencias_codigo_operadora', 'divergencias_rrg_soma',
            'linhas_sem_rrg', 'linhas_sem_justificativa',
            'usuario', 'usuario_nome', 'criado_em', 'iniciado_em', 'concluido_em',
            'progresso_percentual', 'conferencia',
        ]
        read_only_fields = [
            'id', 'hash_sha256', 'tamanho_bytes', 'status',
            'total_linhas', 'linhas_ok', 'linhas_erro',
            'soma_valor_processado', 'soma_valor_liberado', 'soma_valor_glosa',
            'linhas_possivel_duplicidade', 'linhas_agregado_opme', 'valor_agregado_opme_glosa',
            'divergencias_codigo_operadora', 'divergencias_rrg_soma',
            'linhas_sem_rrg', 'linhas_sem_justificativa',
            'usuario', 'criado_em', 'iniciado_em', 'concluido_em',
        ]

    def get_progresso_percentual(self, obj):
        return obj.progresso_percentual

    def get_conferencia(self, obj):
        return {
            'arquivo': {
                'valor_processado': str(obj.soma_valor_processado),
                'valor_liberado': str(obj.soma_valor_liberado),
                'valor_glosa': str(obj.soma_valor_glosa),
            },
            'banco': self._calcular_totais_banco(obj),
            'divergencias': self._calcular_divergencias(obj),
            'bate': obj.bate_conferencia,
        }

    def _calcular_totais_banco(self, obj):
        from django.db.models import Sum

        from apps.contas.models import ItemConta
        itens = ItemConta.objects.filter(conta__arquivo_importacao=obj)
        return {
            'valor_processado': str(itens.aggregate(s=Sum('valor_total'))['s'] or 0),
            'valor_liberado': str(itens.aggregate(s=Sum('valor_liberado'))['s'] or 0),
            'valor_glosa': str(itens.aggregate(s=Sum('valor_glosado'))['s'] or 0),
        }

    def _calcular_divergencias(self, obj):
        from decimal import Decimal

        from apps.contas.models import ItemConta
        
        itens = ItemConta.objects.filter(conta__arquivo_importacao=obj)
        
        # Regra: processado - liberado = glosa
        divergencias_regra = 0
        for item in itens:
            if item.valor_total is not None and item.valor_liberado is not None and item.valor_glosado is not None:
                if abs((item.valor_total - item.valor_liberado) - item.valor_glosado) > Decimal('0.01'):
                    divergencias_regra += 1
        
        return {
            'regra_processado_menos_liberado_igual_glosa': divergencias_regra,
            'codigo_operadora': obj.divergencias_codigo_operadora,
            'rrg_soma': obj.divergencias_rrg_soma,
        }

class ArquivoImportacaoListSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source='unidade.nome', read_only=True)
    convenio_nome = serializers.CharField(source='convenio.nome', read_only=True)
    status_display = serializers.CharField(source='get_status_display', read_only=True)
    progresso_percentual = serializers.SerializerMethodField()

    class Meta:
        model = ArquivoImportacao
        fields = [
            'id', 'unidade', 'unidade_nome', 'convenio', 'convenio_nome',
            'tipo_arquivo', 'nome_original', 'status', 'status_display',
            'total_linhas', 'linhas_ok', 'linhas_erro',
            'soma_valor_processado', 'soma_valor_glosa',
            'progresso_percentual', 'criado_em',
        ]

    def get_progresso_percentual(self, obj):
        return obj.progresso_percentual

class ImportacaoUploadSerializer(serializers.Serializer):
    file = serializers.FileField()
    unidade_id = serializers.IntegerField()
    convenio_id = serializers.IntegerField(required=False, allow_null=True)
    force = serializers.BooleanField(default=False, write_only=True)

    def validate_file(self, value):
        if not value.name.endswith(('.xlsx', '.xml')):
            raise serializers.ValidationError("Apenas arquivos .xlsx ou .xml são permitidos.")
        if value.size > 100 * 1024 * 1024:  # 100MB
            raise serializers.ValidationError("Arquivo muito grande (máx. 100MB).")
        return value

class LinhaImportacaoErroSerializer(serializers.ModelSerializer):
    class Meta:
        model = LinhaImportacaoErro
        fields = ['id', 'linha_numero', 'coluna', 'campo_sistema', 'motivo', 'valor_encontrado', 'criado_em']

class MapeamentoColunaSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source='unidade.nome', read_only=True)
    convenio_nome = serializers.CharField(source='convenio.nome', read_only=True)
    tipo_arquivo_display = serializers.CharField(source='get_tipo_arquivo_display', read_only=True)

    class Meta:
        model = MapeamentoColuna
        fields = [
            'id', 'unidade', 'unidade_nome', 'convenio', 'convenio_nome',
            'tipo_arquivo', 'tipo_arquivo_display', 'nome', 'ativo',
            'mapeamento', 'criado_em', 'atualizado_em',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em']

    def validate_mapeamento(self, value):
        """Garante que campos obrigatórios estão mapeados."""
        campos_obrigatorios = ['conta', 'senha', 'codigo_item', 'descricao', 'valor_total']
        mapeados = set(value.values())
        faltando = [c for c in campos_obrigatorios if c not in mapeados]
        if faltando:
            raise serializers.ValidationError(
                f"Mapeamento deve incluir campos obrigatórios: {', '.join(faltando)}"
            )
        return value