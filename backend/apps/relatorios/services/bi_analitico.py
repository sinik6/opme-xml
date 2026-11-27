"""
Serviço de BI Analítico - Feature 014.
Implementa rankings, contas glosadas, métricas e geração de relatório mestre.
"""
from decimal import Decimal, ROUND_HALF_UP

from django.db.models import Count, Q, Sum
from django.utils import timezone

from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa


def _zero_decimal() -> Decimal:
    return Decimal("0.00")


def _pct(part: Decimal, total: Decimal) -> Decimal:
    """Percentual com divisão por zero -> 0."""
    if total is None or total <= 0:
        return Decimal("0.00")
    return (part * Decimal("100") / total).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def _aplicar_escopo_unidade(qs, unidade_id, lookup="conta__unidade_id"):
    if unidade_id is not None:
        return qs.filter(**{lookup: unidade_id})
    return qs


def _aplicar_competencia(qs, competencia, lookup="conta__competencia"):
    """Filtra por competencia no formato MM/AAAA."""
    if competencia:
        return qs.filter(**{lookup: competencia})
    return qs


def _aplicar_periodo(qs, data_inicio, data_fim, lookup="conta__data_atendimento"):
    if data_inicio:
        qs = qs.filter(**{f"{lookup}__gte": data_inicio})
    if data_fim:
        qs = qs.filter(**{f"{lookup}__lte": data_fim})
    return qs


def rank_ofensores(unidade_id, competencia=None, ordenar_por="volume"):
    """
    Itens/OPMEs mais glosados no período, ordenados por frequência (qtd)
    ou por valor (valor_total_glosado). Exclui itens sem glosa.

    Retorna lista de dicts com:
    codigo_item, descricao, tipo_item, eh_opme, qtd,
    valor_total_glosado, representatividade_percentual.
    """
    qs = (
        ItemConta.objects.filter(valor_glosado__gt=0)
        .select_related("conta__unidade")
        .values("codigo_item", "descricao", "tipo_item")
        .annotate(
            qtd=Count("id"),
            valor_total_glosado=Sum("valor_glosado"),
        )
    )
    qs = _aplicar_escopo_unidade(qs, unidade_id)
    qs = _aplicar_competencia(qs, competencia)

    total_geral = (
        qs.aggregate(total=Sum("valor_total_glosado"))["total"] or Decimal("0.00")
    )

    resultados = []
    for item in qs:
        codigo = item["codigo_item"]
        descricao = item["descricao"]
        tipo = item["tipo_item"]
        eh_opme = tipo in ("opme", "agregado_mat_med_opme")
        qtd = item["qtd"] or 0
        valor = item["valor_total_glosado"] or Decimal("0.00")
        rep = _pct(valor, total_geral)
        resultados.append(
            {
                "codigo_item": codigo,
                "descricao": descricao,
                "tipo_item": tipo,
                "eh_opme": eh_opme,
                "qtd": qtd,
                "valor_total_glosado": valor,
                "representatividade_percentual": rep,
            }
        )

    if ordenar_por == "valor":
        resultados.sort(key=lambda x: (x["valor_total_glosado"], x["qtd"]), reverse=True)
    else:
        # default: ordenar por volume (frequência) desc, depois valor desc
        resultados.sort(key=lambda x: (x["qtd"], x["valor_total_glosado"]), reverse=True)

    return resultados


def rank_motivos(unidade_id, competencia=None):
    """
    Motivos de glosa por competência, ordenados por impacto
    (valor acumulado glosado).
    Retorna lista de dicts com:
    codigo_motivo, descricao_motivo, qtd_ocorrencias,
    valor_acumulado_glosado, representatividade_percentual.
    """
    qs = (
        Glosa.objects.filter(valor_glosado__gt=0)
        .select_related("motivo", "conta__unidade")
        .values("codigo_motivo", "descricao_motivo")
        .annotate(
            qtd_ocorrencias=Count("id"),
            valor_acumulado_glosado=Sum("valor_glosado"),
        )
    )
    qs = _aplicar_escopo_unidade(qs, unidade_id)
    qs = _aplicar_competencia(qs, competencia)

    total_geral = (
        qs.aggregate(total=Sum("valor_acumulado_glosado"))["total"]
        or Decimal("0.00")
    )

    resultados = []
    for item in qs:
        valor = item["valor_acumulado_glosado"] or Decimal("0.00")
        rep = _pct(valor, total_geral)
        resultados.append(
            {
                "codigo_motivo": item["codigo_motivo"],
                "descricao_motivo": item["descricao_motivo"],
                "qtd_ocorrencias": item["qtd_ocorrencias"] or 0,
                "valor_acumulado_glosado": valor,
                "representatividade_percentual": rep,
            }
        )

    resultados.sort(
        key=lambda x: (x["valor_acumulado_glosado"], x["qtd_ocorrencias"]),
        reverse=True,
    )
    return resultados


