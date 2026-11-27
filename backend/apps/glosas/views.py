from decimal import Decimal, InvalidOperation

from django.db import transaction
from django.db.models import Count, Q, Sum
from django.http import Http404
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import serializers, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.pagination import PageNumberPagination

try:
    from config.permissions import (
        IsFaturamentoOuAdminOrReadOnly,
        is_active_authenticated,
        validar_acesso_unidade,
    )
except ImportError:  # pragma: no cover - fallback defensivo
    from rest_framework.permissions import SAFE_METHODS, BasePermission

    def is_active_authenticated(user) -> bool:
        return bool(
            user
            and getattr(user, "is_authenticated", False)
            and getattr(user, "is_active", False)
            and getattr(user, "ativo", True)
        )

    class IsFaturamentoOuAdminOrReadOnly(BasePermission):
        def has_permission(self, request, view) -> bool:
            if not is_active_authenticated(request.user):
                return False
            if request.method in SAFE_METHODS:
                return True
            return getattr(request.user, "perfil", "") in (
                "administrador",
                "faturamento_glosa",
            )

    def validar_acesso_unidade(user, unidade_or_id) -> None:
        if getattr(user, "perfil", "") == "administrador":
            return
        from rest_framework.exceptions import PermissionDenied

        if unidade_or_id is None or not user.tem_acesso_unidade(unidade_or_id):
            raise PermissionDenied("Sem permissão para esta unidade.")


from .models import Glosa, MotivoGlosa
from .serializers import (
    ContaPorMotivoSerializer,
    GestaoKpisSerializer,
    GlosaListSerializer,
    GlosaSerializer,
    MotivoGlosaSerializer,
    ParetoMotivoSerializer,
)
from .services.gestao_pareto import contas_por_motivo, kpis_gestao, pareto_motivos


def _parse_decimal_param(raw_value: str, param_name: str) -> Decimal:
    try:
        return Decimal(raw_value)
    except (InvalidOperation, TypeError, ValueError) as exc:
        raise serializers.ValidationError({param_name: "Valor decimal inválido."}) from exc


class MotivoGlosaViewSet(viewsets.ModelViewSet):
    queryset = MotivoGlosa.objects.all()
    serializer_class = MotivoGlosaSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("categoria", "ativo")
    search_fields = ("codigo", "descricao")
    ordering_fields = ("codigo", "criado_em")
    ordering = ("codigo", "-id")


