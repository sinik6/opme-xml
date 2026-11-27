from decimal import Decimal

from django.db import transaction
from django.db.models import Count, Sum
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from apps.contas.models import ContaMedica
from apps.pagamentos.services.matriz_competencias import (
    convenio_padrao_serpram,
    montar_matriz_competencias,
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


from .models import Pagamento, PrevisaoPagamento
from .serializers import (
    MatrizCompetenciasSerializer,
    PagamentoCreateSerializer,
    PagamentoSerializer,
    PrevisaoPagamentoSerializer,
)


def _sincronizar_valor_pago_conta(conta_id) -> None:
    """Recalcula e persiste atomicamente `conta.valor_pago` via agregação SQL `Sum`."""
    if not conta_id:
        return
    conta = ContaMedica.objects.select_for_update().get(pk=conta_id)
    total_pago = Pagamento.objects.filter(conta_id=conta_id).aggregate(s=Sum("valor_pago"))[
        "s"
    ] or Decimal("0.00")
    conta.valor_pago = total_pago
    conta.save(update_fields=["valor_pago", "atualizado_em"])


class PagamentoViewSet(viewsets.ModelViewSet):
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = Pagamento.objects.select_related(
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
    ordering_fields = ("data_pagamento", "valor_pago", "criado_em")
    ordering = ("-data_pagamento", "-id")

    def get_serializer_class(self):
        if self.action == "create":
            return PagamentoCreateSerializer
        return PagamentoSerializer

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
            qs = qs.filter(data_pagamento__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_pagamento__lte=data_fim)

        return qs

    def create(self, request, *args, **kwargs):
        self.check_permissions(request)
        conta_id = request.data.get("conta")
        if conta_id:
            from apps.contas.models import ContaMedica

            conta = ContaMedica.objects.filter(pk=conta_id).first()
            if conta:
                validar_acesso_unidade(request.user, conta.unidade_id)
        from rest_framework.exceptions import MethodNotAllowed

        raise MethodNotAllowed(
            "POST",
            detail="Criação manual de pagamentos descontinuada. Pagamentos devem derivar da ingestão automatizada de arquivos.",
        )

    def perform_create(self, serializer):
        conta = serializer.validated_data["conta"]
        validar_acesso_unidade(self.request.user, conta.unidade_id)

        with transaction.atomic():
            pagamento = serializer.save(usuario=self.request.user)
            pagamento._history_user = self.request.user
            _sincronizar_valor_pago_conta(conta.id)

    def perform_update(self, serializer):
        old_conta = serializer.instance.conta
        validar_acesso_unidade(self.request.user, old_conta.unidade_id)

        new_conta = serializer.validated_data.get("conta", old_conta)
        if new_conta.id != old_conta.id:
            validar_acesso_unidade(self.request.user, new_conta.unidade_id)

        with transaction.atomic():
            serializer.instance._history_user = self.request.user
            serializer.save()
            _sincronizar_valor_pago_conta(new_conta.id)
            if new_conta.id != old_conta.id:
                _sincronizar_valor_pago_conta(old_conta.id)

    def perform_destroy(self, instance: Pagamento):
        conta_id = instance.conta_id
        validar_acesso_unidade(self.request.user, instance.conta.unidade_id)

        with transaction.atomic():
            instance._history_user = self.request.user
            instance.delete()
            _sincronizar_valor_pago_conta(conta_id)

    @action(detail=False, methods=["get"])
    def resumo(self, request):
        qs = self.get_queryset()
        return Response(
            {
                "total_pagamentos": qs.count(),
                "valor_total": str(qs.aggregate(s=Sum("valor_pago"))["s"] or Decimal("0.00")),
                "por_unidade": list(
                    qs.values("conta__unidade__nome").annotate(
                        total=Sum("valor_pago"), count=Count("id")
                    )
                ),
            }
        )

    @action(detail=False, methods=["get"], url_path="matriz-competencias")
    def matriz_competencias(self, request):
        """Matriz de competências do convênio Serpram (Feature 017).

        GET /api/v1/pagamentos/matriz-competencias/?convenio=serpram&unidade_id=<uuid>

        Query params:
          - convenio (opcional): nome do convênio; default Serpram.
          - unidade_id (obrigatório, CONST-012): unidade de isolamento.
        Sem unidade_id -> 400 UNIDADE_OBRIGATORIA.
        """
        unidade_id = request.query_params.get("unidade_id")
        if not unidade_id:
            return Response(
                {"detail": "unidade_id é obrigatório.", "code": "UNIDADE_OBRIGATORIA"},
                status=status.HTTP_400_BAD_REQUEST,
            )

        convenio = request.query_params.get("convenio") or convenio_padrao_serpram()
        dados = montar_matriz_competencias(unidade_id=unidade_id, convenio=convenio)
        serializer = MatrizCompetenciasSerializer(dados, many=True)
        return Response(serializer.data)


class PrevisaoPagamentoViewSet(viewsets.ModelViewSet):
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = PrevisaoPagamento.objects.select_related(
        "conta__unidade", "conta__convenio", "pagamento_realizado"
    ).all()
    serializer_class = PrevisaoPagamentoSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("conta", "conta__unidade", "conta__convenio", "realizada")
    search_fields = ("descricao", "conta__numero_conta", "conta__numero_guia")
    ordering_fields = ("data_prevista", "valor_previsto", "criado_em")
    ordering = ("data_prevista", "-id")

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

        return qs

    def _validar_pagamento_realizado(self, conta, pagamento_realizado) -> None:
        if pagamento_realizado is None:
            return
        validar_acesso_unidade(self.request.user, pagamento_realizado.conta.unidade_id)
        if pagamento_realizado.conta_id != conta.id:
            raise serializers.ValidationError(
                {"pagamento_realizado": ["O pagamento informado não pertence à conta selecionada."]}
            )

    def perform_create(self, serializer):
        conta = serializer.validated_data["conta"]
        validar_acesso_unidade(self.request.user, conta.unidade_id)
        self._validar_pagamento_realizado(
            conta, serializer.validated_data.get("pagamento_realizado")
        )
        with transaction.atomic():
            serializer.save()

    def perform_update(self, serializer):
        old_conta = serializer.instance.conta
        validar_acesso_unidade(self.request.user, old_conta.unidade_id)

        new_conta = serializer.validated_data.get("conta", old_conta)
        if new_conta.id != old_conta.id:
            validar_acesso_unidade(self.request.user, new_conta.unidade_id)

        pagamento_realizado = serializer.validated_data.get(
            "pagamento_realizado", serializer.instance.pagamento_realizado
        )
        self._validar_pagamento_realizado(new_conta, pagamento_realizado)

        with transaction.atomic():
            serializer.save()

    def perform_destroy(self, instance: PrevisaoPagamento):
        validar_acesso_unidade(self.request.user, instance.conta.unidade_id)
        with transaction.atomic():
            instance.delete()
