# Feature 014: BI Operacional / Relatórios Analíticos

> **Base:** `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` (SPEC-011, §2.3/§3.2, §4 INV-01 a INV-06, §5 Relatórios, §7 AC-04 a AC-21).
> **Depende:** Feature 015 (Multi-tenancy por owner) — `owner` no `FiltroSalvo`/`RelatorioExportacao` é pré-requisito.
> **Status:** Concluída (Fechada em 2026-12-18).

---

## Contexto e Objetivo

O módulo de **Relatórios Gerenciais e Analíticos** consolida as contas já processadas/pagas do convênio Servir em visões **consultáveis e exportáveis**. O objetivo é transformar os demonstrativos processados em inteligência de negócio: **identificar ofensores** (itens/OPMEs mais glosados), **listar contas glosadas**, **medir métricas estatísticas** (ticket médio, % de glosa sobre faturamento, taxa de recuperação) e prover um **Relatório Mestre "tudo-em-um"** exportável em Excel/CSV.

> **Princípio:** "Código é texto" (CONST-004), "Decimal para dinheiro" (CONST-001), "Unidade sempre visível" (CONST-012), "Rastreabilidade total" (CONST-003), "Cursor para paginação" (CONST-011).

---

## Estado Atual

- `ContaMedica` possui `valor_apresentado`, `valor_glosado`, `valor_recuperado`, `valor_pago`, `status_conta`, `numero_guia`, `numero_conta`, `data_atendimento`, `paciente_ref` (hash).
- `ItemConta` possui `tipo_item` (OPME/MEDICAMENTO/...), `valor_*`, `motivo_glosa`, `codigo_item`, `descricao_normalizada`, `classificacao` (OPME).
- `GET /api/v1/contas/` lista contas com filtros, mas **não** há: ranking agregado por item/OPME/motivo, métricas estatísticas, relatório mestre exportável, nem persistência de exportações ou filtros salvos.
- **Não existe** o app `apps/relatorios` (`RelatorioExportacao`, `FiltroSalvo`).

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-014-01** | **Ranking por volume/frequência** | Ranking de ofensores ordenável por **frequência** (nº de ocorrências de glosa) e por **impacto financeiro** (`Sum(valor_glosado)` em R$). Itens/OPMEs com glosa `= 0` ficam fora do ranking. |
| **RN-014-02** | **Ranking de motivos** | Principais motivos de glosa agregados por **competência (Mês/Ano)**: `Count(motivo_glosa)` + `Sum(valor_glosado)`. Motivos em branco/sem glosa não entram. |
| **RN-014-03** | **Contas Glosadas** | Listagem consolidada **apenas** de contas com `valor_glosado > 0` (ou com ≥1 item glosado). Filtros por competência/referência (`Mês 1`, `Mês 2`, ...), data e status de recuperação (`recuperado`/`nao_recuperado`/`em_recurso`). |
| **RN-014-04** | **Métricas Estatísticas** | Cálculo em **Decimal** (CONST-001, sem float): ticket médio das glosas (valor médio glosado por conta e por item), percentual de glosa sobre faturamento total (`glosado / apresentado * 100`), taxa de recuperação financeira (`recuperado / glosado * 100`). Divisão por zero → `0`. |
| **RN-014-05** | **Relatório Mestre / Exportação** | Relatório consolidado "tudo-em-um" exportável em **Excel/CSV** cruzando conta, paciente, senha, competência, datas, itens, classificação OPME, valores, motivo da glosa e status de recuperação. A geração é **assíncrona** (Celery) e persiste um `RelatorioExportacao`; o download é feito quando `status=pronto`. |
| **RN-014-06** | **Isolamento por unidade/hospital** | Toda query/agregação e exportação vinculada ao `unidade_id` ativo; alternar hospital chaveia todo o contexto (CONST-012). |

---

## Arquitetura Técnica

### Serviços novos (apps/relatorios/services/)

```python
# apps/relatorios/services/bi_analitico.py
def rank_ofensores(unidade_id, competencia, ordenar_por='impacto') -> list[OfensorRanking]
def rank_motivos(unidade_id, competencia) -> list[MotivoRanking]
def contas_glosadas(unidade_id, filtros) -> QuerySet[ContaMedica]
def metricas(unidade_id, competencia) -> dict[str, Decimal | int]
def gerar_mestre(filtros, exportacao: RelatorioExportacao) -> None  # via Celery
```

