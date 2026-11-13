from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.filters import OrderingFilter, SearchFilter

from .models import Convenio, Unidade
from .serializers import (
    ConvenioListSerializer,
    ConvenioSerializer,
    UnidadeListSerializer,
    UnidadeSerializer,
)


class UnidadeViewSet(viewsets.ModelViewSet):
    queryset = Unidade.objects.all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['ativo']
    search_fields = ['nome', 'cnpj', 'codigo_sus']
    ordering_fields = ['nome', 'criado_em']
    ordering = ['nome']

    def get_serializer_class(self):
        if self.action == 'list':
            return UnidadeListSerializer
        return UnidadeSerializer

class ConvenioViewSet(viewsets.ModelViewSet):
    queryset = Convenio.objects.all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['ativo', 'tipo']
    search_fields = ['nome', 'registro_ans', 'cnpj']
    ordering_fields = ['nome', 'criado_em']
    ordering = ['nome']

    def get_serializer_class(self):
        if self.action == 'list':
            return ConvenioListSerializer
        return ConvenioSerializer