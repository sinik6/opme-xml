# SPEC: Desempenho do Frontend & Remoção de Glosa/Status/Atendimento (`perf-frontend-contas-tema-sanitizacao`)

- **Status:** `CLOSED`
- **Data:** `2026-12-01`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** `Frontend (Flutter 3.x / Web / Riverpod / GoRouter)`

## 1. Contexto & Objetivo

- **Problema:**
  1. A listagem de **Contas Médicas** congelava ao abrir/rolar: `PaginatedTable` envolvia **cada célula** de **cada linha** em `PaginatedRowEntrance` (1 `AnimationController` + 1 `Timer` por célula). Com `pageSize: 50` × 8 colunas ≈ **400+ controllers vivos** por página; qualquer rebuild (`setState`, scroll, tema) era caro.
  2. A troca para o **modo claro/escuro** congelava: `MaterialApp.router` usava `themeAnimationDuration: 250ms`, animando a **árvore inteira** a cada tema; `AppTheme.buildTheme` reconstruía um `ThemeData` completo a cada `OpmeApp.build`, sem garantia de identidade (invalidava `Theme.of` dependentes).
  3. O detalhe da Conta Médica ainda exibia a **aba/sessão de Glosas** ("Itens & Glosas", "Glosas e Recursos da Conta") e a tela de contas exibia **Status** e **Atendimento**, informações que não existirão mais no domínio.

- **Escopo IN:**
  - Eliminar a causa estrutural do freeze na tabela desktop (remover `PaginatedRowEntrance` por célula no `DataTable`; manter em cards mobile virtualizados).
  - Tornar a troca de tema instantânea (memoizar `ThemeData` por `(brightness, compact)`; `themeAnimationDuration: Duration.zero`).
  - Remover a aba/sessão de Glosas do detalhe da conta (`_buildGlosasTab`, estado `_glosas*`, `_loadGlosas`, tab "Itens & Glosas" → "Itens da Conta").
  - Remover Status e Atendimento das telas de contas (filtro "Status da Conta", ordenação por `data_atendimento`, `_DateFilterField` de Atendimento, linha "Data de Atendimento"; retitular "Dados da Conta e Rastreabilidade").
  - Adicionar testes de regressão (`performance_contas_test.dart`, `theme_switch_performance_test.dart`, `ui_sanitizacao_test.dart`).

- **Escopo OUT:**
  - Alterar contrato de API/dados, RBAC, rotas de navegação.
  - Mudar backend.
  - Reescrever telas do zero.
  - Virtualização de viewport do `DataTable` desktop (reduz ainda mais o custo, mas `pageSize: 50` já elimina o freeze; fica como follow-up).
  - Alterar `api_client.dart` (`getContas` mantém params opcionais `status`/`dataInicio`/`dataFim`/`ordering` — apenas não são mais enviados por `contas_lista`).

## 2. Modelos de Domínio & Persistência

- **Sem efeitos de domínio/persistência.** Mudanças 100% de apresentação e desempenho no frontend.
- **Tabelas/entidades tocadas:** nenhuma. `PII: NONE`.

## 3. Contratos de API & Interfaces

### `AppTheme.buildTheme`

```dart
static ThemeData buildTheme({required Brightness brightness, bool compact = false});
```

- **Comportamento:** memoizado. Para o mesmo `(brightness, compact)` retorna a **mesma instância** (`identical`).
- **Invariante:** o mapa cache tem no máximo 4 entradas (`light|dark × compact|true|false`); as chaves estáticas `lightTheme`/`darkTheme` compartilham o cache com `OpmeApp.build`.

### `MaterialApp.router` (frontend/lib/main.dart)

- `themeAnimationDuration: Duration.zero` — troca de tema sem animação da árvore inteira.

### `PaginatedTable` (frontend/lib/shared/widgets/paginated_table.dart)

- **Desktop** (`_buildDesktopTable`): cada célula envolta em `RepaintBoundary(key: ValueKey('row_<i>_cell_<j>'))` — **sem** `AnimationController`/`Timer`.
- **Mobile** (`_buildMobileCards`): mantém `PaginatedRowEntrance` por card (1 por linha, virtualizado por `ListView.builder`).

### Sem mudanças de contrato REST
- `GET /api/v1/contas/` — `contas_lista` deixa de enviar `status`/`data_inicio`/`data_fim`/`ordering`; o serializer backend não muda.
- `api_client.dart` — assinatura de `getContas` inalterada.

## 4. Regras de Negócio & Invariantes (UX/Perf)

- `UX-01` (**Uma camada dominante por tela**): a rota anima a entrada; seções não repetem fade+slide competitivo. A tabela desktop não anima por célula.
- `UX-02` (**Sem aninhamento de `FadeSlideIn`/`PaginatedRowEntrance` em `DataTable`**): `PaginatedRowEntrance` é usada somente em listas virtualizadas (cards mobile).
- `UX-04` (**`reduceMotion`**): `PaginatedRowEntrance` continua respeitando `MediaQuery.disableAnimations`.
- `UX-P1` (**Freeze de contas eliminado**): não mais de 1 `AnimationController` por linha não-animada no desktop; página fixada em 50 registros.
- `UX-P2` (**Troca de tema instantânea**): `themeAnimationDuration == Duration.zero` e `buildTheme` memoizado (identidade estável).
- `UX-R1` (**Sem Glosas na conta**): o detalhe da conta exibe apenas "Itens da Conta" e "Resumo & Composição"; nenhum texto "Glosas"/"glosas" na tela.
- `UX-R2` (**Sem Status/Atendimento**): listagem e detalhe de contas sem "Status da Conta", "Atendimento", "Data de Atendimento", "Ordenação" por data.

