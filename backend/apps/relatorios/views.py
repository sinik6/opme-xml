from typing import ClassVar

from django.db.models import Count, Q, Sum
from django.http import FileResponse
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.response import Response

from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa
from apps.importacao.models import LinhaImportacaoErro
from apps.pagamentos.models import Pagamento

from .filters import FILTER_SCHEMAS, FilterEngine
from .models import FiltroSalvo, RelatorioExportacao, TipoRelatorio
from .serializers import (
    FiltroSalvoSerializer,
    RelatorioExportacaoCreateSerializer,
    RelatorioExportacaoSerializer,
)
from .tasks import gerar_pdf_relatorio


class RelatorioExportacaoViewSet(viewsets.ModelViewSet):
    queryset: ClassVar = RelatorioExportacao.objects.select_related('unidade', 'solicitado_por').all()
    permission_classes: ClassVar = [permissions.IsAuthenticated]
    filter_backends: ClassVar = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields: ClassVar = ['tipo', 'formato', 'status', 'unidade']
    search_fields: ClassVar = ['filtros']
    ordering: ClassVar = ['-criado_em']

    def get_serializer_class(self):
        if self.action == 'create':
            return RelatorioExportacaoCreateSerializer
        return RelatorioExportacaoSerializer

    def get_queryset(self):
        user = self.request.user
        qs = self.queryset
        if user.perfil != 'administrador':
            qs = qs.filter(unidade__in=user.unidades.all())
        return qs

    def perform_create(self, serializer):
        relatorio = serializer.save(solicitado_por=self.request.user)
        relatorio.status = 'processando'
        relatorio.save(update_fields=['status'])
        gerar_pdf_relatorio.delay(str(relatorio.id))

    @action(detail=True, methods=['post'])
    def exportar(self, request, pk=None):
        relatorio = self.get_object()
        # Aqui geraria o relatório de fato
        # Por enquanto, retorna os dados JSON
        dados = self._gerar_dados_relatorio(relatorio)
        return Response({
            'relatorio_id': str(relatorio.id),
            'dados': dados[:100],  # Preview
            'total': len(dados),
        })

    @action(detail=True, methods=['get'])
    def download(self, request, pk=None):
        relatorio = self.get_object()
        
        if relatorio.status != 'concluido' or not relatorio.arquivo:
            return Response({
                'error': {'code': 404, 'message': 'Relatório não disponível para download'}
            }, status=404)
        
        # Streaming response para arquivos grandes
        response = FileResponse(
            relatorio.arquivo.open('rb'),
            content_type='application/pdf',
            as_attachment=True,
            filename=f'relatorio_{relatorio.tipo}_{relatorio.id}.pdf'
        )
        response['Content-Length'] = relatorio.arquivo.size
        response['X-Content-Type-Options'] = 'nosniff'
        return response
    
    @action(detail=True, methods=['get'])
    def preview(self, request, pk=None):
        relatorio = self.get_object()
        
        # Usa FilterEngine para buscar preview (primeiros 100)
        schema = FILTER_SCHEMAS.get(relatorio.tipo)
        if not schema:
            return Response({'error': 'Tipo não suportado'}, status=400)
        
        engine = FilterEngine(schema)
        qs = self._get_base_queryset(relatorio.tipo)
        
        if relatorio.unidade_id:
            if relatorio.tipo in ['glosa_motivo', 'glosa_convenio_unidade', 'recuperacao_glosa']:
                qs = qs.filter(item__conta__unidade_id=relatorio.unidade_id)
            elif relatorio.tipo == 'erros_importacao':
                qs = qs.filter(arquivo__unidade_id=relatorio.unidade_id)
            else:
                qs = qs.filter(conta__unidade_id=relatorio.unidade_id)
        
        engine = FilterEngine(schema)
        qs = engine.build_queryset(qs, relatorio.filtros)
        
        order_by = relatorio.filtros.get('order_by', '-valor_glosado')
        allowed_order_fields = {
            'itens_glosados': ['valor_total', 'valor_glosado', 'valor_liberado', 'codigo_item', 'conta__numero_conta'],
            'opme_procedimento': ['valor_total', 'valor_glosado', 'procedimento__codigo_tuss'],
            'glosa_motivo': ['valor_glosado', 'motivo__codigo'],
            'contas_medicas': ['valor_apresentado', 'valor_glosado', 'data_atendimento'],
            'pagamentos': ['valor_pago', 'data_pagamento'],
            'itens_classificar': ['classificacao_score', 'conta__numero_conta'],
            'erros_importacao': ['linha_numero', 'arquivo__nome_original'],
            'glosa_convenio_unidade': ['valor_glosado'],
            'recuperacao_glosa': ['valor_glosado', 'status'],
        }
        
        allowed = allowed_order_fields.get(relatorio.tipo, [])
        order_field = order_by.lstrip('-')
        if order_field in allowed:
            qs = qs.order_by(order_by)
        else:
            qs = qs.order_by('-valor_glosado')
        
        qs = qs[:100]
        
        data = list(qs.values(*self._get_preview_fields(relatorio.tipo)))
        
        return Response({
            'preview': data,
            'total_estimado': relatorio.total_registros,
        })
    
    def _get_base_queryset(self, tipo_relatorio: str):
        if tipo_relatorio == 'itens_glosados':
            from apps.contas.models import ItemConta
            return ItemConta.objects.filter(valor_glosado__gt=0).select_related(
                'conta__unidade', 'conta__convenio', 'procedimento'
            )
        elif tipo_relatorio == 'opme_procedimento':
            from apps.contas.models import ItemConta
            return ItemConta.objects.filter(tipo_item__in=['opme', 'agregado_mat_med_opme']).select_related(
                'procedimento', 'conta__unidade', 'conta__convenio'
            )
        elif tipo_relatorio == 'glosa_motivo':
            from apps.glosas.models import Glosa
            return Glosa.objects.select_related(
                'motivo', 'item__conta__unidade', 'item__conta__convenio'
            )
        elif tipo_relatorio == 'contas_medicas':
            from apps.contas.models import ContaMedica
            return ContaMedica.objects.select_related('unidade', 'convenio')
        elif tipo_relatorio == 'pagamentos':
            from apps.pagamentos.models import Pagamento
            return Pagamento.objects.select_related('conta__unidade', 'conta__convenio')
        elif tipo_relatorio == 'itens_classificar':
            from apps.contas.models import ItemConta
            return ItemConta.objects.filter(tipo_item='outro').select_related('conta__unidade', 'conta__convenio')
        elif tipo_relatorio == 'erros_importacao':
            from apps.importacao.models import LinhaImportacaoErro
            return LinhaImportacaoErro.objects.select_related('arquivo__unidade', 'arquivo__convenio')
        elif tipo_relatorio == 'glosa_convenio_unidade':
            from apps.glosas.models import Glosa
            return Glosa.objects.select_related('item__conta__unidade', 'item__conta__convenio')
        elif tipo_relatorio == 'recuperacao_glosa':
            from apps.glosas.models import Glosa
            return Glosa.objects.select_related('item__conta__unidade')
        raise ValueError(f'Tipo de relatório não suportado: {tipo_relatorio}')
    
    def _get_preview_fields(self, tipo_relatorio: str):
        fields_map = {
            'itens_glosados': [
                'id', 'conta__numero_conta', 'codigo_item', 'descricao', 'tipo_item',
                'valor_total', 'valor_glosado', 'valor_liberado', 'valor_recuperado',
                'motivo_glosa', 'justificativa'
            ],
            'opme_procedimento': [
                'procedimento__codigo_tuss', 'procedimento__descricao',
                'codigo_item', 'descricao', 'valor_total', 'valor_glosado'
            ],
            'glosa_motivo': [
                'motivo__codigo', 'motivo__descricao', 'status',
                'valor_glosado', 'valor_recuperado'
            ],
            'contas_medicas': [
                'id', 'numero_conta', 'numero_guia', 'paciente_ref',
                'data_atendimento', 'status_conta',
                'valor_apresentado', 'valor_glosado', 'valor_recuperado', 'valor_pago'
            ],
            'pagamentos': [
                'conta__numero_conta', 'conta__unidade__nome', 'conta__convenio__nome',
                'data_pagamento', 'valor_pago', 'referencia_lote'
            ],
            'itens_classificar': [
                'id', 'conta__numero_conta', 'codigo_item', 'descricao',
                'classificacao_origem', 'classificacao_score', 'classificacao_motivo'
            ],
            'erros_importacao': [
                'arquivo__nome_original', 'linha_numero', 'coluna', 'campo_sistema',
                'motivo', 'valor_encontrado'
            ],
            'glosa_convenio_unidade': [
                'item__conta__unidade__nome', 'item__conta__convenio__nome',
                'valor_glosado', 'valor_recuperado'
            ],
            'recuperacao_glosa': [
                'status', 'valor_glosado', 'valor_recuperado'
            ],
        }
        return fields_map.get(tipo_relatorio, [])

    def _gerar_dados_relatorio(self, relatorio):
        tipo = relatorio.tipo
        filtros = relatorio.filtros
        unidade_id = relatorio.unidade_id
        
        if tipo == TipoRelatorio.CONTAS_MEDICAS:
            return self._relatorio_contas_medicas(filtros, unidade_id)
        elif tipo == TipoRelatorio.ITENS_GLOSADOS:
            return self._relatorio_itens_glosados(filtros, unidade_id)
        elif tipo == TipoRelatorio.OPME_PROCEDIMENTO:
            return self._relatorio_opme_procedimento(filtros, unidade_id)
        elif tipo == TipoRelatorio.GLOSA_MOTIVO:
            return self._relatorio_glosa_motivo(filtros, unidade_id)
        elif tipo == TipoRelatorio.GLOSA_CONVENIO_UNIDADE:
            return self._relatorio_glosa_convenio_unidade(filtros, unidade_id)
        elif tipo == TipoRelatorio.RECUPERACAO_GLOSA:
            return self._relatorio_recuperacao_glosa(filtros, unidade_id)
        elif tipo == TipoRelatorio.PAGAMENTOS:
            return self._relatorio_pagamentos(filtros, unidade_id)
        elif tipo == TipoRelatorio.ITENS_CLASSIFICAR:
            return self._relatorio_itens_classificar(filtros, unidade_id)
        elif tipo == TipoRelatorio.ERROS_IMPORTACAO:
            return self._relatorio_erros_importacao(filtros, unidade_id)
        return []

    def _relatorio_contas_medicas(self, filtros, unidade_id):
        qs = ContaMedica.objects.select_related('unidade', 'convenio').all()
        if unidade_id:
            qs = qs.filter(unidade_id=unidade_id)
        # Aplicar filtros...
        return list(qs.values(
            'id', 'unidade__nome', 'convenio__nome', 'numero_conta', 'numero_guia',
            'data_atendimento', 'status_conta',
            'valor_apresentado', 'valor_glosado', 'valor_recuperado', 'valor_pago'
        )[:5000])

    def _relatorio_itens_glosados(self, filtros, unidade_id):
        qs = ItemConta.objects.filter(valor_glosado__gt=0).select_related('conta__unidade', 'conta__convenio')
        if unidade_id:
            qs = qs.filter(conta__unidade_id=unidade_id)
        return list(qs.values(
            'id', 'conta__numero_conta', 'codigo_item', 'descricao', 'tipo_item',
            'valor_total', 'valor_glosado', 'valor_liberado', 'valor_recuperado',
            'motivo_glosa', 'justificativa'
        )[:5000])

    def _relatorio_opme_procedimento(self, filtros, unidade_id):
        qs = ItemConta.objects.filter(tipo_item='opme').select_related('conta__unidade', 'conta__convenio', 'procedimento')
        if unidade_id:
            qs = qs.filter(conta__unidade_id=unidade_id)
        return list(qs.values(
            'procedimento__codigo_tuss', 'procedimento__descricao',
            'codigo_item', 'descricao', 'valor_total', 'valor_glosado'
        )[:5000])

    def _relatorio_glosa_motivo(self, filtros, unidade_id):
        qs = Glosa.objects.select_related('motivo', 'item__conta__unidade')
        if unidade_id:
            qs = qs.filter(item__conta__unidade_id=unidade_id)
        return list(qs.values(
            'motivo__codigo', 'motivo__descricao', 'status'
        ).annotate(
            total=Sum('valor_glosado'),
            recuperado=Sum('valor_recuperado'),
            count=Count('id')
        ).order_by('-total')[:500])

    def _relatorio_glosa_convenio_unidade(self, filtros, unidade_id):
        qs = Glosa.objects.select_related('item__conta__unidade', 'item__conta__convenio')
        return list(qs.values(
            'item__conta__unidade__nome', 'item__conta__convenio__nome'
        ).annotate(
            total=Sum('valor_glosado'),
            recuperado=Sum('valor_recuperado'),
            count=Count('id')
        ).order_by('-total')[:500])

    def _relatorio_recuperacao_glosa(self, filtros, unidade_id):
        qs = Glosa.objects.select_related('item__conta__unidade')
        if unidade_id:
            qs = qs.filter(item__conta__unidade_id=unidade_id)
        return list(qs.values('status').annotate(
            total=Sum('valor_glosado'),
            recuperado=Sum('valor_recuperado'),
            count=Count('id')
        ).order_by('-total'))

    def _relatorio_pagamentos(self, filtros, unidade_id):
        qs = Pagamento.objects.select_related('conta__unidade', 'conta__convenio')
        if unidade_id:
            qs = qs.filter(conta__unidade_id=unidade_id)
        return list(qs.values(
            'conta__numero_conta', 'conta__unidade__nome', 'conta__convenio__nome',
            'data_pagamento', 'valor_pago', 'referencia_lote'
        )[:5000])

    def _relatorio_itens_classificar(self, filtros, unidade_id):
        qs = ItemConta.objects.filter(tipo_item='outro').select_related('conta__unidade')
        if unidade_id:
            qs = qs.filter(conta__unidade_id=unidade_id)
        return list(qs.values(
            'id', 'conta__numero_conta', 'codigo_item', 'descricao',
            'classificacao_origem', 'classificacao_score', 'classificacao_motivo'
        )[:5000])

    def _relatorio_erros_importacao(self, filtros, unidade_id):
        qs = LinhaImportacaoErro.objects.select_related('arquivo__unidade')
        if unidade_id:
            qs = qs.filter(arquivo__unidade_id=unidade_id)
        return list(qs.values(
            'arquivo__nome_original', 'linha_numero', 'coluna', 'campo_sistema',
            'motivo', 'valor_encontrado'
        )[:5000])


class FiltroSalvoViewSet(viewsets.ModelViewSet):
    queryset: ClassVar = FiltroSalvo.objects.select_related('usuario').all()
    serializer_class: ClassVar = FiltroSalvoSerializer
    permission_classes: ClassVar = [permissions.IsAuthenticated]
    filter_backends: ClassVar = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields: ClassVar = ['endpoint', 'compartilhado']
    search_fields: ClassVar = ['nome', 'descricao']
    ordering: ClassVar = ['-criado_em']

    def get_queryset(self):
        user = self.request.user
        if user.perfil == 'administrador':
            return self.queryset
        return self.queryset.filter(Q(usuario=user) | Q(compartilhado=True))

    def perform_create(self, serializer):
        serializer.save(usuario=self.request.user)