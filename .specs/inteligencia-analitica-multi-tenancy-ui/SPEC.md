# SPEC-011: Inteligência Analítica, Multi-tenancy por Usuário e Refinamento de UI

- **Status:** `CLOSED`
- **Data:** `2026-11-26`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** Fullstack (Django 6.1 / DRF / Celery 5 / PostgreSQL 16 / Redis 7 / Flutter 3.x Web + Riverpod)
- **Slug:** `inteligencia-analitica-multi-tenancy-ui`
- **Constituição Vigente:** `specs/constitution.md` (`CONST-001` a `CONST-012`)
- **Spec-base complementar:** `.specs/reestruturacao-financeira-glosas-ia/SPEC.md` (SPEC-010 — liquidação automatizada, velocity, ingestão resiliente, OPME aprendizado, Command Palette). Esta SPEC-011 **complementa** e **reaproveita** o SPEC-010 onde há sobreposição, sem duplicar o escopo já entregue.

---

## 1. Contexto & Objetivo

- **Problema:** Após a reestruturação financeira (SPEC-010), o sistema ainda carece de: (a) **isolamento por workspace de usuário** — hoje o isolamento é apenas por unidade/hospital via M2M `Usuario.unidades`, e existe hierarquia de perfis RBAC; (b) **contabilidade TISS** rigorosa na aba Contas Médicas (fórmula `V_pago`), **busca temporal** por competência `MM/AAAA` e **KPIs reativos** ao filtro; (c) **BI operacional** consolidado (ranking de ofensores, relatório de contas glosadas, métricas estatísticas e **relatório mestre exportável**); (d) **drill-down de Pareto** na aba Gestão de Glosas; (e) **motor híbrido OPME** com dicionário dinâmico persistente e **foco global OPME-first**; (f) **matriz de competências Servir** na aba Pagamentos; e (g) **refinamento de UI** para sobriedade corporativa (ícones monocromáticos, avatar vetorial, micro-interações).

- **Escopo IN:**
  1. Fundação de multi-tenancy por `owner` (usuário) com abolição da hierarquia de perfis operacionais.
  2. Contabilidade TISS e busca temporal na aba Contas Médicas + KPIs reativos.
  3. Módulo de BI/Relatórios operacional (ofensores, contas glosadas, métricas, relatório mestre).
  4. Aba Gestão de Glosas com KPIs macro + drill-down de Pareto por código/motivo.
  5. Motor híbrido OPME (determinístico + dicionário dinâmico persistente) e foco global OPME-first.
  6. Aba Pagamentos — matriz de competências Servir.
  7. Refinamento de UI (sobriedade, ícones, avatar, micro-interações).

- **Escopo OUT:** Conciliação bancária; controle complexo de recebíveis multi-convênio; envio transacional de recursos a operadoras (permanece como camada analítica passiva, conforme SPEC-010); multi-tenancy de grupos empresariais; novas unidades/hospitais além das existentes no MVP (Santa Thereza, Palmas Medical); redesign da arquitetura espacial de layout.

- **Decisões arquiteturais registradas (arquitetura de usuários):**
  - **Abolição da hierarquia de perfis operacionais:** não haverá distinção de permissão funcional entre "Admin" e "Administrativo/Operador". Todos os usuários criados possuem **nível pleno de acesso operacional** às funcionalidades internas (uso interno). O antigo perfil `CONSULTA` deixa de existir como trava funcional (ver §4).
  - **Gestão de criação:** o **usuário raiz (Admin principal)** tem a capacidade de criar novas contas de usuário. Nenhum outro usuário cria contas.
  - **Isolamento estrito de workspace (multi-tenancy lógico por `owner`):** apesar do mesmo nível de acesso funcional, os usuários **não enxergam os artefatos uns dos outros** (`configurações`, `importações`, `edições`, `relatórios salvos`, `filtros salvos`, `regras manuais`). Toda entidade gerada por ação do usuário carrega `owner = user_id`.
  - **Contexto hospitalar (unidade) compartilhado em leitura:** como todos são nível admin, todos enxergam os dados dos hospitais (`Santa Tereza`, `Palmas`) existentes na base, isolados por `hospital_id` ativo (seletor global de unidade já existente). O isolamento por `owner` se aplica **aos artefatos de ação do usuário**, não aos registros de domínio derivados de arquivos compartilhados.

