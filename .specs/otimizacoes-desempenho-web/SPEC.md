# SPEC: Otimizações de Desempenho Web — Frontend Flutter + Infra (`otimizacoes-desempenho-web`)

- **Status:** `CLOSED`
- **Data:** `2026-11-30`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** `Frontend (Flutter 3.50 Web / dart2js+Skia) + Infra (nginx / docker-compose)`
- **Baseline (Lighthouse 13.6, página de login `:8080`, 2026-11-30):**

| Categoria / métrica | Valor baseline | Meta pós-otimização |
| :--- | :--- | :--- |
| Performance | **0.67** | `>= 0.85` |
| Total Blocking Time (TBT) | **1700 ms** | `<= 300 ms` |
| Speed Index | **6.7 s** | `<= 4.0 s` |
| Main-thread work | **3.9 s** | `<= 2.0 s` |
| Bootup time (JS) | **3.0 s** | `<= 1.2 s` |
| Max Potential FID / INP | **850 ms** | `<= 300 ms` |
| LCP | 1.4 s ✅ | manter `<= 2.5 s` |
| CLS | 0.004 ✅ | manter `<= 0.1` |
| Accessibility | 1.00 ✅ | manter `>= 0.95` |
| Best Practices | 0.81 | `>= 0.90` |
| SEO | 0.91 | `>= 0.90` |

## 1. Contexto & Objetivo

- **Problema:** O frontend Flutter Web serve um bundle pesado — **`main.dart.js` = 4.19 MB** + **`canvaskit.wasm` = 5.2 MB** (Google CDN, sem cache imutável eficiente) + `NOTICES` (1.4 MB). Resultado: **Performance 0.67**, TBT 1700 ms e Speed Index 6.7 s. A build usa `--dart-define=FLUTTER_WEB_USE_SKIA=true` (renderer CanvasKit), e o nginx não aplica cache imutável aos assets hasheados nem compressão `br` para WASM/JS.

- **Estratégia:** Otimizações organizadas em **etapas incrementais e independentes**, cada uma com critério de aceite mensurável no Lighthouse, priorizadas por **maior impacto ÷ menor risco**. Nenhuma etapa altera lógica de negócio, API, RBAC ou dados.

- **Escopo IN:**
  - **Etapa 1 — Infra de entrega (alto impacto, baixo risco):** cache imutável (`Cache-Control: max-age=31536000, immutable`) para assets hasheados no nginx; compressão `brotli`/`gzip` para JS/WASM/JSON/fonts; remover `NOTICES` do build; `manifest.json` e metadados PWA corretos (nome/cores/descrição reais); service worker com pré-cache.
  - **Etapa 2 — Bundle Flutter (alto impacto, risco médio):** reduzir `main.dart.js` via code-splitting (lazy import de telas pesadas: dashboard com `fl_chart`, PDF, `permission_handler`, `file_picker`); confirmar tree-shaking (deps não usadas no caminho de login); considerar `--wasm` (skwasm) com fallback JS após medir; self-host de fontes com `font-display: swap` + subset.
  - **Etapa 3 — Runtime / INP (médio impacto):** reduzir trabalho na main thread em telas de dados (agrupamento de rebuilds Riverpod, `const`, `itemExtent` em listas longas, `Builder`/`RepaintBoundary`), dividir tarefas longas que atravessam `setState`.
  - **Etapa 4 — Medição & regressão (governança):** script Lighthouse local (`scripts/`) + gate de CI que falha quando CWV/Lighthouse regridem além dos thresholds; adicionar `web/index.html` `theme-color`/meta corretos; documentar.

- **Escopo OUT:**
  - Alterar contratos de API, RBAC, rotas, lógica de negócio ou backend.
  - Reescrever telas do zero.
  - Remover funcionalidades (PDF, gráficos, uploads).
  - Mudar o modelo de autenticação/sessão.

## 2. Modelos de Domínio & Persistência

- **Sem efeitos de domínio/persistência.** `PII: NONE`. Mudanças exclusivamente na **camada de entrega web e apresentação** (build, `index.html`, config nginx, estrutura de código Flutter). Nenhuma tabela nova, nenhuma migração.

## 3. Contratos de API & Interfaces

- **Sem mudanças de contrato de API.** Mudanças de interfaces:
  - **Build (etapa 2):** `frontend/build-web-stable.sh` passa a aceitar flags explícitas de perfil (`--release`, `--wasm`) e usa `--tree-shake-icons` (já implícito) e, se aplicável, `--web-renderer`/`--wasm`. O output continua em `build/web/` (inalterado para o nginx).
  - **Infra (etapa 1):** `nginx/conf.d/default.conf` ganha blocos `location` com cache imutável para `/flutter_bootstrap.js`, `/main.dart.js`, `/canvaskit/`, `/assets/`, `/icons/` (assets hasheados) e habilita `brotli_static`/`gzip_static` para tipos web; `manifest.json` (gerado pelo Flutter via `web/manifest.json`) com nome/cores reais.
  - **Governança (etapa 4):** `scripts/lighthouse-check.sh` (raiz do repo) que roda Lighthouse contra `http://localhost:8080/` e falha (exit != 0) se Performance `< 0.85` ou TBT `> 400 ms` ou LCP `> 2.5 s`; hook de CI (`.github/workflows/`) invocando-o.

## 4. Regras de Negócio & Invariantes (UX)

