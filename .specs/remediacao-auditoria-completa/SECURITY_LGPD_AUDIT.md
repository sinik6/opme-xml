# Auditoria Zero-Trust de Segurança (OWASP Top 10 / API Security) & Conformidade LGPD

- **Projeto:** OPME-XML (`/home/junior/opme-xml`)
- **Especificação de Referência:** `.specs/remediacao-auditoria-completa/SPEC.md` (Seção 5)
- **Nó SDD:** `AUDIT-SEC-LGPD` (Fase 4 — Zero-Trust OWASP & LGPD Audit)
- **Data da Auditoria:** `2026-11-18`
- **Veredito:** `APPROVED` (zero bloqueios `CRITICAL` ou `HIGH` remanescentes após remediação cirúrgica e regressão TDD)

---

## 1. Sumário Executivo

Foi conduzida auditoria estática determinística e análise semântica Zero-Trust (source-to-sink) sobre backend Django 6.1 / DRF / Celery, frontend Flutter 3.x Web, infraestrutura Docker / Nginx e higiene Git contra os requisitos da Seção 5 do `SPEC.md` e da Lei 13.709/2018 (LGPD).

Durante a inspeção manual aprofundada foram identificados e imediatamente remediados **3 desvios `HIGH` de autorização multi-unidade (BOLA/IDOR)**, **1 desvio `HIGH` de higiene Git ignorando testes de segurança** e **1 desvio `MEDIUM` de exposição de erro interno em tarefas de relatório**:

1. **`[HIGH · FIXED]` BOLA/IDOR cross-tenant em `GlosaViewSet.perform_create` (`backend/apps/glosas/views.py`):** aceitação simultânea de `conta` (Unidade 1) e `item` (Unidade 2) permitia validar apenas `conta.unidade_id` e mutar `ItemConta.valor_recuperado` na Unidade 2 via `_sincronizar_recuperacao_glosa`. Corrigido com validação explícita de `conta.unidade_id`, `item.conta.unidade_id` e consistência `item.conta_id == conta.id` (e reforçado em `perform_update`, `perform_destroy` e `_executar_acao_em_lote`).
2. **`[HIGH · FIXED]` BOLA/IDOR cross-tenant em `PrevisaoPagamentoViewSet` (`backend/apps/pagamentos/views.py`):** `perform_create` e `perform_update` validavam `conta.unidade_id`, mas permitiam associar `pagamento_realizado` pertencente a outra unidade. Corrigido exigindo `validar_acesso_unidade` sobre `pagamento_realizado.conta.unidade_id` e vínculo `pagamento_realizado.conta_id == conta.id`.
3. **`[HIGH · FIXED]` BOLA/IDOR cross-tenant em `RelatorioExportacaoViewSet` (`backend/apps/relatorios/views.py`):** `PATCH/PUT` permitia reatribuir `unidade` de um relatório existente para unidade não autorizada por ausência de `perform_update`/`perform_destroy`, além de aceitar filtro explícito de unidade não autorizada em `filtros` durante a criação. Corrigido com `_validar_unidade_e_filtros`, `perform_update` e `perform_destroy`.
4. **`[HIGH · FIXED]` Higiene Git em `backend/.gitignore`:** regras legadas `test_*.py` / `*_test.py` em `backend/.gitignore` ainda bloqueavam o rastreamento Git de `backend/apps/accounts/tests/test_security_rbac.py` e `backend/apps/contas/tests/test_contas_glosas_catalogo.py` (mesmo após remoção no `.gitignore` raiz). Regras removidas e verificadas via `git check-ignore`.
5. **`[MEDIUM · FIXED]` Vazamento de detalhes internos em `RelatorioExportacao.erro_mensagem` (`backend/apps/relatorios/tasks.py`):** exceções inesperadas gravavam `f"Erro interno: {e!s}"` em campo serializado na API. Alterado para mensagem genérica sanitizada mantendo `logger.exception` apenas no log do servidor.