---

## 2. Modelos de Domínio & Persistência

> Convenções: todo valor monetário `Decimal` (`CONST-001`); todo código string preservando zeros à esquerda (`CONST-004`); `simple_history` em entidades de negócio (`CONST-010`); paginação por cursor (`CONST-011`); `unidade` sempre presente (`CONST-012`).

### 2.1 `accounts.Usuario` — abolição de perfis + owner raiz

| Entidade | Campo | Tipo | Constraints / Índices | PII / LGPD |
| :--- | :--- | :--- | :--- | :--- |
| `Usuario` | `perfil` | `CharField` | `choices=Perfil` mantido p/ retrocompatibilidade de migração; **valor efetivo passa a `ADMINISTRADOR` fixo**; `default=ADMINISTRADOR` | PII |
| `Usuario` | `eh_raiz` | `BooleanField` | `default=False` — flag do Admin principal; só `eh_raiz=True` cria usuários | PII |
| `Usuario` | `owner_unidades` | `M2M → Unidade` | reuso de `unidades` existente p/ escopo hospitalar do silo | PII |

- **Migração:** adicionar `eh_raiz` (default `False`); migrar usuários existentes para `perfil=ADMINISTRADOR`; **manter** o campo `perfil` apenas como dado residual (não mais usado como gate de permissão). Data-migration de atributos garantida (zero-downtime: additive).

### 2.2 Entidades com novo campo `owner` (FK → `accounts.Usuario`)

| Entidade | App | Campo `owner` | Aplicação |
| :--- | :--- | :--- | :--- |
| `ArquivoImportacao` | importacao | `owner` (FK SET_NULL, `related_name="importacoes_owner"`) | dono do lote importado |
| `MapeamentoColuna` | importacao | `owner` (FK SET_NULL) | perfil de mapeamento criado/atualizado pelo usuário |
| `FiltroSalvo` | relatorios | `owner` (**já existe** `usuario` — renomear semântica p/ `owner`, mantendo `usuario` como FK) | filtro salvo do usuário |
| `RelatorioExportacao` | relatorios | `owner` (**já existe** `solicitado_por` — padronizar para `owner`) | relatório gerado pelo usuário |
| `RegraClassificacao` | catalogo | `owner` (FK SET_NULL) | regra manual criada pelo usuário |
| `ClassificacaoAprendida` | catalogo | `owner` (FK SET_NULL) | aprendizado derivado da revisão daquele usuário |
| `ClassificacaoRevisao` | catalogo | `owner` (FK SET_NULL) | decisão de revisão do usuário |
| `Glosa` | glosas | `owner` (FK SET_NULL) | edição manual de status/justificativa feita pelo usuário |

> **Nota de desenho:** os registros de **domínio compartilhado** (`ContaMedica`, `ItemConta`, `Procedimento`, `Pagamento`, `Glosa` derivada da importação, `PrevisaoPagamento`) **não** recebem `owner` obrigatório — permanecem visíveis a todos os usuários nível admin, isolados por `unidade`. O `owner` de `Glosa` registra **quem editou manualmente** (auditoria de ação), não quem "possui" a glosa.

- **Índices compostos:** `(owner, unidade)` em `ArquivoImportacao`; `(owner, ativo)` em `RegraClassificacao`; `(owner)` em `ClassificacaoRevisao`, `FiltroSalvo`, `RelatorioExportacao`.
- **Migração:** additive; backfill de `owner` para registros existentes com `usuario`/`solicitado_por` correspondente.

### 2.3 `catalogo.RegraClassificacao` — motor híbrido OPME (camada de dicionário dinâmico)

| Entidade | Campo | Tipo | Constraints / Índices | PII / LGPD |
| :--- | :--- | :--- | :--- | :--- |
| `RegraClassificacao` | `dicionario_dinamico` | `BooleanField` | `default=False` — regra oriunda do dicionário persistido por correção de usuário | Public |
| `RegraClassificacao` | `origem_regra` | `CharField` | `choices`: `admin`, `dicionario_usuario`, `tiss`, `aprendizado` | Public |

> Reaproveita os campos do SPEC-010 (`anvisa_exato`, `bloqueio_falso_positivo`, `peso_heuristicas`, `termo_especifico`). O motor passa a **persistir automaticamente** uma `RegraClassificacao` (ou `ClassificacaoAprendida`) sempre que um usuário corrigir/marcar um item como `OPME`/`Não-OPME`, fechando o ciclo human-in-the-loop já iniciado no SPEC-010.

