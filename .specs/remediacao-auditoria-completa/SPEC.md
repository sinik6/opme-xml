# SPEC: Remediação Completa de Auditoria, Segurança/LGPD, Integridade Financeira, Frontend Flutter Web Moderno e Infraestrutura de Produção (`remediacao-auditoria-completa`)

- **Status:** `CLOSED`
- **Data:** `2026-11-18`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** `Fullstack (Backend Django 6.1 / DRF / Celery 5 / PostgreSQL 16 / Redis 7 + Frontend Flutter 3.x Web / Riverpod / GoRouter + Infra Docker / Nginx)`

---

## 1. Contexto & Objetivo

- **Problema:** A auditoria técnica completa ([auditoria_software.md](file:///home/junior/.gemini/antigravity-cli/brain/47e6edd8-7d53-45b1-9ed3-d6d4465d2c98/auditoria_software.md)) classificou o sistema OPME-XML como **não apto para produção** devido a bloqueadores críticos transversais:
  1. **Django Admin sem CSS/JS (R1):** `base.py` usa `STATICFILES_STORAGE` removido no Django 6.x em vez de `STORAGES`, e o bind mount `./backend:/app` sobrescreve `/app/staticfiles` no runtime deixando `/var/www/static/` vazio no Nginx (`HTTP 404` em `/static/admin/css/base.css` na porta `:8080`), além de `Admin` classes quebrarem ao abrir detalhes por omitirem `'id'` em `readonly_fields`.
  2. **Segurança, RBAC & LGPD (Fase 0):** Escalada trivial para Administrador em `PATCH /api/v1/auth/usuarios/me/`, ausência total de `PermissionClasses` de escrita (perfil `consulta` altera qualquer recurso), `Usuario.ativo` dessincronizado de `is_active`, token blacklist JWT inoperante, falhas multi-unidade (IDOR/BOLA) em `ImportacaoUploadView`, `MapeamentoColunaViewSet`, `ProcedimentoViewSet`, `PrevisaoPagamentoViewSet` e `RelatorioExportacaoViewSet`, XSS/SSRF/LFI em WeasyPrint (`|safe` + ausência de `url_fetcher`), XML Bomb/XXE em `XMLParser`, dados reais de pacientes versionados no Git (`.env`, `287` arquivos em `backend/test_media/`, XLSX/XML reais), colunas PII gravadas em `ItemConta.dados_brutos`, `_hash_paciente` sem salt secreto e `/media/` exposto publicamente no Nginx.
  3. **Integridade Financeira, Parsers, Pipeline & Relatórios (Fase 1):** Inflação monetária de 10x–100x em strings ISO/TISS (`"81.48"` → `8148`), zeramento silencioso de glosas implícitas no XML (`Decimal` ignorado por `_normalizar_decimal`), descarte silencioso de 14 linhas no XLSX por `_eh_linha_total` (violando `CONST-002`/`CONST-007`), falha de mapeamento `codigo_procedimento`/`descricao_procedimento` zerando os 20 agregados OPME, divergência de caixa `UPPERCASE` vs `lowercase` em `TipoItem`, crash `integer out of range` no PostgreSQL em `XMLParser._gerar_linha_origem`, aborto na 1ª linha inválida (`raise e` em vez de `yield e`), duplicação em retries sem idempotência, `force=True` quebrando por `hash_sha256` `unique=True`, pipeline desconectado (`ContaMedica` com totais zerados, tabela `Glosa` vazia, `ClassificadorAvancado` nunca invocado, `SimilarityEngine` dependendo de `sentence-transformers`/PyTorch 2 GB, `RegexEngine` retornando `'material'` com termos OPME duplicados, `CatalogoItemViewSet` chamando `ItemConta._normalizar_descricao` inexistente, `UsuarioCreateSerializer` passando M2M no `create`, `Convenio.registro_ans` colidindo em `''`, `ContaMedica` `UniqueConstraint` duplicando quando `convenio=None`), crashes nos 9 relatórios PDF (`date` filter, `group.items`, `@page` literal, `sorted` com `None`, `order_by` inválido) e exportação `xlsx`/`csv` ausente.
  4. **Frontend Flutter Web Moderno & Contratos (Fase 2 + Adendo UX):** 12 de 27 arquivos `.dart` não compilam; `LoginScreen` não salva tokens; `GoRouter` fixa `isLoggedIn = false`; `CurrencyFormatter` multiplica strings ISO por 100x; `dart:io` quebra na Web; URLs divergentes (`/api/v1/dashboard/resumo/`, `/api/v1/busca/itens/`, `/api/v1/glosas/acao-em-lote/`); paginação incompatível com `CursorPagination`; loop infinito em `FutureProvider.family`; `QueuedInterceptorsWrapper` ausente; 2 `ScrollController`s colidindo em `PaginatedTable`; telas mockadas (`Pagamentos`, `Classificação`, `GlosaDetalhe`, abas de `ContaDetalhe`, falta tela de `MapeamentoColuna`) e ausência de Design System moderno com animações, Dark/Light mode funcional e `ShellRoute` com seletor global de unidade (`CONST-012`).
  5. **Infraestrutura, Docker, Celery, Nginx & Testes PostgreSQL (Fase 3):** `CELERY_TASK_ALWAYS_EAGER=True` no Docker Compose travando HTTP, `production.py` quebrando no boot (`/var/log/django/django.log`, loop 301 sem `SECURE_PROXY_SSL_HEADER`, `DebugToolbar` vazando), container `root` sem `.dockerignore`, `/health/` ausente, `test.py` rodando em SQLite e falhando na migração `pg_trgm`, `.gitignore` ignorando `test_*.py`, bundle Flutter Web não compilado/servido no Nginx e zero CI/CD.

- **Escopo IN:**
  - Correção integral de Django Admin + arquivos estáticos (`STORAGES`, volume `static_data`, `collectstatic`, `admin.py`).
  - Saneamento Git e LGPD (`git rm --cached` em `.env`, `__pycache__`, `test_media/`, XLSX/XML reais mantendo os arquivos originais preservados localmente no disco; fixtures sintéticos anonimizados no Git; filtro PII em `dados_brutos`; `HMAC-SHA256` com salt secreto; `/media/` protegido via `internal;` + `X-Accel-Redirect` autenticado).
  - Hardening de segurança, RBAC (`ADMINISTRADOR`, `FATURAMENTO_GLOSA`, `CONSULTA`), anti-BOLA/IDOR por `user.unidades`, JWT blacklist, `defusedxml` + `iterparse`, WeasyPrint `url_fetcher` restritivo + remoção de `|safe`.
  - Correção financeira e operacional completa dos parsers XLSX/XML, pipeline idempotente e transacional de importação, criação automática de `Glosa`, recálculo SQL de `ContaMedica`, integração de `ClassificadorAvancado` com PostgreSQL `pg_trgm` + `SearchVectorField` + `rapidfuzz` (sem `sentence-transformers`/PyTorch), correção de todos os 9 templates PDF + streaming `xlsx`/`csv`, endpoint `/api/v1/dashboard/resumo/` e regeneração de `backend/openapi.yaml`.
  - Correção e entrega completa do Frontend **Flutter 3.x / Dart** (`frontend/lib/`) com Design System moderno (Material 3, `Inter` + `JetBrains Mono`, Light/Dark theme reativo, micro-animações, skeletons/shimmer, `ShellRoute` com `NavigationRail`/Drawer + seletor global de Unidade `CONST-012`), 100% integrado às APIs reais (zero mocks/stubs) e compilado via `flutter build web --release` servido no `opme_nginx`.
  - Endurecimento de produção Docker/Compose/Nginx, Celery assíncrono real com Redis, `/health/` validando PostgreSQL + Redis, suíte `pytest` rodando contra PostgreSQL 16 real (`≥ 80%` cobertura em regras de negócio) e GitHub Actions CI.

- **Escopo OUT:**
  - Reescrita para Next.js/React (frontend oficial do repositório é Flutter 3.x / Dart).
  - Abertura/desdobramento automático do agregado `MAT/MED/OPME` em sub-itens de NF-e (Feature 005 futura).
  - Provisionamento de certificados TLS Let's Encrypt de domínio externo na VPS (Nginx local entrega HTTP `:8080` com suporte pronto para TLS `:443` / `X-Forwarded-Proto`).
  - Reescrita destrutiva automática do histórico remoto (`git filter-repo --force` só deve ser executada manualmente pelo mantenedor após coordenação de force-push; nesta entrega o repositório limpa o índice via `git rm --cached` + `.gitignore` e garante zero vazamento nos commits futuros).

---

## 2. Modelos de Domínio & Persistência

### 2.1 Estratégia de Chaves Primárias e Compatibilidade
- Mantém-se `BigAutoField` nas tabelas existentes que já o utilizam em produção/migrações (`accounts.Usuario`, `unidades.Unidade`, `unidades.Convenio`, `glosas.MotivoGlosa`, `importacao.LinhaImportacaoErro`, `busca.SinonimoBusca`, `busca.IndiceBusca`) e `UUIDField` nas entidades transacionais/negócio (`contas.ContaMedica`, `contas.Procedimento`, `contas.ItemConta`, `importacao.ArquivoImportacao`, `importacao.MapeamentoColuna`, `glosas.Glosa`, `glosas.AnexosGlosa`, `pagamentos.Pagamento`, `pagamentos.PrevisaoPagamento`, `catalogo.CatalogoItem`, `catalogo.RegraClassificacao`, `catalogo.ClassificacaoAprendida`, `catalogo.CatalogoOPME`, `catalogo.ClassificacaoRevisao`, `relatorios.RelatorioExportacao`, `relatorios.FiltroSalvo`). Serializers, OpenAPI e entidades Dart devem refletir exatamente `int` para PKs `BigAutoField` e `String` (UUID) para PKs `UUIDField`.

### 2.2 Alterações de Esquema, Constraints e Índices

| Entidade | Campo | Tipo | Constraints / Índices | PII / LGPD |
| :--- | :--- | :--- | :--- | :--- |
| `accounts.Usuario` | `ativo` / `is_active` | `BooleanField` | Sincronizados bidirecionalmente em `Usuario.save()` e `toggle_ativo`; `default=True` | `Interno` |
| `unidades.Convenio` | `registro_ans` | `CharField(max_length=20)` | `null=True, blank=True, unique=True`; string vazia `''` normalizada para `None` em `clean()`/`save()` e serializer | `Público` |
| `contas.ContaMedica` | `(unidade, convenio, numero_conta, numero_guia)` | `UniqueConstraint` | `nulls_distinct=False`, `name='unique_conta_por_unidade_convenio'` (PostgreSQL 15+) impedindo contas duplicadas com `convenio IS NULL` | `Pseudonimizado` (`paciente_ref` HMAC-SHA256) |
| `contas.ItemConta` | `search_vector` | `SearchVectorField` | `null=True, blank=True`; índice `GinIndex(fields=['search_vector'], name='idx_itens_conta_search_vec')` + trigger PostgreSQL `tsvector_update_trigger` (`portuguese`) sobre `(descricao_normalizada, codigo_item, registro_anvisa, lote, fabricante)` | `Nenhum` (`dados_brutos` sanitizado sem PII) |
| `contas.ItemConta` | `tipo_item` | `CharField(max_length=30)` | Valores estritamente em minúsculas (`TipoItem.*.value`: `opme`, `medicamento`, `material_comum`, `taxa_diaria`, `agregado_mat_med_opme`, `outro`); data migration normaliza legados uppercase | `Nenhum` |
| `contas.ItemConta` | `linha_origem` | `PositiveIntegerField` | Inteiro sequencial `1..N` dentro da importação (sem hash 32-bit que estoura `int32` do PostgreSQL) | `Nenhum` |
| `importacao.ArquivoImportacao` | `hash_sha256` | `CharField(max_length=64)` | Remove `unique=True` global; mantém `db_index=True` + índice composto `(unidade, hash_sha256)` para detecção de duplicidade por unidade | `Nenhum` |
| `importacao.ArquivoImportacao` | `reimportacao_de` | `ForeignKey('self')` | `null=True, blank=True, on_delete=SET_NULL, related_name='reimportacoes'` (rastreia reimportações via `force=True`) | `Nenhum` |
| `catalogo.CatalogoOPME` | `tipo` | `CharField(max_length=20)` | Choices: `('opme', 'OPME')`, `('material_comum', 'Material Comum')`, `('material', 'Material Comum (Legado)')`, `('medicamento', 'Medicamento')` + índice GIN `pg_trgm` sobre `descricao` (`idx_catalogo_opme_desc_trgm`) | `Nenhum` |
| `busca.IndiceBusca` | `id`, `entidade_tipo`, `entidade_id`, `texto_indexado` | `BigAutoField`, `CharField(50)`, `UUIDField`, `TextField` | Gerar migração pendente `busca/0002_indicebusca.py` | `Nenhum` |

- **Migrações Planejadas (Zero-Downtime / Reversíveis):**
  1. `unidades/0002_alter_convenio_registro_ans.py`: `AlterField` para `null=True, blank=True` + `RunPython` convertendo `registro_ans=''` para `None`.
  2. `importacao/0002_arquivoimportacao_reimportacao.py`: remove `unique=True` em `hash_sha256`, adiciona índice `(unidade, hash_sha256)` e `reimportacao_de`.
  3. `contas/0003_contamedica_nulls_distinct_and_search_vector.py`: substitui `UniqueConstraint` por `nulls_distinct=False` (com deduplicação prévia segura caso existam registros nulos), normaliza `tipo_item` existentes para `lower()`, adiciona `search_vector` (`SearchVectorField`), índice `GIN` e trigger SQL no PostgreSQL (com guard `connection.vendor == 'postgresql'`).
  4. `catalogo/0003_alter_catalogoopme_tipo.py`: atualiza choices de `tipo` e converte `'material'` legado para `'material_comum'` + cria índice `GIN (descricao gin_trgm_ops)` quando `postgresql`.
  5. `busca/0002_indicebusca.py`: registra o model `IndiceBusca` pendente.
  6. `token_blacklist` (SimpleJWT): aplicada automaticamente via `'rest_framework_simplejwt.token_blacklist'` em `INSTALLED_APPS`.

---

## 3. Contratos de API & Interfaces

Todos os endpoints sob `/api/v1/` utilizam JSON UTF-8, `JWTAuthentication`, envelopamento de erro padronizado em `config.exceptions.custom_exception_handler` (`{"error": {"code": int, "message": str, "details": any}}`) e `OpmeCursorPagination` (`page_size=50`, `page_size_query_param='page_size'`, `max_page_size=200`, ordering determinístico com tie-breaker `-id`) para coleções paginadas.

### 3.1 Matriz de RBAC & Isolamento Multi-Unidade (`config/permissions.py`)
- **`IsAdminPerfil`:** permite acesso apenas a `user.is_authenticated and user.ativo and user.is_active and user.perfil == Perfil.ADMINISTRADOR`.
- **`IsFaturamentoOuAdminOrReadOnly`:** permite `SAFE_METHODS` (`GET`, `HEAD`, `OPTIONS`) a todos usuários ativos autenticados; exige `user.perfil in (Perfil.ADMINISTRADOR, Perfil.FATURAMENTO_GLOSA)` para `POST`, `PUT`, `PATCH`, `DELETE`. Usuários `Perfil.CONSULTA` recebem **HTTP 403** em qualquer mutação operacional.
- **`PodeImportar`:** exige `user.ativo and user.is_active and user.pode_importar()` (`ADMINISTRADOR` ou `FATURAMENTO_GLOSA`).
- **Escopo por Unidade (Anti-BOLA/IDOR):** Exceto `ADMINISTRADOR`, todo ViewSet filtra `get_queryset()` por `unidade__in=user.unidades.all()` (ou caminho relacional `conta__unidade`, `item__conta__unidade`, `item_conta__conta__unidade`, `arquivo__unidade`) e valida `user.tem_acesso_unidade(unidade_id)` antes de criar/modificar recursos vinculados a uma unidade (`ImportacaoUploadView`, `MapeamentoColunaViewSet`, `RelatorioExportacaoViewSet`, `PagamentoViewSet`, `PrevisaoPagamentoViewSet`). Violação retorna **HTTP 403** (`{"error": {"code": 403, "message": "Sem permissão para esta unidade."}}`).

### 3.2 Endpoints Críticos (Novos ou Corrigidos)

#### `POST /api/v1/auth/login/` e `POST /api/v1/auth/refresh/` e `POST /api/v1/auth/logout/`
- **Auth / RBAC:** `login` e `refresh` são `AllowAny` (validando `user.is_active and user.ativo`); `logout` exige `IsAuthenticated`.
- **Comportamento `login`/`refresh`:** Se `usuario.ativo is False` ou `usuario.is_active is False`, retorna **HTTP 401** (`no_active_account`).
- **Request `POST /api/v1/auth/logout/`:**
  ```json
  { "refresh": "eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9..." }
  ```
- **Responses `logout`:**
  - `204 No Content` (refresh token inserido na `token_blacklist`)
  - `400 Bad Request`: `{ "error": { "code": 400, "message": "Erro na requisição", "details": { "refresh": ["Token inválido ou expirado."] } } }`

#### `GET / PATCH /api/v1/auth/usuarios/me/`
- **Auth / RBAC:** `IsAuthenticated` (qualquer perfil ativo, incluindo `CONSULTA`, pode atualizar apenas seu próprio nome/sobrenome/telefone).
- **Request `PATCH` (`MeUpdateSerializer`):** aceita exclusivamente `{"first_name": str?, "last_name": str?, "telefone": str?}`. Se o payload tentar enviar `perfil`, `unidades`, `ativo`, `is_active`, `is_staff`, `is_superuser` ou `groups`, retorna **HTTP 403 Forbidden** (`{"error": {"code": 403, "message": "Campos de privilégio não podem ser alterados via /me/.", "details": {...}}}`).
- **Response `200 OK` (`MeSerializer`):**
  ```json
  {
    "id": 1,
    "username": "analista",
    "email": "analista@hospital.com",
    "first_name": "Ana",
    "last_name": "Silva",
    "perfil": "faturamento_glosa",
    "perfil_display": "Faturamento/Glosa",
    "unidades": [1, 2],
    "unidades_nomes": ["Hospital Santa Thereza", "Hospital Palmas Medical"],
    "telefone": "(63) 99999-0000",
    "permissoes": { "pode_editar": true, "pode_importar": true, "is_admin": false }
  }
  ```

#### `GET/POST/PATCH/DELETE /api/v1/auth/usuarios/` e `POST /api/v1/auth/usuarios/{id}/toggle_ativo/`
- **Auth / RBAC:** `IsAdminPerfil` obrigatório para listagem completa, criação, edição, exclusão e `toggle_ativo`.
- **Comportamento:** `UsuarioCreateSerializer.create` faz `unidades = validated_data.pop('unidades', [])`, cria usuário via `create_user` / `set_password`, aplica `user.unidades.set(unidades)`. `toggle_ativo` alterna `user.ativo = not user.ativo` e `user.is_active = user.ativo`, salvando ambos.

#### `GET /api/v1/health/`
- **Auth / RBAC:** `AllowAny`.
- **Responses:**
  - `200 OK`: `{ "status": "ok", "database": "ok", "redis": "ok" }`
  - `503 Service Unavailable`: `{ "status": "degraded", "database": "ok|error", "redis": "ok|error" }`

#### `GET /api/v1/media/<path:file_path>`
- **Auth / RBAC:** `IsAuthenticated`.
- **Comportamento:** Resolve o arquivo solicitado contra `ArquivoImportacao.arquivo_original`, `RelatorioExportacao.arquivo` ou `AnexosGlosa.arquivo`, verifica se o arquivo pertence a uma unidade acessível por `request.user` (`tem_acesso_unidade`) — caso negativo retorna `403 Forbidden` (ou `404 Not Found` se inexistente). Em ambiente atrás do Nginx (`USE_X_ACCEL_REDIRECT=True` por default em Docker/Prod), retorna `HttpResponse(status=200)` com header `X-Accel-Redirect: /_protected_media/<file_path>`, `Content-Type` apropriado e `Content-Disposition`. Em ambiente sem proxy Nginx (`test`/`local`), retorna `FileResponse` seguro após normalização de path (`Path.resolve()` anti-path-traversal). Acesso direto a `/media/` no Nginx retorna **HTTP 403**.

#### `POST /api/v1/importacoes/upload/`
- **Auth / RBAC:** `PodeImportar` + validação `request.user.tem_acesso_unidade(unidade_id)`.
- **Headers / Multipart:** `file` (`.xlsx` ou `.xml`, máx. 100 MB), `unidade_id` (`int`), `convenio_id` (`int?`), `force` (`bool`, default `false`).
- **Responses:**
  - `202 Accepted`: `{ "importacao_id": "uuid", "status": "recebido", "tipo_arquivo": "xlsx|xml", "message": "..." }`
  - `403 Forbidden`: usuário sem acesso à unidade ou perfil `CONSULTA`.
  - `409 Conflict`: arquivo com mesmo `hash_sha256` **na mesma unidade** e `force=false`, retornando `importacao_id`, `nome_original`, `status`, `criado_em`. Com `force=true`, cria nova `ArquivoImportacao` vinculada via `reimportacao_de=existing` sem erro de `unique` no banco.

#### `GET /api/v1/dashboard/resumo/`
- **Auth / RBAC:** `IsAuthenticated` (escopo por `user.unidades`, aceitando query param opcional `?unidade=<int>`; se `unidade` for passada e o usuário não tiver acesso, retorna **HTTP 403**).
- **Response `200 OK`:**
  ```json
  {
    "valor_apresentado": "478391.86",
    "valor_glosado": "397712.01",
    "valor_recuperado": "0.00",
    "valor_pago": "0.00",
    "percentual_glosa": 83.14,
    "percentual_recuperacao": 0.0,
    "total_contas": 120,
    "total_glosas": 42,
    "glosa_por_mes": [ { "mes": "2026-11", "valor": "397712.01" } ],
    "glosa_por_motivo": [ { "codigo": "2003", "descricao": "Material não coberto", "valor": "363620.90", "percentual": 91.43 } ],
    "glosa_por_convenio": [ { "nome": "SERVIR", "valor": "395062.30" } ],
    "glosa_por_unidade": [ { "nome": "Palmas Medical", "valor": "397712.01" } ]
  }
  ```

#### `GET /api/v1/busca/`
- **Auth / RBAC:** `IsAuthenticated` (escopo por `user.unidades`).
- **Query Params:** `q` (`str`, mínimo 2 chars), `tipo` (`TipoItem`), `unidade` (`int`), `convenio` (`int`), `importacao` (`uuid`), `data_inicio`, `data_fim`, `status_glosa`, `cursor`, `page_size`.
- **Response `200 OK` (Cursor Pagination unificada):**
  ```json
  {
    "next": "http://.../api/v1/busca/?cursor=...",
    "previous": null,
    "tipo_busca": "codigo_exato|prefixo_codigo|fulltext_trigram",
    "total": 42,
    "results": [
      {
        "id": "uuid",
        "conta": "uuid",
        "conta_numero": "3754204",
        "conta_guia": "003754204",
        "unidade_nome": "Palmas Medical",
        "convenio_nome": "SERVIR",
        "linha_origem": 12,
        "codigo_item": "88888883",
        "descricao": "OPME",
        "tipo_item": "agregado_mat_med_opme",
        "tipo_item_display": "Agregado MAT/MED/OPME",
        "quantidade": "2.000",
        "valor_total": "136000.00",
        "valor_liberado": "0.00",
        "valor_glosado": "136000.00",
        "valor_recuperado": "0.00",
        "glosa_liquida": "136000.00",
        "data_utilizacao": "2026-07-06",
        "possivel_duplicidade": false,
        "registro_anvisa": ""
      }
    ]
  }
  ```

#### `POST /api/v1/glosas/acao_em_lote/` & `GET /api/v1/glosas/{id}/historico/`
- **Auth / RBAC:** `IsFaturamentoOuAdminOrReadOnly` + validação de unidade em todos os `ids` solicitados (`403`/`404` se houver item fora das unidades do usuário).
- **Request `acao_em_lote`:** `{ "ids": ["uuid"], "status": "aceita|nao_aceita|em_recurso|...", "justificativa": "str", "usuario_responsavel": 1 }` (`usuario_responsavel` agora `IntegerField`).
- **Response `GET /api/v1/glosas/{id}/historico/`:** lista ordenada por `-history_date` com `{history_id, history_date, history_type, history_user, status, valor_recuperado, justificativa}`.

#### `POST /api/v1/relatorios/relatorios/` & `GET /api/v1/relatorios/relatorios/{id}/download/`
- **Auth / RBAC:** `IsFaturamentoOuAdminOrReadOnly` + `tem_acesso_unidade(unidade_id)`.
- **Comportamento:** Suporta `formato: "pdf" | "xlsx" | "csv"`. Task `gerar_relatorio_exportacao` (mantendo alias `gerar_pdf_relatorio` para retrocompatibilidade) gera PDF (WeasyPrint com `url_fetcher` restritivo), XLSX (`openpyxl(write_only=True)`) ou CSV (`csv.writer` UTF-8 BOM `;`). `download` retorna `Content-Type` correto (`application/pdf`, `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`, `text/csv; charset=utf-8`) e `Content-Disposition` com extensão correta (`.pdf`, `.xlsx`, `.csv`).

### 3.3 Contratos & Arquitetura do Frontend Flutter 3.x / Dart (`frontend/lib/`)
- **Stack Obrigatória:** Flutter 3.x (Dart 3.3+), `flutter_riverpod`, `go_router`, `dio`, `decimal` (para TODO cálculo monetário `CONST-001`), `fl_chart`, `file_picker` (via `bytes` Web-safe), `package:web` (`dart:js_interop`) para download browser-safe com conditional import (zero `dart:io` em código compilado para Web).
- **Design System & Animações (`core/theme/app_theme.dart`, `shared/widgets/animations.dart`):**
  - Paleta hospitalar executiva (`AppColors` + `AppColorExtension` via `ThemeExtension<AppColorExtension>` com `success`, `successContainer`, `warning`, `warningContainer`, `info`, `infoContainer` eliminando getters inválidos em `ColorScheme`).
  - Tipografia `Inter` (corpo/títulos) e `JetBrains Mono` (valores monetários `tabular-nums`, códigos TUSS, hashes SHA-256) carregadas em `frontend/web/index.html`.
  - Suporte funcional a **Light Mode** e **Dark Mode** persistidos em `SharedPreferences` via `themeModeProvider`.
  - Micro-animações e transições: `CustomTransitionPage` (fade + slide vertical `12px`, `220ms`, `Curves.easeOutCubic`) nas rotas; `AnimatedKpiValue` (`TweenAnimationBuilder`) nos cards numéricos; `SkeletonCard`/`SkeletonTable` (`Shimmer` animado) em carregamentos; `AnimatedSwitcher` entre estado vazio/loading/dados; `AnimatedContainer` nos chips e hover states em linhas de tabela Web; animações nativas suaves nos gráficos `fl_chart`.
- **Navegação & Estado Global (`core/auth/auth_provider.dart`, `shared/widgets/app_shell.dart`, `core/router/app_router.dart`):**
  - `AuthNotifier` (Riverpod `StateNotifier` + `ChangeNotifier` bridge para `GoRouter.refreshListenable`) restaura sessão no boot via `SharedPreferences`, consulta `GET /api/v1/auth/usuarios/me/`, armazena `UsuarioMe` (incluindo `permissoes` RBAC e `unidades`), controla `unidadeSelecionadaProvider` (`CONST-012` — exibido persistentemente no header do `AppShell` e sincronizado com filtros das telas) e executa `logout()` chamando `POST /api/v1/auth/logout/` + limpeza local.
  - `ShellRoute` envolve todas as rotas autenticadas (`/dashboard`, `/importar`, `/importacoes`, `/importacoes/:id`, `/mapeamentos`, `/contas`, `/contas/:id`, `/busca`, `/glosas`, `/glosas/:id`, `/classificacao`, `/pagamentos`, `/relatorios`, `/relatorios/historico`, `/configuracoes`) com `NavigationRail` colapsável em desktop (`>= 900px`) e `NavigationDrawer`/AppBar em mobile, ocultando ações de escrita quando `!usuario.permissoes.podeEditar` ou `!podeImportar`.
  - `ApiClient` usa `baseUrl` relativo `''` em Web (ou `--dart-define=API_BASE_URL`, default `''` quando servido pelo mesmo Nginx `:8080`, configurável em `ConfiguracoesScreen`), `QueuedInterceptorsWrapper` para serializar refresh `401` sem race condition, e cursor pagination (`cursor` extraído de `next` URI).
  - `PaginatedTable<T>` utiliza **dois `ScrollController`s distintos** (`_horizontalController` e `_verticalController`) evitando `AssertionError`.
  - `RelatoriosHistoricoScreen` e `RelatoriosScreen` usam record/classe imutável `RelatorioFilterKey` (com `==` e `hashCode`) como chave de `FutureProvider.family`, eliminando o loop infinito causado por `Map` inline.

---

## 4. Regras de Negócio & Invariantes

- `INV-01` (**Precisão Monetária & Parser Decimal — `CONST-001`):** `parse_decimal_monetario` aceita `Decimal` já instanciado retornando-o intacto (`quantize` preservado); diferencia formato ISO/TISS (`"81.48"`, `"427.8"`, `"10063.0"` — ponto decimal sem vírgula) de formato pt-BR (`"1.234,56"` ou `"81,48"` — vírgula como separador decimal e ponto como milhar). No Frontend, `CurrencyFormatter` usa `Decimal.tryParse` direto para strings ISO (`^\d+(\.\d+)?$`) antes de tentar formato pt-BR, sem nunca passar por `double` antes do cálculo.
- `INV-02` (**Zero Descarte no XLSX & Golden File — `CONST-002` / `CONST-007`):** `XLSXParser._eh_linha_total` só descarta linhas de rodapé onde **tanto `conta` quanto `codigo_procedimento` estão vazios** E a primeira célula preenchida inicia exatamente com `total`, `subtotal`, `soma`, `total geral` ou `sub total`. Procedimentos contendo `"TOTAL"`/`"SOMA"` (ex.: `"USG - ABDOME TOTAL"`, `"ARTROPLASTIA TOTAL"`) e pacientes homônimos **jamais são descartados**. `_validar_linha` aceita `valor_total == Decimal('0')` (rejeitando apenas `None`).
- `INV-03` (**Mapeamento & Classificação no XLSX/XML:**) `XLSXParser` resolve `codigo = dados.get('codigo_item') or dados.get('codigo_procedimento', '')` e `descricao = dados.get('descricao') or dados.get('descricao_procedimento', '')`. Todos os parsers e tasks gravam `tipo_item` **exclusivamente em lowercase** (`TipoItem.<CHOICE>.value`). Na fixture `tests/fixtures/auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx`, o parser deve produzir **exatamente**: `491` linhas lidas/OK (`0` erros), `20` itens `agregado_mat_med_opme` somando `R$ 363.620,90` de glosa, `soma_valor_processado = R$ 478.391,86`, `soma_valor_liberado = R$ 80.679,85`, `soma_valor_glosa = R$ 397.712,01`, `491/491` regra `processado - liberado == glosa` OK, `9` `divergencias_codigo_operadora` (`'|' in cod_op` ou código operadora divergente do código do motivo), `5` `divergencias_rrg_soma`, `114` `linhas_sem_rrg`, `313` `linhas_sem_justificativa`. Em `possivel_duplicidade`, ocorrências excedentes (`ordem_repeticao >= 2`) para a chave `(conta, senha, codigo_item, quantidade, valor_total)` são marcadas `possivel_duplicidade=True` (`71` excedentes / `120` em grupos na fixture, enquanto `114` corresponde a linhas 100% idênticas no JSON exploratório inicial — ambas métricas são rastreáveis sem descartar nenhuma linha).
- `INV-04` (**Resiliência em Linhas Inválidas & Retries Idempotentes:**) Ambos os parsers (`XLSXParser` e `XMLParser`) fazem `yield e` ao capturar `ValidationError`, registrando `LinhaImportacaoErro` sem abortar o arquivo. `processar_xlsx` e `processar_xml` rodam sob idempotência: antes de inserir lotes em retry ou `force=True`, removem `LinhaImportacaoErro` prévios daquela `ArquivoImportacao` e `ItemConta` anteriores vinculados àquela importação (ou às contas substituídas quando reimportação `force=True` dentro de `transaction.atomic()` por conta/lote), evitando duplicação tripla em retries do Celery.
- `INV-05` (**Pipeline Completo Pós-Importação:**) Ao concluir os lotes de `processar_xlsx` ou `processar_xml` dentro de fluxo transacional consistente:
  1. Invoca `ClassificadorAvancado.classificar_lote(itens)` (singleton/cache em módulo sem PyTorch; usando Catálogo Mestre + `RegexEngine` corrigido com `'material_comum'` + `SimilarityEngine` PostgreSQL `pg_trgm` + `rapidfuzz`), atualizando `ItemConta` e criando `ClassificacaoRevisao` quando `precisa_revisao=True`.
  2. Cria/atualiza registros em `Glosa` (`StatusGlosa.APLICADA` ou conforme `valor_rrg` se aplicável) para todo `ItemConta` com `valor_glosado > 0`, resolvendo ou criando `MotivoGlosa` via código extraído de `motivo_glosa` (fallback `'9999' - 'Motivo não especificado'`).
  3. Recalcula via agregação SQL (`Sum`/`Subquery`) `valor_apresentado`, `valor_glosado`, `valor_recuperado` e atualiza `status_conta` (`COM_GLOSA` se `valor_glosado > 0`, senão `PROCESSADA`) em todas as `ContaMedica` afetadas.
- `INV-06` (**Conferência Matemática (`CONST-007`):**) `ArquivoImportacaoSerializer._calcular_divergencias` executa agregação SQL pura usando `F('valor_total') - F('valor_liberado') - F('valor_glosado')` (sem carregar objetos Python na memória).
- `INV-07` (**Geração Segura e Completa de Relatórios:**) Os 9 tipos de relatório renderizam sem erro para datasets vazios, com datas `date`/`datetime`/string ISO, valores `None` em chaves de ordenação (`key=lambda r: (r.get(...) or '')`), `group['items']` nos templates, rodapé `@page` interpolado dinamicamente no HTML/CSS, e suportam exportação assíncrona nos 3 formatos (`pdf`, `xlsx`, `csv`) respeitando limite de `MAX_LINHAS = 50_000`.

---

## 5. Conformidade LGPD & Segurança (Zero-Trust)

- **Dados Pessoais / Sensíveis (PII/PHI — LGPD Art. 11):**
  - Nomes completos de beneficiários (`Nome Beneficiario (ELG)`), CPF, RG, cartão SUS e número de carteirinha (`numeroCarteira`) são classificados como **Dados Pessoais Sensíveis de Saúde (PHI)**.
  - **Proibição em `dados_brutos` (`CONST-006`):** `XLSXParser` e `XMLParser` aplicam denylist normalizada (`nome`, `beneficiario`, `paciente`, `cpf`, `rg`, `cns`, `carteira`, `carteirinha`, `nascimento`, `mae`, `telefone`, `email`, `endereco`) removendo qualquer coluna PII/PHI antes de persistir `ItemConta.dados_brutos`.
  - **Pseudonimização Criptográfica (`_hash_paciente`):** Substitui SHA-256 simples truncado por `hmac.new(settings.PATIENT_HASH_SALT.encode(), identificador.strip().encode(), hashlib.sha256).hexdigest()` (64 chars hex completos, não reversível por rainbow table/força bruta sem a chave secreta).
- **Base Legal (LGPD Art. 7º, II/IX e Art. 11, II, 'a'/'f'):** Execução de obrigação regulatória ANS/TISS, faturamento hospitalar e exercício regular de direitos em auditoria de contas médicas e recursos de glosa.
- **Proteção de Arquivos em Disco (`/media/`):**
  - Nginx bloqueia acesso público direto a `/media/` (`HTTP 403`) e define `location /_protected_media/ { internal; alias /var/www/media/; add_header Cache-Control "private, no-store"; }`.
  - Downloads de planilhas originais, XMLs, anexos de glosas e relatórios passam obrigatoriamente por `GET /api/v1/media/<path>` autenticado com validação RBAC/Unidade e `X-Accel-Redirect`.
- **Higiene Git & Preservação Local:**
  - `.gitignore` remove as regras destrutivas `test_*.py` / `*_test.py` e passa a ignorar `.env`, `__pycache__/`, `*.pyc`, `backend/test_media/`, `backend/celerybeat-schedule`, `backend/staticfiles/`, `fix_test*.py`, `test*.pdf`, `auditar_glosas_*.xlsx` e `demonstrativo_servicos_*.xml`.
  - `git rm --cached` remove `.env`, `.pyc`, `287` arquivos em `backend/test_media/` e os arquivos XLSX/XML reais do índice Git **sem apagar os arquivos originais do disco local** (preservando os dados locais da equipe para testes manuais enquanto os testes versionados usam fixtures sintéticos `synthetic_contas_opme.xlsx` e `synthetic_tiss_demonstrativo.xml`).
- **Mitigação OWASP (BOLA/IDOR, Injection/XSS, SSRF/LFI, XXE, Supply Chain):**
  - **BOLA/IDOR & Escalada:** `PATCH /me/` bloqueia campos de privilégio; `PermissionClasses` restringem `CONSULTA` a leitura e admins para gestão de usuários/unidades; queries filtradas por `user.unidades`.
  - **XSS & SSRF/LFI no WeasyPrint:** Removido `|safe` de `base.html` (Jinja2 autoescape ativo); configurado `url_fetcher` restritivo no `PDFRenderer` que permite apenas `file://` estritamente dentro de `Path(TEMPLATE_DIR).resolve()` e `data:` MIME seguro, rejeitando `http://`, `https://`, `ftp://` e `file://` externo com `ValueError`.
  - **XXE / XML Bomb:** `XMLParser` utiliza `defusedxml.ElementTree.iterparse` bloqueando DTDs, entidades externas e expansão exponencial de entidades, liberando elementos da árvore com `elem.clear()`.
  - **Infraestrutura Non-Root & Segredos:** `Dockerfile` roda com usuário não-privilegiado `appuser`; `production.py` exige `DJANGO_SECRET_KEY` explícita (proibindo fallback inseguro) e configura `SECURE_PROXY_SSL_HEADER = ('HTTP_X_FORWARDED_PROTO', 'https')`; portas `5432` e `6379` no `docker-compose.yml` vinculadas exclusivamente a `127.0.0.1`.

---

## 6. Edge Cases & Modos de Falha

- `EC-01` (**Concorrência em Refresh 401 no Flutter Web):** Múltiplas chamadas simultâneas no Dashboard/Detalhe recebendo `401` são enfileiradas por `QueuedInterceptorsWrapper`, executando apenas **uma** chamada `POST /api/v1/auth/refresh/` e reenviando as requisições pendentes com o novo access token (se o refresh também falhar, limpa sessão e redireciona para `/login`).
- `EC-02` (**Retry de Task Celery & Reimportação `force=True`:**) Se o worker falhar no meio de um lote ou receber `force=true` para o mesmo arquivo, a transação atômica reverte lotes parciais ou limpa itens/erros prévios daquela importação antes de regravar, garantindo que a conferência final não duplique valores nem produza `IntegrityError`.
- `EC-03` (**Valores Extremos, Zero & Campos Nulos:**) Itens com `valor_total = Decimal('0.00')` são aceitos sem `ValidationError`; códigos numéricos longos e com zeros à esquerda (`"0000171520"`) permanecem `str` (`CONST-004`); campos opcionais `None` (`procedimento`, `referencia_lote`, `convenio`, `data_atendimento`) não quebram `sorted()` em PDFs, `UniqueConstraint` no PostgreSQL nem `DateFormatter.parse` no Flutter.
- `EC-04` (**XML Grande (>50 MB) & Overflow `int32`:**) `defusedxml` com `iterparse` mantém memória constante limpando subárvores já processadas; `linha_origem` sequencial (`1..N`) evita overflow de `PositiveIntegerField` (`2.147.483.647`) no PostgreSQL 16.
- `EC-05` (**Rebuild Loop e Controllers no Flutter Web:**) `FutureProvider.family` recebe parâmetros imutáveis por valor (`RelatorioFilterKey`) evitando loops infinitos; `PaginatedTable` separa `ScrollController` horizontal e vertical; `PagamentosScreen` faz `dispose()` de todos os `TextEditingController`s; `FilePicker` lê `bytes` (`withData: true`) sem tocar `dart:io`.
- `EC-06` (**Falha de Banco ou Redis em Produção:**) `/health/` executa `SELECT 1` e `redis.ping()` retornando `503` se algum serviço cair; `production.py` loga para `stdout` (sem depender de `/var/log/django/`); Celery executa realmente assíncrono no `celery_worker` (`CELERY_TASK_ALWAYS_EAGER=False` no Compose).

---

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

### `AC-01`: Django Admin & Arquivos Estáticos Funcionais via Nginx e Backend
- **Test Target:** `backend/apps/accounts/tests/test_security_rbac.py`
- **Given** a aplicação Django 6.1 configurada com `STORAGES` e `collectstatic --noinput` executado em volume compartilhado `/app/staticfiles`
- **When** um cliente solicita `GET /admin/login/` e `GET /static/admin/css/base.css` tanto no backend (`:8000`) quanto no Nginx (`:8080`)
- **Then** ambos retornam `HTTP 200`, o CSS do Admin é servido com `Content-Type: text/css` válido e as telas de edição do Admin (`ContaMedica`, `ItemConta`, `Glosa`) abrem sem `FieldError`

### `AC-02`: Bloqueio de Escalada de Privilégio, RBAC Estrito e Isolamento Multi-Unidade (BOLA/IDOR)
- **Test Target:** `backend/apps/accounts/tests/test_security_rbac.py`, `backend/apps/importacao/tests/test_mapeamento_colunas.py`, `backend/apps/contas/tests/test_contas_glosas_catalogo.py`, `backend/apps/relatorios/tests/test_views.py`
- **Given** usuários ativos com perfis `consulta`, `faturamento_glosa` (associado apenas à Unidade 1) e `administrador`, além de um usuário com `ativo=False`
- **When** o usuário `consulta` envia `PATCH /api/v1/auth/usuarios/me/` com `{"perfil": "administrador"}` ou tenta `POST/PATCH/DELETE` em contas, glosas, pagamentos, catálogo ou importações; o usuário `faturamento_glosa` tenta acessar/criar importação, mapeamento, previsão de pagamento ou relatório da Unidade 2; o usuário inativo tenta login/refresh; e o usuário realiza `POST /api/v1/auth/logout/`
- **Then** a escalada em `/me/` e todas as escritas de `consulta` retornam `403 Forbidden`; o acesso cruzado à Unidade 2 retorna `403 Forbidden` (ou `404` na listagem filtrada); o usuário inativo recebe `401 Unauthorized`; e o refresh token revogado no logout é rejeitado pela blacklist

### `AC-03`: Conformidade LGPD, Sanitização PII, HMAC, Proteção `/media/` e Anti-SSRF/LFI/XXE
- **Test Target:** `backend/apps/accounts/tests/test_security_rbac.py`, `backend/apps/importacao/tests/test_importacao_xlsx.py`, `backend/apps/importacao/tests/test_importacao_xml.py`, `backend/apps/relatorios/tests/test_pdf_renderer.py`
- **Given** arquivos de importação com colunas PII (`Nome Beneficiario (ELG)`, `numeroCarteira`), um payload de relatório com filtro `<link rel="attachment" href="file:///app/.env">`, e um XML com entidade `<!ENTITY xxe ...>`
- **When** o arquivo é importado, o PDF é renderizado, o XML malicioso é enviado ao parser e um usuário não autenticado ou de outra unidade tenta baixar um arquivo de `/media/` ou `/api/v1/media/`
- **Then** `ItemConta.dados_brutos` não contém nenhuma chave PII; `paciente_ref` usa HMAC-SHA256 completo (64 chars hex com `PATIENT_HASH_SALT`); o HTML do PDF escapa o filtro malicioso e o `url_fetcher` bloqueia `file://` externo e `http://`; o `XMLParser` rejeita a entidade XXE com `ParseError`; e `/media/` público retorna `403` enquanto `/api/v1/media/` valida JWT + unidade antes de emitir `X-Accel-Redirect`

### `AC-04`: Integridade Financeira XLSX & Golden File (`491` linhas) + Pipeline Automático Completo
- **Test Target:** `backend/apps/importacao/tests/test_importacao_xlsx.py`
- **Given** uma planilha XLSX no layout `confirmados-itens` (incluindo procedimentos com `"TOTAL"` no nome, `valor_total == 0`, códigos `88888882`/`88888883` e itens glosados)
- **When** `ImportacaoUploadView` e `processar_xlsx` processam o arquivo (e em seguida `force=True` ou retry é executado)
- **Then** todas as `491` linhas válidas são importadas sem descarte (`R$ 478.391,86` processado, `R$ 80.679,85` liberado, `R$ 397.712,01` glosa, `20` agregados OPME = `R$ 363.620,90`, `9` divergências código operadora, `5` divergências RRG), `ContaMedica` tem seus totais recalculados no banco, `Glosa` é populada automaticamente para itens com `valor_glosado > 0`, `ClassificadorAvancado` classifica e cria `ClassificacaoRevisao`, e o retry/`force=True` mantém contagem exata sem duplicação

### `AC-05`: Integridade Financeira XML TISS (Sem Inflação 100x e Sem Overflow `int32` no PostgreSQL)
- **Test Target:** `backend/apps/importacao/tests/test_importacao_xml.py`
- **Given** um XML TISS `DEMONSTRATIVO_ANALISE_CONTA` com valores decimais com ponto (`"81.48"`, `"427.8"`) e glosas implícitas (`valorProcessado - valorLiberado`) e explícitas (`relacaoGlosa`)
- **When** `XMLParser` e `processar_xml` executam contra PostgreSQL 16 real
- **Then** os valores gravados correspondem exatamente a `Decimal('81.48')` e `Decimal('427.80')` (zero multiplicação por 100x), glosas implícitas são preservadas, `tipo_item` é gravado em lowercase (`'agregado_mat_med_opme'`, `'medicamento'`, `'material_comum'`, `'taxa_diaria'`), `linha_origem` sequencial não estoura `int32`, e `Glosa` + totais de `ContaMedica` são persistidos atomicamente

### `AC-06`: Catálogo Sem PyTorch, Busca PostgreSQL GIN, Dashboard Resumo e Relatórios PDF/XLSX/CSV
- **Test Target:** `backend/apps/contas/tests/test_contas_glosas_catalogo.py`, `backend/apps/relatorios/tests/test_pdf_renderer.py`, `backend/apps/relatorios/tests/test_tasks.py`, `backend/apps/relatorios/tests/test_views.py`
- **Given** itens no catálogo OPME, contas com `convenio=None`, convênios sem `registro_ans` e registros de contas, glosas, pagamentos e erros
- **When** `ClassificadorAvancado` é executado, `GET /api/v1/busca/` e `GET /api/v1/dashboard/resumo/` são consultados, e todos os 9 tipos de relatório são gerados em `pdf`, `xlsx` e `csv`
- **Then** `ClassificadorAvancado` classifica deterministicamente via Catálogo + `RegexEngine` (`'material_comum'`) + `pg_trgm`/`rapidfuzz` sem importar `sentence_transformers`; `GET /api/v1/busca/` usa `SearchVectorField` + GIN retornando envelope cursor-paginado único; `GET /api/v1/dashboard/resumo/` retorna agregados financeiros reais; e os 9 relatórios são gerados sem crashes nos 3 formatos (`pdf`, `xlsx`, `csv`)

### `AC-07`: Frontend Flutter Web Moderno, Animado, Compilável e 100% Integrado
- **Test Target:** `frontend/test/widget_test.dart`, `frontend/test/core_utils_test.dart`, `frontend/test/relatorios_test.dart`
- **Given** a aplicação Flutter Web compilada com `flutter analyze` e `flutter test` no SDK Flutter 3.x
- **When** o usuário formata `"45000.00"` com `CurrencyFormatter`, autentica-se via `LoginScreen`, navega pelo `ShellRoute` com alternância Light/Dark e seletor global de Unidade, envia/baixa arquivos na Web, pagina via cursor e interage com todas as telas (Dashboard, Importar/Importações/Mapeamentos, Contas/Detalhe 4 abas, Busca, Glosas/Detalhe, Classificação/Catálogo, Pagamentos, Relatórios/Histórico, Configurações)
- **Then** `flutter analyze` e `flutter test` passam com `exit code 0` e zero erros, `CurrencyFormatter.format("45000.00")` retorna `"R$ 45.000,00"`, `flutter build web --release` gera o bundle sem `dart:io`, e nenhuma tela contém stubs ou arrays mockados

### `AC-08`: Infraestrutura Produção, Celery Assíncrono Real, Saúde e Higiene Git
- **Test Target:** `backend/apps/accounts/tests/test_security_rbac.py` + validação CLI Docker/Compose/Nginx
- **Given** os containers `postgres`, `redis`, `backend`, `celery_worker`, `celery_beat` e `nginx` configurados para produção
- **When** `GET /health/` é consultado, o bundle Flutter Web é servido em `http://localhost:8080/`, o Admin é servido em `http://localhost:8080/admin/` com CSS em `/static/admin/css/base.css`, e o índice Git é inspecionado
- **Then** `/health/` retorna `200 {"status": "ok", "database": "ok", "redis": "ok"}`, `CELERY_TASK_ALWAYS_EAGER` é `False` no Compose, container backend roda como usuário non-root, portas `5432`/`6379` estão restritas a `127.0.0.1`, e `.env`/`__pycache__`/`test_media/`/XLSX/XML reais não estão mais rastreados no Git (mas preservados localmente no disco)