- Agregações com **`Sum`/`Count`/`F`** (SQL puro, `Decimal`, sem float).
- **Paginção por cursor** (`OpmeCursorPagination`, CONST-011) em listagens.
- **Isolamento** por `unidade_id` (CONST-012).
- `owner` em `FiltroSalvo` e `RelatorioExportacao` (Feature 015).

### Endpoints (apps/relatorios/views.py, urls.py)

| Método | Path | Propósito |
|--------|------|-----------|
| `GET` | `/api/v1/relatorios/analiticos/rank-ofensores/` | Ranking de itens/OPMEs mais glosados por volume/frequência e impacto financeiro (R$). |
| `GET` | `/api/v1/relatorios/analiticos/rank-motivos/` | Principais motivos de glosa no mês/competência. |
| `GET` | `/api/v1/relatorios/analiticos/contas-glosadas/` | Listagem consolidada apenas das contas com glosa; filtros por competência, data, status de recuperação. |
| `GET` | `/api/v1/relatorios/analiticos/metricas/` | Métricas estatísticas (ticket médio, % glosa/faturamento, taxa de recuperação). |
| `POST` | `/api/v1/relatorios/analiticos/mestre/exportar/` | Agenda geração assíncrona (Celery) do Relatório Mestre; retorna `RelatorioExportacao` (id/status). |

### Permissões

- `IsActiveAuthenticated` (acesso pleno operacional — Feature 015 abole gate por perfil).
- `unidade_id` obrigatório (CONST-012); queryset filtrado pelo hospital ativo (`RN-014-06`).

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-014-01** | Itens com glosa em 01/2026 | `rank-ofensores` retorna itens/OPMEs ordenáveis por frequência e por impacto em R$; itens sem glosa ausentes (RN-014-01). |
| **AC-014-02** | Motivos de glosa em 01/2026 | `rank-motivos` agrega por competência `Count`+`Sum`; motivos em branco/sem glosa ausentes (RN-014-02). |
| **AC-014-03** | Contas com e sem glosa | `contas-glosadas` retorna **apenas** contas com `valor_glosado > 0`; filtros por competência (`Mês 1`, `Mês 2`), data e status de recuperação funcionam (RN-014-03). |
| **AC-014-04** | Contas com apresentado=1000, glosado=200, recuperado=50 | Ticket médio, `% glosa = 20%`, `taxa recuperação = 25%`, todos em `Decimal`; divisão por zero → `0` (RN-014-04). |
| **AC-014-05** | `POST mestre/exportar/` | Cria `RelatorioExportacao` com `status=em_processamento`, geração assíncrona Celery, download disponível quando `status=pronto` com colunas completas (RN-014-05). |
| **AC-014-06** | Selecionar hospital A vs B | Toda query/agregação/exportação reflete apenas o hospital selecionado (RN-014-06). |

---

## Fora de Escopo

- ETL externo / ingestão de novos demonstrativos.
- Fluxo transacional de envio de recurso de glosa (permanece camada analítica passiva).
- Dashboards charting em tempo real (mantém-se REST + exportação).
- Novos hospitais além de Santa Thereza / Palmas.

---

## Dependências

| Dependência | Tipo | Uso |
|-------------|------|-----|
| Feature 015 (multi-tenancy owner) | backend | `owner` em `FiltroSalvo`/`RelatorioExportacao` |
| Feature 012 (Contas TISS) | backend | `ContaMedica`, `ItemConta`, `status_conta`, classificação OPME |
| Celery + broker (Redis/RabbitMQ) | infra | fila assíncrona do Relatório Mestre |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Serviços BI analítico (rankings, métricas, contas glosadas) | 4 | 1.5 dia |
| Endpoints + filtros | 4 | 1 dia |
| Relatório Mestre assíncrono (Celery + exportação) | 3 | 1 dia |
| Testes TDD | 4 | 1 dia |
| **Total** | **15** | **~4.5 dias** |

---

## Próximos Passos (Quando Ativar)

1. Criar branch `feature/014-bi-relatorios`.
2. Criar app `apps/relatorios` e modelos `RelatorioExportacao`/`FiltroSalvo`.
3. Implementar `bi_analitico.py` (rank_ofensores, rank_motivos, contas_glosadas, metricas, gerar_mestre).
4. Expor endpoints analíticos e task Celery do Relatório Mestre.
5. Testes TDD (AC-014-01 a AC-014-06).
6. Integração frontend (Feature 014-FE).