### 2.4 `pagamentos.Pagamento` / `PrevisaoPagamento` — escopo convênio único (Servir)

- **Nenhuma mudança estrutural de schema** além do já feito no SPEC-010. O **escopo convênio único (Servir)** é uma **regra de apresentação/filtragem**, não um novo modelo. Adicionar filtro global `convenio = Servir` nas queries de Pagamentos (configurável por constant/variável de ambiente `CONVENIO_PADRAO_SERVIR`).

### 2.5 View materializada / agregado de BI (desempenho)

- **`analytics_mv_glosa`** — view materializada opcional (PostgreSQL) agregando por `(unidade, convenio, competencia, codigo_motivo, tipo_item, eh_opme, status_recuperacao)` com somatórios `(valor_glosado, valor_recuperado, qtd_glosas, qtd_recuperadas, valor_apresentado, valor_pago)`. Usada pelos endpoints de relatório/BI e pelo drill-down de Pareto. Refresh pós-importação (task Celery) e refresh manual no admin. Se não for viável MV no tempo, adotar **agregação SQL indexada em tempo real** (query builder) como fallback equivalente — decisão registrada, não bloqueante.

---

## 3. Contratos de API & Interfaces

> Auth padrão: `IsActiveAuthenticated`. Escopo: `owner` aplicado via `request.user`. Hospital: `unidade_id` obrigatório via query ou header (`CONST-012`). Todos os endpoints sob `/api/v1/`.

### 3.1 Multi-tenancy / Gestão de usuários

#### `GET /api/v1/auth/usuarios/`
- **Auth/RBAC:** `IsActiveAuthenticated` + `user.eh_raiz == True` (somente Admin raiz lista/cria).
- **Responses:** `200` → lista paginada de usuários (sem expor credenciais); `403` se não-raiz.

#### `POST /api/v1/auth/usuarios/`
- **Auth/RBAC:** `IsActiveAuthenticated` + `user.eh_raiz == True`.
- **Request JSON:** `{ "email", "first_name", "last_name", "password", "unidades": [ids] }`.
- **Responses:** `201` → usuário criado com `perfil=ADMINISTRADOR`, `eh_raiz=False`; `400/422` validação; `403` não-raiz.

#### `GET /api/v1/auth/usuarios/me/`
- **Auth/RBAC:** `IsActiveAuthenticated`.
- **Responses:** `200` → perfil próprio com `{ email, first_name, eh_raiz, unidades: [{id, nome}] }`.

### 3.2 Contas Médicas — Deep Lookup, filtro OPME, busca temporal, KPIs reativos

#### `GET /api/v1/contas/?numero_conta=<>&q=<>&competencia=MM/AAAA&categoria=opme|demais&unidade_id=<>`
- **Auth/RBAC:** `IsActiveAuthenticated`.
- **Query params:** `numero_conta` (deep lookup exato); `q` (paciente_ref ou senha/guia); `competencia` (normalizado p/ `MM/AAAA`); `categoria` (`opme` isolam itens OPME / `demais` isolam não-OPME); `status` (`recebida`/`com_glosa`/`em_recurso`); `unidade_id` (obrigatório).
- **Responses:** `200` → lista de contas + **totais agregados do recorte** (`total_apresentado`, `total_glosado`, `total_recuperado`, `total_pago`, `qtd_contas`, `qtd_glosas`) para reatividade dos KPIs; `422` competência malformada.

#### `GET /api/v1/contas/{id}/`
- **Responses:** `200` → conta completa (valor apresentado, liberado/pago, glosado, status recuperação) + vínculos (paciente, senha, competência, datas) + `itens` com status individual + campo `eh_opme` + `categoria`.

#### `POST /api/v1/contas/{id}/itens/{item_id}/categoria/`
- **Auth/RBAC:** `IsActiveAuthenticated`.
- **Request JSON:** `{ "tipo_item": "opme" | "nao_opme" }`.
- **Responses:** `200` → item atualizado; **efeito colateral:** persiste regra no dicionário dinâmico (motor híbrido OPME) aplicada às contas atuais e próximas importações; `404` se item não pertence à conta/unidade.

