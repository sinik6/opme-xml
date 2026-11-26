# Feature 014: BI Operacional / Relatórios Analíticos — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.

---

## Fase 1: Modelos e Serviços BI Analítico

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T014-01** | Criar app `apps/relatorios` e modelos `RelatorioExportacao` (tipo/formato/filtros/status/arquivo/unidade/owner) e `FiltroSalvo` (nome/payload/unidade/owner) + migração | RN-014-05, AC-014-05 | Tabelas migradas com índices em `unidade_id`, `status`, `criado_em`; `owner` presente (Feature 015) |
| **T014-02** | Criar `services/bi_analitico.py` com `rank_ofensores()` (Sum/Count por item/OPME, ordenável por impacto ou frequência) | RN-014-01, AC-014-01 | Ranking em `Decimal`; itens sem glosa ausentes; ordena por impacto/frequência |
| **T014-03** | Criar `rank_motivos()` agregando `Count`+`Sum` por competência | RN-014-02, AC-014-02 | Motivos em branco/sem glosa ausentes; agrega por Mês/Ano |
| **T014-04** | Criar `contas_glosadas()` filtrando apenas `valor_glosado > 0` + filtros (competência, data, status recuperação) | RN-014-03, AC-014-03 | Prefetch itens+glosas; somente contas com glosa |
| **T014-05** | Criar `metricas()` (ticket médio por conta e item, % glosa/faturamento, taxa recuperação) em `Decimal` | RN-014-04, AC-014-04 | Cálculo Decimal; divisão por zero → `0` |
| **T014-06** | Testes unitários dos serviços | RN-014-01 a 04 | Cobertura dos serviços; `test_rank_ofensores`, `test_rank_motivos`, `test_contas_glosadas`, `test_metricas` |

---

## Fase 2: Endpoints Analíticos

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T014-07** | Criar `RelatorioAnaliticoViewSet` com action `rank-ofensores/` (GET) | RN-014-01, AC-014-01 | GET `?unidade_id=X&competencia=01/2026&ordenar_por=impacto` retorna ranking |
| **T014-08** | Action `rank-motivos/` (GET) | RN-014-02, AC-014-02 | Agrega motivos por competência |
| **T014-09** | Action `contas-glosadas/` (GET) com paginação por cursor (CONST-011) | RN-014-03, AC-014-03 | Lista paginada por cursor; filtros competência/data/status |
| **T014-10** | Action `metricas/` (GET) | RN-014-04, AC-014-04 | Métricas em `Decimal` |
| **T014-11** | Aplicar isolamento por `unidade_id` em todas as actions | RN-014-06, AC-014-06 | Alternar unidade não vaza dados |
| **T014-12** | Testes de views (rankings, contas glosadas, métricas) | RN-014-01 a 04/06 | Tests de actions verdes |

---

## Fase 3: Relatório Mestre Assíncrono (Celery + Exportação)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T014-13** | Implementar `gerar_mestre()` em `bi_analitico.py` (linhas consolidadas conta/paciente/senha/competência/datas/itens/OPME/valores/motivo/status) | RN-014-05, AC-014-05 | Gera linhas com todas as colunas do Mestre |
| **T014-14** | Criar task Celery `gerar_relatorio_mestre` e escritor Excel/CSV | RN-014-05, AC-014-05 | Task gera arquivo; `status=pronto`; erro → `status=erro` |
| **T014-15** | Action `mestre/exportar/` (POST) — cria `RelatorioExportacao`, agenda task assíncrona | RN-014-05, AC-014-05 | POST retorna `RelatorioExportacao` com `status=em_processamento`; download quando pronto |
| **T014-16** | Testes do Relatório Mestre | RN-014-05 | `test_relatorio_mestre` + `test_isolamento_hospital` (exportação) passam |

---

## Fase 4: Testes / Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T014-17** | Testes E2E de aceite | AC-014-01 a 06 verdes |
| **T014-18** | Lint `ruff check apps/relatorios apps/contas` + `dart analyze` | Zero erros |
| **T014-19** | Atualizar `openapi.yaml` (5 endpoints + modelos) | Diff limpo |
| **T014-20** | Teste de performance das agregações SQL (índices) | Rankings/métricas respondem sem N+1 |

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-014-01 (Ranking ofensores) | T014-02, T014-07 | `test_rank_ofensores` |
| RN-014-02 (Ranking motivos) | T014-03, T014-08 | `test_rank_motivos` |
| RN-014-03 (Contas glosadas) | T014-04, T014-09 | `test_contas_glosadas` |
| RN-014-04 (Métricas estatísticas) | T014-05, T014-10 | `test_metricas` |
| RN-014-05 (Relatório Mestre) | T014-01, T014-13 a 16 | `test_relatorio_mestre` |
| RN-014-06 (Isolamento unidade) | T014-11, T014-16 | `test_isolamento_hospital` |

---

## Arquivos a Criar/Modificar

```
backend/apps/relatorios/
├── __init__.py                       # NOVO
├── apps.py                            # NOVO
├── models.py                          # NOVO (RelatorioExportacao, FiltroSalvo)
├── migrations/0001_initial.py         # NOVO
├── services/
│   ├── __init__.py                    # NOVO
│   └── bi_analitico.py                # NOVO
├── tasks.py                           # NOVO (gerar_relatorio_mestre, Celery)
├── serializers.py                     # NOVO (RelatorioExportacaoSerializer)
├── views.py                           # NOVO (RelatorioAnaliticoViewSet)
├── urls.py                            # NOVO
└── tests/
    ├── test_rank_ofensores.py         # NOVO
    ├── test_rank_motivos.py           # NOVO
    ├── test_contas_glosadas.py        # NOVO
    ├── test_metricas.py               # NOVO
    ├── test_relatorio_mestre.py       # NOVO
    └── test_isolamento_hospital.py    # NOVO
backend/config/
├── urls.py                            # MODIFICAR (mount /api/v1/relatorios/)
├── celery.py                          # MODIFICAR (se necessário, registra task)
├── openapi.yaml                       # MODIFICAR
```

---

## Status: 📋 **Planejado — Aguardando Priorização**