- `UX-01` (**Sem regressão funcional):** nenhuma tela perde funcionalidade; mudanças de bundle/lazy-import mantêm o mesmo comportamento observável.
- `UX-02` (**Cache imutável seguro):** apenas assets **hasheados** (nome com hash de conteúdo) recebem `immutable`; `index.html` e `manifest.json` **nunca** ficam em cache longo (sempre `no-cache`/`must-revalidate`) para permitir deploy atômico.
- `UX-03` (**Primeira renderização estável):** splash (`#opme-splash`) permanece até `flutter-first-frame`; nenhuma otimização reduz a confiabilidade da primeira tela.
- `UX-04` (**Acessibilidade preservada):** `prefers-reduced-motion` continua respeitado; não remover `aria-label`/roles existentes; a11y não regride abaixo de `0.95`.
- `UX-05` (**PWA íntegro):** `manifest.json` e service worker não quebram instalação/atualização; cor/descrição coerentes com a marca.

## 5. Conformidade LGPD & Segurança (Zero-Trust)

- `PII: NONE` — otimizações de build/entrega, sem coleta/processamento novo de dados pessoais.
- `SEC-01` (**Sem expor source maps):** manter `--no-source-maps` em produção; o `canvaskit.js.symbols` não é servido publicamente via cache imutável sem necessidade.
- `SEC-02` (**Sem depender de CDN não confiável):** avaliar self-host do CanvasKit (em vez de `www.gstatic.com`) para reduzir dependência de terceiros e permitir cache imutável controlado e CSP previsível.
- `SEC-03` (**Compressão sem vazamento):** `brotli_static`/`gzip_static` servem apenas arquivos pré-comprimidos já existentes no build (`*.br`/`.gz`), sem processamento dinâmico de respostas sensíveis.

## 6. Edge Cases & Modos de Falha

- `EC-01` (**Cache imutável vs deploy):** se `index.html` ficar em cache longo, usuários veem bundle velho. Mitigação: `index.html` com `no-cache`; assets hasheados imutáveis (o nome do arquivo muda a cada build).
- `EC-02` (**WASM não suportado):** `--wasm` (skwasm) requer WebAssembly; manter fallback JS (dart2js) e servir o perfil correto via detection, sem quebrar navegadores sem WASM.
- `EC-03` (**Lazy-import e FOUC):** telas com lazy import mostram `CircularProgressIndicator` durante carregamento do chunk; garantir que o splash/loading não pisca com a tela já montada.
- `EC-04` (**brotli ausente no build):** se não houver `*.br`, o `brotli_static on` deve degradar para gzip/identidade sem 404 (testar). Não quebrar o nginx com `try_files` de `.br` inexistente.
- `EC-05` (**CI/Lighthouse flaky):** Lighthouse em CI pode variar; usar **múltiplas execuções + mediana** e tolerância (ex.: média de 3 runs), e rodar contra build local (não interferir no stack de produção).

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

> Métricas medidas com **Lighthouse 13.x** (chrome standalone headless) contra `http://localhost:8080/`, média de **3 execuções**, mesmo perfil de baseline.

### `AC-01`: Cache imutável e compressão aplicados no nginx
- **Test Target:** `nginx/conf.d/default.conf` + `curl -I` de assets hasheados
- **Given** um asset hasheado (`main.dart.js`, `/assets/`, `/canvaskit/`)
- **When** o nginx serve esse asset com `Cache-Control` verificado via `curl -sI`
- **Then** o header contém `immutable` e `max-age>=31536000`
- **And** `index.html` retorna `Cache-Control: no-cache`
- **And** JS/WASM são servidos com `Content-Encoding: br` (ou `gzip`) quando o `*.br`/`.gz` existir no build
- **Impacto:** reduz transferência de rede e tempo de cache miss.

### `AC-02`: Transferência de bytes do bundle reduzida
- **Test Target:** build Flutter + Lighthouse `total-byte-weight`
- **Given** o novo build web
- **When** Lighthouse mede o `total-byte-weight` e `network-requests` da carga inicial
- **Then** a soma dos recursos de carregamento inicial é **menor** que o baseline (2.935 KiB de payload transferido + 5.2 MB do CanvasKit sob demanda)
- **And** o `main.dart.js` servido é **menor** que 4.19 MB (via code-splitting / wasm / tree-shaking)
- **Impacto:** menor LCP e rede.

### `AC-03`: Core Web Vitals de interação no alvo
- **Test Target:** Lighthouse
- **Given** a página de login carregada
- **When** Lighthouse mede TBT, INP/FID, bootup e main-thread work
- **Then** TBT `<= 300 ms`
- **And** bootup time `<= 1.2 s`
- **And** main-thread work `<= 2.0 s`
- **Impacto:** INP responsivo (etapa 3).

### `AC-04`: Performance e demais categorias no alvo
- **Test Target:** Lighthouse
- **Given** a build otimizada
- **When** Lighthouse audita performance, accessibility, best-practices, seo
- **Then** Performance `>= 0.85`
- **And** Accessibility `>= 0.95`
- **And** Best Practices `>= 0.90`
- **And** SEO `>= 0.90`
- **Impacto:** parâmetro objetivo de qualidade (etapas 1–4).

### `AC-05`: Sem regressão funcional e de testes
- **Test Target:** `flutter test`, `flutter analyze`, navegação manual
- **Given** todas as otimizações aplicadas
- **When** rodo `flutter test` (suíte completa) e `flutter analyze`
- **Then** nenhuma falha nova
- **And** o app continua carregando (splash → login → telas) sem erro de console
- **And** `PII: NONE`, sem source maps expostos
- **Impacto:** garante que a otimização não quebrou o produto (gate final).