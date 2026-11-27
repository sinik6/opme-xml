"""Serviço de agregação para a aba Gestão de Glosas (Feature 013).

Fornece:
- kpis_gestao(qs) -> KPIs macro (total bruto, recuperado, liquida, qtds, % recuperacao)
- pareto_motivos(qs) -> agrupamento por codigo+motivo com indice de recuperabilidade
- contas_por_motivo(codigo_motivo, unidade_id) -> contas/itens vinculados por causa-raiz
"""

from decimal import Decimal

from django.db.models import Count, Q, Sum

from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa


def _zero_decimal() -> Decimal:
    return Decimal("0.00")


def kpis_gestao(qs) -> dict:
    """Calcula KPIs macro de gestao de glosas sobre o queryset informado.

    Estado vazio retorna zeros (nunca NaN/nulo).
    """
    agg = qs.aggregate(
        total_glosado_bruto=Sum("valor_glosado"),
        total_recuperado=Sum("valor_recuperado"),
        qtd_glosas=Count("id"),
    )

    total_glosado_bruto = agg["total_glosado_bruto"] or _zero_decimal()
    total_recuperado = agg["total_recuperado"] or _zero_decimal()
    qtd_glosas = agg["qtd_glosas"] or 0

    glosa_liquida = total_glosado_bruto - total_recuperado

    # qtd_recuperadas = glosas com valor_recuperado > 0
    qtd_recuperadas = (
        qs.filter(valor_recuperado__gt=Decimal("0.00")).distinct().count()
    )

    if total_glosado_bruto > Decimal("0.00"):
        percentual_recuperacao = round(
            float(total_recuperado / total_glosado_bruto * 100), 2
        )
    else:
        percentual_recuperacao = 0.0

    return {
        "total_glosado_bruto": str(total_glosado_bruto),
        "total_recuperado": str(total_recuperado),
        "glosa_liquida": str(glosa_liquida),
        "qtd_glosas": qtd_glosas,
        "qtd_recuperadas": qtd_recuperadas,
        "percentual_recuperacao": percentual_recuperacao,
    }


def pareto_motivos(qs) -> list[dict]:
    """Agrupa glosas por codigo_motivo + descricao_motivo, ordenado por impacto.

    Calcula qtd_ocorrencias, representatividade_percentual,
    indice_recuperabilidade_historica, valor_acumulado_glosado,
    valor_acumulado_recuperado.

    Estado vazio retorna lista vazia.
    """
    agrupado = (
        qs.values("codigo_motivo", "descricao_motivo")
        .annotate(
            qtd_ocorrencias=Count("id"),
            valor_glosado=Sum("valor_glosado"),
            valor_recuperado=Sum("valor_recuperado"),
        )
        .order_by("-valor_glosado", "codigo_motivo")
    )

    total_geral = (
        qs.aggregate(total=Sum("valor_glosado"))["total"] or Decimal("0.00")
    )

    resultado = []
    acumulado_glosado = Decimal("0.00")
    acumulado_recuperado = Decimal("0.00")

    for item in agrupado:
        vg = item["valor_glosado"] or Decimal("0.00")
        vr = item["valor_recuperado"] or Decimal("0.00")

        acumulado_glosado += vg
        acumulado_recuperado += vr

        if total_geral > Decimal("0.00"):
            representatividade = round(float(vg / total_geral * 100), 2)
        else:
            representatividade = 0.0

        if vg > Decimal("0.00"):
            indice_recuperabilidade = round(float(vr / vg * 100), 2)
        else:
            indice_recuperabilidade = 0.0

        resultado.append(
            {
                "codigo_motivo": item["codigo_motivo"],
                "descricao_motivo": item["descricao_motivo"],
                "qtd_ocorrencias": item["qtd_ocorrencias"],
                "valor_acumulado_glosado": str(acumulado_glosado),
                "valor_acumulado_recuperado": str(acumulado_recuperado),
                "representatividade_percentual": representatividade,
                "indice_recuperabilidade_historica": indice_recuperabilidade,
            }
        )

    return resultado


def contas_por_motivo(codigo_motivo: str, unidade_id) -> dict:
    """Retorna contas (e seus itens) que sofreram o dado codigo de motivo, isolado por unidade.

    Retorna dicionario com 'contas' (lista de dicts com 'itens' embutido).
    """
    glosas_qs = Glosa.objects.filter(
        codigo_motivo=codigo_motivo,
    ).filter(
        Q(conta__unidade_id=unidade_id) | Q(item__conta__unidade_id=unidade_id)
    )

    contas_ids = glosas_qs.values_list("conta_id", flat=True).distinct()

    contas_qs = (
        ContaMedica.objects.filter(id__in=contas_ids)
        .select_related("unidade", "convenio")
        .prefetch_related("itens")
        .order_by("numero_conta")
    )

    contas_data = []
    for conta in contas_qs:
        itens_qs = ItemConta.objects.filter(conta=conta).order_by("linha_origem")
        contas_data.append(
            {
                "id": str(conta.id),
                "numero_conta": conta.numero_conta,
                "numero_guia": conta.numero_guia,
                "unidade": str(conta.unidade_id),
                "unidade_nome": conta.unidade.nome,
                "convenio": str(conta.convenio_id) if conta.convenio_id else None,
                "convenio_nome": conta.convenio.nome if conta.convenio else None,
                "valor_apresentado": str(conta.valor_apresentado),
                "valor_glosado": str(conta.valor_glosado),
                "valor_recuperado": str(conta.valor_recuperado),
                "valor_pago": str(conta.valor_pago),
                "status_conta": conta.status_conta,
                "competencia": conta.competencia,
                "itens": [
                    {
                        "id": str(item.id),
                        "codigo_item": item.codigo_item,
                        "descricao": item.descricao,
                        "tipo_item": item.tipo_item,
                        "valor_total": str(item.valor_total),
                        "valor_glosado": str(item.valor_glosado),
                        "valor_recuperado": str(item.valor_recuperado),
                    }
                    for item in itens_qs
                ],
            }
        )

    return {"contas": contas_data}
