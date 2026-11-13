from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.filters import OrderingFilter, SearchFilter

from .models import CatalogoItem, ClassificacaoAprendida, RegraClassificacao
from .serializers import (
    CatalogoItemSerializer,
    ClassificacaoAprendidaSerializer,
    RegraClassificacaoSerializer,
)


class CatalogoItemViewSet(viewsets.ModelViewSet):
    queryset = CatalogoItem.objects.all()
    serializer_class = CatalogoItemSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['tipo_item', 'eh_opme', 'ativo', 'fabricante']
    search_fields = ['codigo', 'descricao_padrao', 'descricao_normalizada', 'registro_anvisa', 'fabricante']
    ordering_fields = ['codigo', 'criado_em']
    ordering = ['codigo']

    def perform_create(self, serializer):
        from apps.contas.models import ItemConta
        item = serializer.save()
        item.descricao_normalizada = ItemConta._normalizar_descricao(item.descricao_padrao)
        item.save(update_fields=['descricao_normalizada'])


class RegraClassificacaoViewSet(viewsets.ModelViewSet):
    queryset = RegraClassificacao.objects.all()
    serializer_class = RegraClassificacaoSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['tipo_regra', 'tipo_resultado', 'ativo']
    search_fields = ['padrao', 'descricao']
    ordering = ['-prioridade', 'tipo_regra']


class ClassificacaoAprendidaViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = ClassificacaoAprendida.objects.all()
    serializer_class = ClassificacaoAprendidaSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['tipo_item', 'origem']
    search_fields = ['codigo_item', 'descricao_normalizada']
    ordering = ['-contador_usos', '-atualizado_em']