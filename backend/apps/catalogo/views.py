from django.db.models import Count
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.permissions import SAFE_METHODS, BasePermission, IsAuthenticated
from rest_framework.response import Response

try:
    from config.permissions import (
        IsFaturamentoOuAdminOrReadOnly,
        filtrar_queryset_por_unidade,
        validar_acesso_unidade,
    )
except ImportError:  # pragma: no cover - fallback resiliente
    from rest_framework.exceptions import PermissionDenied

    class IsFaturamentoOuAdminOrReadOnly(BasePermission):
        message = "Perfil Consulta possui acesso somente leitura."

        def has_permission(self, request, view) -> bool:
            user = request.user
            if not (
                user
                and getattr(user, "is_authenticated", False)
                and getattr(user, "is_active", False)
                and getattr(user, "ativo", True)
            ):
                return False
            if request.method in SAFE_METHODS:
                return True
            return getattr(user, "perfil", None) in ("administrador", "faturamento_glosa")

    def validar_acesso_unidade(user, unidade_or_id) -> None:
        if getattr(user, "perfil", None) == "administrador":
            return
        unidade_id = getattr(unidade_or_id, "pk", unidade_or_id)
        if not user.tem_acesso_unidade(unidade_id):
            raise PermissionDenied("Sem permissão para esta unidade.")

    def filtrar_queryset_por_unidade(queryset, user, lookup: str = "unidade"):
        if getattr(user, "perfil", None) == "administrador":
            return queryset
        return queryset.filter(**{f"{lookup}__in": user.unidades.all()})


try:
    from config.utils import normalizar_descricao
except ImportError:  # pragma: no cover - fallback resiliente
    import re
    import unicodedata

    def normalizar_descricao(descricao: str | None) -> str:
        if not descricao:
            return ""
        texto = unicodedata.normalize("NFD", str(descricao).upper())
        texto = "".join(ch for ch in texto if unicodedata.category(ch) != "Mn")
        texto = re.sub(r"[^\w\s]", " ", texto)
        texto = re.sub(r"\s+", " ", texto)
        return texto.strip()


from .models import (
    CatalogoItem,
    CatalogoOPME,
    ClassificacaoAprendida,
    ClassificacaoRevisao,
    RegraClassificacao,
)
from .serializers import (
    CatalogoItemSerializer,
    CatalogoOPMESerializer,
    ClassificacaoAprendidaSerializer,
    ClassificacaoRevisaoAprovarSerializer,
    ClassificacaoRevisaoSerializer,
    RegraClassificacaoSerializer,
)
from .services import ClassificadorAvancado


class CatalogoItemViewSet(viewsets.ModelViewSet):
    queryset = CatalogoItem.objects.all()
    serializer_class = CatalogoItemSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("tipo_item", "eh_opme", "ativo", "fabricante")
    search_fields = (
        "codigo",
        "descricao_padrao",
        "descricao_normalizada",
        "registro_anvisa",
        "fabricante",
    )
    ordering_fields = ("codigo", "criado_em", "id")
    ordering = ("codigo", "-id")

    def perform_create(self, serializer):
        descricao_padrao = serializer.validated_data.get("descricao_padrao", "")
        serializer.save(descricao_normalizada=normalizar_descricao(descricao_padrao))
        ClassificadorAvancado().invalidate_cache()

    def perform_update(self, serializer):
        descricao_padrao = serializer.validated_data.get(
            "descricao_padrao",
            getattr(serializer.instance, "descricao_padrao", ""),
        )
        serializer.save(descricao_normalizada=normalizar_descricao(descricao_padrao))
        ClassificadorAvancado().invalidate_cache()

    def perform_destroy(self, instance):
        super().perform_destroy(instance)
        ClassificadorAvancado().invalidate_cache()


class CatalogoOPMEViewSet(viewsets.ModelViewSet):
    queryset = CatalogoOPME.objects.all()
    serializer_class = CatalogoOPMESerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("tipo", "ativo")
    search_fields = ("codigo_tuss", "descricao")
    ordering_fields = ("codigo_tuss", "criado_em", "id")
    ordering = ("codigo_tuss", "-id")

    def perform_create(self, serializer):
        serializer.save()
        ClassificadorAvancado().invalidate_cache()

    def perform_update(self, serializer):
        serializer.save()
        ClassificadorAvancado().invalidate_cache()

    def perform_destroy(self, instance):
        super().perform_destroy(instance)
        ClassificadorAvancado().invalidate_cache()

    @action(detail=False, methods=["post"])
    def recarregar_cache(self, request):
        """Força recarga do cache singleton do classificador."""
        ClassificadorAvancado().invalidate_cache()
        return Response({"status": "Cache invalidado"})


