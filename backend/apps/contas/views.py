from decimal import Decimal

from django.db.models import Sum
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter

from .models import ContaMedica, ItemConta, Procedimento
from .serializers import (
    ContaMedicaListSerializer,
    ContaMedicaSerializer,
    ItemContaListSerializer,
    ItemContaSerializer,
    ProcedimentoSerializer,
)


class ContaMedicaViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = ContaMedica.objects.select_related('unidade', 'convenio', 'arquivo_importacao').prefetch_related('itens', 'procedimentos')
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['unidade', 'convenio', 'status_conta', 'arquivo_importacao']
    search_fields = ['numero_conta', 'numero_guia', 'paciente_ref']
    ordering_fields = ['data_atendimento', 'valor_apresentado', 'criado_em']
    ordering = ['-data_atendimento', '-criado_em']

    def get_serializer_class(self):
        if self.action == 'list':
            return ContaMedicaListSerializer
        return ContaMedicaSerializer

    def get_queryset(self):
        user = self.request.user
        qs = self.queryset
        if user.perfil != 'administrador':
            qs = qs.filter(unidade__in=user.unidades.all())
        
        data_inicio = self.request.query_params.get('data_inicio')
        data_fim = self.request.query_params.get('data_fim')
        if data_inicio:
            qs = qs.filter(data_atendimento__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_atendimento__lte=data_fim)
        
        return qs

    @action(detail=True, methods=['get'])
    def resumo(self, request, pk=None):
        conta = self.get_object()
        itens = conta.itens.all()
        
        por_tipo = itens.values('tipo_item').annotate(
            total=Sum('valor_total'),
            glosado=Sum('valor_glosado'),
            liberado=Sum('valor_liberado'),
            recuperado=Sum('valor_recuperado'),
            count=Sum('quantidade')
        )
        
        return Response({
            'conta': ContaMedicaListSerializer(conta).data,
            'por_tipo_item': list(por_tipo),
            'total_itens': itens.count(),
        })


class ProcedimentoViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = Procedimento.objects.select_related('conta__unidade', 'conta__convenio').all()
    serializer_class = ProcedimentoSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['conta', 'conta__unidade', 'conta__convenio']
    search_fields = ['codigo_tuss', 'descricao']
    ordering = ['-data_realizacao']


class ItemContaViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = ItemConta.objects.select_related('conta__unidade', 'conta__convenio', 'procedimento').all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = [
        'conta', 'conta__unidade', 'conta__convenio', 'tipo_item',
        'classificacao_origem', 'possivel_duplicidade'
    ]
    search_fields = ['codigo_item', 'descricao', 'descricao_normalizada', 'registro_anvisa', 'lote', 'fabricante']
    ordering_fields = ['data_utilizacao', 'valor_total', 'valor_glosado', 'linha_origem']
    ordering = ['-data_utilizacao', '-valor_total']

    def get_serializer_class(self):
        if self.action == 'list':
            return ItemContaListSerializer
        return ItemContaSerializer

    def get_queryset(self):
        user = self.request.user
        qs = self.queryset
        if user.perfil != 'administrador':
            qs = qs.filter(conta__unidade__in=user.unidades.all())
        
        valor_min = self.request.query_params.get('valor_min')
        valor_max = self.request.query_params.get('valor_max')
        if valor_min:
            qs = qs.filter(valor_total__gte=Decimal(valor_min))
        if valor_max:
            qs = qs.filter(valor_total__lte=Decimal(valor_max))
        
        return qs

    @action(detail=True, methods=['patch'])
    def reclassificar(self, request, pk=None):
        item = self.get_object()
        novo_tipo = request.data.get('tipo_item')
        motivo = request.data.get('motivo', '')
        
        if novo_tipo not in dict(TipoItem.choices):
            return Response({'error': 'Tipo de item inválido'}, status=400)
        
        item.tipo_item = novo_tipo
        item.classificacao_origem = 'manual'
        item.classificacao_score = 100
        item.classificacao_motivo = f'Reclassificação manual: {motivo}'
        item.save(update_fields=['tipo_item', 'classificacao_origem', 'classificacao_score', 'classificacao_motivo', 'atualizado_em'])
        
        return Response(ItemContaSerializer(item).data)