#### `GET /api/v1/contas/parser-competencia/?texto=<input>`
- **Responses:** `200` → `{ "competencia": "01/2026", "inicio", "fim" }` — utilidade de normalização temporal (mesmo motor usado no filtro de lista).

### 3.3 BI / Relatórios operacionais

#### `GET /api/v1/relatorios/analiticos/rank-ofensores/`
- **Query params:** `unidade_id`, `competencia` (ou `data_inicio`/`data_fim`).
- **Responses:** `200` → lista ordenada por `volume` (freq.) e `valor_glosado` (R$), agrupada por `codigo_item`/`descricao`/`tipo_item`/`eh_opme`, com `qtd`, `valor_total_glosado`, `representatividade_percentual`.

#### `GET /api/v1/relatorios/analiticos/rank-motivos/`
- **Responses:** `200` → motivos de glosa do período/competência ordenados por volume/valor.

#### `GET /api/v1/relatorios/analiticos/contas-glosadas/`
- **Query params:** `unidade_id`, `competencia`, `status_recuperacao`, `data_inicio`, `data_fim`.
- **Responses:** `200` → consolidação apenas das contas com glosa (nº conta, paciente, senha, competência, datas, valores, status de recuperação) + paginação cursor.

#### `GET /api/v1/relatorios/analiticos/metricas/`
- **Responses:** `200` → `{ ticket_medio_glosa_conta, ticket_medio_glosa_item, percentual_glosa_faturamento, taxa_recuperacao_financeira }`.

#### `POST /api/v1/relatorios/analiticos/mestre/exportar/`
- **Auth/RBAC:** `IsActiveAuthenticated`; gera `RelatorioExportacao` assíncrona.
- **Request JSON:** `{ "formato": "xlsx"|"csv", "filtros": { unidade_id, competencia, datas } }`.
- **Responses:** `201` → `{ "relatorio_id", "status" }`; o relatório mestre cruza conta, paciente, senha, competência, datas, itens, classificação OPME, valores, motivo da glosa, status de recuperação (tudo-em-um).

### 3.4 Gestão de Glosas — KPIs + drill-down Pareto

#### `GET /api/v1/glosas/gestao/`  *(novo)*
- **Auth/RBAC:** `IsActiveAuthenticated`.
- **Query params:** `unidade_id`, `competencia`, `data_inicio`, `data_fim`.
- **Responses:** `200` → visão principal minimalista:
  `{ total_glosado_bruto, total_recuperado, glosa_liquida, qtd_glosas, qtd_recuperadas, percentual_recuperacao }`.

#### `GET /api/v1/glosas/gestao/pareto/`
- **Responses:** `200` → agrupado por `codigo_motivo` + `descricao_motivo`, ordenado por maior impacto (freq. e valor), cada item com: `qtd_ocorrencias`, `representatividade_percentual`, `indice_recuperabilidade_historica` (%, por status histórico), `valor_acumulado_glosado`, `valor_acumulado_recuperado`.

#### `GET /api/v1/glosas/gestao/pareto/{codigo_motivo}/contas/`
- **Responses:** `200` → todas as **Contas** (e itens) que sofreram exatamente aquela glosa (auditoria em lote por causa-raiz), paginação cursor.

> **Nota:** `GET /api/v1/glosas/analytics/` (SPEC-010) permanece; estes endpoints de `gestao/` são a camada de UI da aba Gestão de Glosas, podendo reutilizar a mesma fonte de agregação.

### 3.5 Pagamentos — Matriz de Competências Servir

#### `GET /api/v1/pagamentos/matriz-competencias/?convenio=serpram&unidade_id=<>`
- **Responses:** `200` → linha do tempo/tabela sequencial das competências consolidadas no convênio, cada referência com: `{ competencia, volume_faturado, volume_pago, qtd_glosas, valor_glosas }`.

### 3.6 Classificação OPME — dicionário dinâmico

#### `POST /api/v1/catalogo/dicionario/`
- **Auth/RBAC:** `IsActiveAuthenticated`.
- **Request JSON:** `{ "codigo_item", "descricao_normalizada", "tipo_item": "opme"|"nao_opme", "scope": "codigo"|"descricao" }`.
- **Responses:** `201` → regra persistida com `origem_regra="dicionario_usuario"`, `owner=request.user`, aplicada automaticamente; `409` se conflito de regra existente.

