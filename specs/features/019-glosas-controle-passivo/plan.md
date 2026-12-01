# Feature 019 — Plano

> Implementação fullstack mínima: 1 patch pequeno no backend (exposição de `totais`) + redesign
> da feature `glosas` no Flutter + limpeza de código morto. Sem migrations.

## 1. Backend (`backend/apps/glosas/views.py`)

### 1.1 Patch — `totais` na resposta paginada

- `itens_mais_glosados` (l.269): extrair o cálculo de `totais` para variável; quando
  `paginator.paginate_queryset` retornar página, montar `data = dict(paginator.get_paginated_response(page).data)`
  e injetar `data["totais"]`. Manter branch não paginado como fallback.
- `contas_por_item_glosado` (l.343): mesmo padrão, com
  `totais = {total_contas, valor_glosado_total, valor_recuperado_total}` calculado sobre a lista
  completa (antes da paginação).
- Decimal → `str(...)` (CONST-001) já garantido no código existente.

### 1.2 Testes (`backend/apps/glosas/tests/`)

- Novo arquivo `test_itens_mais_glosados_paginacao.py`:
  - `test_resposta_paginada_contem_totais` — cria 3 glosas de 2 itens, chama o endpoint com
    `page_size=2`, asserts: `count == 2+`, `results` tem 2 registros e `totais.valor_glosado_total`
    == soma **global** (das 3 glosas).
  - `test_contas_por_item_contem_totais` — sub-endpoint retorna `totais.total_contas` com
    paginação ativa.
  - `test_sem_competencia_retorna_400` (regressão do contrato atual).

## 2. Frontend (Flutter)

### 2.1 `api_client.dart` — adicionar (seção 7, Glosas)

```dart
Future<Map<String, dynamic>> getItensMaisGlosados({
  required String competencia,          // MM/AAAA (obrigatório — RN-019-01)
  Object? unidadeId,
  String? tipoItem,                     // filtro OPME/demais
  String? search,
  int pageSize = 50,
  int? page,
});
Future<Map<String, dynamic>> getContasPorItemGlosado({
  required String codigoItem,
  required String competencia,
  Object? unidadeId,
  int pageSize = 50,
  int? page,
});
Future<Map<String, dynamic>> getMateriaisGlosas({
  Object? unidadeId, String? q, String? codigoGlosa,
  String? statusGlosa, String? dataInicio, String? dataFim,
  int pageSize = 200,
});
Future<List<int>> exportarMateriaisGlosas({          // bytes + nome p/ download web
  required String formato, // 'xlsx' | 'csv'
  ResponseType responseType = ResponseType.bytes,
  ...mesmos filtros de getMateriaisGlosas,
});
```

Parâmetros `unidadeId` enviados como `unidade` (contrato `_materiais_queryset`) e
`unidade_id` nos endpoints de itens-mais-glosados (`_obter_unidade_id` lê `unidade_id`).

### 2.2 `api_client.dart` — remover (RN-019-07)

`updateGlosa`, `getGlosaHistorico`, `acaoEmLoteGlosas` (l.888–926) e
`getPrevisoesPagamento`, `createPrevisaoPagamento`, `updatePrevisaoPagamento` (l.1232–1271).
`getGlosa`/`getGlosas`/`getGlosasResumo`/`getMotivosGlosa` só permanecem se houver referência —
após remover as telas antigas, nenhum uso restará em `lib/` → remover também (`grep` valida).

### 2.3 Nova tela `features/glosas/presentation/screens/glosas_conferencia_screen.dart`

Estrutura (desktop ≥ 960px; mobile empilha, drawer vira bottom sheet):

