from decimal import Decimal, InvalidOperation

from django.db import transaction
from django.db.models import Case, Count, Q, Sum, Value, IntegerField, When
from django.http import Http404
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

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

from .models import ClassificacaoOrigem, ContaMedica, ItemConta, Procedimento, TipoItem
from .serializers import (
    ContaMedicaListSerializer,
    ContaMedicaSerializer,
    ItemContaListSerializer,
    ItemContaSerializer,
    ProcedimentoSerializer,
)
from .filters import ContaFiltro
from .services.parser_competencia import competencia_range, normalizar_competencia
from .services.aggregacao_tiss import agregar_kpis


def _parse_decimal_param(raw_value: str, param_name: str) -> Decimal:
    try:
        return Decimal(raw_value)
    except (InvalidOperation, TypeError, ValueError) as exc:
        raise serializers.ValidationError(
            {param_name: "Valor decimal inválido."}
        ) from exc


class ContaMedicaViewSet(viewsets.ReadOnlyModelViewSet):
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = ContaMedica.objects.select_related(
        "unidade", "convenio", "arquivo_importacao"
    ).prefetch_related("itens", "procedimentos")
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_class = ContaFiltro
    search_fields = ("numero_conta", "numero_guia", "paciente_ref")
    ordering_fields = ("data_atendimento", "valor_apresentado", "valor_glosado", "criado_em")
    ordering = ("-criado_em", "-id")

    def get_serializer_class(self):
        if self.action == "list" and self.request.query_params.get("numero_conta"):
            return ContaMedicaSerializer
        if self.action == "list":
            return ContaMedicaListSerializer
        return ContaMedicaSerializer

    def get_serializer_context(self):
        context = super().get_serializer_context()
        categoria = self.request.query_params.get("categoria")
        if categoria:
            context["categoria"] = categoria.strip().lower()
        return context

    def filter_queryset(self, queryset):
        # Rejeita o status depreciado 'nao_recebida' (AC-012-06)
        status = self.request.query_params.get("status")
        if status and status.strip().lower() == "nao_recebida":
            raise ValidationError({"status": "Status 'nao_recebida' nao e uma opcao valida."})
        return super().filter_queryset(queryset)

    def list(self, request, *args, **kwargs):
        queryset = self.filter_queryset(self.get_queryset())

        # Agregacao dos KPIs sobre o recorte filtrado (INV-02 / AC-012-02)
        totais = agregar_kpis(queryset)

        # Retornar TODOS os resultados sem paginacao quando ?all=true (exigencia de
        # vizualizacao completa: so muda os cards ao pesquisar/filtrar).
        if request.query_params.get("all", "").strip().lower() in ("1", "true", "sim"):
            serializer = self.get_serializer(queryset, many=True)
            return Response(
                {
                    "results": serializer.data,
                    "totais": totais,
                    "agregado": totais,
                    "next_cursor": None,
                    "has_more": False,
                    "all": True,
                }
            )

        page = self.paginate_queryset(queryset)
        if page is not None:
            serializer = self.get_serializer(page, many=True)
            response = self.get_paginated_response(serializer.data)
            response.data["totais"] = totais
            response.data["agregado"] = totais  # retrocompatibilidade (Feature 015)
            return response

        serializer = self.get_serializer(queryset, many=True)
        return Response(
            {"results": serializer.data, "totais": totais, "agregado": totais}
        )

    def get_queryset(self):
        base_qs = ContaMedica.objects.select_related(
            "unidade", "convenio", "arquivo_importacao"
        )

        # Prefetch itens quando deep lookup ou filtro de categoria esta ativo
        if self.request.query_params.get("numero_conta") or self.request.query_params.get(
            "categoria"
        ):
            base_qs = base_qs.prefetch_related("itens__conta", "procedimentos")

        qs = filtrar_queryset_por_unidade(base_qs, self.request.user, "unidade")

        unidade_id = self.request.query_params.get("unidade_id")
        if unidade_id:
            qs = qs.filter(unidade_id=unidade_id)

        # Filtro de competencia (normaliza MM/AAAA e filtra data_atendimento)
        competencia = self.request.query_params.get("competencia")
        if competencia:
            try:
                inicio, fim = competencia_range(competencia)
                qs = qs.filter(data_atendimento__range=(inicio, fim))
            except ValueError:
                qs = qs.none()

        data_inicio = self.request.query_params.get("data_inicio")
        data_fim = self.request.query_params.get("data_fim")
        if data_inicio:
            qs = qs.filter(data_atendimento__gte=data_inicio)
        if data_fim:
            qs = qs.filter(data_atendimento__lte=data_fim)

        return qs

    @action(detail=True, methods=["get"])
    def resumo(self, request, pk=None):
        conta = self.get_object()
        itens = conta.itens.all()

        por_tipo = itens.values("tipo_item").annotate(
            total=Sum("valor_total"),
            glosado=Sum("valor_glosado"),
            liberado=Sum("valor_liberado"),
            recuperado=Sum("valor_recuperado"),
            count=Sum("quantidade"),
        )

        return Response(
            {
                "conta": ContaMedicaListSerializer(conta).data,
                "por_tipo_item": list(por_tipo),
                "total_itens": itens.count(),
            }
        )

    @action(detail=True, methods=["post"], url_path=r"itens/(?P<item_id>[0-9a-fA-F-]+)/categoria")
    def categoria_item(self, request, pk=None, item_id=None):
        conta = self.get_object()
        try:
            item = conta.itens.get(pk=item_id)
        except ItemConta.DoesNotExist:
            raise Http404("Item não encontrado nesta conta.")

        # Isolamento por unidade: usuário só acessa itens de unidades às quais
        # está vinculado (CONST-012), mesmo sendo administrador operacional.
        if not request.user.unidades.filter(id=conta.unidade_id).exists():
            from rest_framework.exceptions import PermissionDenied

            raise PermissionDenied("Sem permissão para esta unidade.")

        tipo_solicitado = request.data.get("tipo_item")
        if tipo_solicitado == "opme":
            novo_tipo = TipoItem.OPME
        elif tipo_solicitado in ("nao_opme", "demais"):
            novo_tipo = TipoItem.MATERIAL_COMUM
        elif tipo_solicitado in dict(TipoItem.choices):
            novo_tipo = tipo_solicitado
        else:
            raise serializers.ValidationError({"tipo_item": "Tipo inválido."})

        with transaction.atomic():
            item.tipo_item = novo_tipo
            item.classificacao_origem = ClassificacaoOrigem.MANUAL
            item.classificacao_score = 100
            item.classificacao_motivo = "Dicionário dinâmico / categoria"
            item._history_user = request.user
            item.save(
                update_fields=[
                    "tipo_item",
                    "classificacao_origem",
                    "classificacao_score",
                    "classificacao_motivo",
                    "atualizado_em",
                ]
            )

            # Persiste regra no dicionário dinâmico (efeito colateral AC-016-01)
            from apps.catalogo.services import registrar_regra_dicionario

            registrar_regra_dicionario(
                item=item,
                tipo_item=novo_tipo,
                usuario=request.user,
                unidade_id=getattr(conta, "unidade_id", None),
            )

        return Response(ItemContaSerializer(item).data)

    @action(detail=False, methods=["get"], url_path="parser-competencia")
    def parser_competencia(self, request):
        """GET /api/v1/contas/parser-competencia/?texto=... -> {competencia, inicio, fim}."""
        texto = request.query_params.get("texto")
        if not texto:
            return Response(
                {"detail": "Parametro 'texto' e obrigatorio."},
                status=status.HTTP_422_UNPROCESSABLE_ENTITY,
            )
        try:
            competencia = normalizar_competencia(texto)
            inicio, fim = competencia_range(texto)
        except ValueError:
            return Response(
                {"detail": f"Competencia invalida: {texto}"},
                status=status.HTTP_422_UNPROCESSABLE_ENTITY,
            )
        return Response(
            {
                "competencia": competencia,
                "inicio": inicio.isoformat(),
                "fim": fim.isoformat(),
            }
        )