class RegraClassificacaoViewSet(viewsets.ModelViewSet):
    queryset = RegraClassificacao.objects.all()
    serializer_class = RegraClassificacaoSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("tipo_regra", "tipo_resultado", "ativo")
    search_fields = ("padrao", "descricao")
    ordering_fields = ("prioridade", "tipo_regra", "criado_em", "id")
    ordering = ("-prioridade", "-criado_em", "-id")


class ClassificacaoAprendidaViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = ClassificacaoAprendida.objects.all()
    serializer_class = ClassificacaoAprendidaSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("tipo_item", "origem")
    search_fields = ("codigo_item", "descricao_normalizada")
    ordering_fields = ("contador_usos", "atualizado_em", "criado_em", "id")
    ordering = ("-contador_usos", "-atualizado_em", "-id")


class ClassificacaoRevisaoViewSet(viewsets.ModelViewSet):
    queryset = ClassificacaoRevisao.objects.select_related(
        "item_conta__conta__unidade",
        "catalogo_match",
        "usuario_revisor",
    ).all()
    serializer_class = ClassificacaoRevisaoSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = (
        "status",
        "tipo_sugerido",
        "classificacao_origem",
        "usuario_revisor",
        "item_conta__conta__unidade",
    )
    search_fields = ("codigo_item", "descricao")
    ordering_fields = ("criado_em", "score_final", "status", "id")
    ordering = ("-criado_em", "-id")

    def get_queryset(self):
        user = self.request.user
        qs = filtrar_queryset_por_unidade(
            super().get_queryset(),
            user,
            lookup="item_conta__conta__unidade",
        )

        unidade_param = self.request.query_params.get("unidade")
        if unidade_param not in (None, ""):
            try:
                unidade_id = int(unidade_param)
            except (TypeError, ValueError) as exc:
                raise ValidationError({"unidade": ["ID de unidade inválido."]}) from exc
            validar_acesso_unidade(user, unidade_id)
            qs = qs.filter(item_conta__conta__unidade_id=unidade_id)

        return qs

    @action(detail=True, methods=["post"])
    def aprovar(self, request, pk=None):
        revisao = self.get_object()
        validar_acesso_unidade(request.user, revisao.item_conta.conta.unidade_id)

        serializer = ClassificacaoRevisaoAprovarSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        classificador = ClassificadorAvancado()
        sucesso = classificador.aprovar_revisao(
            str(revisao.id),
            serializer.validated_data["tipo_confirmado"],
            request.user,
            serializer.validated_data.get("observacao", ""),
        )

        if sucesso:
            revisao.refresh_from_db()
            return Response(ClassificacaoRevisaoSerializer(revisao).data)
        return Response({"error": "Falha ao aprovar"}, status=status.HTTP_400_BAD_REQUEST)

    @action(detail=True, methods=["post"])
    def rejeitar(self, request, pk=None):
        revisao = self.get_object()
        validar_acesso_unidade(request.user, revisao.item_conta.conta.unidade_id)

        observacao = request.data.get("observacao", "")
        classificador = ClassificadorAvancado()
        sucesso = classificador.rejeitar_revisao(str(revisao.id), request.user, observacao)

        if sucesso:
            revisao.refresh_from_db()
            return Response(ClassificacaoRevisaoSerializer(revisao).data)
        return Response({"error": "Falha ao rejeitar"}, status=status.HTTP_400_BAD_REQUEST)

    @action(detail=False, methods=["get"])
    def pendentes(self, request):
        """Lista itens pendentes de revisão respeitando paginação por cursor e filtro de unidade."""
        qs = self.filter_queryset(self.get_queryset().filter(status="pendente"))
        page = self.paginate_queryset(qs)
        if page is not None:
            serializer = self.get_serializer(page, many=True)
            return self.get_paginated_response(serializer.data)
        serializer = self.get_serializer(qs, many=True)
        return Response(serializer.data)

    @action(detail=False, methods=["get"])
    def estatisticas(self, request):
        """Estatísticas da fila de revisão escopadas por unidade."""
        qs = self.get_queryset()
        stats = qs.values("status").annotate(count=Count("id"))
        stats_dict = {s["status"]: s["count"] for s in stats}
        return Response(
            {
                "total": sum(stats_dict.values()),
                "por_status": stats_dict,
                "pendentes": stats_dict.get("pendente", 0),
                "aprovados": stats_dict.get("aprovado", 0),
                "rejeitados": stats_dict.get("rejeitado", 0),
                "em_analise": stats_dict.get("em_analise", 0),
            }
        )