#### `GET /api/v1/catalogo/dicionario/`
- **Responses:** `200` → catálogo de termos/códigos do dicionário dinâmico (com `owner` e `ativo`).

> **Foco global OPME-first:** regra de **apresentação** — em todas as listagens de contas/itens, os itens `tipo_item=OPME` são priorizados/primeiros por padrão, com alternativa para expandir/alternar aos demais. Implementado no backend (ordenação default `opme DESC` + flag `categoria`) e consumido pelo frontend.

---

## 4. Regras de Negócio & Invariantes

- `INV-01` **(Fórmula TISS — V_pago):** `V_pago = (V_apresentado - V_glosado) + V_recuperado`. Enquanto não houver recuperação, `V_pago = V_apresentado - V_glosado` (valor líquido liberado). Fonte da verdade no backend; cards da aba Contas Médicas refletem exatamente esta equação.
- `INV-02` **(KPIs reativos):** estado padrão (sem filtro) = totais consolidados de toda a base do hospital selecionado; estado filtrado (busca/competência/filtro) = totais recalculados **estritamente** sobre o recorte das contas exibidas. Reagregam via query (não cache estalecedor).
- `INV-03` **(Sem "Não Recebida"):** removido o filtro/status de conta pendente de pagamento inicial (base = demonstrativos já processados e pagos do convênio). Filtros válidos: `Recebidas`, `Com Glosa`, `Em Recurso` (que espelha itens glosados sem abrir fluxo de envio).
- `INV-04` **(Parser temporal):** qualquer entrada de data digitada normaliza para competência `MM/AAAA` (`01/2026`, `01/26`, `1/2026`, `15/01/2026`, `31/01/26` → `01/2026`). Entradas ambíguas/errôneas → `422` com mensagem clara.
- `INV-05` **(Deep lookup):** digitar/selecionar nº da conta carrega imediatamente a visão completa (totais + vínculos + todos os itens com status individual).
- `INV-06` **(Filtro categoria):** filtro `OPME` vs `Demais Itens` dentro da conta e nas listagens gerais.
- `INV-07` **(Glosa líquida):** `Glosa Líquida = Glosado Bruto - Recuperado`.
- `INV-08` **(Drill-down Pareto):** clique nos indicadores de Volume/Recuperação abre visão analítica agrupada por Código+Motivo, ordenada por maior impacto, com correlacionamento automático (frequência, % representatividade, índice de recuperabilidade histórica) e **listagem vinculada** de contas/itens por causa-raiz.
- `INV-09` **(Motor híbrido OPME):** Camada 1 determinística (tabelas/grupos TISS + palavras-chave técnicas) + Camada 2 dicionário dinâmico (persistência de toda correção manual em `RegraClassificacao`/`ClassificacaoAprendida` com `origem_regra="dicionario_usuario"`). Aplica-se às contas atuais e próximas importações.
- `INV-10` **(OPME-first global):** toda listagem de contas/detalhamento de itens prioriza itens OPME por padrão, com opção de alternar/expandir para demais itens.
- `INV-11` **(Escopo Servir):** a aba Pagamentos opera exclusivamente sobre o convênio Servir; linha do tempo de competências em ordem contínua (Mês 1, Mês 2, ...), exibindo volume faturado/pago, qtd e valor de glosas por referência.
- `INV-12` **(Workspace por owner):** toda entidade de ação do usuário (importação, mapeamento, filtro salvo, relatório, regra manual, dicionário, decisão de revisão, edição manual de glosa) é filtrada por `owner=request.user`. Nenhum usuário enxerga/altera o artefato de outro (anti-BOLA/IDOR por owner).
- `INV-13` **(Acesso pleno operacional):** todos os usuários têm o mesmo nível pleno de acesso funcional (sem gate por `perfil`). Apenas a criação de contas de usuário é restrita ao `eh_raiz`.
- `INV-14` **(Isolamento por hospital):** dados exibidos são sempre vinculados ao `hospital_id`/`unidade_id` ativo; alternar hospital chaveia todo o contexto (importações, contas, relatórios, métricas).
- `INV-15` **(Atomicidade):** persistência de dicionário/regra OPME e atualização de itens ocorre em `transaction.atomic`; falha não deixa estado parcial.
- `INV-16` **(Auditoria):** toda criação/edição por usuário registra `owner` + `simple_history` (quem, o quê, antes/depois, quando) — `CONST-010`.

