from django.db.models import Count, Q, Sum
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.response import Response

from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa
from apps.importacao.models import LinhaImportacaoErro
from apps.pagamentos.models import Pagamento

from .models import FiltroSalvo, RelatorioExportacao, TipoRelatorio
from .serializers import (
    FiltroSalvoSerializer,
    RelatorioExportacaoCreateSerializer,
    RelatorioExportacaoSerializer,
)


class RelatorioExportacaoViewSet(viewsets.ModelViewSet):
    queryset = RelatorioExportacao.objects.select_related('unidade', 'solicitado_por').all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['tipo', 'formato', 'status', 'unidade']
    search_fields = ['filtros']
    ordering = ['-criado_em']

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
        # Em produção, dispararia task Celery para gerar
        # self.gerar_relatorio.delay(str(relatorio.id))
        # Por enquanto, marca como processando
        relatorio.status = 'processando'
        relatorio.save(update_fields=['status'])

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
    queryset = FiltroSalvo.objects.select_related('usuario').all()
    serializer_class = FiltroSalvoSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['endpoint', 'compartilhado']
    search_fields = ['nome', 'descricao']
    ordering = ['-criado_em']

    def get_queryset(self):
        user = self.request.user
        if user.perfil == 'administrador':
            return self.queryset
        return self.queryset.filter(Q(usuario=user) | Q(compartilhado=True))

    def perform_create(self, serializer):
        serializer.save(usuario=self.request.user)