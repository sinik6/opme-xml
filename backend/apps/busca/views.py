
from django.contrib.postgres.search import (
    SearchQuery,
    SearchRank,
    SearchVector,
    TrigramSimilarity,
)
from django.db.models import Q
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.response import Response

from apps.contas.models import ItemConta
from apps.contas.serializers import ItemContaListSerializer

from .models import SinonimoBusca
from .serializers import SinonimoBuscaSerializer


class BuscaViewSet(viewsets.GenericViewSet):
    permission_classes = [permissions.IsAuthenticated]
    serializer_class = ItemContaListSerializer
    
    @action(detail=False, methods=['get'])
    def itens(self, request):
        q = request.query_params.get('q', '').strip()
        if not q or len(q) < 2:
            return Response({'error': 'Query deve ter pelo menos 2 caracteres'}, status=400)
        
        tipo = request.query_params.get('tipo')
        unidade = request.query_params.get('unidade')
        convenio = request.query_params.get('convenio')
        data_inicio = request.query_params.get('data_inicio')
        data_fim = request.query_params.get('data_fim')
        status_glosa = request.query_params.get('status_glosa')
        
        qs = ItemConta.objects.select_related('conta__unidade', 'conta__convenio', 'procedimento')
        
        user = request.user
        if user.perfil != 'administrador':
            qs = qs.filter(conta__unidade__in=user.unidades.all())
        
        if tipo:
            qs = qs.filter(tipo_item=tipo)
        if unidade:
            qs = qs.filter(conta__unidade_id=unidade)
        if convenio:
            qs = qs.filter(conta__convenio_id=convenio)
        if data_inicio:
            qs = qs.filter(data_utilizacao__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_utilizacao__lte=data_fim)
        if status_glosa:
            qs = qs.filter(glosas__status=status_glosa).distinct()
        
        # Busca exata por código
        if q.isdigit() or (len(q) >= 6 and q.replace('.', '').isdigit()):
            exact = qs.filter(codigo_item__iexact=q)
            if exact.exists():
                return Response({
                    'resultados': ItemContaListSerializer(exact[:20], many=True).data,
                    'tipo_busca': 'codigo_exato',
                    'total': exact.count(),
                })
        
        # Busca por prefixo de código
        prefix = qs.filter(codigo_item__istartswith=q)
        if prefix.exists():
            return Response({
                'resultados': ItemContaListSerializer(prefix[:20], many=True).data,
                'tipo_busca': 'prefixo_codigo',
                'total': prefix.count(),
            })
        
        # Busca full-text + trigram
        q_expandido = self._expandir_sinonimos(q)
        
        vector = SearchVector('descricao_normalizada', 'codigo_item', 'registro_anvisa', 'lote', 'fabricante', config='portuguese')
        query = SearchQuery(q_expandido, config='portuguese')
        
        qs_ranked = qs.annotate(
            rank=SearchRank(vector, query),
            similarity=TrigramSimilarity('descricao_normalizada', q_expandido)
        ).filter(
            Q(rank__gte=0.1) | Q(similarity__gte=0.3)
        ).order_by('-rank', '-similarity')
        
        page = self.paginate_queryset(qs_ranked)
        if page is not None:
            serializer = ItemContaListSerializer(page, many=True)
            return self.get_paginated_response({
                'resultados': serializer.data,
                'tipo_busca': 'fulltext_trigram',
                'total': qs_ranked.count(),
            })
        
        serializer = ItemContaListSerializer(qs_ranked[:50], many=True)
        return Response({
            'resultados': serializer.data,
            'tipo_busca': 'fulltext_trigram',
            'total': qs_ranked.count(),
        })
    
    def _expandir_sinonimos(self, query: str) -> str:
        sinonimos = SinonimoBusca.objects.filter(ativo=True)
        for s in sinonimos:
            if s.termo.lower() in query.lower():
                query = query.replace(s.termo, s.expansao)
        return query


class SinonimoBuscaViewSet(viewsets.ModelViewSet):
    queryset = SinonimoBusca.objects.all()
    serializer_class = SinonimoBuscaSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['ativo']
    search_fields = ['termo', 'expansao']
    ordering = ['termo']