import logging
import math
from collections.abc import Sequence
from datetime import date, timedelta
from decimal import Decimal

from django.db import transaction

from apps.contas.models import ContaMedica
from apps.pagamentos.models import (
    OrigemPrevisao,
    Pagamento,
    PrevisaoPagamento,
    VelocidadePagamentoOperadora,
)

logger = logging.getLogger(__name__)


def calcular_velocidade_operadora(
    unidade_id: int,
    convenio_id: int,
    dias_historico: int = 180,
) -> VelocidadePagamentoOperadora:
    """
    Computa o Prazo Médio de Recebimento (PMR) histórico para a operadora nos últimos N dias,
    utilizando a Mediana Interquartil (IQR) para aparar distorções e outliers.
    """
    data_limite = date.today() - timedelta(days=dias_historico)

    # Busca pagamentos com suas contas vinculadas no período
    pagamentos = (
        Pagamento.objects.filter(
            conta__unidade_id=unidade_id,
            conta__convenio_id=convenio_id,
            data_pagamento__gte=data_limite,
            conta__data_atendimento__isnull=False,
        )
        .select_related("conta")
        .order_by("data_pagamento")
    )

    deltas: list[int] = []
    for pag in pagamentos:
        dt_inicio = pag.conta.data_atendimento
        if dt_inicio and pag.data_pagamento >= dt_inicio:
            delta = (pag.data_pagamento - dt_inicio).days
            deltas.append(delta)

    if not deltas:
        # Cria ou obtém com valores padrão regulatórios de 60 dias
        obj, _ = VelocidadePagamentoOperadora.objects.get_or_create(
            unidade_id=unidade_id,
            convenio_id=convenio_id,
            defaults={
                "lag_medio_dias": Decimal("60.00"),
                "lag_mediano_dias": 60,
                "desvio_padrao_dias": Decimal("0.00"),
                "total_amostras": 0,
                "percentil_25_dias": 45,
                "percentil_75_dias": 90,
            },
        )
        return obj

    deltas.sort()
    n = len(deltas)

    # Cálculo dos percentis 25 e 75
    p25_idx = int(math.floor(0.25 * n))
    p75_idx = int(math.floor(0.75 * n))
    p25 = deltas[min(p25_idx, n - 1)]
    p75 = deltas[min(p75_idx, n - 1)]

    # Aparamento Interquartil (IQR)
    iqr = p75 - p25
    limite_inf = max(0, p25 - int(1.5 * iqr))
    limite_sup = p75 + int(1.5 * iqr)

    deltas_filtrados = [d for d in deltas if limite_inf <= d <= limite_sup]
    if not deltas_filtrados:
        deltas_filtrados = deltas

    # Mediana e média
    m_len = len(deltas_filtrados)
    if m_len % 2 == 1:
        mediana = deltas_filtrados[m_len // 2]
    else:
        mediana = int(
            round((deltas_filtrados[(m_len // 2) - 1] + deltas_filtrados[m_len // 2]) / 2)
        )

    media = Decimal(str(round(sum(deltas_filtrados) / m_len, 2)))

    # Desvio padrão
    variancia = sum((float(x) - float(media)) ** 2 for x in deltas_filtrados) / m_len
    desvio = Decimal(str(round(math.sqrt(variancia), 2)))

    with transaction.atomic():
        obj, _ = VelocidadePagamentoOperadora.objects.update_or_create(
            unidade_id=unidade_id,
            convenio_id=convenio_id,
            defaults={
                "lag_medio_dias": media,
                "lag_mediano_dias": max(1, mediana),
                "desvio_padrao_dias": desvio,
                "total_amostras": n,
                "percentil_25_dias": p25,
                "percentil_75_dias": p75,
            },
        )

    return obj


def projetar_previsoes_para_contas(
    conta_ids: Sequence[str],
    override_lag_dias: int | None = None,
) -> list[PrevisaoPagamento]:
    """
    Gera previsões de pagamento automáticas para contas faturadas com saldo em aberto.
    Se override_lag_dias for informado (ex: pelo usuário no upload em lote), usa este valor;
    caso contrário, utiliza o lag mediano histórico da operadora (ou 60 dias como fallback).
    """
    if not conta_ids:
        return []

    contas = ContaMedica.objects.filter(id__in=conta_ids).select_related("convenio", "unidade")
    previsoes_geradas: list[PrevisaoPagamento] = []

    # Cache de velocidades calculadas
    cache_velocidades: dict[tuple[int, int | None], int] = {}

    for conta in contas:
        # Se conta já foi totalmente paga ou cancelada, não precisa de previsão
        saldo_a_receber = (
            (conta.valor_apresentado or Decimal("0.00"))
            - (conta.valor_pago or Decimal("0.00"))
            - (conta.valor_glosado or Decimal("0.00"))
        )
        if saldo_a_receber <= Decimal("0.00"):
            continue

        if override_lag_dias is not None and override_lag_dias > 0:
            dias_aplicados = override_lag_dias
            origem = OrigemPrevisao.OVERRIDE_IMPORTACAO
        else:
            chave = (conta.unidade_id, conta.convenio_id)
            if chave not in cache_velocidades:
                if conta.convenio_id:
                    vel = VelocidadePagamentoOperadora.objects.filter(
                        unidade_id=conta.unidade_id,
                        convenio_id=conta.convenio_id,
                    ).first()
                    cache_velocidades[chave] = vel.lag_mediano_dias if vel else 60
                else:
                    cache_velocidades[chave] = 60
            dias_aplicados = cache_velocidades[chave]
            origem = OrigemPrevisao.MOTOR_VELOCITY

        dt_base = conta.data_atendimento or conta.data_envio or date.today()
        dt_prevista = dt_base + timedelta(days=dias_aplicados)

        previsao, _ = PrevisaoPagamento.objects.update_or_create(
            conta=conta,
            realizada=False,
            defaults={
                "data_prevista": dt_prevista,
                "valor_previsto": saldo_a_receber,
                "descricao": f"Projeção automática ({dias_aplicados} dias lag)",
                "origem": origem,
                "dias_lag_aplicados": dias_aplicados,
            },
        )
        previsoes_geradas.append(previsao)

    return previsoes_geradas