def contas_glosadas(unidade_id, competencia=None, data_inicio=None, data_fim=None, status_recuperacao=None):
    """
    APENAS contas com valor_glosado > 0, paginadas pelo caller (ViewSet aplica paginação).
    Filtros: competencia (MM/AAAA), data_inicio/data_fim, status_recuperacao.
    """
    qs = (
        ContaMedica.objects.filter(valor_glosado__gt=0)
        .select_related("unidade", "convenio")
        .order_by("-data_atendimento", "-criado_em")
    )
    qs = _aplicar_escopo_unidade(qs, unidade_id, lookup="unidade_id")
    qs = _aplicar_competencia(qs, competencia, lookup="competencia")
    qs = _aplicar_periodo(qs, data_inicio, data_fim, lookup="data_atendimento")

    if status_recuperacao:
        # status_recuperacao espelha o status da glosa vinculada (mais recente)
        qs = qs.filter(glosas__status=status_recuperacao).distinct()

    return qs


def metricas(unidade_id, competencia=None):
    """
    Métricas estatísticas em Decimal:
    ticket_medio_glosa_conta, ticket_medio_glosa_item,
    percentual_glosa_faturamento, taxa_recuperacao_financeira.
    Divisão por zero -> 0.
    """
    contas_qs = ContaMedica.objects.filter(valor_glosado__gt=0)
    contas_qs = _aplicar_escopo_unidade(contas_qs, unidade_id, lookup="unidade_id")
    contas_qs = _aplicar_competencia(contas_qs, competencia, lookup="competencia")

    itens_qs = ItemConta.objects.filter(valor_glosado__gt=0)
    itens_qs = _aplicar_escopo_unidade(itens_qs, unidade_id)
    itens_qs = _aplicar_competencia(itens_qs, competencia)

    agg_contas = contas_qs.aggregate(
        total_glosado=Sum("valor_glosado"),
        total_recuperado=Sum("valor_recuperado"),
        qtd_contas=Count("id", distinct=True),
    )

    agg_itens = itens_qs.aggregate(
        total_glosado_itens=Sum("valor_glosado"),
        qtd_itens_glosados=Count("id", distinct=True),
    )

    # Faturamento total da unidade/competencia (todas as contas, não só glosas)
    faturamento_qs = ContaMedica.objects.all()
    faturamento_qs = _aplicar_escopo_unidade(faturamento_qs, unidade_id, lookup="unidade_id")
    faturamento_qs = _aplicar_competencia(faturamento_qs, competencia, lookup="competencia")
    agg_faturamento = faturamento_qs.aggregate(total_apresentado=Sum("valor_apresentado"))

    total_glosado = agg_contas["total_glosado"] or Decimal("0.00")
    total_recuperado = agg_contas["total_recuperado"] or Decimal("0.00")
    qtd_contas = agg_contas["qtd_contas"] or 0
    qtd_itens = agg_itens["qtd_itens_glosados"] or 0
    total_faturamento = agg_faturamento["total_apresentado"] or Decimal("0.00")

    ticket_medio_conta = (
        (total_glosado / qtd_contas).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        if qtd_contas > 0
        else Decimal("0.00")
    )
    ticket_medio_item = (
        (total_glosado / qtd_itens).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        if qtd_itens > 0
        else Decimal("0.00")
    )
    percentual_glosa = _pct(total_glosado, total_faturamento)
    taxa_recuperacao = _pct(total_recuperado, total_glosado)

    return {
        "ticket_medio_glosa_conta": ticket_medio_conta,
        "ticket_medio_glosa_item": ticket_medio_item,
        "percentual_glosa_faturamento": percentual_glosa,
        "taxa_recuperacao_financeira": taxa_recuperacao,
    }


def gerar_mestre(filtros, formato, unidade_id, usuario):
    """
    Cria RelatorioExportacao assíncrona (Celery) em XLSX/CSV cruzando todos os campos
    do relatório mestre: conta, paciente, senha, competência, datas, itens,
    classificação OPME, valores, motivo da glosa, status de recuperação.
    """
    from apps.relatorios.models import FormatoExportacao, RelatorioExportacao
    from apps.relatorios.tasks import gerar_relatorio_exportacao

    relatorio = RelatorioExportacao.objects.create(
        tipo="contas_medicas",
        formato=formato,
        filtros=filtros or {},
        unidade_id=unidade_id,
        owner=usuario,
        solicitado_por=usuario,
        status="pendente",
    )

    if getattr(__import__("django.conf", fromlist=["settings"]).settings, "CELERY_TASK_ALWAYS_EAGER", False):
        gerar_relatorio_exportacao.delay(str(relatorio.id))
    else:
        from django.db import transaction

        transaction.on_commit(lambda: gerar_relatorio_exportacao.delay(str(relatorio.id)))

    return relatorio
