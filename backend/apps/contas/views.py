from decimal import Decimal, InvalidOperation

from django.db import transaction
from django.db.models import Sum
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
    filterset_fields = ("unidade", "convenio", "status_conta", "arquivo_importacao")
    search_fields = ("numero_conta", "numero_guia", "paciente_ref")
    ordering_fields = ("data_atendimento", "valor_apresentado", "valor_glosado", "criado_em")
    ordering = ("-criado_em", "-id")

    def get_serializer_class(self):
        if self.action == "list":
            return ContaMedicaListSerializer
        return ContaMedicaSerializer

    def get_queryset(self):
        base_qs = ContaMedica.objects.select_related(
            "unidade", "convenio", "arquivo_importacao"
        )
        if self.action != "list":
            base_qs = base_qs.prefetch_related("itens__conta", "procedimentos")

        qs = filtrar_queryset_por_unidade(base_qs, self.request.user, "unidade")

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

            # Persiste regra no catálogo com origem dicionario_usuario
            from apps.catalogo.models import RegraClassificacao, TipoRegra
            RegraClassificacao.objects.update_or_create(
                padrao=item.codigo_item,
                defaults={
                    "tipo_regra": TipoRegra.CODIGO_EXATO,
                    "tipo_resultado": novo_tipo,
                    "prioridade": 100,
                    "ativo": True,
                },
            )

        return Response(ItemContaSerializer(item).data)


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