class ProcedimentoViewSet(viewsets.ReadOnlyModelViewSet):
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = Procedimento.objects.select_related("conta__unidade", "conta__convenio").all()
    serializer_class = ProcedimentoSerializer
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("conta", "conta__unidade", "conta__convenio")
    search_fields = ("codigo_tuss", "descricao")
    ordering_fields = ("data_realizacao", "valor", "criado_em")
    ordering = ("-criado_em", "-id")

    def get_queryset(self):
        qs = filtrar_queryset_por_unidade(
            self.queryset, self.request.user, "conta__unidade"
        )

        unidade = self.request.query_params.get("unidade")
        if unidade:
            qs = qs.filter(conta__unidade_id=unidade)

        convenio = self.request.query_params.get("convenio")
        if convenio:
            qs = qs.filter(conta__convenio_id=convenio)

        return qs


class ItemContaViewSet(viewsets.ReadOnlyModelViewSet):
    lookup_value_regex = r"[0-9a-fA-F-]{32,36}"
    queryset = ItemConta.objects.select_related(
        "conta__unidade", "conta__convenio", "procedimento"
    ).all()
    permission_classes = (IsAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = (
        "conta",
        "conta__unidade",
        "conta__convenio",
        "tipo_item",
        "classificacao_origem",
        "possivel_duplicidade",
    )
    search_fields = (
        "codigo_item",
        "descricao",
        "descricao_normalizada",
        "registro_anvisa",
        "lote",
        "fabricante",
    )
    ordering_fields = (
        "linha_origem",
        "data_utilizacao",
        "valor_total",
        "valor_glosado",
        "criado_em",
    )
    ordering = ("linha_origem", "-id")

    def get_serializer_class(self):
        if self.action == "list":
            return ItemContaListSerializer
        return ItemContaSerializer

    def get_queryset(self):
        qs = filtrar_queryset_por_unidade(
            self.queryset, self.request.user, "conta__unidade"
        )

        unidade = self.request.query_params.get("unidade")
        if unidade:
            qs = qs.filter(conta__unidade_id=unidade)

        convenio = self.request.query_params.get("convenio")
        if convenio:
            qs = qs.filter(conta__convenio_id=convenio)

        valor_min = self.request.query_params.get("valor_min")
        valor_max = self.request.query_params.get("valor_max")
        if valor_min:
            qs = qs.filter(valor_total__gte=_parse_decimal_param(valor_min, "valor_min"))
        if valor_max:
            qs = qs.filter(valor_total__lte=_parse_decimal_param(valor_max, "valor_max"))

        # Ordenação OPME-first: itens tipo_item=OPME aparecem primeiro (INV-10 / AC-016-03)
        qs = qs.annotate(
            opme_first=Case(
                When(tipo_item=TipoItem.OPME, then=Value(0)),
                default=Value(1),
                output_field=IntegerField(),
            )
        ).order_by("opme_first", "linha_origem", "-id")

        return qs

    @action(detail=True, methods=["patch"])
    def reclassificar(self, request, pk=None):
        item = self.get_object()
        validar_acesso_unidade(request.user, item.conta.unidade_id)

        novo_tipo = request.data.get("tipo_item")
        motivo = request.data.get("motivo", "")

        if novo_tipo not in dict(TipoItem.choices):
            raise serializers.ValidationError({"tipo_item": "Tipo de item inválido."})

        with transaction.atomic():
            locked_item = ItemConta.objects.select_for_update().select_related(
                "conta__unidade", "conta__convenio", "procedimento"
            ).get(pk=item.pk)
            locked_item.tipo_item = novo_tipo
            locked_item.classificacao_origem = ClassificacaoOrigem.MANUAL
            locked_item.classificacao_score = 100
            locked_item.classificacao_motivo = f"Reclassificação manual: {motivo}"
            locked_item._history_user = request.user
            locked_item.save(
                update_fields=[
                    "tipo_item",
                    "classificacao_origem",
                    "classificacao_score",
                    "classificacao_motivo",
                    "atualizado_em",
                ]
            )

        return Response(ItemContaSerializer(locked_item).data)