---

## 5. Conformidade LGPD & Segurança (Zero-Trust)

- **Dados Pessoais / Sensíveis (PII/PHI):** `paciente_ref` (hash HMAC) e `senha/guia` são pseudonimizados (`config.utils.hash_paciente_hmac`, `sanitizar_dados_brutos_pii`). Nome/CPF de paciente **não** são persistidos em claro. `Usuario.email`, `first_name`, `last_name`, `telefone` são PII de colaborador.
- **Base legal (LGPD Art. 7º):** legítimo interesse (gestão de faturamento médico-hospitalar) e execução de contrato com operadora (Art. 7º, V). Sem tratamento de dados sensíveis de saúde de paciente em claro; pseudonimização aplicada.
- **Criptografia/Hashing/Blind-index:** senha via `Argon2`/`PBKDF2` do Django; paciente via HMAC-SHA256 com `PATIENT_HASH_SALT`; JWT (SimpleJWT) com blacklist; token de acesso não exposto em logs.
- **Mascaramento de Logs:** `sanitizar_dados_brutos_pii` remove PII antes de gravar `dados_brutos`/`payload_anomalias`; logs de exceção filtrados (sem tokens, sem email completo).
- **Retenção/Expurgo:** usuários desativados (não excluídos) preservam trilha de auditoria; expurgo de dados de importação exige fluxo administrativo explícito.
- **Mitigação OWASP:**
  - **BOLA/IDOR:** toda queryset de artefato de usuário filtrada por `owner=request.user`; endpoints de deep-lookup validam `unidade_id` pertencente ao escopo; `ProtectedMediaView` valida `owner`/`unidade`.
  - **Injection:** ORM + parametrização; busca full-text/trigram parametrizada; sem concatenação SQL.
  - **XSS:** relatórios PDF/Jinja2 com autoescape; dados de importação renderizados como texto escapado no Flutter.
  - **CSRF:** API stateless JWT (Bearer), sem cookies de sessão sensíveis.
  - **Rate Limit:** login com throttling (já existente) e reforço em `POST /auth/usuarios/`.

---

## 6. Edge Cases & Modos de Falha

- `EC-01` **(Concorrência na criação de regra de dicionário):** dois usuários criam regra para o mesmo `codigo_item`/`descricao_normalizada` → `IntegrityError` capturado → `409 CONFLICT` com sugestão de conflito; usar `select_for_update` na checagem dentro de `transaction.atomic`.
- `EC-02` **(Competência ambígua):** `02/03` é interpretado como `02/2003` ou `02/03`? Regra: se 4 dígitos → ano completo; se 2 dígitos → ano corrente (`datetime.now().year`); se omisso mês → mês 1 do ano; entrada inválida → `422 VALIDATION_ERROR` com `code="INVALID_COMPETENCIA"`.
- `EC-03` **(Base grande / latência de BI):** agregados de relatório/BI sobre muitos itens → usar agregação SQL indexada ou MV; paginação por cursor; timeout de exportação → relatório assíncrono via Celery com progresso e download posterior.
- `EC-04` **(Relatório mestre grande):** limite de linhas (ex.: 50k por exportação, streaming); exceder → aviso e paginação incremental ou múltiplas exportações.
- `EC-05` **(Dicionário conflitante com tabela TISS determinística):** precedência — regra `dicionario_usuario` explícita e recém-criada prevalece sobre heurística, mas a **Camada 1 determinística** (tabela TISS exata) tem precedência igual; documentar em `classificacao_motivo` a origem da decisão vencedora.
- `EC-06` **(Owner órfão):** usuário desativado/excluído → `on_delete=SET_NULL`; artefatos ficam acessíveis apenas para auditoria admin raiz.
- `EC-07` **(KPIs reativos em tela vazia):** filtro sem resultados → cards zerados (`0.00`) com estado vazio amigável, nunca NaN/nulo.
- `EC-08` **(Sem recuperação registrada):** `V_pago = V_apresentado - V_glosado` (INV-01) — apresentar a decomposição, não apenas o número final.
- `EC-09` **(Hospital sem dados):** alternar para hospital sem importações → estado vazio claro nos cards/listagens, sem erro.
- `EC-10` **(Concorrência de exportação duplicada):** idempotência por `(owner, filtros, formato)` — reutilizar `RelatorioExportacao` pendente se idêntico, ou exigir confirmação.