---

## 2. Scanners Determinísticos (Pós-Remediação)

Todos os diretórios de código e infraestrutura foram varridos individualmente após as correções finais:

| Scanner / Verificação | Alvo | Resultado | Achados Bloqueantes |
| :--- | :--- | :--- | :---: |
| `lgpd_sec_scan.py` | `backend/config` (`1.192` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `backend/apps` (`17.565` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `frontend/lib` (`31.293` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `nginx` (`170` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `docker-compose.yml` (`266` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `backend/Dockerfile` (`78` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `backend/entrypoint.sh` (`65` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `.github` (`139` linhas) | `ok: true` | `0` |
| `lgpd_sec_scan.py` | `git diff HEAD` (`35.472` linhas) | `ok: true` | `0` |
| `infra_lint.py` | `./docker-compose.yml`, `./backend/Dockerfile` | `ok: true` | `0` |
| `manage.py check --deploy` | `config.settings.production` | `exit 0` (`0` erros; `12` hints `drf_spectacular.W001`, `1` `security.W008` esperado atrás de proxy HTTP/TLS) | `0` |
| `ruff check` | Arquivos modificados (`glosas`, `pagamentos`, `relatorios`, `test_security_rbac.py`) | `All checks passed!` | `0` |
| `pytest --ds=config.settings.test -q` | Suíte completa contra PostgreSQL 16 real (`113` testes) | **`113 passed`** (inclui `15` testes em `test_security_rbac.py`) | `0` |

> **Nota sobre higiene Git (`OPS-RELEASE`):** Conforme previsto no plano do pipeline, `.env`, `backend/test_media/`, `auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx`, `demonstrativo_servicos_1..3.xml`, `fix_test*.py` e `*.pyc` legados permanecem no índice atual apenas até a execução de `git rm --cached` no nó `OPS-RELEASE`; o `.gitignore` raiz já contém as regras completas de bloqueio preservando `synthetic_*` e `golden/**`.

---

## 3. Matriz de Auditoria Manual contra `SPEC.md` (Seção 5)

### 3.1 API1 / API5 — BOLA/IDOR, Escalada de Privilégio & RBAC

| Superfície / ViewSet | Permissões Explícitas | Escopo Multi-Unidade (`user.unidades`) | Status |
| :--- | :--- | :--- | :---: |
| `accounts.UsuarioViewSet` | `IsAdminPerfil` (`list/create/update/destroy/toggle_ativo`); `IsActiveAuthenticated` em `me` e `change_password` | Admin global; `PATCH /me/` bloqueia `FORBIDDEN_ME_FIELDS` (`perfil`, `unidades`, `ativo`, `is_active`, `is_staff`, `is_superuser`, `groups`, `user_permissions`, `password`) com **HTTP 403** e usa `MeUpdateSerializer` (`first_name`, `last_name`, `telefone`) | `CONFORME` |
| `unidades.UnidadeViewSet` | `IsAdminOrReadOnly` | `get_queryset()` restringe não-admins a `user.unidades.all()` | `CONFORME` |
| `unidades.ConvenioViewSet` | `IsFaturamentoOuAdminOrReadOnly` | Tabela mestre global de operadoras | `CONFORME` |
| `importacao.ImportacaoUploadView` | `IsActiveAuthenticated`, `PodeImportar` | `validar_acesso_unidade(request.user, unidade_id)` antes da leitura/gravação e detecção de duplicidade por `(unidade, hash_sha256)` | `CONFORME` |
| `importacao.ImportacaoViewSet` | `IsActiveAuthenticated` (`ReadOnlyModelViewSet`) | `filtrar_queryset_por_unidade(..., 'unidade')` em listagem, detalhe, `erros` e `conferencia` | `CONFORME` |
| `importacao.MapeamentoColunaViewSet` | `IsActiveAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` | `filtrar_queryset_por_unidade` + `validar_acesso_unidade` em `perform_create`, `perform_update`, `perform_destroy` e `detectar` | `CONFORME` |
| `contas.ContaMedicaViewSet` | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` (`ReadOnlyModelViewSet`) | `filtrar_queryset_por_unidade(..., 'unidade')` | `CONFORME` |
| `contas.ProcedimentoViewSet` | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` (`ReadOnlyModelViewSet`) | `filtrar_queryset_por_unidade(..., 'conta__unidade')` | `CONFORME` |
| `contas.ItemContaViewSet` | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` | `filtrar_queryset_por_unidade(..., 'conta__unidade')` + `validar_acesso_unidade` em `reclassificar` | `CONFORME` |
| `glosas.MotivoGlosaViewSet` | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` | Catálogo TISS de motivos compartilhado | `CONFORME` |
| `glosas.GlosaViewSet` | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` | `get_queryset` filtrado por `Q(conta__unidade__in=...) \| Q(item__conta__unidade__in=...)`; **remediado** `perform_create`, `perform_update`, `perform_destroy` e `acao_em_lote` validando `conta` e `item.conta` + consistência `item.conta_id == conta.id` | `CONFORME (REMEDIADO)` |
| `pagamentos.PagamentoViewSet` | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` | `filtrar_queryset_por_unidade(..., 'conta__unidade')` + `validar_acesso_unidade` em `perform_create/update/destroy` | `CONFORME` |
| `pagamentos.PrevisaoPagamentoViewSet` | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` | `filtrar_queryset_por_unidade(..., 'conta__unidade')` + **remediado** `perform_create/update` validando unidade e vínculo de `pagamento_realizado` | `CONFORME (REMEDIADO)` |
| `catalogo.*` (`CatalogoItem`, `CatalogoOPME`, `RegraClassificacao`, `ClassificacaoAprendida`, `ClassificacaoRevisao`) | `IsAuthenticated`, `IsFaturamentoOuAdminOrReadOnly` | `ClassificacaoRevisaoViewSet` filtra `item_conta__conta__unidade`, valida `?unidade=` e valida `aprovar`/`rejeitar` via `validar_acesso_unidade` | `CONFORME` |
| `busca.BuscaViewSet` & `SinonimoBuscaViewSet` | `IsActiveAuthenticated` (`BuscaViewSet`); `IsFaturamentoOuAdminOrReadOnly` (`SinonimoBuscaViewSet`) | `BuscaViewSet.itens` filtra `conta__unidade__in=user.unidades.all()` e valida `?unidade=` com `validar_acesso_unidade` | `CONFORME` |
| `busca.DashboardResumoView` | `IsActiveAuthenticated` | Escopo em `ContaMedica` e `Glosa` por `user.unidades` + `validar_acesso_unidade` em `?unidade=` | `CONFORME` |
| `relatorios.RelatorioExportacaoViewSet` & `FiltroSalvoViewSet` | `IsFaturamentoOuAdminOrReadOnly` | `get_queryset`, `create`, `download`, `preview` e **remediado** `perform_update`/`perform_destroy` + validação de filtros de unidade; `FiltroSalvo` restringe alteração/exclusão ao autor ou admin | `CONFORME (REMEDIADO)` |

### 3.2 A03 — Injection, XSS, SSRF, LFI e XXE

- **SQL Injection / Command Injection:** Zero ocorrências de `RawSQL`, `QuerySet.extra`, interpolação em `cursor.execute()` (apenas DDL estático em migrações e `SELECT 1` no healthcheck) ou execução com shell ativo em subprocessos.
- **XSS / SSTI em PDFs (`WeasyPrint` + `Jinja2`):**
  - `backend/apps/relatorios/templates/base.html` e os 9 templates filhos **não utilizam `|safe`**.
  - `PDFRenderer.__init__` (`backend/apps/relatorios/pdf_renderer.py`) habilita `autoescape=select_autoescape(["html", "xml"], default=True, default_for_string=True)`.
  - Metadados em `@page` CSS passam por `_escape_css_string`.
- **SSRF / LFI em `WeasyPrint`:**
  - `PDFRenderer.render` passa explicitamente `url_fetcher=self._url_fetcher` construído por `build_safe_url_fetcher(self.template_dir)`.
  - Bloqueia `http://`, `https://`, `ftp://`, `ftps://`, `ws://`, `wss://`, `gopher://`, `ldap://`, `dict://`, hosts remotos em `file://` e qualquer `file://` fora de `Path(TEMPLATE_DIR).resolve()`. Permite apenas `data:image/*` / `data:font/*` seguros.
- **XXE / XML Bomb / XLSX Zip-XML:**
  - `XMLParser` (`backend/apps/importacao/parsers/xml_parser.py`) utiliza `defusedxml.ElementTree.iterparse(..., forbid_dtd=True, forbid_entities=True, forbid_external=True)` com `elem.clear()` em streaming.
  - Verificado em runtime no container: `openpyxl.xml.DEFUSEDXML == True`, protegendo também o parsing XML interno de planilhas `.xlsx`.
- **CSV / Formula Injection:** `backend/apps/relatorios/exporters.py` (`_sanitize_spreadsheet_cell`) prefixa apóstrofo em valores textuais iniciando com `=`, `+`, `@`, `\t`, `\r` ou `-` não numérico em exports XLSX e CSV.

### 3.3 A07 & A01 — Autenticação, JWT, Sessão e Proteção de `/media/`

- **Token Blacklist & Rotação JWT (`backend/config/settings/base.py`):**
  - `'rest_framework_simplejwt.token_blacklist'` ativo em `INSTALLED_APPS`.
  - `ROTATE_REFRESH_TOKENS = True`, `BLACKLIST_AFTER_ROTATION = True`.
  - `LogoutView` (`POST /api/v1/auth/logout/`) valida e revoga refresh token via `RefreshToken.blacklist()`.
  - `USER_AUTHENTICATION_RULE = "apps.accounts.models.active_user_authentication_rule"` exige `is_active and ativo`.
- **Sincronismo `ativo <-> is_active` (`backend/apps/accounts/models.py` & `views.py`):**
  - `Usuario.save()` sincroniza `ativo` e `is_active` bidirecionalmente (incluindo `update_fields`), e `toggle_ativo` executa sob `select_for_update()` atômico.
  - `CustomTokenObtainPairSerializer` e `CustomTokenRefreshSerializer` rejeitam usuários inativos com **HTTP 401**.
- **Proteção Zero-Trust de `/media/` (`nginx/conf.d/default.conf` & `backend/config/media_views.py`):**
  - Nginx bloqueia `location = /media` e `location /media/` com `return 403;` e configura `location /_protected_media/ { internal; alias /var/www/media/; add_header Cache-Control "private, no-store" always; }`.
  - `BlockPublicMediaView` provê defesa em profundidade no Django (`/media/<path>` -> `403`).
  - `ProtectedMediaView` (`GET /api/v1/media/<path:file_path>`) exige `IsActiveAuthenticated`, bloqueia null-bytes/backslashes/`..` com `Path.resolve().is_relative_to(media_root)`, autoriza contra `RelatorioExportacao`, `ArquivoImportacao` e `AnexosGlosa` por `user.unidades` (ou `owner_user_id`), e emite `X-Accel-Redirect: /_protected_media/<path>` quando `USE_X_ACCEL_REDIRECT=True`.
- **Observação `LOW` (Hardening de Expiração JWT):** `ACCESS_TOKEN_LIFETIME` está definido como `timedelta(hours=2)` em `base.py` (o frontend já suporta renovação transparente serializada via `QueuedInterceptorsWrapper`). Recomenda-se opcionalmente tornar `JWT_ACCESS_MINUTES` configurável em `production.py` (ex.: `15`–`30` min) caso a política de sessão hospitalar exija janela menor.

### 3.4 Conformidade Estrita LGPD (Lei 13.709/2018 — Art. 6º, 11º e 46º)

- **Minimização e Sanitização de PII/PHI em `dados_brutos` (`CONST-006`):**
  - `config.utils.eh_coluna_pii` e `sanitizar_dados_brutos_pii` aplicam denylist normalizada (`nome`, `beneficiario`, `paciente`, `cpf`, `carteira`, `carteirinha`, `nascimento`, `telefone`, `celular`, `email`, `e-mail`, `endereco`, `logradouro`, `prontuario`, `filiacao`, `genitora`, `cartao sus`, `cartaosus` + tokens `rg`, `cns`, `mae`, `pai`, `dn` sem colidir com `rrg`), incluindo separação camelCase (`numeroCarteira`).
  - `XLSXParser` filtra colunas PII no mapeamento automático (exceto `senha`) e antes de montar `dados_brutos`, e `tasks._criar_item_conta` aplica novamente `sanitizar_dados_brutos_pii`.
  - `XMLParser` monta `dados_brutos` apenas com metadados operacionais/institucionais permitidos e aplica `sanitizar_dados_brutos_pii`, excluindo `numeroCarteira`, `nomeBeneficiario` e `nomeOperadora`.
- **Pseudonimização Criptográfica (`hash_paciente_hmac`):**
  - `config.utils.hash_paciente_hmac` gera digest HMAC-SHA256 completo de 64 caracteres hexadecimais utilizando `settings.PATIENT_HASH_SALT` (em `production.py`, `PATIENT_HASH_SALT` usa `env` com fallback para `SECRET_KEY` obrigatório e nunca chave hardcoded de dev).
  - *Nota operacional:* configurar `PATIENT_HASH_SALT` dedicado e distinto de `DJANGO_SECRET_KEY` no `.env` de produção para permitir rotação independente de chaves.
- **Trilha de Auditoria e Logs:**
  - `django-simple-history` ativo em `ArquivoImportacao`, `MapeamentoColuna`, `ContaMedica`, `Procedimento`, `ItemConta`, `Glosa`, `Pagamento`, `Unidade` e `Convenio` com registro de `_history_user` nas mutações (`GlosaViewSet`, `PagamentoViewSet`, `ItemContaViewSet.reclassificar`).
  - Nenhum log ou resposta de erro 500 expõe CPF, prontuário, carteirinha, senhas ou tokens JWT.
- **Hardening de Infraestrutura:**
  - `backend/Dockerfile`: multi-stage build rodando como usuário não-privilegiado `opmeuser` (`UID 10001`), sem secrets em `ENV`/`ARG`.
  - `docker-compose.yml`: `no-new-privileges:true`, portas `5432`, `6379` e `8000` vinculadas exclusivamente a `127.0.0.1`, `CELERY_TASK_ALWAYS_EAGER="False"`, redes isoladas `opme_backend_net` e `opme_proxy_net`.
  - `nginx`: `server_tokens off`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: SAMEORIGIN`, `Referrer-Policy`, `Permissions-Policy`, HSTS e `limit_req` em `/api/v1/auth/login/` e `/api/`.

---

## 4. Testes de Regressão de Segurança Executados

Adicionados 4 novos testes de regressão em `backend/apps/accounts/tests/test_security_rbac.py`:
- `test_glosa_create_bloqueia_item_de_outra_unidade_anti_bola`
- `test_previsao_pagamento_bloqueia_pagamento_realizado_de_outra_unidade`
- `test_relatorio_patch_bloqueia_reatribuicao_para_unidade_nao_autorizada_e_filtro_cruzado`
- `test_relatorio_task_sanitiza_erro_inesperado_sem_vazar_detalhes_internos`

**Resultado final da suíte completa (PostgreSQL 16 real):**
`pytest --ds=config.settings.test -q` → **`113 passed, 1 warning in 22.49s`**.
