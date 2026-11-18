from decimal import ROUND_HALF_UP, Decimal

from django.db.models import Count, DateField, F, Q, Sum, Value
from django.db.models.functions import Cast, Coalesce, TruncMonth
from drf_spectacular.utils import OpenApiParameter, OpenApiTypes, extend_schema
from rest_framework import serializers
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import Perfil
from apps.contas.models import ContaMedica
from apps.glosas.models import Glosa
from config.permissions import IsActiveAuthenticated, validar_acesso_unidade


class _GlosaMesItemSerializer(serializers.Serializer):
    mes = serializers.CharField()
    valor = serializers.CharField()


class _GlosaMotivoItemSerializer(serializers.Serializer):
    codigo = serializers.CharField()
    descricao = serializers.CharField()
    valor = serializers.CharField()
    percentual = serializers.FloatField()


class _GlosaNomeValorItemSerializer(serializers.Serializer):
    nome = serializers.CharField()
    valor = serializers.CharField()


class DashboardResumoOutputSerializer(serializers.Serializer):
    valor_apresentado = serializers.CharField()
    valor_glosado = serializers.CharField()
    valor_recuperado = serializers.CharField()
    valor_pago = serializers.CharField()
    percentual_glosa = serializers.FloatField()
    percentual_recuperacao = serializers.FloatField()
    total_contas = serializers.IntegerField()
    total_glosas = serializers.IntegerField()
    glosa_por_mes = _GlosaMesItemSerializer(many=True)
    glosa_por_motivo = _GlosaMotivoItemSerializer(many=True)
    glosa_por_convenio = _GlosaNomeValorItemSerializer(many=True)
    glosa_por_unidade = _GlosaNomeValorItemSerializer(many=True)


def _fmt_money(val: Decimal | None) -> str:
    d = (val or Decimal("0.00")).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
    return f"{d:.2f}"


def _calc_percent(numerator: Decimal, denominator: Decimal) -> float:
    if denominator <= Decimal("0.00"):
        return 0.0
    pct = (numerator / denominator * Decimal(100)).quantize(
        Decimal("0.01"), rounding=ROUND_HALF_UP
    )
    return float(pct)