---

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

### `AC-01` (Abolição de perfis / acesso pleno)
- **Test Target:** `backend/apps/accounts/tests/test_workspace_flat_access.py`
- **Dado** um usuário não-raiz com `perfil` antigo `faturamento_glosa`
- **Quando** ele tenta `GET /api/v1/contas/` e `POST /api/v1/contas/{id}/itens/{item}/categoria/`
- **Então** ambos retornam `200`/`2xx` (acesso pleno operacional, sem gate por perfil).

### `AC-02` (Somente raiz cria usuários)
- **Test Target:** `backend/apps/accounts/tests/test_workspace_flat_access.py`
- **Dado** um usuário não-raiz
- **Quando** ele chama `POST /api/v1/auth/usuarios/`
- **Então** retorna `403 FORBIDDEN`; e um usuário `eh_raiz=True` obtém `201`.

### `AC-03` (Isolamento por owner — relatório/importação)
- **Test Target:** `backend/apps/accounts/tests/test_workspace_flat_access.py`
- **Dado** usuário A cria `RelatorioExportacao` e importa um lote
- **Quando** usuário B tenta listar/ler os artefatos de A
- **Então** B não recebe os artefatos de A (queryset filtrado por `owner`), sem vazamento (anti-IDOR).

### `AC-04` (Fórmula TISS nos KPIs da aba Contas)
- **Test Target:** `backend/apps/contas/tests/test_kpis_tiss.py`
- **Dado** uma conta com `apresentado=1000`, `glosado=200`, `recuperado=50`
- **Quando** o endpoint de contas agrega o recorte
- **Então** `total_pago = (1000-200)+50 = 850` e `total_glosado=200`, `total_recuperado=50`.

### `AC-05` (KPIs reativos ao filtro de competência)
- **Test Target:** `backend/apps/contas/tests/test_kpis_tiss.py`
- **Dado** contas nas competências 01/2026 e 02/2026
- **Quando** aplico filtro `competencia=01/2026`
- **Então** os 4 cards refletem estritamente as contas de 01/2026.

### `AC-06` (Parser temporal normalizado)
- **Test Target:** `backend/apps/contas/tests/test_parser_competencia.py`
- **Dado** entradas `01/2026`, `01/26`, `1/2026`, `15/01/2026`, `31/01/26`
- **Quando** o parser é executado
- **Então** todas retornam competência `01/2026`; entrada `13/2026` retorna `422`.

### `AC-07` (Deep lookup por número da conta)
- **Test Target:** `backend/apps/contas/tests/test_deep_lookup.py`
- **Dado** um `numero_conta` existente
- **Quando** busco por número da conta
- **Então** retorno a conta completa com itens, status individual, `eh_opme` e totais.

### `AC-08` (Filtro categoria OPME vs demais)
- **Test Target:** `backend/apps/contas/tests/test_filtro_categoria.py`
- **Dado** uma conta com itens OPME e não-OPME
- **Quando** filtro `categoria=opme`
- **Então** retorno apenas itens `tipo_item=OPME`; `categoria=demais` retorna os demais.

### `AC-09` (Sem filtro "Não Recebida")
- **Test Target:** `backend/apps/contas/tests/test_filtro_status.py`
- **Dado** o endpoint de filtros de status
- **Então** não existe opção "Não Recebida"; `em_recurso` espelha itens glosados sem abrir fluxo de envio.

### `AC-10` (Ranking de ofensores)
- **Test Target:** `backend/apps/relatorios/tests/test_analiticos.py`
- **Dado** glosas de itens OPME e não-OPME no período
- **Quando** chamo `rank-ofensores/`
- **Então** retorna ordenado por volume e por valor (R$), com `representatividade_percentual`.

### `AC-11` (Relatório de contas glosadas)
- **Test Target:** `backend/apps/relatorios/tests/test_analiticos.py`
- **Dado** contas com e sem glosa
- **Quando** chamo `contas-glosadas/`
- **Então** retorna apenas as contas que sofreram glosa, com filtros por competência/data/status.

### `AC-12` (Métricas estatísticas)
- **Test Target:** `backend/apps/relatorios/tests/test_analiticos.py`
- **Dado** um conjunto de glosas
- **Quando** chamo `metricas/`
- **Então** retorna ticket médio por conta e por item, % glosa sobre faturamento e taxa de recuperação financeira.