```
Header: "Itens Mais Glosados — SERVIR"  [Competência MM/AAAA ▾]
KPIs:   [Itens Únicos] [Ocorrências] [Vl. Glosado] [Glosa Líquida]   (AnimatedKpiCard)
Tabs:   [Conferência | Materiais & Glosas]                            (TabBar sóbria)
└ Tab 1: busca + PaginatedTable (page/cursor via PageNumber → página numerada)
         linhas: #, Código, Descrição (+ registro ANVISA em caption), Tipo, Ocorr., Vl. Glosado, ▸
         drawer: Drawer lateral 480px (>=960) / modal bottom sheet (<960)
                 título "Contas onde {código} foi glosado" + totais + lista de contas
└ Tab 2: filtros (q, codigo_glosa, status_glosa) + tabela 5 colunas + card de Totais
         + FilledButton "Exportar XLSX" / OutlinedButton "Exportar CSV"
```

- Providers no próprio arquivo (padrão `relatorios_screen.dart`):
  - `itensMaisGlosadosProvider = FutureProvider.autoDispose.family<ItemPage, GlosaFiltroKey>`
  - `contasPorItemProvider = FutureProvider.autoDispose.family<ContasPage, ItemFiltroKey>`
  - `materiaisGlosasProvider = FutureProvider.autoDispose.family<MateriaisPage, MateriaisFiltroKey>`
  - Chaves imutáveis (`==`/`hashCode`) — anti loop `family` (lição remediacao).
- Tipos leves no topo do arquivo (`ItemGlosadoAgg`, `ContaVinculada`, `MateriaisRow`, páginas)
  parseados de `Map<String, dynamic>` com valores monetários como `String` → `Decimal`.
- `selectedUnidadeIdProvider` (shell) aplicado a todas as chamadas (CONST-012).
- Estados: `SkeletonTable` (loading), vazio com ícone + CTA "Ir para Importações", erro com retry.
- Animação única de entrada (`StaggeredEntrance`), drawer 220 ms `easeOutCubic`.

### 2.4 Remover

- `features/glosas/presentation/screens/glosas_lista_screen.dart` (inteiro)
- `features/glosas/presentation/screens/glosa_detalhe_screen.dart` (inteiro)
- Rota `/glosas/:id` em `app_router.dart` (l.149–157) + import do detalhe
- Imports/referências a métodos removidos (grep final AC-019-04)

### 2.5 `app_router.dart` / `app_shell.dart`

- `/glosas` → `GlosasConferenciaScreen` (mesmo path — sem breaking de deep link).
- Nav item: label "Glosas & Classificação OPME" → "Conferência de Glosas" (§2.3 refactor:
  a tela é conferência, não gestão); ícone `gavel` mantido (monocromático).

### 2.6 Testes Flutter (`test/glosas_conferencia_test.dart`)

- Override dos providers com fixtures sintéticas:
  - `testWidgets` KPIs renderizam valores de `totais` (R$ formatado, tabular).
  - `testWidgets` tabela exibe código/descrição/ocorrências e abre drawer ao clicar `▸`
    (drawer lista contas do item com mock do `contasPorItemProvider`).
  - `testWidgets` aba Materiais: exatamente 5 cabeçalhos de coluna + bloco de totais.
  - `testWidgets` estado vazio orienta importação; estado erro mostra retry.
- Sem rede: nenhum teste toca `ApiClient` real (padrão das suítes existentes).

## 3. Documentação

- `README.md` — seção "Gestão de Glosas": endpoints atualizados
  (`itens-mais-glosados`, `materiais`, `materiais/exportar`; remoção de escrita).
- Esta feature numerada em `specs/features/019-*` completa (spec/plan/tasks) — rastreabilidade SDD.

## 4. Impactos / riscos

| Risco | Mitigação |
|---|---|
| Backend quebrar testes existentes de glosas | Patch só adiciona chave `totais`; suíte `apps/glosas` roda no CI |
| Página numerada vs cursor (`PaginatedTable` espera cursor) | Tab 1 usa tabela própria com paginação por página (PageNumberPagination) ou carrega `page_size=200` com paginação client-side — decidido: **pagina por página numérica simples** com `next/previous` |
| Deep links `/glosas/:id` antigos | Rota removida cai no `errorBuilder` existente com CTA para dashboard |
