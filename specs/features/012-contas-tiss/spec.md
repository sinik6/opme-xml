# Feature 012: Contas Médicas — Contabilidade TISS, Busca Temporal e KPIs Reativos

> **Base:** `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` (SPEC-011, §2.3/§3.2/§4 INV-01 a INV-06, §6, §7 AC-04 a AC-09 e AC-21).
> **Depende:** Feature 015 (Multi-tenancy por owner) — o `owner` da edição de itens e filtros é pré-requisito.
> **Status:** Concluída (Fechada em 2026-12-18).

---

## Contexto e Objetivo

A aba **Contas Médicas** precisa obedecer rigorosamente à equação contábil de demonstrativo de pagamento médico (padrão TISS) e oferecer **busca instantânea por conta**, **filtro de categoria OPME vs demais itens** e **KPIs reativos** ao filtro. Como o sistema é alimentado por demonstrativos já processados/pagos do convênio Servir, não existe conta pendente de pagamento inicial.

> **Princípio:** "Código é texto" (CONST-004), "Decimal para dinheiro" (CONST-001), "Unidade sempre visível" (CONST-012), "Rastreabilidade total" (CONST-003).

---

## Estado Atual

- `ContaMedica` já possui `valor_apresentado`, `valor_glosado`, `valor_recuperado`, `valor_pago`, `status_conta`, `paciente_ref` (hash), `numero_guia`, `numero_conta`, datas.
- `ItemConta` possui `tipo_item` (OPME/MEDICAMENTO/...), `valor_*`, `motivo_glosa`, `codigo_item`, `descricao_normalizada`.
- `GET /api/v1/contas/` lista contas (ReadOnly) com filtros Django; **não** há agregação reativa de KPIs nem parser temporal de competência; filtro de status inclui valores não aplicáveis ao escopo Servir.

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-012-01** | **Fórmula TISS — V_pago** | `V_pago = (V_apresentado - V_glosado) + V_recuperado`. Sem recuperação registrada, `V_pago = V_apresentado - V_glosado` (valor líquido liberado). Backend = fonte da verdade. |
| **RN-012-02** | **KPIs reativos** | Sem filtro → totais de toda a base do hospital selecionado. Com filtro/busca/competência → totais recalculados **estritamente** sobre o recorte das contas exibidas. |
| **RN-012-03** | **Deep Lookup por conta** | Digitar/selecionar o nº da conta carrega imediatamente a visão completa (totais + vínculos + todos os itens com status individual). |
| **RN-012-04** | **Filtro categoria** | Filtro rápido `OPME` isola itens OPME; `Demais` isola os não-OPME; aplicável dentro da conta e nas listagens gerais. |
| **RN-012-05** | **Parser temporal** | Qualquer formato de data digitado normaliza para competência `MM/AAAA`. Ex.: `01/2026`, `01/26`, `1/2026`, `15/01/2026`, `31/01/26` → `01/2026`. Ambíguo/errôneo → `422`. |
| **RN-012-06** | **Sem "Não Recebida"** | Removido o filtro/status de conta pendente de pagamento inicial. Válidos: `Recebidas`, `Com Glosa`, `Em Recurso` (espelha itens glosados, sem abrir fluxo de envio). |
| **RN-012-07** | **Isolamento por hospital** | Toda query/agregação vinculada ao `unidade_id` ativo; alternar hospital chaveia todo o contexto. |

---

## Arquitetura Técnica

### Serviços novos (apps/contas/services/)

```python
# apps/contas/services/parser_competencia.py
def normalizar_competencia(texto: str, hoje: date | None = None) -> Competencia:
    """
    Retorna dataclass Competencia(mes:int, ano:int, inicio:date, fim:date).
    Aceita: '01/2026', '01/26', '1/2026', '15/01/2026', '31/01/26'.
    Ano 2 dígitos → ano corrente se futuro > +1 ano? Regra: 'YY' → 2000+YY; se > ano_atual+1 → 1900+YY.
    Mês omitido (somente ano) → competência mês 1.
    Inválido → ValueError("competencia_invalida").
    """

# apps/contas/services/aggregacao_tiss.py
def agregar_kpis(contas_qs) -> KPIAggregate:
    """retorna apresentado, glosado, recuperado, pago = (apresentado-glosado)+recuperado,
    qtd_contas, qtd_glosas. Usa Sum/Count SQL (nunca float)."""

# apps/contas/services/deep_lookup.py
def buscar_conta(numero_conta: str, unidade_id) -> ContaMedica | None:
    """Deep lookup exato por numero_conta (+ numero_guia/senha opcional). Prefetch itens + glosas."""
```