class DashboardResumoView(APIView):
    """Retorna KPIs financeiros e séries analíticas agregadas do Dashboard."""

    permission_classes = [IsActiveAuthenticated]  # noqa: RUF012
    serializer_class = DashboardResumoOutputSerializer

    @extend_schema(
        parameters=[
            OpenApiParameter(
                name="unidade",
                type=OpenApiTypes.INT,
                location=OpenApiParameter.QUERY,
                required=False,
                description="Filtra os indicadores para uma unidade específica permitida ao usuário.",
            ),
            OpenApiParameter(
                name="convenio",
                type=OpenApiTypes.INT,
                location=OpenApiParameter.QUERY,
                required=False,
                description="Filtra os indicadores por convênio.",
            ),
            OpenApiParameter(
                name="data_inicio",
                type=OpenApiTypes.DATE,
                location=OpenApiParameter.QUERY,
                required=False,
                description="Data inicial de atendimento (YYYY-MM-DD).",
            ),
            OpenApiParameter(
                name="data_fim",
                type=OpenApiTypes.DATE,
                location=OpenApiParameter.QUERY,
                required=False,
                description="Data final de atendimento (YYYY-MM-DD).",
            ),
        ],
        responses={200: DashboardResumoOutputSerializer},
    )
    def get(self, request):
        user = request.user
        unidade_param = request.query_params.get("unidade")
        convenio_param = request.query_params.get("convenio")
        data_inicio = request.query_params.get("data_inicio")
        data_fim = request.query_params.get("data_fim")

        contas_qs = ContaMedica.objects.all()
        glosas_qs = Glosa.objects.all()

        if user.perfil != Perfil.ADMINISTRADOR:
            unidades_user = user.unidades.all()
            contas_qs = contas_qs.filter(unidade__in=unidades_user)
            glosas_qs = glosas_qs.filter(
                Q(conta__unidade__in=unidades_user)
                | Q(conta__isnull=True, item__conta__unidade__in=unidades_user)
            )

        if unidade_param not in (None, ""):
            try:
                unidade_id = int(unidade_param)
            except (TypeError, ValueError) as exc:
                raise ValidationError({"unidade": ["Identificador de unidade inválido."]}) from exc

            validar_acesso_unidade(user, unidade_id)
            contas_qs = contas_qs.filter(unidade_id=unidade_id)
            glosas_qs = glosas_qs.filter(
                Q(conta__unidade_id=unidade_id)
                | Q(conta__isnull=True, item__conta__unidade_id=unidade_id)
            )

        if convenio_param not in (None, ""):
            try:
                convenio_id = int(convenio_param)
            except (TypeError, ValueError) as exc:
                raise ValidationError({"convenio": ["Identificador de convênio inválido."]}) from exc
            contas_qs = contas_qs.filter(convenio_id=convenio_id)
            glosas_qs = glosas_qs.filter(
                Q(conta__convenio_id=convenio_id)
                | Q(conta__isnull=True, item__conta__convenio_id=convenio_id)
            )

        if data_inicio:
            contas_qs = contas_qs.filter(data_atendimento__gte=data_inicio)
            glosas_qs = glosas_qs.filter(
                Q(data_glosa__gte=data_inicio)
                | Q(data_glosa__isnull=True, conta__data_atendimento__gte=data_inicio)
            )
        if data_fim:
            contas_qs = contas_qs.filter(data_atendimento__lte=data_fim)
            glosas_qs = glosas_qs.filter(
                Q(data_glosa__lte=data_fim)
                | Q(data_glosa__isnull=True, conta__data_atendimento__lte=data_fim)
            )

        kpis = contas_qs.aggregate(
            total_contas=Count("id"),
            valor_apresentado=Coalesce(Sum("valor_apresentado"), Decimal("0.00")),
            valor_glosado=Coalesce(Sum("valor_glosado"), Decimal("0.00")),
            valor_recuperado=Coalesce(Sum("valor_recuperado"), Decimal("0.00")),
            valor_pago=Coalesce(Sum("valor_pago"), Decimal("0.00")),
        )

        valor_apresentado: Decimal = kpis["valor_apresentado"]
        valor_glosado: Decimal = kpis["valor_glosado"]
        valor_recuperado: Decimal = kpis["valor_recuperado"]
        valor_pago: Decimal = kpis["valor_pago"]
        total_contas: int = kpis["total_contas"]

        glosas_stats = glosas_qs.aggregate(
            total_glosas=Count("id"),
            soma_glosas=Coalesce(Sum("valor_glosado"), Decimal("0.00")),
        )
        total_glosas: int = glosas_stats["total_glosas"]
        soma_glosas: Decimal = glosas_stats["soma_glosas"]

        # Série 1: Glosa por mês (YYYY-MM)
        if total_glosas > 0:
            mes_rows = (
                glosas_qs.annotate(
                    ref_date=Coalesce(
                        "data_glosa",
                        "conta__data_atendimento",
                        "item__conta__data_atendimento",
                        Cast("criado_em", output_field=DateField()),
                    )
                )
                .annotate(mes_trunc=TruncMonth("ref_date"))
                .values("mes_trunc")
                .annotate(total=Coalesce(Sum("valor_glosado"), Decimal("0.00")))
                .order_by("mes_trunc")
            )
        else:
            mes_rows = (
                contas_qs.filter(valor_glosado__gt=0)
                .annotate(
                    ref_date=Coalesce(
                        "data_atendimento",
                        Cast("criado_em", output_field=DateField()),
                    )
                )
                .annotate(mes_trunc=TruncMonth("ref_date"))
                .values("mes_trunc")
                .annotate(total=Coalesce(Sum("valor_glosado"), Decimal("0.00")))
                .order_by("mes_trunc")
            )

        glosa_por_mes = [
            {
                "mes": row["mes_trunc"].strftime("%Y-%m") if row["mes_trunc"] else "N/A",
                "valor": _fmt_money(row["total"]),
            }
            for row in mes_rows
        ]

        # Série 2: Glosa por motivo (Top 10)
        denom_motivo = soma_glosas if soma_glosas > Decimal("0.00") else valor_glosado
        motivo_rows = (
            glosas_qs.annotate(
                cod_ref=Coalesce("motivo__codigo", "codigo_motivo", Value("9999")),
                desc_ref=Coalesce(
                    "motivo__descricao", "descricao_motivo", Value("Motivo não especificado")
                ),
            )
            .values("cod_ref", "desc_ref")
            .annotate(total=Coalesce(Sum("valor_glosado"), Decimal("0.00")))
            .order_by("-total", "cod_ref")[:10]
        )
        glosa_por_motivo = [
            {
                "codigo": row["cod_ref"] or "9999",
                "descricao": row["desc_ref"] or "Motivo não especificado",
                "valor": _fmt_money(row["total"]),
                "percentual": _calc_percent(row["total"], denom_motivo),
            }
            for row in motivo_rows
        ]

        # Série 3: Glosa por convênio (Top 10)
        convenio_rows = (
            contas_qs.filter(valor_glosado__gt=0)
            .annotate(conv_nome=Coalesce("convenio__nome", Value("Sem Convênio")))
            .values("conv_nome")
            .annotate(total=Coalesce(Sum("valor_glosado"), Decimal("0.00")))
            .order_by("-total", "conv_nome")[:10]
        )
        glosa_por_convenio = [
            {
                "nome": row["conv_nome"],
                "valor": _fmt_money(row["total"]),
            }
            for row in convenio_rows
        ]

        # Série 4: Glosa por unidade
        unidade_rows = (
            contas_qs.filter(valor_glosado__gt=0)
            .annotate(unid_nome=F("unidade__nome"))
            .values("unid_nome")
            .annotate(total=Coalesce(Sum("valor_glosado"), Decimal("0.00")))
            .order_by("-total", "unid_nome")
        )
        glosa_por_unidade = [
            {
                "nome": row["unid_nome"],
                "valor": _fmt_money(row["total"]),
            }
            for row in unidade_rows
        ]

        payload = {
            "valor_apresentado": _fmt_money(valor_apresentado),
            "valor_glosado": _fmt_money(valor_glosado),
            "valor_recuperado": _fmt_money(valor_recuperado),
            "valor_pago": _fmt_money(valor_pago),
            "percentual_glosa": _calc_percent(valor_glosado, valor_apresentado),
            "percentual_recuperacao": _calc_percent(valor_recuperado, valor_glosado),
            "total_contas": total_contas,
            "total_glosas": total_glosas,
            "glosa_por_mes": glosa_por_mes,
            "glosa_por_motivo": glosa_por_motivo,
            "glosa_por_convenio": glosa_por_convenio,
            "glosa_por_unidade": glosa_por_unidade,
        }
        return Response(payload)


dashboard_resumo = DashboardResumoView.as_view()
