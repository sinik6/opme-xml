from decimal import Decimal

from django.db.models import Sum
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter

from .models import Pagamento, PrevisaoPagamento
from .serializers import (
    PagamentoCreateSerializer,
    PagamentoSerializer,
    PrevisaoPagamentoSerializer,
)


class PagamentoViewSet(viewsets.ModelViewSet):
    queryset = Pagamento.objects.select_related('conta__unidade', 'conta__convenio', 'usuario').all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['conta', 'conta__unidade', 'conta__convenio']
    search_fields = ['referencia_lote', 'observacao']
    ordering_fields = ['data_pagamento', 'valor_pago']
    ordering = ['-data_pagamento']

    def get_serializer_class(self):
        if self.action == 'create':
            return PagamentoCreateSerializer
        return PagamentoSerializer

    def get_queryset(self):
        user = self.request.user
        qs = self.queryset
        if user.perfil != 'administrador':
            qs = qs.filter(conta__unidade__in=user.unidades.all())
        return qs

    def perform_create(self, serializer):
        serializer.save(usuario=self.request.user)

    @action(detail=False, methods=['get'])
    def resumo(self, request):
        qs = self.get_queryset()
        return Response({
            'total_pagamentos': qs.count(),
            'valor_total': str(qs.aggregate(s=Sum('valor_pago'))['s'] or Decimal(0)),
            'por_unidade': list(qs.values('conta__unidade__nome').annotate(
                total=Sum('valor_pago'), count=Sum('valor_pago')
            )),
        })


class PrevisaoPagamentoViewSet(viewsets.ModelViewSet):
    queryset = PrevisaoPagamento.objects.select_related('conta__unidade', 'conta__convenio', 'pagamento_realizado').all()
    serializer_class = PrevisaoPagamentoSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['conta', 'realizada']
    ordering = ['data_prevista']