### Endpoints (apps/contas/views.py, urls.py)

| Método | Path | Propósito |
|--------|------|-----------|
| `GET` | `/api/v1/contas/` | Lista paginada; params: `numero_conta`, `q` (paciente_ref ou senha), `competencia` (normalizado p/ MM/AAAA), `categoria` (`opme`/`demais`), `status` (`recebida`/`com_glosa`/`em_recurso`), `unidade_id`. Retorna também `totais_do_recorte` (apresentado/glosado/recuperado/pago) p/ reatividade dos cards. |
| `GET` | `/api/v1/contas/{id}/` | Conta completa (totais + vínculos + itens com status individual + `eh_opme` + `categoria`). |
| `POST` | `/api/v1/contas/{id}/itens/{item_id}/categoria/` | Marca `tipo_item=opme|nao_opme`; **efeito colateral:** persiste regra no dicionário dinâmico OPME (Feature 016). |
| `GET` | `/api/v1/contas/parser-competencia/?texto=<input>` | Utilidade de normalização temporal; retorna `{competencia, inicio, fim}`. |

- **Query params `competencia`**: aplicam filtro `data_atendimento` no intervalo `[inicio, fim]` da competência.
- **Ordenação default**: `numero_conta` + `-data_atendimento`.

### Permissões

- `IsActiveAuthenticated` (acesso pleno operacional — Feature 015 abole gate por perfil).
- `unidade_id` obrigatório (CONST-012); queryset filtrado pelo hospital ativo (`RN-012-07`).

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-012-01** | Conta com apresentado=1000, glosado=200, recuperado=50 | `total_pago = (1000-200)+50 = 850`; `total_glosado=200`; `total_recuperado=50` (RN-012-01). |
| **AC-012-02** | Contas em 01/2026 e 02/2026; filtro `competencia=01/2026` | Os 4 cards refletem estritamente as contas de 01/2026 (RN-012-02). |
| **AC-012-03** | Parser `01/2026`, `01/26`, `1/2026`, `15/01/2026`, `31/01/26` | Todos retornam `01/2026`; `13/2026` → `422` (RN-012-05). |
| **AC-012-04** | Busca por nº da conta existente | Retorna conta completa com itens, status individual, `eh_opme`, totais (RN-012-03). |
| **AC-012-05** | Filtro `categoria=opme` em conta mista | Retorna apenas itens `tipo_item=OPME`; `categoria=demais` retorna os demais (RN-012-04). |
| **AC-012-06** | Endpoint de filtros de status | Não existe "Não Recebida"; `em_recurso` espelha itens glosados sem abrir fluxo de envio (RN-012-06). |
| **AC-012-07** | Selecionar hospital A vs B | Toda query/agregação reflete apenas o hospital selecionado (RN-012-07). |

---

## Fora de Escopo

- Conciliação bancária / recebíveis complexos.
- Fluxo transacional de envio de recurso de glosa (permanece camada analítica passiva).
- Novos hospitais além de Santa Thereza / Palmas.

---

## Dependências

| Dependência | Tipo | Uso |
|-------------|------|-----|
| Feature 015 (multi-tenancy owner) | backend | `owner` de edições de itens e filtros |
| `apps/contas` existente | backend | `ContaMedica`, `ItemConta` |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Serviços (parser, agregação, deep lookup) | 4 | 1 dia |
| Endpoints + filtros | 3 | 1 dia |
| KPIs reativos | 2 | 0.5 dia |
| Testes TDD | 4 | 1 dia |
| **Total** | **13** | **~3.5 dias** |

---

## Próximos Passos (Quando Ativar)

1. Criar branch `feature/012-contas-tiss`.
2. Implementar `parser_competencia.py`, `aggregacao_tiss.py`, `deep_lookup.py`.
3. Expor endpoints e filtros de status/categoria/competência.
4. Testes TDD (AC-012-01 a AC-012-07).
5. Integração frontend (Feature 012-FE).