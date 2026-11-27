from decimal import Decimal, InvalidOperation

from django.contrib.auth import get_user_model
from django.db import transaction
from django.db.models import Count, Q, Sum
from django.http import Http404
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import serializers, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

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
    AcaoEmLoteSerializer,
    ContaPorMotivoSerializer,
    GestaoKpisSerializer,
    GlosaHistoricoSerializer,
    GlosaListSerializer,
    GlosaSerializer,
    GlosaUpdateSerializer,
    MotivoGlosaSerializer,
    ParetoMotivoSerializer,
)
from .services.gestao_pareto import contas_por_motivo, kpis_gestao, pareto_motivos


def _parse_decimal_param(raw_value: str, param_name: str) -> Decimal:
    try:
        return Decimal(raw_value)
    except (InvalidOperation, TypeError, ValueError) as exc:
        raise serializers.ValidationError({param_name: "Valor decimal inválido."}) from exc


def _sincronizar_recuperacao_glosa(glosa: Glosa) -> None:
    """Sincroniza `ItemConta.valor_recuperado` e `ContaMedica.recalcular_totais()`."""
    conta_obj = glosa.conta or (glosa.item.conta if glosa.item is not None else None)
    if glosa.item is not None:
        total_item_recuperado = glosa.item.glosas.aggregate(s=Sum("valor_recuperado"))[
            "s"
        ] or Decimal("0.00")
        if glosa.item.valor_recuperado != total_item_recuperado:
            glosa.item.valor_recuperado = total_item_recuperado
            glosa.item.save(update_fields=["valor_recuperado", "atualizado_em"])

    if conta_obj is not None:
        conta_obj.recalcular_totais()


class MotivoGlosaViewSet(viewsets.ModelViewSet):
    queryset = MotivoGlosa.objects.all()
    serializer_class = MotivoGlosaSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("categoria", "ativo")
    search_fields = ("codigo", "descricao")
    ordering_fields = ("codigo", "criado_em")
    ordering = ("codigo", "-id")


