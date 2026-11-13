from decimal import Decimal

from django.db.models import Count, Sum
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.response import Response

from .models import Glosa, MotivoGlosa
from .serializers import (
    AcaoEmLoteSerializer,
    GlosaListSerializer,
    GlosaSerializer,
    GlosaUpdateSerializer,
    MotivoGlosaSerializer,
)


class MotivoGlosaViewSet(viewsets.ModelViewSet):
    queryset = MotivoGlosa.objects.all()
    serializer_class = MotivoGlosaSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['categoria', 'ativo']
    search_fields = ['codigo', 'descricao']
    ordering = ['codigo']


class GlosaViewSet(viewsets.ModelViewSet):
    queryset = Glosa.objects.select_related(
        'item__conta__unidade', 'item__conta__convenio', 'motivo', 'usuario_responsavel'
    ).prefetch_related('anexos_arquivos').all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['status', 'motivo', 'item__conta__unidade', 'item__conta__convenio', 'item__tipo_item']
    search_fields = ['item__codigo_item', 'item__descricao', 'codigo_motivo', 'justificativa']
    ordering_fields = ['data_glosa', 'valor_glosado', 'valor_recuperado', 'criado_em']
    ordering = ['-data_glosa', '-criado_em']

    def get_serializer_class(self):
        if self.action == 'list':
            return GlosaListSerializer
        if self.action in ['update', 'partial_update']:
            return GlosaUpdateSerializer
        return GlosaSerializer

    def get_queryset(self):
        user = self.request.user
        qs = self.queryset
        if user.perfil != 'administrador':
            qs = qs.filter(item__conta__unidade__in=user.unidades.all())
        
        data_inicio = self.request.query_params.get('data_inicio')
        data_fim = self.request.query_params.get('data_fim')
        if data_inicio:
            qs = qs.filter(data_glosa__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_glosa__lte=data_fim)
        
        valor_min = self.request.query_params.get('valor_min')
        valor_max = self.request.query_params.get('valor_max')
        if valor_min:
            qs = qs.filter(valor_glosado__gte=Decimal(valor_min))
        if valor_max:
            qs = qs.filter(valor_glosado__lte=Decimal(valor_max))
        
        return qs

    @action(detail=False, methods=['post'])
    def acao_em_lote(self, request):
        serializer = AcaoEmLoteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        
        ids = serializer.validated_data['ids']
        novo_status = serializer.validated_data['status']
        justificativa = serializer.validated_data.get('justificativa', '')
        usuario_id = serializer.validated_data.get('usuario_responsavel')
        
        glosas = self.get_queryset().filter(id__in=ids)
        count = glosas.count()
        valor_total = glosas.aggregate(s=Sum('valor_glosado'))['s'] or Decimal(0)
        
        from django.contrib.auth import get_user_model
        Usuario = get_user_model()
        usuario = None
        if usuario_id:
            try:
                usuario = Usuario.objects.get(id=usuario_id)
            except Usuario.DoesNotExist:
                pass
        
        for glosa in glosas:
            glosa.status = novo_status
            if justificativa:
                glosa.justificativa = justificativa
            if usuario:
                glosa.usuario_responsavel = usuario
            glosa.save(update_fields=['status', 'justificativa', 'usuario_responsavel', 'atualizado_em'])
        
        return Response({
            'message': f'{count} glosas atualizadas para "{novo_status}"',
            'quantidade': count,
            'valor_total': str(valor_total),
        })

    @action(detail=False, methods=['get'])
    def resumo(self, request):
        qs = self.get_queryset()
        
        por_status = qs.values('status').annotate(
            count=Count('id'),
            valor_total=Sum('valor_glosado'),
            valor_recuperado=Sum('valor_recuperado')
        )
        
        por_motivo = qs.values('motivo__codigo', 'motivo__descricao').annotate(
            count=Count('id'),
            valor_total=Sum('valor_glosado'),
            valor_recuperado=Sum('valor_recuperado')
        ).order_by('-valor_total')[:20]
        
        por_unidade = qs.values('item__conta__unidade__nome').annotate(
            count=Count('id'),
            valor_total=Sum('valor_glosado'),
            valor_recuperado=Sum('valor_recuperado')
        )
        
        return Response({
            'total_glosas': qs.count(),
            'valor_total_glosado': str(qs.aggregate(s=Sum('valor_glosado'))['s'] or Decimal(0)),
            'valor_total_recuperado': str(qs.aggregate(s=Sum('valor_recuperado'))['s'] or Decimal(0)),
            'por_status': list(por_status),
            'por_motivo': list(por_motivo),
            'por_unidade': list(por_unidade),
        })