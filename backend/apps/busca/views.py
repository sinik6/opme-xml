import re
from typing import ClassVar

from django.contrib.postgres.search import (
    SearchQuery,
    SearchRank,
    SearchVector,
    TrigramSimilarity,
)
from django.db.models import F, Q
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import serializers, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.response import Response

from apps.accounts.models import Perfil
from apps.contas.models import ItemConta
from config.pagination import OpmeCursorPagination
from config.permissions import (
    IsActiveAuthenticated,
    IsFaturamentoOuAdminOrReadOnly,
    validar_acesso_unidade,
)

from .models import SinonimoBusca
from .serializers import SinonimoBuscaSerializer


class BuscaItemSerializer(serializers.ModelSerializer):
    """Serializer enxuto e sem N+1 para resultados unificados de `/api/v1/busca/`."""

    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    conta_guia = serializers.CharField(source="conta.numero_guia", read_only=True)
    unidade_nome = serializers.CharField(source="conta.unidade.nome", read_only=True)
    convenio_nome = serializers.SerializerMethodField()
    tipo_item_display = serializers.CharField(source="get_tipo_item_display", read_only=True)
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = ItemConta
        fields: ClassVar[list[str]] = [
            "id",
            "conta",
            "conta_numero",
            "conta_guia",
            "unidade_nome",
            "convenio_nome",
            "linha_origem",
            "codigo_item",
            "descricao",
            "tipo_item",
            "tipo_item_display",
            "quantidade",
            "valor_total",
            "valor_liberado",
            "valor_glosado",
            "valor_recuperado",
            "glosa_liquida",
            "data_utilizacao",
            "possivel_duplicidade",
            "registro_anvisa",
        ]

    def get_convenio_nome(self, obj: ItemConta) -> str:
        if obj.conta_id and obj.conta.convenio_id and obj.conta.convenio:
            return obj.conta.convenio.nome
        return ""


class _BuscaCursorPagination(OpmeCursorPagination):
    """Instância isolada por requisição evitando mutação de estado compartilhado."""

    ordering = ("-criado_em", "-id")


def _model_has_field(model, field_name: str) -> bool:
    return any(f.name == field_name for f in model._meta.get_fields())


class BuscaViewSet(viewsets.GenericViewSet):
    permission_classes: ClassVar = [IsActiveAuthenticated]
    serializer_class = BuscaItemSerializer

    @action(detail=False, methods=["get"])
    def itens(self, request):
        q = request.query_params.get("q", "").strip()
        if len(q) < 2:
            raise ValidationError({"q": ["Informe ao menos 2 caracteres para a busca."]})

        tipo = request.query_params.get("tipo")
        unidade = request.query_params.get("unidade")
        convenio = request.query_params.get("convenio")
        importacao = request.query_params.get("importacao")
        data_inicio = request.query_params.get("data_inicio")
        data_fim = request.query_params.get("data_fim")
        status_glosa = request.query_params.get("status_glosa")

        qs = ItemConta.objects.select_related(
            "conta__unidade", "conta__convenio", "procedimento"
        )

        user = request.user
        if user.perfil != Perfil.ADMINISTRADOR:
            qs = qs.filter(conta__unidade__in=user.unidades.all())

        if unidade not in (None, ""):
            try:
                unidade_id = int(unidade)
            except (TypeError, ValueError) as exc:
                raise ValidationError({"unidade": ["Identificador de unidade inválido."]}) from exc
            validar_acesso_unidade(user, unidade_id)
            qs = qs.filter(conta__unidade_id=unidade_id)

        if tipo:
            qs = qs.filter(tipo_item=tipo)
        if convenio not in (None, ""):
            qs = qs.filter(conta__convenio_id=convenio)
        if importacao:
            qs = qs.filter(conta__arquivo_importacao_id=importacao)
        if data_inicio:
            qs = qs.filter(
                Q(data_utilizacao__gte=data_inicio)
                | Q(data_utilizacao__isnull=True, conta__data_atendimento__gte=data_inicio)
            )
        if data_fim:
            qs = qs.filter(
                Q(data_utilizacao__lte=data_fim)
                | Q(data_utilizacao__isnull=True, conta__data_atendimento__lte=data_fim)
            )
        if status_glosa:
            qs = qs.filter(glosas__status=status_glosa).distinct()

        matched_qs = None
        tipo_busca = "fulltext_trigram"

        # 1. Busca exata por código
        if q.isdigit() or (len(q) >= 6 and q.replace(".", "").replace("-", "").isdigit()):
            exact = qs.filter(codigo_item__iexact=q)
            if exact.exists():
                matched_qs = exact
                tipo_busca = "codigo_exato"

        # 2. Busca por prefixo de código
        if matched_qs is None:
            prefix = qs.filter(codigo_item__istartswith=q)
            if prefix.exists():
                matched_qs = prefix
                tipo_busca = "prefixo_codigo"

        # 3. Busca full-text PostgreSQL (SearchVectorField GIN) + trigram
        if matched_qs is None:
            q_expandido = self._expandir_sinonimos(q)
            q_norm = q_expandido.upper()
            search_query = SearchQuery(q_expandido, config="portuguese", search_type="websearch")

            if _model_has_field(ItemConta, "search_vector"):
                matched_qs = qs.annotate(
                    rank=SearchRank(F("search_vector"), search_query),
                    similarity=TrigramSimilarity("descricao_normalizada", q_norm),
                ).filter(
                    Q(search_vector=search_query)
                    | Q(rank__gte=0.05)
                    | Q(similarity__gte=0.25)
                    | Q(descricao_normalizada__icontains=q_norm)
                )
            else:
                vector = SearchVector(
                    "descricao_normalizada",
                    "codigo_item",
                    "registro_anvisa",
                    "lote",
                    "fabricante",
                    config="portuguese",
                )
                matched_qs = qs.annotate(
                    rank=SearchRank(vector, search_query),
                    similarity=TrigramSimilarity("descricao_normalizada", q_norm),
                ).filter(
                    Q(rank__gte=0.05)
                    | Q(similarity__gte=0.25)
                    | Q(descricao_normalizada__icontains=q_norm)
                )

        total = matched_qs.count()
        paginator = _BuscaCursorPagination()
        page = paginator.paginate_queryset(matched_qs, request, view=self)
        items_to_serialize = page if page is not None else matched_qs.order_by("-criado_em", "-id")[:50]
        serialized = BuscaItemSerializer(items_to_serialize, many=True).data

        return Response(
            {
                "next": paginator.get_next_link() if page is not None else None,
                "previous": paginator.get_previous_link() if page is not None else None,
                "tipo_busca": tipo_busca,
                "total": total,
                "results": serialized,
            }
        )

    def _expandir_sinonimos(self, query: str) -> str:
        sinonimos = SinonimoBusca.objects.filter(ativo=True).only("termo", "expansao")
        expanded = query
        for s in sinonimos:
            pattern = rf"\b{re.escape(s.termo)}\b"
            if re.search(pattern, expanded, flags=re.IGNORECASE):
                expanded = re.sub(pattern, s.expansao, expanded, flags=re.IGNORECASE)
        return expanded


class SinonimoBuscaViewSet(viewsets.ModelViewSet):
    queryset = SinonimoBusca.objects.all()
    serializer_class = SinonimoBuscaSerializer
    permission_classes: ClassVar = [IsFaturamentoOuAdminOrReadOnly]
    filter_backends: ClassVar = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields: ClassVar = ["ativo"]
    search_fields: ClassVar = ["termo", "expansao"]
    ordering_fields: ClassVar = ["termo", "criado_em", "id"]
    ordering: ClassVar = ["termo", "-id"]
