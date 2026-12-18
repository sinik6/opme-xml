# SPEC: Refinamento de Animações no Frontend Flutter (anti-sobreposição & qualidade) (`refinamento-animacoes-frontend`)

- **Status:** `CLOSED`
- **Data:** `2026-11-29`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** `Frontend (Flutter 3.x / Web / Riverpod / GoRouter)`

## 1. Contexto & Objetivo

- **Problema:** As animações do app estão distribuídas de forma que, em diversas telas, **três camadas de movimento rodam simultaneamente**, gerando efeito de "sobreposição"/ruído visual:
  1. **Transição de rota global** — `buildSmoothTransitionPage` (fade + slide `12px`, `220ms`, `easeOutCubic`) aplicada a **todas** as 17 rotas.
  2. **Entrada por seção** — `FadeSlideIn` escalonado (delays 0–160ms) em cada card/seção dentro da tela.
  3. **Micro-animações internas** — `AnimatedKpiCard` (hover/press), `AnimatedKpiValue` (interpolação numérica), `HoverScaleCard`, `StatusPulseBadge`, `AnimatedSwitcher` de loading→content.

  Combinadas, `FadeSlideIn` aninhados (ex.: `login_screen.dart:120` dentro de `:86`; `configuracoes_screen.dart:478` sobre cartões internos) e `FadeSlideIn` dentro de telas já cobertas por `AnimatedSwitcher` (ex.: `dashboard_screen.dart:169`+`:519`) produzem movimento duplicado e distração. Paralelamente, duas telas (`importacoes_lista_screen.dart` e `mapeamentos_screen.dart`) e a tabela compartilhada `PaginatedTable` **não têm animação de entrada**, criando inconsistência de percepção entre telas.

- **Regra de Ouro:** Não alterar lógica de dados/navegação/estado; mudanças são **estritamente visuais** (camadas de animação, timing, consistência). Não reescrever arquivos; refinar os pontos identificados.

- **Escopo IN:**
  - Eliminar a **sobreposição de camadas**: escolher uma camada dominante por tela (rota OU entrada por seção, nunca ambas com slide/opacidade competitiva) e remover/neutralizar `FadeSlideIn` redundantes quando a rota já anima o conteúdo.
  - Destensionar aninhamentos: remover `FadeSlideIn` interno quando o pai já anima a região.
  - Harmonizar timing/curves em todo o app (padrões consistentes de duration e `Curves.easeOutCubic`, com delays escalonados controlados).
  - Adicionar animação de entrada de conteúdo às telas `importacoes_lista_screen.dart` e `mapeamentos_screen.dart`.
  - Adicionar animação de entrada de **linhas** na tabela compartilhada `PaginatedTable` (fade/slide sutil por linha, sem conflito com os 2 `ScrollController`s existentes).

- **Escopo OUT:**
  - Alterar contrato de API/dados, RBAC, rotas, lógica de negócio.
  - Mudar backend.
  - Reescrever telas do zero.
  - Alterar `PaginatedTable` de forma que quebre a rolagem horizontal/vertical atual.

## 2. Modelos de Domínio & Persistência

- **Sem efeitos de domínio/persistência** — camada de apresentação puramente. `PII: NONE`.

## 3. Contratos de API & Interfaces

- **Sem mudanças de contrato de API.** Esta spec é de **componentes/UX**:
  - Padrões de duração (constantes reutilizáveis em `shared/widgets/animations.dart`):
    - Rota/entrada de tela: `220ms` (manter), reverso `160ms`.
    - Entrada de card/seção: `180ms` com delay escalonado `60ms` entre itens, máx. `300ms`.
    - Interpolação de valor KPI: `300ms`.
    - Hover/press de card: `140–180ms`.
    - Skeleton shimmer: `1800ms` loop.
  - **Nova API de componente:** um wrapper `StaggeredEntrance` (ou equivalente) em `shared/widgets/animations.dart` que anima uma lista de filhos em sequência com um único controller, evitando `FadeSlideIn` aninhados.

## 4. Regras de Negócio & Invariantes (UX)

