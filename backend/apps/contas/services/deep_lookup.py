"""Serviço de deep lookup para conta médica."""

from django.db.models import Prefetch

from .models import ContaMedica, ItemConta


def buscar_conta(queryset, conta_id, usuario):
    """Retorna uma conta completa com itens e procedimentos, respeitando isolamento por unidade.

    Aplica filtrar_queryset_por_unidade sobre o queryset recebido.
    """
    from config.permissions import filtrar_queryset_por_unidade

    qs = filtrar_queryset_por_unidade(queryset, usuario, "unidade")
    qs = qs.prefetch_related(
        Prefetch("itens", queryset=ItemConta.objects.select_related("procedimento")),
        "procedimentos",
    )
    return qs.get(pk=conta_id)