### `AC-13` (Relatório mestre exportável)
- **Test Target:** `backend/apps/relatorios/tests/test_analiticos.py`
- **Dado** dados completos (conta, paciente, senha, competência, itens, OPME, valores, motivo, status)
- **Quando** gero `mestre/exportar/` em XLSX/CSV
- **Então** gera `RelatorioExportacao` assíncrona cujo arquivo cruza todos os campos listados.

### `AC-14` (Aba Gestão de Glosas — KPIs macro)
- **Test Target:** `backend/apps/glosas/tests/test_gestao_pareto.py`
- **Dado** glosas aplicadas e recuperadas
- **Quando** chamo `glosas/gestao/`
- **Então** retorna total glosado bruto, recuperado, glosa líquida, qtd glosas/recuperadas e % recuperação.

### `AC-15` (Drill-down de Pareto + recuperabilidade)
- **Test Target:** `backend/apps/glosas/tests/test_gestao_pareto.py`
- **Dado** glosas agrupadas por código/motivo
- **Quando** chamo `gestao/pareto/`
- **Então** ordena por impacto e exibe qtd, % representatividade, índice de recuperabilidade histórica e valores acumulados.

### `AC-16` (Listagem vinculada por causa-raiz)
- **Test Target:** `backend/apps/glosas/tests/test_gestao_pareto.py`
- **Dado** um `codigo_motivo` específico
- **Quando** chamo `gestao/pareto/{codigo_motivo}/contas/`
- **Então** retorna todas as contas/itens que sofreram exatamente aquela glosa.

### `AC-17` (Motor híbrido OPME — dicionário dinâmico)
- **Test Target:** `backend/apps/catalogo/tests/test_dicionario_hibrido.py`
- **Dado** usuário corrige um item como `OPME` via `categoria/` ou `dicionario/`
- **Quando** reimporto ou reclassifico o mesmo código/descrição
- **Então** a regra persiste (`origem_regra="dicionario_usuario"`, `owner=usuario`) e é aplicada automaticamente (score 100).

### `AC-18` (Cadastro manual de termos OPME)
- **Test Target:** `backend/apps/catalogo/tests/test_dicionario_hibrido.py`
- **Dado** cadastro manual via `POST /catalogo/dicionario/`
- **Então** a regra é persistida e passa a reger importações atuais e futuras; conflito → `409`.

### `AC-19` (Foco global OPME-first)
- **Test Target:** `frontend/test/opme_first_order_test.dart`
- **Dado** uma listagem de itens de conta com OPME e não-OPME
- **Quando** a página abre no estado padrão
- **Então** os itens OPME aparecem em primeiro lugar, com opção de alternar/expandir para os demais.

### `AC-20` (Matriz de competências Servir)
- **Test Target:** `backend/apps/pagamentos/tests/test_matriz_competencias.py`
- **Dado** pagamentos e glosas no convênio Servir por competência
- **Quando** chamo `pagamentos/matriz-competencias/`
- **Então** retorna linha do tempo de competências com volume faturado/pago, qtd e valor de glosas por referência.

### `AC-21` (Isolamento por hospital)
- **Test Target:** `backend/apps/contas/tests/test_isolamento_hospital.py`
- **Dado** dados de importação em "Santa Thereza" e "Palmas"
- **Quando** seleciono `unidade_id` de um hospital
- **Então** toda query/agregação reflete apenas aquele hospital (sem vazamento cruzado).

### `AC-22` (Refinamento de UI — ícones/avatar/micro-interações)
- **Test Target:** `frontend/test/ui_sobriedade_test.dart` + inspeção visual
- **Dado** o AppShell e cards de KPI
- **Quando** a UI é renderizada
- **Então** não há gradientes decorativos em ícones/badges, ícones são monocromáticos (slate/neutro/primária em baixa opacidade), destaque cromático restrito a indicadores críticos (glosa vs recuperado), e o avatar do perfil é um ícone vetorial sóbrio (não placeholder textual "AD").

### `AC-23` (Animações suaves)
- **Test Target:** `frontend/test/ui_sobriedade_test.dart`
- **Dado** abertura de drawer/atualização de KPI/troca de aba
- **Então** transições usam `easeOutCubic` (ou equivalente) com duração `~180–220ms`, sem saltos bruscos.