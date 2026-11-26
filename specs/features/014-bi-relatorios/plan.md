# Feature 014: BI Operacional / Relatórios Analíticos — Plano Técnico

## Visão Geral

Implementar módulo de relatórios gerenciais e analíticos em `apps/relatorios`: ranking de ofensores (itens/OPMEs mais glosados), ranking de motivos de glosa por competência, listagem de contas glosadas, métricas estatísticas (ticket médio, % glosa/faturamento, taxa de recuperação) e Relatório Mestre exportável (Excel/CSV) de forma assíncrona (Celery).

---

## Arquitetura

### Modelos (apps/relatorios/models.py)

```python
from django.db import models

class RelatorioExportacao(models.Model):
    class Tipo(models.TextChoices):
        MESTRE = 'mestre', 'Mestre'
        RANK_OPEN_SORES = 'rank_ofensores', 'Ranking de Ofensores'
        RANK_MOTIVOS = 'rank_motivos', 'Ranking de Motivos'
        CONTAS_GLOSADAS = 'contas_glosadas', 'Contas Glosadas'

    class Formato(models.TextChoices):
        EXCEL = 'xlsx', 'Excel'
        CSV = 'csv', 'CSV'

    class Status(models.TextChoices):
        EM_PROCESSAMENTO = 'em_processamento', 'Em Processamento'
        PRONTO = 'pronto', 'Pronto'
        ERRO = 'erro', 'Erro'

    tipo = models.CharField(max_length=30, choices=Tipo.choices)
    formato = models.CharField(max_length=10, choices=Formato.choices, default=Formato.EXCEL)
    filtros = models.JSONField(default=dict)          # competencia, data, status, unidade_id
    status = models.CharField(max_length=20, choices=Status.choices,
                              default=Status.EM_PROCESSAMENTO)
    arquivo = models.FileField(upload_to='relatorios/', null=True, blank=True)
    owner = models.ForeignKey('contas.Usuario', on_delete=models.CASCADE, null=True)  # Feature 015
    unidade = models.ForeignKey('contas.Unidade', on_delete=models.CASCADE)
    criado_em = models.DateTimeField(auto_now_add=True)
    concluido_em = models.DateTimeField(null=True, blank=True)

class FiltroSalvo(models.Model):
    nome = models.CharField(max_length=120)
    payload = models.JSONField(default=dict)
    owner = models.ForeignKey('contas.Usuario', on_delete=models.CASCADE, null=True)  # Feature 015
    unidade = models.ForeignKey('contas.Unidade', on_delete=models.CASCADE)
    criado_em = models.DateTimeField(auto_now_add=True)
```

> Base = Modelo Real: `RelatorioExportacao` (tipo/formato/filtros/status) e `FiltroSalvo`, isolados por unidade (RN-014-06) e com `owner` da Feature 015.

### Serviços (apps/relatorios/services/bi_analitico.py)

