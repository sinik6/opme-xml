# Feature 019: Glosas — Conferência de Itens Mais Glosados e Controle Passivo de Materiais (Frontend)

> **Status:** Concluída (Fechada em 2026-12-18).
> **Fontes de verdade:** `.specs/opme-xml-refactor-2026/SPEC.md` (§2.3, INV-01, AC-02/AC-03),
> `.specs/controle-passivo-materiais-glosas/SPEC.md` (INV-01 a INV-06, AC-01 a AC-05),
> `specs/constitution.md` (CONST-001, CONST-002, CONST-006, CONST-012).
> **Motivação:** o backend já expõe os endpoints finais (`/glosas/itens-mais-glosados/`,
> `/glosas/itens-mais-glosados/{codigo_item}/contas/`, `/glosas/materiais/`, `/glosas/materiais/exportar/`),
> mas o frontend ainda usa a tela antiga de "gestão de glosas" e chama endpoints **removidos**
> (`PATCH /glosas/{id}/`, `/glosas/{id}/historico/`, `/glosas/acao_em_lote/`, `/pagamentos/previsoes/`).

## Contexto e objetivo

O módulo de glosas migrou de "gestão de recurso ativo" para **controle passivo de materiais e
conferência de itens mais glosados**. O backend é ReadOnly (`GlosaViewSet(ReadOnlyModelViewSet)`)
e os endpoints de escrita foram removidos. O frontend, porém, ainda possui a tela antiga
(`glosas_lista_screen.dart`, `glosa_detalhe_screen.dart`) com ações em lote, histórico e seletor
de convênio — código que hoje produz **404/405 em runtime**.

Objetivo: entregar a tela final de glosas conforme as specs mais recentes, remover todo código
morto do `api_client.dart` e do roteador, e garantir que os KPIs globais estejam disponíveis na
resposta paginada do backend.

## Usuários e permissões

- Todos os usuários autenticados (acesso pleno operacional igualitário — SPEC-011).
- Isolamento por unidade permanece no backend (`_obter_unidade_id` / escopo anti-BOLA).
- Sem operação de escrita: não há permissão a modelar no frontend.

## Regras de negócio

| ID | Regra |
|----|-------|
| **RN-019-01** | `/glosas` renderiza "Conferência de Itens Mais Glosados — SERVIR": KPIs, filtro de competência `MM/AAAA` (obrigatório — backend rejeita sem), busca, tabela agregada por `codigo_item` e drawer de contas vinculadas (layout §2.3 do refactor-2026). |
| **RN-019-02** | KPIs (Total Itens Únicos, Total Ocorrências, Valor Glosado Total, Glosa Líquida) vêm do bloco `totais` da API — **agregados globais**, nunca calculados sobre a página atual. |
| **RN-019-03** | Tabela: `#`, Código, Descrição, Tipo (com destaque discreto para OPME), Ocorrências, Vl. Glosado e ação `▸` que abre drawer/bottom-sheet com as contas do item (`numero_conta`, `numero_guia`, unidade, competência, ocorrências, Vl. Glosado, Vl. Recuperado). |
| **RN-019-04** | Aba "Materiais & Glosas" segue o **contrato estrito de 5 campos** (`codigo_item`, `nome_item`, `valor`, `codigo_glosa`, `valor_glosa`) + totais (`valor`, `valor_glosa`, `valor_liquido`). Nenhum campo de auditoria/recurso é exibido (INV-01/INV-02 controle-passivo). |
| **RN-019-05** | Exportação via `GET /api/v1/glosas/materiais/exportar/?formato=xlsx|csv` preservando os filtros ativos (5 colunas + linha TOTAL). |
| **RN-019-06** | **Zero escrita em glosas**: nenhuma chamada `PATCH/POST /glosas/*` no frontend (INV-01 refactor-2026). |
| **RN-019-07** | Código morto removido do `api_client.dart`: `updateGlosa`, `getGlosaHistorico`, `acaoEmLoteGlosas`, `getPrevisoesPagamento`, `createPrevisaoPagamento`, `updatePrevisaoPagamento`; telas `glosas_lista_screen.dart` e `glosa_detalhe_screen.dart` e a rota `/glosas/:id` excluídas. |
| **RN-019-08** | Sem seletor de convênio na tela de glosas (SERVIR único — refactor-2026 §1.6); o seletor global de unidade do shell é preservado (CONST-012). |
| **RN-019-09** | Valores monetários formatados por `CurrencyFormatter` (2 casas, R$, tabular figures — CONST-001); códigos de item exibidos como texto (CONST-004). |
| **RN-019-10** | Estados de carregamento (skeleton/shimmer), vazio (com direção: importar demonstrativo do Servir) e erro (com retry) em todas as abas. |
| **RN-019-11** | Animações: uma camada por tela (`StaggeredEntrance`), 180–220 ms `easeOutCubic`, respeitando `MediaQuery.disableAnimations` (spec refinamento-animacoes). |
| **RN-019-12** | Backend: `itens-mais-glosados` e `itens-mais-glosados/{codigo_item}/contas/` retornam `totais` também na resposta paginada (hoje o bloco só existe no branch não paginado — inalcançável). |

