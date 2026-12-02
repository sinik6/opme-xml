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
        IsActiveAuthenticated,
        IsFaturamentoOuAdminOrReadOnly,
        OwnerScopedMixin,
        filtrar_queryset_por_unidade,
        validar_acesso_unidade,
    )
except ImportError:  # pragma: no cover - fallback resiliente
    from rest_framework.exceptions import PermissionDenied
    from rest_framework.permissions import SAFE_METHODS, BasePermission

    class IsActiveAuthenticated(BasePermission):
        message = "Conta de usuário inativa ou não autenticada."

        def has_permission(self, request, view) -> bool:
            user = request.user
            return bool(
                user
                and getattr(user, "is_authenticated", False)
                and getattr(user, "is_active", False)
                and getattr(user, "ativo", True)
            )

    class OwnerScopedMixin:
        owner_lookup: str = "owner"

        def get_queryset(self):
            qs = super().get_queryset()
            if not IsActiveAuthenticated().has_permission(self.request, self):
                return qs.none()
            return qs.filter(**{self.owner_lookup: self.request.user})

        def perform_create(self, serializer):
            serializer.save(owner=self.request.user)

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
    TipoRegra,
)
from .serializers import (
    CatalogoItemSerializer,
    CatalogoOPMESerializer,
    ClassificacaoAprendidaSerializer,
    ClassificacaoRevisaoAprovarSerializer,
    ClassificacaoRevisaoSerializer,
    DicionarioDinamicoSerializer,
    RegraClassificacaoSerializer,
)
from .services import ClassificadorAvancado, registrar_regra_dicionario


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

    @action(detail=False, methods=["get"], url_path="tabela-servir")
    def tabela_servir(self, request):
        """Listagem ultraleve e paginada dos itens da Tabela SERVIR (132k+).

        Retorna somente 4 campos essenciais (codigo, descricao, eh_opme, valor)
        com page_size fixo (default 50, máx 100) para evitar lentidão no front.
        """
        qs = CatalogoOPME.objects.filter(ativo=True).only(
            "id", "codigo_tuss", "descricao", "tipo", "valor_referencia"
        )
        opme_param = (request.query_params.get("opme") or "").strip().lower()
        if opme_param in ("true", "1", "sim", "opme"):
            qs = qs.filter(tipo="opme")
        elif opme_param in ("false", "0", "nao", "não"):
            qs = qs.exclude(tipo="opme")

        search = (request.query_params.get("search") or "").strip()
        if search:
            from django.db.models import Q

            qs = qs.filter(
                Q(codigo_tuss__icontains=search) | Q(descricao__icontains=search)
            )

        try:
            page = max(1, int(request.query_params.get("page", 1)))
        except (TypeError, ValueError):
            page = 1
        try:
            page_size = min(100, max(10, int(request.query_params.get("page_size", 50))))
        except (TypeError, ValueError):
            page_size = 50

        offset = (page - 1) * page_size
        # Busca page_size + 1 para saber se há próxima página sem COUNT(*) caro em 132k linhas
        rows = list(qs.order_by("codigo_tuss")[offset : offset + page_size + 1])
        has_next = len(rows) > page_size
        rows = rows[:page_size]

        results = [
            {
                "codigo": r.codigo_tuss,
                "descricao": r.descricao,
                "eh_opme": r.tipo == "opme",
                "tipo": r.tipo,
                "valor": str(r.valor_referencia) if r.valor_referencia is not None else None,
            }
            for r in rows
        ]
        return Response(
            {
                "page": page,
                "page_size": page_size,
                "has_next": has_next,
                "has_prev": page > 1,
                "results": results,
            }
        )


class RegraClassificacaoViewSet(viewsets.ModelViewSet):
    queryset = RegraClassificacao.objects.all()
    serializer_class = RegraClassificacaoSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("tipo_regra", "tipo_resultado", "ativo")
    search_fields = ("padrao", "descricao")
    ordering_fields = ("prioridade", "tipo_regra", "criado_em", "id")
    ordering = ("-prioridade", "-criado_em", "-id")


class DicionarioDinamicoViewSet(viewsets.ModelViewSet):
    """Endpoint /api/v1/catalogo/dicionario/ — cadastro e consulta de regras
    do dicionário dinâmico OPME (Feature 016, AC-016-02).

    GET  → lista regras do dicionário filtradas por owner (isolamento por unidade)
    POST → cria regra com origem_regra='dicionario_usuario', owner=request.user;
           conflito (mesmo código+descrição+tipo+owner) → 409.
    """

    serializer_class = DicionarioDinamicoSerializer
    permission_classes = (IsActiveAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    search_fields = ("padrao", "descricao")
    ordering_fields = ("criado_em", "atualizado_em", "id")
    ordering = ("-criado_em", "-id")

    def get_queryset(self):
        user = self.request.user
        qs = RegraClassificacao.objects.filter(
            origem_regra="dicionario_usuario",
            dicionario_dinamico=True,
        )
        # Isolamento por owner (INV-12)
        qs = qs.filter(owner=user)
        # Isolamento por unidade quando informado
        unidade_id = self.request.query_params.get("unidade_id")
        if unidade_id:
            qs = qs.filter(owner__unidades__id=unidade_id)
        return qs.distinct()

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        codigo_item = serializer.validated_data.get("padrao", "").strip()
        descricao_normalizada = serializer.validated_data.get("descricao", "").strip()
        tipo_item = serializer.validated_data.get("tipo_resultado")

        # Detecção de conflito: mesma combinação já existe para este owner
        if RegraClassificacao.objects.filter(
            padrao=codigo_item,
            descricao=descricao_normalizada,
            tipo_resultado=tipo_item,
            origem_regra="dicionario_usuario",
            owner=request.user,
        ).exists():
            return Response(
                {
                    "detail": "Conflito: já existe regra do dicionário para este código/descrição/tipo."
                },
                status=status.HTTP_409_CONFLICT,
            )

        # Sem cadastro sem código e sem descrição (422)
        if not codigo_item and not descricao_normalizada:
            return Response(
                {"detail": "codigo_item ou descricao_normalizada é obrigatório."},
                status=status.HTTP_422_UNPROCESSABLE_ENTITY,
            )

        self.perform_create(serializer)
        headers = self.get_success_headers(serializer.data)
        return Response(
            serializer.data, status=status.HTTP_201_CREATED, headers=headers
        )

    def perform_create(self, serializer):
        serializer.save(
            owner=self.request.user,
            origem_regra="dicionario_usuario",
            dicionario_dinamico=True,
            tipo_regra=TipoRegra.CODIGO_EXATO,
            prioridade=100,
            ativo=True,
        )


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