```python
from decimal import Decimal, DivisionByZero
from django.db.models import Sum, Count, Q, F, Value, IntegerField
from django.db.models.functions import Coalesce

# ----- Ranking de Ofensores (RN-014-01) -----
def rank_ofensores(unidade_id, competencia=None, ordenar_por='impacto'):
    """
    Itens/OPMEs mais glosados por:
      - frequência: Count(id)  [número de ocorrências de glosa]
      - impacto:    Sum(valor_glosado)  [R$]
    Ordena por 'impacto' (default) ou 'frequencia'.
    Itens sem glosa (valor_glosado=0) ficam fora (filter).
    """
    qs = ItemConta.objects.filter(
        conta__unidade_id=unidade_id,
        valor_glosado__gt=Decimal('0.00'),
    ).exclude(motivo_glosa__isnull=True).exclude(motivo_glosa='')
    if competencia:
        qs = qs.filter(conta__data_atendimento__range=(competencia.inicio, competencia.fim))

    agg = qs.values('codigo_item', 'descricao_normalizada', 'tipo_item') \
            .annotate(
                frequencia=Count('id'),
                impacto=Coalesce(Sum('valor_glosado'), Value(Decimal('0.00'))),
            )
    order = '-impacto' if ordenar_por == 'impacto' else '-frequencia'
    return list(agg.order_by(order, '-frequencia', '-impacto'))


# ----- Ranking de Motivos (RN-014-02) -----
def rank_motivos(unidade_id, competencia=None):
    """Count(motivo_glosa) + Sum(valor_glosado) por competência (Mês/Ano)."""
    qs = ItemConta.objects.filter(
        conta__unidade_id=unidade_id,
        valor_glosado__gt=Decimal('0.00'),
    ).exclude(motivo_glosa__isnull=True).exclude(motivo_glosa='')
    if competencia:
        qs = qs.filter(conta__data_atendimento__range=(competencia.inicio, competencia.fim))
    return list(qs.values('motivo_glosa').annotate(
        ocorrencias=Count('id'),
        impacto=Coalesce(Sum('valor_glosado'), Value(Decimal('0.00'))),
    ).order_by('-ocorrencias', '-impacto'))


# ----- Contas Glosadas (RN-014-03) -----
def contas_glosadas(unidade_id, filtros):
    """Somente contas com glosa (valor_glosado > 0) + filtros (competência, data, status recuperação)."""
    qs = ContaMedica.objects.filter(
        unidade_id=unidade_id,
        valor_glosado__gt=Decimal('0.00'),
    )
    comp = filtros.get('competencia')
    if comp:
        qs = qs.filter(data_atendimento__range=(comp.inicio, comp.fim))
    if filtros.get('data_inicio') and filtros.get('data_fim'):
        qs = qs.filter(data_atendimento__range=(filtros['data_inicio'], filtros['data_fim']))
    status = filtros.get('status_recuperacao')  # recuperado | nao_recuperado | em_recurso
    if status == 'recuperado':
        qs = qs.filter(valor_recuperado__gt=Decimal('0.00'))
    elif status == 'nao_recuperado':
        qs = qs.filter(valor_recuperado=Decimal('0.00'))
    elif status == 'em_recurso':
        qs = qs.filter(status_conta='em_recurso')
    return qs.select_related('unidade', 'convenio').prefetch_related('itens')


# ----- Métricas Estatísticas (RN-014-04) -----
def metricas(unidade_id, competencia=None):
    """Ticket médio, % glosa/faturamento, taxa recuperação. Tudo em Decimal (sem float)."""
    base = ContaMedica.objects.filter(unidade_id=unidade_id)
    if competencia:
        base = base.filter(data_atendimento__range=(competencia.inicio, competencia.fim))

    agg = base.aggregate(
        apresentado=Coalesce(Sum('valor_apresentado'), Value(Decimal('0.00'))),
        glosado=Coalesce(Sum('valor_glosado'), Value(Decimal('0.00'))),
        recuperado=Coalesce(Sum('valor_recuperado'), Value(Decimal('0.00'))),
        qtd_contas=Count('id'),
        qtd_itens_glosados=Count(
            'itens__id',
            filter=Q(itens__valor_glosado__gt=Decimal('0.00')),
            distinct=True,
        ),
    )
    qtd_contas = agg['qtd_contas'] or 0
    qtd_itens = agg['qtd_itens_glosados'] or 0
    apresentado = agg['apresentado']
    glosado = agg['glosado']
    recuperado = agg['recuperado']

    return {
        'total_apresentado': apresentado,
        'total_glosado': glosado,
        'total_recuperado': recuperado,
        'ticket_medio_por_conta': _div(glosado, qtd_contas),
        'ticket_medio_por_item': _div(glosado, qtd_itens),
        'percentual_glosa_faturamento': _div(glosado * 100, apresentado),  # % glosa/apresentado
        'taxa_recuperacao': _div(recuperado * 100, glosado),               # % recuperado/glosado
        'qtd_contas': qtd_contas,
        'qtd_itens_glosados': qtd_itens,
    }

def _div(numerador, denominador):
    try:
        return (numerador / denominador).quantize(Decimal('0.01')) if denominador else Decimal('0.00')
    except (DivisionByZero, ZeroDivisionError):
        return Decimal('0.00')


# ----- Relatório Mestre (RN-014-05) -----
def gerar_mestre(filtros, exportacao: RelatorioExportacao):
    """Gera planilha consolidada (Excel/CSV) cruzando conta, paciente, senha, competência,
    datas, itens, classificação OPME, valores, motivo da glosa e status de recuperação.
    Executada em task Celery; atualiza status/arquivo do RelatorioExportacao."""
    linhas = _coletar_linhas_mestre(filtros)
    arquivo = _escrever_arquivo(linhas, exportacao.formato)
    exportacao.arquivo = arquivo
    exportacao.status = RelatorioExportacao.Status.PRONTO
    exportacao.concluido_em = timezone.now()
    exportacao.save(update_fields=['arquivo', 'status', 'concluido_em'])

def _coletar_linhas_mestre(filtros):
    qs = contas_glosadas(filtros['unidade_id'], filtros)
    linhas = []
    for conta in qs:
        for item in conta.itens.all():
            linhas.append({
                'conta': conta.numero_conta,
                'guia': conta.numero_guia,
                'senha': conta.senha,
                'paciente': conta.paciente_ref,
                'competencia': conta.competencia_rotulo(),
                'data_atendimento': conta.data_atendimento,
                'item_codigo': item.codigo_item,
                'item_descricao': item.descricao_normalizada,
                'classificacao_opme': item.tipo_item,
                'valor_apresentado': item.valor_apresentado,
                'valor_glosado': item.valor_glosado,
                'motivo_glosa': item.motivo_glosa,
                'status_recuperacao': conta.status_recuperacao,
            })
    return linhas
```

