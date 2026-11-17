from django.db.models import Q
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.response import Response

from .models import (
    CatalogoItem,
    CatalogoOPME,
    ClassificacaoAprendida,
    ClassificacaoRevisao,
    RegraClassificacao,
    StatusRevisao,
    TipoItem,
)
from .serializers import (
    CatalogoItemSerializer,
    CatalogoOPMESerializer,
    CatalogoOPMECreateSerializer,
    ClassificacaoAprendidaSerializer,
    ClassificacaoRevisaoSerializer,
    ClassificacaoRevisaoConfirmarSerializer,
    ClassificacaoRevisaoRejeitarSerializer,
    RegraClassificacaoSerializer,
)
from .services import classificador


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


class CatalogoOPMEViewSet(viewsets.ModelViewSet):
    """ViewSet para catálogo mestre OPME (TUSS oficial)."""
    queryset = CatalogoOPME.objects.all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['tipo', 'eh_opme', 'ativo']
    search_fields = ['codigo_tuss', 'descricao', 'descricao_normalizada']
    ordering_fields = ['codigo_tuss', 'criado_em']
    ordering = ['codigo_tuss']

    def get_serializer_class(self):
        if self.action in ['create', 'update', 'partial_update']:
            return CatalogoOPMECreateSerializer
        return CatalogoOPMESerializer

    def perform_create(self, serializer):
        item = serializer.save()
        item.descricao_normalizada = self._normalizar_descricao(item.descricao)
        item.save(update_fields=['descricao_normalizada'])

    def perform_update(self, serializer):
        item = serializer.save()
        item.descricao_normalizada = self._normalizar_descricao(item.descricao)
        item.save(update_fields=['descricao_normalizada'])

    @staticmethod
    def _normalizar_descricao(desc: str) -> str:
        import unicodedata
        import re
        if not desc:
            return ''
        desc = desc.upper()
        desc = unicodedata.normalize('NFD', desc)
        desc = ''.join(c for c in desc if unicodedata.category(c) != 'Mn')
        desc = re.sub(r'[^\w\s]', ' ', desc)
        desc = re.sub(r'\s+', ' ', desc)
        return desc.strip()

    @action(detail=False, methods=['post'])
    def importar_csv(self, request):
        """Importa catálogo OPME de CSV (código_tuss, descricao, tipo, eh_opme, vigencia_inicio)."""
        import csv
        from io import StringIO
        from datetime import date

        file = request.FILES.get('file')
        if not file:
            return Response({'error': 'Arquivo CSV obrigatório'}, status=status.HTTP_400_BAD_REQUEST)

        content = file.read().decode('utf-8')
        reader = csv.DictReader(StringIO(content))

        criados = 0
        atualizados = 0
        erros = []

        for row_num, row in enumerate(reader, start=2):
            try:
                codigo_tuss = row.get('codigo_tuss', '').strip()
                descricao = row.get('descricao', '').strip()
                tipo = row.get('tipo', '').strip()
                eh_opme = row.get('eh_opme', 'false').lower() in ('true', '1', 'sim', 'yes')
                vigencia_inicio = row.get('vigencia_inicio', '').strip()
                vigencia_fim = row.get('vigencia_fim', '').strip()

                if not codigo_tuss or not descricao or not tipo:
                    erros.append(f'Linha {row_num}: campos obrigatórios faltando')
                    continue

                if tipo not in TipoItem.values:
                    erros.append(f'Linha {row_num}: tipo inválido "{tipo}"')
                    continue

                obj, created = CatalogoOPME.objects.update_or_create(
                    codigo_tuss=codigo_tuss,
                    defaults={
                        'descricao': descricao,
                        'tipo': tipo,
                        'eh_opme': eh_opme,
                        'vigencia_inicio': vigencia_inicio or date.today(),
                        'vigencia_fim': vigencia_fim or None,
                        'ativo': True,
                    }
                )
                if created:
                    criados += 1
                else:
                    atualizados += 1
            except Exception as e:
                erros.append(f'Linha {row_num}: {str(e)}')

        return Response({
            'criados': criados,
            'atualizados': atualizados,
            'erros': erros[:50],
        })


class RegraClassificacaoViewSet(viewsets.ModelViewSet):
    queryset = RegraClassificacao.objects.all()
    serializer_class = RegraClassificacaoSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['tipo_regra', 'tipo_resultado', 'ativo']
    search_fields = ['padrao', 'descricao']
    ordering = ['-prioridade', 'tipo_regra']


class ClassificacaoRevisaoViewSet(viewsets.ModelViewSet):
    """ViewSet para fila de revisão de classificação."""
    queryset = ClassificacaoRevisao.objects.select_related(
        'item_conta', 'item_conta__conta', 'catalogo_match', 'usuario_revisor'
    ).all()
    serializer_class = ClassificacaoRevisaoSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['status', 'tipo_sugerido', 'classificacao_origem', 'usuario_revisor']
    search_fields = ['codigo_item', 'descricao', 'descricao_normalizada']
    ordering_fields = ['score_final', 'criado_em', 'revisado_em']
    ordering = ['-criado_em']

    def get_queryset(self):
        user = self.request.user
        if user.perfil == 'administrador':
            return self.queryset
        return self.queryset.filter(item_conta__conta__unidade__in=user.unidades.all())

    @action(detail=True, methods=['post'])
    def confirmar(self, request, pk=None):
        """Confirma a classificação sugerida."""
        revisao = self.get_object()
        serializer = ClassificacaoRevisaoConfirmarSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        tipo_confirmado = serializer.validated_data['tipo_confirmado']
        observacao = serializer.validated_data.get('observacao', '')

        revisao.confirmar(request.user, tipo_confirmado, observacao)

        return Response(ClassificacaoRevisaoSerializer(revisao).data)

    @action(detail=True, methods=['post'])
    def rejeitar(self, request, pk=None):
        """Rejeita a classificação - item volta para não classificado."""
        revisao = self.get_object()
        serializer = ClassificacaoRevisaoRejeitarSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        observacao = serializer.validated_data.get('observacao', '')
        revisao.rejeitar(request.user, observacao)

        return Response(ClassificacaoRevisaoSerializer(revisao).data)

    @action(detail=False, methods=['get'])
    def estatisticas(self, request):
        """Retorna estatísticas da fila de revisão."""
        from django.db.models import Count, Avg

        qs = self.get_queryset()
        stats = qs.aggregate(
            total=Count('id'),
            pendentes=Count('id', filter=Q(status=StatusRevisao.PENDENTE)),
            em_analise=Count('id', filter=Q(status=StatusRevisao.EM_ANALISE)),
            concluidas=Count('id', filter=Q(status=StatusRevisao.CONCLUIDO)),
            rejeitadas=Count('id', filter=Q(status=StatusRevisao.REJEITADO)),
            score_medio=Avg('score_final'),
        )

        por_tipo = qs.values('tipo_sugerido').annotate(
            count=Count('id')
        ).order_by('-count')

        por_origem = qs.values('classificacao_origem').annotate(
            count=Count('id')
        ).order_by('-count')

        return Response({
            'resumo': stats,
            'por_tipo_sugerido': list(por_tipo),
            'por_origem': list(por_origem),
        })


class ClassificacaoAprendidaViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = ClassificacaoAprendida.objects.all()
    serializer_class = ClassificacaoAprendidaSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['tipo_item', 'origem']
    search_fields = ['codigo_item', 'descricao_normalizada']
    ordering = ['-contador_usos', '-atualizado_em']