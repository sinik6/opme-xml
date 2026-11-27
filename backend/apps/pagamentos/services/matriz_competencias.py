"""Serviço de agregação da Matriz de Competências do convênio Serpram (Feature 017).

Agrega ContaMedica por competência (MM/AAAA de ``data_atendimento``),
com isolamento estrito por ``unidade_id`` e filtro por convênio Serpram,
sem vazamento de outros convênios/unidades. Todos os valores monetários
são ``Decimal`` (sem float).
"""

import os
from decimal import Decimal
from typing import Optional, Union

from django.conf import settings
from django.db.models import Count, Q, Sum
from django.db.models.functions import ExtractMonth, ExtractYear

from apps.contas.models import ContaMedica


def convenio_padrao_serpram() -> str:
    """Nome do convênio padrão do escopo Serpram.

    Configurável via variável de ambiente ``CONVENIO_PADRAO_SERRAM`` (ou
    setting Django homônimo), com default ``serpram``.
    """
    configurado = getattr(settings, "CONVENIO_PADRAO_SERRAM", None)
    if configurado:
        return str(configurado)
    return os.getenv("CONVENIO_PADRAO_SERRAM", "serpram")


def montar_matriz_competencias(
    unidade_id: Optional[Union[int, str]], convenio: Optional[str] = None
) -> list[dict]:
    """Agrega contas médicas por competência (MM/AAAA) no escopo Serpram.

    Retorna lista ordenada crescentemente por ano/mês com:
        competencia, volume_faturado, volume_pago, qtd_glosas, valor_glosas

    Regras de negócio (RN-017-01 a 05):
      - competência derivada de ContaMedica.data_atendimento (mês/ano);
      - ordem contínua crescente (Mês 1, Mês 2, ...);
      - volume faturado = volume pago no escopo Serpram;
      - qtd_glosas = contas com valor_glosado > 0;
      - valor_glosas = soma dos valor_glosado da competência.
    """
    if convenio is None:
        convenio = convenio_padrao_serpram()

    if unidade_id is None:
        return []

    qs = (
        ContaMedica.objects.filter(
            unidade_id=unidade_id,
            convenio__nome__iexact=convenio,
            data_atendimento__isnull=False,
        )
        .annotate(ano=ExtractYear("data_atendimento"), mes=ExtractMonth("data_atendimento"))
        .values("ano", "mes")
        .annotate(
            volume_faturado=Sum("valor_apresentado"),
            volume_pago=Sum("valor_pago"),
            qtd_glosas=Count("id", filter=Q(valor_glosado__gt=0)),
            valor_glosas=Sum("valor_glosado"),
        )
        .order_by("ano", "mes")
    )

    matriz: list[dict] = []
    for linha in qs:
        ano = int(linha["ano"])
        mes = int(linha["mes"])
        competencia = f"{mes:02d}/{ano}"
        volume_faturado = linha["volume_faturado"] or Decimal("0.00")
        volume_pago = linha["volume_pago"] or Decimal("0.00")
        valor_glosas = linha["valor_glosas"] or Decimal("0.00")
        matriz.append(
            {
                "competencia": competencia,
                "volume_faturado": volume_faturado,
                "volume_pago": volume_pago,
                "qtd_glosas": int(linha["qtd_glosas"] or 0),
                "valor_glosas": valor_glosas,
            }
        )
    return matriz


# Alias compatível com o nome da tarefa T017-01.
matriz_competencias = montar_matriz_competencias