## Fluxo principal

1. Usuário abre `/glosas`; a tela carrega a competência mais recente disponível ou `MM/AAAA` corrente.
2. Frontend chama `GET /api/v1/glosas/itens-mais-glosados/?competencia=MM/AAAA&unidade_id=...&page_size=50`.
3. KPIs renderizam de `totais`; tabela renderiza `results` ordenado por maior `valor_glosado_total`.
4. Clique em `▸` abre drawer: `GET /api/v1/glosas/itens-mais-glosados/{codigo_item}/contas/?competencia=...`.
5. Aba "Materiais & Glosas": `GET /api/v1/glosas/materiais/` com filtros (unidade, `q`, `codigo_glosa`, `status_glosa`, datas) → tabela de 5 colunas + totais; botão Exportar → download xlsx/csv.

## Casos de borda e erros

- Competência sem dados → estado vazio com orientação ("Importe demonstrativos do Servir…").
- Backend `400` por competência ausente/inválida → validação client-side antes da chamada.
- Item sem contas vinculadas (glosa de nível conta) → drawer exibe vazio explicativo.
- `401` → interceptador existente renova sessão; `403` → mensagem de escopo de unidade.

## Critérios de aceite (Dado / Quando / Então)

- **AC-019-01:** **Dado** usuário autenticado em `/glosas`, **quando** seleciona a competência `01/2026`, **então** os KPIs exibem os valores de `totais` (globais) e a tabela lista itens ordenados por valor glosado.
- **AC-019-02:** **Dado** um item na tabela, **quando** clico em `▸`, **então** o drawer lista as contas daquele `codigo_item` com total de contas e valores do bloco `totais` do sub-endpoint.
- **AC-019-03:** **Dado** a aba "Materiais & Glosas", **quando** carregada, **então** exibe exatamente as 5 colunas + totais (`valor`, `valor_glosa`, `valor_liquido`), e "Exportar XLSX/CSV" baixa o arquivo com os filtros ativos.
- **AC-019-04:** **Dado** o código migrado, **quando** executado `grep -E "acao_em_lote|/historico|previsoes|updateGlosa" frontend/lib`, **então** nenhum resultado é encontrado.
- **AC-019-05:** **Dado** a rota `/glosas/:id` removida, **quando** o app navega, **então** não existem links ou imports órfãos (`flutter analyze` sem erros).
- **AC-019-06:** **Dado** `GET itens-mais-glosados` paginado, **quando** o backend responde, **então** o JSON contém `count`, `next`, `previous`, `results` **e** `totais` (teste pytest novo).
- **AC-019-07:** **Dado** a suíte Flutter, **quando** `flutter analyze` + `flutter test` rodam, **então** tudo verde, incluindo novos testes de widget da tela (KPIs, tabela, drawer, estados vazio/erro).

## Dados de teste (fixtures)

- Widget tests com providers overridden por dados sintéticos coerentes com o contrato real
  (`item__codigo_item`, `qtd_ocorrencias`, `valor_glosado_total`, bloco `totais`).
- Backend: estende a suíte `apps/glosas/tests/` com caso de resposta paginada contendo `totais`.

## Fora de escopo

- Remoção do seletor de convênio em Contas e Relatórios (Feature 020 — P1).
- Coluna score em `conta_detalhe_screen` (Feature 020 — P1).
- Command Palette `Ctrl+K`, virtualização de tabelas, build WASM (specs próprias).
- Qualquer escrita em glosas / reabertura de recurso (INV-01 — permanente).

## Perguntas em aberto

1. Competência padrão inicial: a mais recente com dados (requer endpoint) ou mês corrente? **Decisão provisória:** mês corrente com fallback manual — sem novo endpoint.
