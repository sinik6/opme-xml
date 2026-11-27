"""Serviço de agregação de KPIs TISS para contas médicas.

Fórmula TISS: V_pago = (V_apresentado - V_glosado) + V_recuperado
"""

from decimal import Decimal

from django.db.models import Count, Q, Sum


def agregar_kpis(queryset) -> dict:
    """Agrega KPIs sobre um queryset de ContaMedica já filtrado.

    Retorna dicionario com chaves:
        total_apresentado, total_glosado, total_recuperado,
        total_pago (fórmula TISS), qtd_contas, qtd_glosas.
    """
    agregado = queryset.aggregate(
        total_apresentado=Sum("valor_apresentado"),
        total_glosado=Sum("valor_glosado"),
        total_recuperado=Sum("valor_recuperado"),
        total_pago_raw=Sum("valor_pago"),
        qtd_contas=Count("id"),
        qtd_glosas=Count("id", filter=Q(status_conta="com_glosa")),
    )

    apresentado = agregado["total_apresentado"] or Decimal("0.00")
    glosado = agregado["total_glosado"] or Decimal("0.00")
    recuperado = agregado["total_recuperado"] or Decimal("0.00")

    # Fórmula TISS: V_pago = (V_apresentado - V_glosado) + V_recuperado
    total_pago = (apresentado - glosado) + recuperado

    return {
        "total_apresentado": apresentado,
        "total_glosado": glosado,
        "total_recuperado": recuperado,
        "total_pago": total_pago,
        "qtd_contas": agregado["qtd_contas"] or 0,
        "qtd_glosas": agregado["qtd_glosas"] or 0,
    }