class GlosaViewSet(viewsets.ModelViewSet):
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = (
        Glosa.objects.select_related(
            "conta__unidade",
            "conta__convenio",
            "item__conta__unidade",
            "item__conta__convenio",
            "motivo",
            "usuario_responsavel",
        )
        .prefetch_related("anexos_arquivos")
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
        "justificativa",
    )
    ordering_fields = ("data_glosa", "valor_glosado", "valor_recuperado", "criado_em")
    ordering = ("-criado_em", "-id")

    def get_serializer_class(self):
        if self.action == "list":
            return GlosaListSerializer
        if self.action in ["update", "partial_update"]:
            return GlosaUpdateSerializer
        if self.action == "historico":
            return GlosaHistoricoSerializer
        if self.action in ["acao_em_lote", "acao_em_lote_alias"]:
            return AcaoEmLoteSerializer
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

    def perform_create(self, serializer):
        conta = serializer.validated_data.get("conta")
        item = serializer.validated_data.get("item")
        if conta is not None:
            validar_acesso_unidade(self.request.user, conta.unidade_id)
        if item is not None:
            validar_acesso_unidade(self.request.user, item.conta.unidade_id)
        if conta is None and item is None:
            validar_acesso_unidade(self.request.user, None)
            raise serializers.ValidationError({"conta": "Informe a conta ou o item da glosa."})
        if conta is not None and item is not None and item.conta_id != conta.id:
            raise serializers.ValidationError(
                {"item": "O item informado não pertence à conta informada."}
            )

        conta_obj = conta or item.conta

        with transaction.atomic():
            extra_kwargs = {}
            if conta is None and conta_obj is not None:
                extra_kwargs["conta"] = conta_obj
            glosa = serializer.save(**extra_kwargs)
            if glosa.valor_recuperado and glosa.valor_recuperado > Decimal("0.00"):
                _sincronizar_recuperacao_glosa(glosa)
            elif conta_obj is not None:
                conta_obj.recalcular_totais()

    def perform_update(self, serializer):
        instance: Glosa = serializer.instance
        if instance.conta_id is not None:
            validar_acesso_unidade(self.request.user, instance.conta.unidade_id)
        if instance.item_id is not None:
            validar_acesso_unidade(self.request.user, instance.item.conta.unidade_id)
        if instance.conta_id is None and instance.item_id is None:
            validar_acesso_unidade(self.request.user, None)

        valor_recuperado_anterior = instance.valor_recuperado
        with transaction.atomic():
            instance._history_user = self.request.user
            glosa = serializer.save()
            if (
                "valor_recuperado" in serializer.validated_data
                and glosa.valor_recuperado != valor_recuperado_anterior
            ):
                _sincronizar_recuperacao_glosa(glosa)

    def perform_destroy(self, instance: Glosa):
        if instance.conta_id is not None:
            validar_acesso_unidade(self.request.user, instance.conta.unidade_id)
        if instance.item_id is not None:
            validar_acesso_unidade(self.request.user, instance.item.conta.unidade_id)
        if instance.conta_id is None and instance.item_id is None:
            validar_acesso_unidade(self.request.user, None)
        conta_obj = instance.conta or (
            instance.item.conta if instance.item_id is not None else None
        )
        with transaction.atomic():
            instance._history_user = self.request.user
            instance.delete()
            if conta_obj is not None:
                conta_obj.recalcular_totais()

    def _executar_acao_em_lote(self, request):
        serializer = AcaoEmLoteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        unique_ids = list(dict.fromkeys(serializer.validated_data["ids"]))
        novo_status = serializer.validated_data["status"]
        justificativa = serializer.validated_data.get("justificativa", "")
        usuario_id = serializer.validated_data.get("usuario_responsavel")

        usuario = None
        if usuario_id is not None:
            UsuarioModel = get_user_model()
            try:
                usuario = UsuarioModel.objects.get(id=usuario_id)
            except UsuarioModel.DoesNotExist as exc:
                raise serializers.ValidationError(
                    {"usuario_responsavel": "Usuário responsável não encontrado."}
                ) from exc

        with transaction.atomic():
            glosas_locked = list(
                Glosa.objects.select_for_update(of=("self",))
                .select_related("conta", "item__conta")
                .filter(id__in=unique_ids)
            )
            if len(glosas_locked) != len(unique_ids):
                raise Http404("Uma ou mais glosas não foram encontradas.")

            for glosa in glosas_locked:
                if glosa.conta_id is not None:
                    validar_acesso_unidade(request.user, glosa.conta.unidade_id)
                if glosa.item_id is not None:
                    validar_acesso_unidade(request.user, glosa.item.conta.unidade_id)
                if glosa.conta_id is None and glosa.item_id is None:
                    validar_acesso_unidade(request.user, None)

            valor_total = Decimal("0.00")
            for glosa in glosas_locked:
                valor_total += glosa.valor_glosado or Decimal("0.00")
                glosa.status = novo_status
                update_fields = ["status", "atualizado_em"]
                if justificativa:
                    glosa.justificativa = justificativa
                    update_fields.append("justificativa")
                if usuario is not None:
                    glosa.usuario_responsavel = usuario
                    update_fields.append("usuario_responsavel")
                glosa._history_user = request.user
                glosa.save(update_fields=update_fields)

        count = len(glosas_locked)
        return Response(
            {
                "message": f'{count} glosas atualizadas para "{novo_status}"',
                "quantidade": count,
                "valor_total": str(valor_total),
            }
        )

    @action(detail=False, methods=["post"])
    def acao_em_lote(self, request):
        return self._executar_acao_em_lote(request)

    @action(
        detail=False,
        methods=["post"],
        url_path="acao-em-lote",
        url_name="acao-em-lote-hyphen",
    )
    def acao_em_lote_alias(self, request):
        return self._executar_acao_em_lote(request)

    @action(detail=True, methods=["get"])
    def historico(self, request, pk=None):
        glosa = self.get_object()
        registros = glosa.history.select_related("history_user").order_by(
            "-history_date", "-history_id"
        )[:200]
        serializer = GlosaHistoricoSerializer(registros, many=True)
        return Response(serializer.data)

    @action(detail=False, methods=["get"])
    def resumo(self, request):
        qs = self.get_queryset()

        por_status = qs.values("status").annotate(
            count=Count("id"),
            valor_total=Sum("valor_glosado"),
            valor_recuperado=Sum("valor_recuperado"),
        )

        por_motivo = (
            qs.values("motivo__codigo", "motivo__descricao")
            .annotate(
                count=Count("id"),
                valor_total=Sum("valor_glosado"),
                valor_recuperado=Sum("valor_recuperado"),
            )
            .order_by("-valor_total")[:20]
        )

        por_unidade = qs.values("conta__unidade__nome").annotate(
            count=Count("id"),
            valor_total=Sum("valor_glosado"),
            valor_recuperado=Sum("valor_recuperado"),
        )

        totais = qs.aggregate(
            total_glosado=Sum("valor_glosado"),
            total_recuperado=Sum("valor_recuperado"),
        )

        return Response(
            {
                "total_glosas": qs.count(),
                "valor_total_glosado": str(totais["total_glosado"] or Decimal("0.00")),
                "valor_total_recuperado": str(totais["total_recuperado"] or Decimal("0.00")),
                "por_status": list(por_status),
                "por_motivo": list(por_motivo),
                "por_unidade": list(por_unidade),
            }
        )

    @action(detail=False, methods=["get"])
    def analytics(self, request):
        qs = self.get_queryset()

        totais = qs.aggregate(
            total_glosado=Sum("valor_glosado"),
            total_recuperado=Sum("valor_recuperado"),
        )
        total_glosado = totais["total_glosado"] or Decimal("0.00")
        total_recuperado = totais["total_recuperado"] or Decimal("0.00")
        perda_liquida = total_glosado - total_recuperado
        taxa_recuperacao = (
            round(float(total_recuperado / total_glosado * 100), 2)
            if total_glosado > Decimal("0.00")
            else 0.0
        )

        motivos_pareto = list(
            qs.values("codigo_motivo", "descricao_motivo")
            .annotate(
                total_glosado=Sum("valor_glosado"),
                total_recuperado=Sum("valor_recuperado"),
                ocorrencias=Count("id"),
            )
            .order_by("-total_glosado")[:15]
        )

        opme_ranking = list(
            qs.filter(item__tipo_item="opme")
            .values("item__codigo_item", "item__descricao")
            .annotate(
                total_glosado=Sum("valor_glosado"),
                ocorrencias=Count("id"),
            )
            .order_by("-total_glosado")[:15]
        )
        for r in opme_ranking:
            r["codigo_item"] = r.pop("item__codigo_item")
            r["descricao"] = r.pop("item__descricao")

        por_operadora = list(
            qs.values("conta__convenio__nome", "conta__convenio__registro_ans")
            .annotate(
                total_glosado=Sum("valor_glosado"),
                total_recuperado=Sum("valor_recuperado"),
                ocorrencias=Count("id"),
            )
            .order_by("-total_glosado")[:15]
        )

        return Response(
            {
                "kpis": {
                    "total_glosado": str(total_glosado),
                    "total_recuperado": str(total_recuperado),
                    "perda_liquida": str(perda_liquida),
                    "taxa_recuperacao_percentual": taxa_recuperacao,
                    "total_glosas": qs.count(),
                },
                "motivos_pareto": motivos_pareto,
                "opme_ranking": opme_ranking,
                "por_operadora": por_operadora,
            }
        )

    # ------------------------------------------------------------------
    # Feature 013 — Gestão de Glosas: KPIs + drill-down Pareto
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

        # Paginação compatível com lista Python (PageNumberPagination).
        from rest_framework.pagination import PageNumberPagination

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

        # Paginação por cursor (CONST-011) — dados são lista Python,
        # usa PageNumberPagination compatível com listas.
        from rest_framework.pagination import PageNumberPagination

        paginator = PageNumberPagination()
        paginator.page_size = int(request.query_params.get("page_size", 50))
        page = paginator.paginate_queryset(contas, request, view=self)
        if page is not None:
            serializer = ContaPorMotivoSerializer(page, many=True)
            return paginator.get_paginated_response(serializer.data)

        serializer = ContaPorMotivoSerializer(contas, many=True)
        return Response(serializer.data)