- `UX-01` (**Uma camada dominante por tela):** se a rota anima a entrada global, seções **não** repetem fade+slide na mesma carga; usam apenas `AnimatedSwitcher`/valor quando houver troca de estado.
- `UX-02` (**Sem aninhamento de `FadeSlideIn`):** um `FadeSlideIn` não pode envolver outro `FadeSlideIn` na mesma subárvore.
- `UX-03` (**Consistência de timing):** delays escalonados seguem passo `60ms` e cap `300ms`; duração única `180ms` para cards.
- `UX-04` (**Reduzir movimento com `reduceMotion`):** respeitar `MediaQuery.disableAnimations` / `reduceMotion` para acessibilidade, desativando slide (mantendo apenas fade curto).
- `UX-05` (**Acessibilidade & foco):** animações não bloqueiam interação; estados de foco/hover permanecem.
- `UX-06` (**Cobertura mínima):** `importacoes_lista_screen.dart` e `mapeamentos_screen.dart` passam a ter entrada animada; `PaginatedTable` anima linhas de forma sutil.

## 5. Conformidade LGPD & Segurança (Zero-Trust)

- `PII: NONE` — mudanças visuais, sem dados pessoais novos. Respeitar `MediaQuery.disableAnimations` (acessibilidade/`prefers-reduced-motion`).

## 6. Edge Cases & Modos de Falha

- `EC-01` (**Flicker na entrada com dados lentos):** a entrada animada só dispara quando o conteúdo está pronto (não animar skeleton + conteúdo simultaneamente).
- `EC-02` (**`PaginatedTable` rolagem):** animação de linha não interfere nos `ScrollController`s horizontal/vertical; usa `AnimatedBuilder`/`TweenAnimationBuilder` por linha sem reordenar viewport.
- `EC-03` (**`reduceMotion` ativo):** animações reduzem para fade curto/sem slide; nada quebra.
- `EC-04` (**Testes/widget):** `flutter test` continua verde; animações usam `duration` curtas para não pendurar testes (ou desativáveis em ambiente de teste).

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

### `AC-01`: Sem sobreposição de camadas competitivas por tela
- **Test Target:** `frontend/test/animation_layer_test.dart` (widget smoke + inspeção de árvore)
- **Given** as telas `dashboard`, `glosa_detalhe`, `glosas_lista`, `login`, `configuracoes`, `itens_busca`, `conta_detalhe`
- **When** a árvore de widgets é inspecionada após a entrada
- **Then** nenhuma subárvore possui `FadeSlideIn` aninhado dentro de outro `FadeSlideIn` na mesma região, e não há `FadeSlideIn` por seção competindo com a transição de rota na carga inicial (≤1 camada de entrada ativa)

### `AC-02`: Telas sem animação passam a ter entrada
- **Test Target:** `frontend/test/animation_layer_test.dart`
- **Given** `importacoes_lista_screen.dart` e `mapeamentos_screen.dart`
- **When** a tela é montada com conteúdo carregado
- **Then** os cards/conteúdo entram com a transição padrão (fade/slide sutil escalonado)

### `AC-03`: `PaginatedTable` anima linhas sutilmente
- **Test Target:** `frontend/test/animation_layer_test.dart`
- **Given** uma `PaginatedTable` com linhas de dados
- **When** as linhas são renderizadas
- **Then** cada linha entra com fade/slide sutil (passo `60ms`) sem conflitar com a rolagem horizontal/vertical

### `AC-04`: `reduceMotion` respeitado
- **Test Target:** `frontend/test/animation_layer_test.dart`
- **Given** `MediaQuery.disableAnimations == true` (ou `reduceMotion`)
- **When** qualquer tela monta
- **Then** o movimento é reduzido a fade curto (sem slide), sem erro e sem bloqueio de interação

### `AC-05`: Sem regressão funcional
- **Test Target:** suíte existente `frontend/test/` + `flutter analyze`
- **Given** as mudanças visuais
- **When** `flutter test` e `flutter analyze` são executados
- **Then** passam com `exit code 0`, sem quebra de navegação, estado ou rolagem