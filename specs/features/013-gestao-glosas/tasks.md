# Feature 013: Gestão de Glosas — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.

---

## Fase 1: Serviço de Pareto

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T013-01** | Criar `apps/glosas/services/gestao_pareto.py` com `kpis_gestao()` | RN-013-01/02, AC-013-01 | Retorna total bruto, recuperado, glosa líquida, qtd e % recuperação |
| **T013-02** | Implementar `pareto_motivos()` agrupando por código+motivo ordenado por impacto | RN-013-03/04, AC-013-02 | `representatividade_percentual` e `indice_recuperabilidade` calculados |
| **T013-03** | Implementar `contas_por_motivo()` (listagem vinculada) | RN-013-05, AC-013-03 | Retorna contas/itens daquele motivo, isoladas por unidade |

---

## Fase 2: Endpoints

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T013-04** | Expor `gestao/` (KPIs macro) | RN-013-01, AC-013-01 | GET `?unidade_id=&competencia=` retorna KPIs |
| **T013-05** | Expor `gestao/pareto/` | RN-013-03/04, AC-013-02 | GET retorna lista ordenada |
| **T013-06** | Expor `gestao/pareto/{codigo}/contas/` | RN-013-05, AC-013-03 | GET retorna contas/itens paginados |

---

## Fase 3: Testes e Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T013-07** | Testes `test_gestao_pareto.py` | AC-013-01 a 03 verdes |
| **T013-08** | Lint `ruff check apps/glosas` | Zero erros |
| **T013-09** | Atualizar `openapi.yaml` | Diff limpo |

---

## Rastreabilidade

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-013-01/02 (KPIs macro / glosa líquida) | T013-01 | `test_kpis_macro` |
| RN-013-03/04 (Pareto / correlação) | T013-02 | `test_pareto_motivos` |
| RN-013-05 (Listagem vinculada) | T013-03 | `test_contas_por_motivo` |

---

## Arquivos a Criar/Modificar

```
backend/apps/glosas/
├── services/gestao_pareto.py      # NOVO
├── views.py                        # MODIFICAR
├── serializers.py                  # MODIFICAR
├── urls.py                         # MODIFICAR
└── tests/test_gestao_pareto.py     # NOVO
```

---

## Status: 📋 **Planejado — Aguardando Priorização**