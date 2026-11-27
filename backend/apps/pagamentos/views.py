from decimal import Decimal

from django.db.models import Count, Sum
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from apps.contas.models import ContaMedica
from apps.pagamentos.models import RecebimentoConvenio
from apps.pagamentos.serializers import (
    MatrizCompetenciasSerializer,
    RecebimentoConvenioSerializer,
    RecebimentoConvenioCreateSerializer,
)

try:
    from config.permissions import (
        IsFaturamentoOuAdminOrReadOnly,
        filtrar_queryset_por_unidade,
        validar_acesso_unidade,
    )
except ImportError:  # pragma: no cover - fallback defensivo
    from rest_framework.permissions import SAFE_METHODS, BasePermission

    class IsFaturamentoOuAdminOrReadOnly(BasePermission):
        def has_permission(self, request, view) -> bool:
            user = request.user
            if not user or not user.is_authenticated:
                return False
            if request.method in SAFE_METHODS:
                return True
            return getattr(user, "perfil", "") in ("administrador", "faturamento_glosa")

    def filtrar_queryset_por_unidade(queryset, user, lookup: str = "unidade"):
        if getattr(user, "perfil", "") == "administrador":
            return queryset
        return queryset.filter(**{f"{lookup}__in": user.unidades.all()})

    def validar_acesso_unidade(user, unidade_or_id) -> None:
        if getattr(user, "perfil", "") == "administrador":
            return
        from rest_framework.exceptions import PermissionDenied

        if unidade_or_id is None or not user.tem_acesso_unidade(unidade_or_id):
            raise PermissionDenied("Sem permissão para esta unidade.")


class RecebimentoConvenioViewSet(viewsets.ReadOnlyModelViewSet):
    """
    Recebimentos do convênio SERVIR - read-only.
    Não há criação manual - recebimentos derivam da ingestão automatizada de arquivos.
    Baseado na competência dos dados importados (ex: importei dados do mês 1 -> referência 01/2026).
    """
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = RecebimentoConvenio.objects.select_related(
        "conta__unidade", "conta__convenio", "usuario"
    ).all()
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("conta", "conta__unidade", "conta__convenio")
    search_fields = (
        "referencia_lote",
        "observacao",
        "conta__numero_conta",
        "conta__numero_guia",
    )
    ordering_fields = ("data_recebimento", "valor_recebido", "criado_em")
    ordering = ("-data_recebimento", "-id")
    serializer_class = RecebimentoConvenioSerializer

    def get_queryset(self):
        qs = filtrar_queryset_por_unidade(self.queryset, self.request.user, "conta__unidade")

        unidade = self.request.query_params.get("unidade")
        if unidade:
            qs = qs.filter(conta__unidade_id=unidade)

        convenio = self.request.query_params.get("convenio")
        if convenio:
            qs = qs.filter(conta__convenio_id=convenio)

        conta = self.request.query_params.get("conta")
        if conta:
            qs = qs.filter(conta_id=conta)

        data_inicio = self.request.query_params.get("data_inicio")
        data_fim = self.request.query_params.get("data_fim")
        if data_inicio:
            qs = qs.filter(data_recebimento__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_recebimento__lte=data_fim)

        competencia = self.request.query_params.get("competencia")
        if competencia:
            qs = qs.filter(conta__competencia=competencia)

        return qs

    @action(detail=False, methods=["get"])
    def resumo(self, request):
        qs = self.get_queryset()
        return Response(
            {
                "total_recebimentos": qs.count(),
                "valor_total": str(qs.aggregate(s=Sum("valor_recebido"))["s"] or Decimal("0.00")),
                "por_unidade": list(
                    qs.values("conta__unidade__nome").annotate(
                        total=Sum("valor_recebido"), count=Count("id")
                    )
                ),
                "por_competencia": list(
                    qs.values("conta__competencia").annotate(
                        total=Sum("valor_recebido"), count=Count("id")
                    ).order_by("-conta__competencia")
                ),
            }
        )

    @action(detail=False, methods=["get"], url_path="matriz-competencias")
    def matriz_competencias(self, request):
        """
        Matriz de competências do convênio SERVIR.

        GET /api/v1/recebimentos/matriz-competencias/?unidade_id=<uuid>

        Query params:
          - unidade_id (obrigatório, CONST-012): unidade de isolamento.
        Sem unidade_id -> 400 UNIDADE_OBRIGATORIA.
        """
        unidade_id = request.query_params.get("unidade_id")
        if not unidade_id:
            return Response(
                {"detail": "unidade_id é obrigatório.", "code": "UNIDADE_OBRIGATORIA"},
                status=status.HTTP_400_BAD_REQUEST,
            )

        # Agrupar por competência dos dados importados
        from django.db.models import Sum, Count
        qs = self.get_queryset().filter(conta__unidade_id=unidade_id)

        dados = qs.values("conta__competencia").annotate(
            contas_importadas=Count("conta", distinct=True),
            valor_apresentado_total=Sum("conta__valor_apresentado"),
            valor_recebido_total=Sum("valor_recebido"),
            recebimentos_count=Count("id"),
        ).order_by("-conta__competencia")

        resultado = []
        for item in dados:
            competencia = item["conta__competencia"] or "Não informada"
            valor_apresentado = item["valor_apresentado_total"] or Decimal("0.00")
            valor_recebido = item["valor_recebido_total"] or Decimal("0.00")
            pendente = valor_apresentado - valor_recebido
            pct_recebido = (
                round(float(valor_recebido / valor_apresentado * 100), 2)
                if valor_apresentado > Decimal("0.00")
                else 0.0
            )
            resultado.append({
                "competencia": competencia,
                "contas_importadas": item["contas_importadas"],
                "valor_apresentado": str(valor_apresentado),
                "valor_recebido": str(valor_recebido),
                "valor_pendente": str(pendente),
                "percentual_recebido": pct_recebido,
                "recebimentos_count": item["recebimentos_count"],
            })

        serializer = MatrizCompetenciasSerializer(resultado, many=True)
        return Response(serializer.data)