class GlosaViewSet(viewsets.ReadOnlyModelViewSet):
    """
    Glosa read-only - apenas consulta e relatórios (INV-01).
    Não há endpoints para criar/atualizar/deletar glosas manualmente.
    """
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = (
        Glosa.objects.select_related(
            "conta__unidade",
            "conta__convenio",
            "item__conta__unidade",
            "item__conta__convenio",
            "motivo",
        )
        .all()
    )
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = (
        "status",
        "motivo",
        "conta",
        "item",
        "item__conta__unidade",
        "item__conta__convenio",
        "item__tipo_item",
    )
    search_fields = (
        "item__codigo_item",
        "item__descricao",
        "conta__numero_conta",
        "codigo_motivo",
        "descricao_motivo",
    )
    ordering_fields = ("data_glosa", "valor_glosado", "valor_recuperado", "criado_em")
    ordering = ("-criado_em", "-id")

    def get_serializer_class(self):
        if self.action == "list":
            return GlosaListSerializer
        return GlosaSerializer

    def get_queryset(self):
        user = self.request.user
        qs = self.queryset
        if not is_active_authenticated(user):
            return qs.none()

        if getattr(user, "perfil", "") != "administrador":
            unidades_user = user.unidades.all()
            qs = qs.filter(
                Q(conta__unidade__in=unidades_user) | Q(item__conta__unidade__in=unidades_user)
            )

        unidade = self.request.query_params.get("unidade")
        if unidade:
            qs = qs.filter(Q(conta__unidade_id=unidade) | Q(item__conta__unidade_id=unidade))

        convenio = self.request.query_params.get("convenio")
        if convenio:
            qs = qs.filter(Q(conta__convenio_id=convenio) | Q(item__conta__convenio_id=convenio))

        tipo_item = self.request.query_params.get("tipo_item")
        if tipo_item:
            qs = qs.filter(item__tipo_item=tipo_item)

        conta = self.request.query_params.get("conta")
        if conta:
            qs = qs.filter(Q(conta_id=conta) | Q(item__conta_id=conta))

        data_inicio = self.request.query_params.get("data_inicio")
        data_fim = self.request.query_params.get("data_fim")
        if data_inicio:
            qs = qs.filter(data_glosa__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_glosa__lte=data_fim)

        valor_min = self.request.query_params.get("valor_min")
        valor_max = self.request.query_params.get("valor_max")
        if valor_min:
            qs = qs.filter(valor_glosado__gte=_parse_decimal_param(valor_min, "valor_min"))
        if valor_max:
            qs = qs.filter(valor_glosado__lte=_parse_decimal_param(valor_max, "valor_max"))

        return qs

    # ------------------------------------------------------------------
    # Feature 013 — Gestão de Glosas: KPIs + drill-down Pareto (read-only)
    # ------------------------------------------------------------------

    def _obter_unidade_id(self) -> str:
        unidade_id = self.request.query_params.get("unidade_id")
        if not unidade_id:
            raise serializers.ValidationError(
                {"unidade_id": "O parâmetro unidade_id é obrigatório."}
            )
        return unidade_id

    @action(detail=False, methods=["get"], url_path="gestao")
    def gestao(self, request):
        """GET /api/v1/glosas/gestao/ — KPIs macro de gestão de glosas."""
        unidade_id = self._obter_unidade_id()

        qs = Glosa.objects.filter(
            Q(conta__unidade_id=unidade_id) | Q(item__conta__unidade_id=unidade_id)
        )

        competencia = request.query_params.get("competencia")
        data_inicio = request.query_params.get("data_inicio")
        data_fim = request.query_params.get("data_fim")
        if competencia:
            from apps.contas.services.parser_competencia import competencia_range

            inicio, fim = competencia_range(competencia)
            qs = qs.filter(data_glosa__range=(inicio, fim))
        if data_inicio:
            qs = qs.filter(data_glosa__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_glosa__lte=data_fim)

        dados = kpis_gestao(qs)
        serializer = GestaoKpisSerializer(dados)
        return Response(serializer.data)

    @action(detail=False, methods=["get"], url_path="gestao/pareto")
    def gestao_pareto(self, request):
        """GET /api/v1/glosas/gestao/pareto/ — Pareto agrupado por motivo."""
        unidade_id = self._obter_unidade_id()

        qs = Glosa.objects.filter(
            Q(conta__unidade_id=unidade_id) | Q(item__conta__unidade_id=unidade_id)
        )

        competencia = request.query_params.get("competencia")
        data_inicio = request.query_params.get("data_inicio")
        data_fim = request.query_params.get("data_fim")
        if competencia:
            from apps.contas.services.parser_competencia import competencia_range

            inicio, fim = competencia_range(competencia)
            qs = qs.filter(data_glosa__range=(inicio, fim))
        if data_inicio:
            qs = qs.filter(data_glosa__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_glosa__lte=data_fim)

        dados = pareto_motivos(qs)

        paginator = PageNumberPagination()
        paginator.page_size = int(request.query_params.get("page_size", 50))
        page = paginator.paginate_queryset(dados, request, view=self)
        if page is not None:
            serializer = ParetoMotivoSerializer(page, many=True)
            return paginator.get_paginated_response(serializer.data)

        serializer = ParetoMotivoSerializer(dados, many=True)
        return Response(serializer.data)

    @action(
        detail=False,
        methods=["get"],
        url_path=r"gestao/pareto/(?P<codigo_motivo>[^/.]+)/contas",
    )
    def contas_por_motivo(self, request, codigo_motivo=None):
        """GET /api/v1/glosas/gestao/pareto/{codigo_motivo}/contas/ — drill-down."""
        unidade_id = self._obter_unidade_id()

        dados = contas_por_motivo(codigo_motivo, unidade_id)
        contas = dados["contas"]

        paginator = PageNumberPagination()
        paginator.page_size = int(request.query_params.get("page_size", 50))
        page = paginator.paginate_queryset(contas, request, view=self)
        if page is not None:
            serializer = ContaPorMotivoSerializer(page, many=True)
            return paginator.get_paginated_response(serializer.data)

        serializer = ContaPorMotivoSerializer(contas, many=True)
        return Response(serializer.data)

    @action(detail=False, methods=["get"], url_path="itens-mais-glosados")
    def itens_mais_glosados(self, request):
        """
        GET /api/v1/glosas/itens-mais-glosados/
        Agrupa glosas por codigo_item + descricao, retorna totais por item.
        Query params: competencia (obrigatório), unidade_id, tipo_item, ordering, page_size, cursor
        """
        unidade_id = self._obter_unidade_id()
        competencia = request.query_params.get("competencia")
        if not competencia:
            raise serializers.ValidationError(
                {"competencia": "O parâmetro competencia (MM/AAAA) é obrigatório."}
            )

        from apps.contas.services.parser_competencia import competencia_range
        inicio, fim = competencia_range(competencia)

        qs = Glosa.objects.filter(
            Q(conta__unidade_id=unidade_id) | Q(item__conta__unidade_id=unidade_id),
            data_glosa__range=(inicio, fim),
        )

        tipo_item = request.query_params.get("tipo_item")
        if tipo_item:
            qs = qs.filter(item__tipo_item=tipo_item)

        # Agrupar por item
        from django.db.models import Sum, Count
        itens = qs.values(
            "item__codigo_item",
            "item__descricao",
            "item__tipo_item",
            "item__registro_anvisa",
        ).annotate(
            qtd_ocorrencias=Count("id"),
            valor_glosado_total=Sum("valor_glosado"),
            valor_recuperado_total=Sum("valor_recuperado"),
        ).order_by("-valor_glosado_total")

        # Contar contas relacionadas distintas
        for item in itens:
            contas_count = qs.filter(
                item__codigo_item=item["item__codigo_item"]
            ).values("conta").distinct().count()
            item["contas_relacionadas_count"] = contas_count
            item["glosa_liquida_total"] = (
                (item["valor_glosado_total"] or Decimal("0.00")) -
                (item["valor_recuperado_total"] or Decimal("0.00"))
            )

        # Paginação
        page_size = int(request.query_params.get("page_size", 50))
        paginator = PageNumberPagination()
        paginator.page_size = page_size
        page = paginator.paginate_queryset(list(itens), request, view=self)
        if page is not None:
            return paginator.get_paginated_response(page)

        return Response({
            "results": list(itens),
            "totais": {
                "total_itens_unicos": len(itens),
                "total_ocorrencias": sum(i["qtd_ocorrencias"] for i in itens),
                "valor_glosado_total": str(sum(i["valor_glosado_total"] or Decimal("0.00") for i in itens)),
                "valor_recuperado_total": str(sum(i["valor_recuperado_total"] or Decimal("0.00") for i in itens)),
                "glosa_liquida_total": str(sum(i["glosa_liquida_total"] or Decimal("0.00") for i in itens)),
            }
        })

    @action(
        detail=False,
        methods=["get"],
        url_path=r"itens-mais-glosados/(?P<codigo_item>[^/.]+)/contas",
    )
    def contas_por_item_glosado(self, request, codigo_item=None):
        """
        GET /api/v1/glosas/itens-mais-glosados/{codigo_item}/contas/
        Lista contas onde aquele item foi glosado.
        Query params: competencia (obrigatório), unidade_id, page_size, cursor
        """
        unidade_id = self._obter_unidade_id()
        competencia = request.query_params.get("competencia")
        if not competencia:
            raise serializers.ValidationError(
                {"competencia": "O parâmetro competencia (MM/AAAA) é obrigatório."}
            )

        from apps.contas.services.parser_competencia import competencia_range
        inicio, fim = competencia_range(competencia)

        qs = Glosa.objects.filter(
            Q(conta__unidade_id=unidade_id) | Q(item__conta__unidade_id=unidade_id),
            item__codigo_item=codigo_item,
            data_glosa__range=(inicio, fim),
        ).select_related(
            "conta__unidade",
            "conta__convenio",
            "motivo",
        )

        # Agrupar por conta
        from django.db.models import Sum, Count, F
        contas_agrupadas = qs.values(
            "conta_id",
            "conta__numero_conta",
            "conta__numero_guia",
            "conta__paciente_ref",
            "conta__unidade__nome",
            "conta__convenio__nome",
            "conta__competencia",
        ).annotate(
            valor_glosado_total=Sum("valor_glosado"),
            valor_recuperado_total=Sum("valor_recuperado"),
            qtd_ocorrencias=Count("id"),
        ).order_by("-valor_glosado_total")

        for conta in contas_agrupadas:
            conta["glosa_liquida_total"] = (
                (conta["valor_glosado_total"] or Decimal("0.00")) -
                (conta["valor_recuperado_total"] or Decimal("0.00"))
            )

        paginator = PageNumberPagination()
        paginator.page_size = int(request.query_params.get("page_size", 50))
        page = paginator.paginate_queryset(list(contas_agrupadas), request, view=self)
        if page is not None:
            return paginator.get_paginated_response(page)

        return Response({
            "codigo_item": codigo_item,
            "results": list(contas_agrupadas),
            "totais": {
                "total_contas": len(contas_agrupadas),
                "valor_glosado_total": str(sum(c["valor_glosado_total"] or Decimal("0.00") for c in contas_agrupadas)),
                "valor_recuperado_total": str(sum(c["valor_recuperado_total"] or Decimal("0.00") for c in contas_agrupadas)),
            }
        })