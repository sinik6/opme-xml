# Feature 013: Gestão de Glosas — KPIs Consolidadas e Drill-Down de Ofensores (Pareto)

> **Status:** Concluída / Substituída por Feature 019 (Fechada em 2026-12-18).

## Contexto e Objetivo

Implementar a aba **Gestão de Glosas** com visão principal minimalista de KPIs macro e um **drill-down analítico (análise de Pareto)** por código/motivo de glosa, com correlação de recuperabilidade histórica e listagem vinculada de contas por causa-raiz.

> **Princípio:** BI forense passivo (SPEC-010) — sem envio transacional de recursos a operadoras. "Decimal para dinheiro" (CONST-001).

---

## Estado Atual

- `GET /api/v1/glosas/analytics/` (SPEC-010) já agrega KPIs e Pareto de motivos.
- `Glosa` possui `codigo_motivo`, `descricao_motivo`, `valor_glosado`, `valor_recuperado`, `status`, `data_glosa`.
- `ItemConta` possui `tipo_item`, `eh_opme` derivado, `valor_*`, `motivo_glosa`.

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-013-01** | **Visão principal minimalista** | A aba exibe exclusivamente: Total Glosado Bruto (R$), Total Recuperado (R$), Glosa Líquida/Perda Efetiva (R$), Quantidade de Glosas vs Glosas Recuperadas e % de Recuperação. |
| **RN-013-02** | **Glosa líquida** | `Glosa Líquida = Glosado Bruto - Recuperado` (INV-07). |
| **RN-013-03** | **Drill-down de Pareto** | Ao clicar nos indicadores de Volume/Recuperação, abre visão analítica agrupada por Código+Motivo, ordenada por maior impacto (frequência de ocorrência e valor acumulado). |
| **RN-013-04** | **Correlação automática** | Para cada código listado: nº de repetições + representatividade (%) sobre o total de glosas; índice de recuperabilidade histórica (quais motivos revertem facilmente, quais viram perda definitiva). |
| **RN-013-05** | **Listagem vinculada** | Expandindo/clicando no motivo, exibe todas as **Contas** (e itens) que sofreram aquela glosa — auditoria em lote por causa-raiz. |

---

## Arquitetura Técnica

### Serviço (apps/glosas/services/gestao_pareto.py)

```python
# apps/glosas/services/gestao_pareto.py
def kpis_gestao(glosas_qs):
    agg = glosas_qs.aggregate(
        bruto=Sum('valor_glosado'),
        recuperado=Sum('valor_recuperado'),
        qtd=Count('id'),
        qtd_recuperadas=Count('id', filter=Q(valor_recuperado__gt=Decimal('0.00'))),
    )
    bruto = agg['bruto'] or Decimal('0.00')
    recuperado = agg['recuperado'] or Decimal('0.00')
    return {
        'total_glosado_bruto': bruto,
        'total_recuperado': recuperado,
        'glosa_liquida': bruto - recuperado,
        'qtd_glosas': agg['qtd'],
        'qtd_recuperadas': agg['qtd_recuperadas'],
        'percentual_recuperacao': round(float(recuperado / bruto * 100), 2) if bruto else 0.0,
    }

def pareto_motivos(glosas_qs):
    """Agrupa por codigo_motivo; ordena por valor acumulado desc; calcula
    qtd, representatividade %, indice_recuperabilidade (recuperado/glosado % por status histórico)."""
    from django.db.models import Sum, Count, F, ExpressionWrapper, FloatField, Q, DecimalField
    rows = (glosas_qs.values('codigo_motivo', 'descricao_motivo')
        .annotate(
            qtd_ocorrencias=Count('id'),
            valor_glosado=Sum('valor_glosado'),
            valor_recuperado=Sum('valor_recuperado'),
            qtd_recuperadas=Count('id', filter=Q(valor_recuperado__gt=Decimal('0.00'))),
        )
        .order_by('-valor_glosado'))
    total_glosado = sum(r['valor_glosado'] or Decimal('0') for r in rows) or Decimal('1')
    for r in rows:
        g = r['valor_glosado'] or Decimal('0')
        rec = r['valor_recuperado'] or Decimal('0')
        r['representatividade_percentual'] = round(float(g / total_glosado * 100), 2)
        r['indice_recuperabilidade'] = round(float(rec / g * 100), 2) if g else 0.0
    return rows

def contas_por_motivo(codigo_motivo, unidade_id, pagination):
    return Glosa.objects.filter(codigo_motivo=codigo_motivo,
                                item__conta__unidade_id=unidade_id) \
        .select_related('item', 'item__conta') \
        .order_by('-valor_glosado')
```

### Endpoints (apps/glosas/views.py, urls.py)

| Método | Path | Propósito |
|--------|------|-----------|
| `GET` | `/api/v1/glosas/gestao/` | KPIs macro (`kpis_gestao`). |
| `GET` | `/api/v1/glosas/gestao/pareto/` | Agrupado por código+motivo ordenado por impacto (`pareto_motivos`). |
| `GET` | `/api/v1/glosas/gestao/pareto/{codigo_motivo}/contas/` | Contas (e itens) que sofreram aquela glosa (listagem vinculada). |

- Query params comuns: `unidade_id`, `competencia`, `data_inicio`, `data_fim`.
- Isolamento por hospital (CONST-012, RN-012-07).

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-013-01** | Glosas aplicadas e recuperadas | `gestao/` retorna total glosado bruto, recuperado, glosa líquida, qtd glosas/recuperadas e % recuperação (RN-013-01/02). |
| **AC-013-02** | Glosas de vários códigos/motivos | `gestao/pareto/` ordena por impacto e exibe qtd, % representatividade, índice de recuperabilidade e valores acumulados (RN-013-03/04). |
| **AC-013-03** | Um `codigo_motivo` específico | `gestao/pareto/{codigo}/contas/` retorna todas as contas/itens que sofreram exatamente aquela glosa (RN-013-05). |

---

## Fora de Escopo

- Envio transacional de recurso/treplica a operadoras (camada analítica passiva).
- Conciliação bancária.

---

## Dependências

| Dependência | Tipo | Uso |
|-------------|------|-----|
| Feature 012 (Contas TISS) | backend | agregação de itens/contas por competência |
| `glosas/analytics.py` (SPEC-010) | backend | reuso da fonte de agregação |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Serviço `gestao_pareto.py` | 2 | 0.5 dia |
| Endpoints | 3 | 0.5 dia |
| Testes TDD | 3 | 0.5 dia |
| **Total** | **8** | **~1.5 dias** |

---

## Próximos Passos (Quando Ativar)

1. Criar branch `feature/013-gestao-glosas`.
2. Implementar `gestao_pareto.py` + endpoints.
3. Testes TDD (AC-013-01 a 03).
4. Integração frontend (drawer de Pareto).