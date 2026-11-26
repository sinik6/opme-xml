# Feature 012: Contas Médicas — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.

---

## Fase 1: Serviços de Agregação e Parser Temporal

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T012-01** | Criar `apps/contas/services/parser_competencia.py` com `normalizar_competencia()` | RN-012-05, AC-012-03 | `01/2026`,`01/26`,`1/2026`,`15/01/2026`,`31/01/26` → `01/2026`; `13/2026` → `ValueError` |
| **T012-02** | Criar `apps/contas/services/aggregacao_tiss.py` com `agregar_kpis()` | RN-012-01, AC-012-01 | `pago = (apresentado-glosado)+recuperado`, Decimal, sem float |
| **T012-03** | Criar `apps/contas/services/deep_lookup.py` com `buscar_conta()` | RN-012-03, AC-012-04 | Prefetch itens+glosas+pagamentos; filtra por unidade |
| **T012-04** | Testes unitários dos 3 serviços | RN-012-01/03/05 | Cobertura 100% dos serviços |

---

## Fase 2: Filtros e Endpoints

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T012-05** | Criar `ContaFiltro` (numero_conta, q, competencia, categoria, status) | RN-012-04/05/06 | Filtros funcionam via query params |
| **T012-06** | Expor `parser-competencia/` (GET) retornando `{competencia,inicio,fim}`; `422` em inválido | RN-012-05, AC-012-03 | GET `?texto=01/2026` → `01/2026` |
| **T012-07** | Atualizar `list` do `ContaMedicaViewSet` p/ retornar `totais` (KPIs reativos) | RN-012-02, AC-012-02 | `totais` refletem o recorte filtrado |
| **T012-08** | Remover filtro/status "Não Recebida"; `em_recurso` espelha itens glosados | RN-012-06, AC-012-06 | Não existe opção não-aplicável |
| **T012-09** | Aplicar isolamento por `unidade_id` em todo queryset | RN-012-07, AC-012-07 | Alternar unidade não vaza dados |
| **T012-10** | Testes de views/filtros | RN-012-02/04/06/07 | `test_filtro_categoria`, `test_filtro_status`, `test_isolamento_hospital` passam |

---

## Fase 3: Ação de Categoria + Integração

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T012-11** | Implementar `POST /contas/{id}/itens/{item_id}/categoria/` | RN-012-04 | Marca `tipo_item`; retorna `ItemContaSerializer` |
| **T012-12** | Disparar persistência no dicionário dinâmico OPME (hook Feature 016) | Feature 016 | Chamada idempotente; `transaction.atomic` |
| **T012-13** | Integrar frontend (busca temporal, KPIs reativos, filtro categoria/status) | RN-012-01 a 07 | UI consome `totais` e parser |

---

## Fase 4: Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T012-14** | Lint `ruff check apps/contas` + `dart analyze` | Zero erros |
| **T012-15** | Atualizar `openapi.yaml` | Diff limpo |
| **T012-16** | Testes E2E de aceite | AC-012-01 a 07 verdes |

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-012-01 (Fórmula V_pago) | T012-02 | `test_kpis_tiss` |
| RN-012-02 (KPIs reativos) | T012-07 | `test_kpis_tiss` |
| RN-012-03 (Deep lookup) | T012-03 | `test_deep_lookup` |
| RN-012-04 (Filtro categoria) | T012-05, T012-11 | `test_filtro_categoria` |
| RN-012-05 (Parser temporal) | T012-01, T012-06 | `test_parser_competencia` |
| RN-012-06 (Sem Não Recebida) | T012-08 | `test_filtro_status` |
| RN-012-07 (Isolamento hospital) | T012-09 | `test_isolamento_hospital` |

---

## Arquivos a Criar/Modificar

```
backend/apps/contas/
├── services/__init__.py
├── services/parser_competencia.py     # NOVO
├── services/aggregacao_tiss.py        # NOVO
├── services/deep_lookup.py            # NOVO
├── filters.py                          # NOVO
├── views.py                            # MODIFICAR
├── serializers.py                      # MODIFICAR
├── urls.py                             # MODIFICAR
└── tests/
    ├── test_parser_competencia.py      # NOVO
    ├── test_kpis_tiss.py               # NOVO
    ├── test_deep_lookup.py             # NOVO
    ├── test_filtro_categoria.py        # NOVO
    ├── test_filtro_status.py           # NOVO
    └── test_isolamento_hospital.py     # NOVO
```

---

## Status: 📋 **Planejado — Aguardando Priorização**