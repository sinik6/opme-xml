# Feature 019 — Tarefas

> Ordem DAG: B1 → F1 → F2 → F3 → F4 → F5 → D1. Cada tarefa termina com verificação própria.

## Backend

- [ ] **B1 — `totais` na resposta paginada (TDD-RED → GREEN)**
  - [ ] B1.1 Criar `backend/apps/glosas/tests/test_itens_mais_glosados_paginacao.py` com os 3 testes do plan §1.2 (RED).
  - [ ] B1.2 Patch em `views.py` (`itens_mais_glosados`, `contas_por_item_glosado`) injetando `totais` na resposta paginada (GREEN).
  - [ ] B1.3 Rodar suíte `apps/glosas` (CI/local com PG) — sem regressão.

## Frontend

- [ ] **F1 — `api_client.dart`: adicionar métodos finais**
  - [ ] F1.1 `getItensMaisGlosados`, `getContasPorItemGlosado` (competência obrigatória, `unidade_id`).
  - [ ] F1.2 `getMateriaisGlosas` + `exportarMateriaisGlosas` (bytes, filtros preservados).

- [ ] **F2 — `api_client.dart`: remover código morto (RN-019-07)**
  - [ ] F2.1 Remover `updateGlosa`, `getGlosaHistorico`, `acaoEmLoteGlosas`, `getPrevisoesPagamento`, `createPrevisaoPagamento`, `updatePrevisaoPagamento`.
  - [ ] F2.2 Remover `getGlosa`/`getGlosas`/`getGlosasResumo`/`getMotivosGlosa` se (e somente se) `grep` mostrar zero usos após F3.
  - [ ] F2.3 Gate: `grep -rnE "acao_em_lote|/historico/|previsoes|updateGlosa|acaoEmLote" frontend/lib` → vazio.

- [ ] **F3 — Nova tela `glosas_conferencia_screen.dart` (RN-019-01/02/03/10/11)**
  - [ ] F3.1 Modelos leves + providers `family` com chaves imutáveis.
  - [ ] F3.2 Header + filtro de competência (`MM/AAAA` validado) + KPIs de `totais`.
  - [ ] F3.3 Tab Conferência: busca, tabela agregada, coluna Tipo com destaque OPME discreto, ação `▸`.
  - [ ] F3.4 Drawer/bottom-sheet de contas vinculadas (totais do sub-endpoint).
  - [ ] F3.5 Tab Materiais & Glosas: filtros (`q`, `codigo_glosa`, `status_glosa`), tabela de 5 colunas, card de totais, botões Exportar XLSX/CSV (download web-safe `web_download.dart`).
  - [ ] F3.6 Estados loading/vazio/erro + `StaggeredEntrance` única + `disableAnimations`.

- [ ] **F4 — Roteamento e navegação**
  - [ ] F4.1 `/glosas` → `GlosasConferenciaScreen`; remover rota `/glosas/:id` e imports.
  - [ ] F4.2 Excluir `glosas_lista_screen.dart` e `glosa_detalhe_screen.dart`.
  - [ ] F4.3 `app_shell.dart`: label → "Conferência de Glosas".

- [ ] **F5 — Testes Flutter (AC-019-07)**
  - [ ] F5.1 `test/glosas_conferencia_test.dart` (KPIs, tabela, drawer, 5 colunas, vazio/erro) com providers overridden.
  - [ ] F5.2 `flutter analyze` limpo; `flutter test` verde.

## Documentação

- [ ] **D1 — SDD & README**
  - [ ] D1.1 Marcar tasks concluídas; atualizar critérios de aceite executados.
  - [ ] D1.2 README: endpoints da seção Glosas atualizados (consulta only).
  - [ ] D1.3 Commit Conventional: `feat(glosas): conferência de itens mais glosados + controle passivo de materiais (frontend)`.

## Definition of Done (da feature)

1. spec/plan/tasks atualizados e marcados
2. `flutter analyze` + `flutter test` verdes; `ruff check` backend limpo
3. Testes pytest novos passando (CI)
4. Gate AC-019-04 (grep de código morto) vazio
5. Nenhum link/import órfão das telas removidas