### Tasks Celery (apps/relatorios/tasks.py)

```python
from config.celery import app as celery_app

@celery_app.task(bind=True)
def gerar_relatorio_mestre(self, exportacao_id):
    from .models import RelatorioExportacao
    try:
        exp = RelatorioExportacao.objects.get(pk=exportacao_id)
        gerar_mestre(exp.filtros, exp)
    except Exception:
        exp.status = RelatorioExportacao.Status.ERRO
        exp.save(update_fields=['status'])
        raise
```

### Endpoints (apps/relatorios/views.py, urls.py)

```python
class RelatorioAnaliticoViewSet(viewsets.ViewSet):
    permission_classes = [IsAuthenticated]

    def _unidade(self, request):
        return request.query_params.get('unidade_id') or getattr(request, 'unidade_id_ativa', None)

    @action(detail=False, methods=['get'], url_path='rank-ofensores')
    def rank_ofensores(self, request):
        comp = _parse_competencia(request.query_params.get('competencia'))
        return Response(rank_ofensores(self._unidade(request), comp,
                                       request.query_params.get('ordenar_por', 'impacto')))

    @action(detail=False, methods=['get'], url_path='rank-motivos')
    def rank_motivos(self, request):
        comp = _parse_competencia(request.query_params.get('competencia'))
        return Response(rank_motivos(self._unidade(request), comp))

    @action(detail=False, methods=['get'], url_path='contas-glosadas')
    def contas_glosadas(self, request):
        filtros = _filtros(request)
        qs = contas_glosadas(self._unidade(request), filtros)
        page = self.paginate_queryset(qs)  # OpmeCursorPagination (CONST-011)
        return self.get_paginated_response(self.get_serializer(page, many=True).data)

    @action(detail=False, methods=['get'], url_path='metricas')
    def metricas(self, request):
        comp = _parse_competencia(request.query_params.get('competencia'))
        return Response(metricas(self._unidade(request), comp))

    @action(detail=False, methods=['post'], url_path='mestre/exportar')
    def exportar_mestre(self, request):
        filtros = _filtros(request)
        exp = RelatorioExportacao.objects.create(
            tipo=RelatorioExportacao.Tipo.MESTRE,
            formato=request.data.get('formato', 'xlsx'),
            filtros=filtros,
            unidade_id=self._unidade(request),
            owner=request.user,  # Feature 015
        )
        gerar_relatorio_mestre.delay(exp.pk)  # assíncrono
        return Response(RelatorioExportacaoSerializer(exp).data, status=201)
```

- **Paginação por cursor** (`OpmeCursorPagination`, CONST-011) em `contas-glosadas`.
- **`Decimal`** em todos os valores monetários (CONST-001).

### Migração

- Nova migração para `apps/relatorios`: tabelas `relatorios_relatorioexportacao` e `relatorios_filtrosalvo` (+ índices em `unidade_id`, `status`, `criado_em`).

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `test_rank_ofensores.py` | Ordenação por impacto e frequência; exclusão de itens sem glosa; filtro competência |
| `test_rank_motivos.py` | `Count`+`Sum` por motivo; exclusão de motivos em branco |
| `test_contas_glosadas.py` | Somente contas com glosa; filtros competência/data/status recuperação |
| `test_metricas.py` | Ticket médio, % glosa, taxa recuperação em `Decimal`; divisão por zero → `0` |
| `test_relatorio_mestre.py` | Task Celery gera arquivo; `status=pronto`; colunas completas; download |
| `test_isolamento_hospital.py` | Alternar unidade não vaza dados em rankings/métricas/exportação |

---

## Estimativa de Esforço

| Fase | Esforço |
|------|---------|
| Serviços + modelos | 1.5 dia |
| Endpoints + filtros | 1 dia |
| Relatório Mestre assíncrono (Celery + exportação) | 1 dia |
| Testes | 1 dia |
| **Total** | **~4.5 dias** |

---

## Status: 📋 **Planejado — Aguardando Priorização**