## 5. Conformidade LGPD & Segurança (Zero-Trust)

- `PII: NONE` — mudanças visuais e de desempenho; nenhum dado pessoal novo.
- **Mascaramento:** o detalhe da conta mantém o hash de paciente (`paciente_ref`) truncado; nenhum dado é exposto novo.
- **Segurança:** nenhuma superfície de rede alterada; sem mudança de RBAC/CORS.

## 6. Edge Cases & Modos de Falha

- `EC-01` (**Tabela com muitas linhas**): `pageSize: 50` limita o `DataTable` à página atual; `hasMore`/`onLoadMore` no rodapé. Para 4K, follow-up de virtualização de viewport.
- `EC-02` (**Rebuild por tema/scroll**): sem `AnimationController` por célula no desktop, rebuilds são baratos; `RepaintBoundary` isola o repaint por célula.
- `EC-03` (**`reduceMotion`**): animação reduzida a fade curto sem slide; nada quebra.
- `EC-04` (**`themeMode.system`**): alterna entre as mesmas instâncias memoizadas de light/dark.
- `EC-05` (**Payload sem `status_conta`/`data_atendimento`**): a UI não referencia mais esses campos; a tela renderiza sem eles.
- `EC-06` (**Testes/widget**): `flutter test` continua verde; animações com duration curta ou ausentes para não pendurar.

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

### `AC-P1`: A tabela desktop de Contas não anima por célula
- **Test Target:** `frontend/test/performance_contas_test.dart`
- **Given** uma `PaginatedTable` desktop com 60 linhas
- **When** a árvore é inspecionada após `pumpAndSettle`
- **Then** `find.descendant(of: DataTable, matching: PaginatedRowEntrance)` é `findsNothing` e `takeException()` é nulo

### `AC-P1b`: Tabela com 120 linhas renderiza sem travar
- **Test Target:** `frontend/test/performance_contas_test.dart`
- **Given** 120 linhas sintéticas
- **When** `pumpWidget` + `pumpAndSettle`
- **Then** construção < 3000ms, `takeException()` nulo, e as linhas `conta-0`/`conta-119` presentes

### `AC-P2`: Troca de tema é instantânea e memoizada
- **Test Target:** `frontend/test/theme_switch_performance_test.dart`
- **Given** `themeModeProvider` e `AppTheme`
- **When** `buildTheme` é chamado para o mesmo `(brightness, compact)` e o tema é alternado
- **Then** `identical(buildTheme(...), buildTheme(...))` para o mesmo par, `themeAnimationDuration == Duration.zero`, e o toggle não lança exceção

### `AC-R1`: Detalhe da conta não exibe Glosas
- **Test Target:** `frontend/test/ui_sanitizacao_test.dart`
- **Given** `ContaDetalheScreen` com `apiClientProvider` mockado (rotas reais `/api/v1/contas/...`)
- **When** a tela renderiza no caminho de sucesso (aba "Itens da Conta" e "Resumo & Composição")
- **Then** `find.textContaining('Glosas')` e `find.textContaining('glosas')` são `findsNothing` e `takeException()` é nulo

### `AC-R2`: Contas não exibem Status nem Atendimento
- **Test Target:** `frontend/test/ui_sanitizacao_test.dart`
- **Given** `ContasListaScreen` e `ContaDetalheScreen` com API mockada
- **When** as telas renderizam no caminho de sucesso
- **Then** `find.text('Status da Conta')`, `find.text('Atendimento (Início)')`, `find.text('Atendimento (Fim)')`, `find.text('Data de Atendimento')` são `findsNothing` (com `skipOffstage: false` na lista)

### `AC-05`: Sem regressão funcional
- **Test Target:** suíte existente `frontend/test/` + `flutter analyze`
- **Given** as mudanças visuais
- **When** `flutter test` e `flutter analyze` (arquivos tocados) são executados
- **Then** passam; apenas avisos pré-existentes permanecem

## Diagramas

### Arquitetura de animação: antes × depois (PaginatedTable)

```mermaid
graph TD
    subgraph ANTES
        A[PaginatedTable desktop] --> B[DataRow 1..50]
        B --> C[DataCell 1..8]
        C --> D[PaginatedRowEntrance<br/>1 AnimationController + 1 Timer]
        D --> E[Freeze: 400+ controllers<br/>em todo rebuild]
    end

    subgraph DEPOIS
        F[PaginatedTable desktop] --> G[DataRow 1..50]
        G --> H[DataCell 1..8]
        H --> I[RepaintBoundary<br/>sem vSync / sem controller]
        I --> J[Rebuild barato]
    end
```

### Troca de tema: memoização

```mermaid
flowchart LR
    K[OpmeApp.build] --> L{buildTheme}
    L --> M{_cache existe?}
    M -- sim --> N[retorna instância cacheada<br/>identical]
    M -- não --> O[constrói _buildTheme<br/>grava no _cache]
    O --> N
    N --> P[themeAnimationDuration: Duration.zero<br/>troca instantânea]
```

### Fluxo de remoção de Glosa/Status/Atendimento

```mermaid
flowchart LR
    Q[ContaDetalheScreen] --> R[Tabs]
    R --> S["Itens da Conta (n)"]
    R --> T["Resumo & Composição"]
    U[ContasListaScreen] --> V[Filtros]
    V --> W[Busca + Convênio]
    X[Dados da Conta e Rastreabilidade] --> Y[Unidade, Convênio, Internação, Alta, Envio]
```