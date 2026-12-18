# SPEC: Refatoração Completa OPME-XML para Convênio SERVIR (`opme-xml-refactor-2026`)

- **Status:** `CLOSED`
- **Data:** `2026-11-27`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** `Fullstack` (Backend Django 6.1 + DRF + Celery 5 + PostgreSQL 16 + Redis 7 / Frontend Flutter 3.x Web / Infra Docker Compose + Nginx)

---

## 1. Contexto & Objetivo

### Problema
O sistema OPME-XML atual possui:
- Funcionalidades de "gestão de glosas" (registrar glosa, abrir recurso, justificativas) que **não serão usadas** — apenas consulta e relatórios
- Módulo "pagamentos" com engine de velocidade/previsão/velocity forecasting que **não se aplica** — o recebimento do SERVIR baseia-se na competência dos dados importados (ex: importei dados do mês 1 → referência 01/2026)
- Relatórios expõem hash do paciente (`paciente_ref`) em vez de identificadores legíveis (nº conta, guia, código item, carteira)
- Documentos PDF/XLSX/CSV contêm nome do sistema/empresa — devem conter apenas informações pertinentes com referência explícita (Competência MM/AAAA)
- UI poluída com muitos filtros, animações conflitantes, score de classificação exposto no frontend
- Convênio não fixado ao SERVIR — sistema deve ser adaptado para convênio único
- Usuários e permissões não definidos — precisam de 4 usuários fixos com roles específicas
- Score de classificação OPME exposto no frontend — deve ser apenas informação interna do backend/logs

### Escopo IN
1. **Backend**: Remover campos/actions de glosa (justificativa, recurso, anexos, status mutáveis), renomear `Pagamento` → `RecebimentoConvenio`, adicionar `referencia_recebimento` em `ContaMedica`, criar `AuditLog`, seed 4 usuários fixos, hardcode convênio SERVIR, novos endpoints para "itens mais glosados" e "recebimentos por competência"
2. **Frontend**: Redesign completo da tela de glosas (conferência de itens mais glosados com drawer de contas), nova tela de recebimentos (matriz por competência), declutter relatórios, remover score da aba itens, corrigir animações, virtualizar tabelas, design system enterprise (figma.com/x.ai)
3. **Relatórios**: Remover nome do sistema, adicionar "Competência MM/AAAA" explícita, paciente = conta/guia/item/carteira (sem truncar, sem hash)
4. **Segurança/Auditoria**: Campos sensíveis (`tipo_item`, `motivo_glosa`, `descricao_motivo`, `classificacao_origem`) só editáveis pelo Owner; admins normais têm acesso pleno operacional mas readonly nesses campos; log de auditoria para toda edição sensível
4. **Performance**: Zero N+1 nos novos endpoints, virtualização frontend, build WASM

### Escopo OUT
- Qualquer funcionalidade de "abrir recurso", "registrar glosa manual", "justificativa de glosa"
- Engine de velocity forecasting, previsão de pagamento, reconciliação bancária
- Multi-convênio (além do SERVIR hardcoded)
- Hierarquia de perfis operacionais (todos admins normais têm acesso pleno igualitário)
- App mobile nativo (apenas Flutter Web responsivo)

### Impacto Sistêmico
- **Banco**: Migrações em tabelas `glosas`, `pagamentos`→`recebimentos_convenio`, `contas_medicas`, nova tabela `auditoria_log`, seed `usuarios`
- **API**: Endpoints removidos (`POST /glosas/{id}/status/`, `POST /glosas/bulk/`, `GET /pagamentos/matriz-competencias/`), novos endpoints (`GET /glosas/itens-mais-glosados/`, `GET /glosas/itens-mais-glosados/{codigo_item}/contas/`, `GET /recebimentos/`, `GET /recebimentos/resumo/`)
- **Frontend**: Rotas alteradas (`/pagamentos`→`/recebimentos`, `/glosas`→`/glosas/itens-mais-glosados`), componentes removidos/adicionados
- **Testes**: Atualização completa de testes backend (pytest) e frontend (flutter_test)

---

## 2. Modelos de Domínio & Persistência

### 2.1 Tabelas Alteradas

| Entidade | Campo | Tipo | Constraints / Índices | PII / LGPD | Ação |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `glosas.Glosa` | `justificativa` | `TextField` | `blank=True` | PII: NONE | **REMOVER** |
| `glosas.Glosa` | `justificativa_operadora` | `TextField` | `blank=True` | PII: NONE | **REMOVER** |
| `glosas.Glosa` | `data_recurso` | `DateField` | `null=True, blank=True` | PII: NONE | **REMOVER** |
| `glosas.Glosa` | `data_resposta` | `DateField` | `null=True, blank=True` | PII: NONE | **REMOVER** |
| `glosas.Glosa` | `usuario_responsavel` | `FK(User)` | `SET_NULL, null=True, blank=True` | PII: NONE | **REMOVER** |
| `glosas.Glosa` | `anexos` | `JSONField` | `default=list, blank=True` | PII: NONE | **REMOVER** |
| `glosas.Glosa` | `status` | `CharField` | `choices=StatusGlosa, default=APLICADA, db_index=True` | PII: NONE | **MANTER** (read-only, apenas para filtro/exibição) |
| `glosas.Glosa` | `valor_recuperado` | `DecimalField` | `max_digits=18, decimal_places=2, default=0` | PII: NONE | **MANTER** |
| `pagamentos.Pagamento` | **TABELA INTEIRA** | — | — | — | **RENOMEAR** → `recebimentos_convenio.RecebimentoConvenio` |
| `pagamentos.VelocidadePagamentoOperadora` | **TABELA INTEIRA** | — | — | — | **REMOVER** |
| `pagamentos.PrevisaoPagamento` | **TABELA INTEIRA** | — | — | — | **REMOVER** |
| `contas.ContaMedica` | `referencia_recebimento` | `CharField` | `max_length=7, db_index=True` (formato MM/AAAA) | PII: NONE | **ADICIONAR** |
| `contas.ItemConta` | `classificacao_score` | `PositiveSmallIntegerField` | `default=0` | PII: NONE | **MANTER no BD, REMOVER do frontend/API response** |
| `accounts.Usuario` | `eh_raiz` | `BooleanField` | `default=False` | PII: NONE | **MANTER** (define Owner) |
| `accounts.Usuario` | `perfil` | `CharField` | `choices=Perfil` | PII: NONE | **MANTER** (Admin Normal vs Owner) |

### 2.2 Novas Tabelas

| Entidade | Campo | Tipo | Constraints / Índices | PII / LGPD |
| :--- | :--- | :--- | :--- | :--- |
| `auditoria.AuditLog` | `id` | `UUIDField` | `PK, default=uuid.uuid4` | Public |
| `auditoria.AuditLog` | `usuario` | `FK(User)` | `SET_NULL, null=True, related_name='audit_logs'` | Public |
| `auditoria.AuditLog` | `modelo` | `CharField` | `max_length=100` (ex: `glosas.Glosa`, `contas.ItemConta`) | Public |
| `auditoria.AuditLog` | `objeto_id` | `UUIDField` | — | Public |
| `auditoria.AuditLog` | `campo` | `CharField` | `max_length=100` (ex: `tipo_item`, `motivo_glosa`, `descricao_motivo`, `classificacao_origem`) | Public |
| `auditoria.AuditLog` | `valor_anterior` | `JSONField` | `null=True, blank=True` | **Sensível** (pode conter PII indireta) |
| `auditoria.AuditLog` | `valor_novo` | `JSONField` | `null=True, blank=True` | **Sensível** |
| `auditoria.AuditLog` | `ip` | `GenericIPAddressField` | `null=True, blank=True` | PII: Indireta |
| `auditoria.AuditLog` | `user_agent` | `TextField` | `null=True, blank=True` | PII: Indireta |
| `auditoria.AuditLog` | `criado_em` | `DateTimeField` | `auto_now_add=True, db_index=True` | Public |

### 2.3 Índices Compostos

```sql
-- Glosas: consultas por item + competência + status
CREATE INDEX idx_glosas_item_competencia_status ON glosas_glosa (item_id, data_glosa, status);

-- Glosas: Pareto por codigo_item + valor_glosado
CREATE INDEX idx_glosas_pareto_item ON glosas_glosa (item__codigo_item, -valor_glosado);

-- Recebimentos: por competência + unidade
CREATE INDEX idx_recebimentos_competencia_unidade ON recebimentos_convenio_recebimentoconvenio (conta__competencia, conta__unidade_id);

-- Contas: referência recebimento
CREATE INDEX idx_contas_referencia_recebimento ON contas_medicas (referencia_recebimento, unidade_id);

-- AuditLog: rastreabilidade
CREATE INDEX idx_auditlog_usuario_modelo ON auditoria_auditlog (usuario_id, modelo);
CREATE INDEX idx_auditlog_objeto ON auditoria_auditlog (objeto_id);
CREATE INDEX idx_auditlog_criado_em ON auditoria_auditlog (-criado_em);
```

### 2.4 Estratégia de Migração Zero-Downtime (Expand → Migrate → Contract)

| Fase | Migração | Operação | `atomic` |
| :--- | :--- | :--- | :--- |
| 1 (Expand) | `0001_add_referencia_recebimento` | `AddField ContaMedica.referencia_recebimento` | `True` |
| 2 (Expand) | `0002_create_auditlog` | `CreateModel AuditLog` | `True` |
| 3 (Expand) | `0003_rename_pagamentos_to_recebimentos` | `RenameTable pagamentos_pagamento → recebimentos_convenio_recebimentoconvenio`, `RenameModel Pagamento → RecebimentoConvenio` | `True` |
| 4 (Expand) | `0004_remove_glosa_action_fields` | `RemoveField Glosa.justificativa`, `RemoveField Glosa.justificativa_operadora`, `RemoveField Glosa.data_recurso`, `RemoveField Glosa.data_resposta`, `RemoveField Glosa.usuario_responsavel`, `RemoveField Glosa.anexos` | `True` |
| 5 (Expand) | `0005_drop_velocity_previsao` | `DeleteModel VelocidadePagamentoOperadora`, `DeleteModel PrevisaoPagamento` | `True` |
| 6 (Migrate) | `0006_seed_usuarios_iniciais` | `RunPython seed_4_usuarios` (idempotente por email) | `False` |
| 7 (Contract) | `0007_hardcode_servir_convenio` | `RunSQL` update convenios set ativo=False where nome!='SERVIR'; add CHECK constraint | `False` |

> **Nota**: Migrações 1-5 podem rodar em paralelo (arquivos disjuntos). Migração 6 depende de 1-5. Migração 7 depende de 6.

---

## 3. Contratos de API & Interfaces

### 3.1 Endpoints Removidos

| Método | Path | Substituto |
| :--- | :--- | :--- |
| `POST` | `/api/v1/glosas/{id}/status/` | — (glosa é read-only) |
| `POST` | `/api/v1/glosas/bulk/` | — (ações em lote removidas) |
| `GET` | `/api/v1/pagamentos/matriz-competencias/` | `GET /api/v1/recebimentos/resumo/` |
| `GET/POST` | `/api/v1/pagamentos/` | `GET /api/v1/recebimentos/` |

### 3.2 Novos Endpoints

#### `GET /api/v1/glosas/itens-mais-glosados/`
**Auth/RBAC:** `Authenticated` + `unidade_id` scope (owner ou admin)
**Query Params:**
- `competencia` (string, MM/AAAA, obrigatório) — referência dos dados importados
- `unidade_id` (UUID, opcional) — default: unidade do usuário
- `tipo_item` (string, opcional) — filtro: `opme`, `medicamento`, `material_comum`, `taxa_diaria`, `agregado_mat_med_opme`, `outro`
- `ordering` (string, opcional) — `-valor_glosado_total`, `-qtd_ocorrencias`, `codigo_item` (default: `-valor_glosado_total`)
- `page_size` (int, max 100, default 50)
- `cursor` (string, opcional) — paginação cursor

**Response 200:**
```json
{
  "results": [
    {
      "codigo_item": "40301002",
      "descricao": "STENT FARMACOLOGICO ELUTANTE",
      "tipo_item": "opme",
      "registro_anvisa": "80123456789",
      "qtd_ocorrencias": 47,
      "valor_glosado_total": "1250000.00",
      "valor_recuperado_total": "890000.00",
      "glosa_liquida_total": "360000.00",
      "competencia": "01/2026",
      "contas_relacionadas_count": 42
    }
  ],
  "next_cursor": "abc123...",
  "has_more": true,
  "totais": {
    "total_itens_unicos": 156,
    "total_ocorrencias": 1234,
    "valor_glosado_total": "45600000.00",
    "valor_recuperado_total": "38200000.00",
    "glosa_liquida_total": "7400000.00"
  }
}
```

#### `GET /api/v1/glosas/itens-mais-glosados/{codigo_item}/contas/`
**Auth/RBAC:** `Authenticated` + `unidade_id` scope
**Path Param:** `codigo_item` (string)
**Query Params:**
- `competencia` (string, MM/AAAA, obrigatório)
- `unidade_id` (UUID, opcional)
- `page_size` (int, max 100, default 50)
- `cursor` (string, opcional)

**Response 200:**
```json
{
  "codigo_item": "40301002",
  "descricao": "STENT FARMACOLOGICO ELUTANTE",
  "tipo_item": "opme",
  "results": [
    {
      "conta_id": "uuid...",
      "numero_conta": "2026001234",
      "numero_guia": "556677",
      "paciente_ref": "A1B2C3D4",  -- hash, não exposto no frontend
      "carteira_codigo": "CARTEIRA_001",  -- se houver
      "competencia": "01/2026",
      "valor_glosado": "24500.00",
      "valor_recuperado": "0.00",
      "motivo_glosa_codigo": "12345",
      "motivo_glosa_descricao": "Material não autorizado para procedimento",
      "status_glosa": "aplicada"
    }
  ],
  "next_cursor": "def456...",
  "has_more": false,
  "totais": {
    "total_contas": 42,
    "valor_glosado_total": "1029000.00",
    "valor_recuperado_total": "0.00"
  }
}
```

#### `GET /api/v1/recebimentos/`
**Auth/RBAC:** `Authenticated` + `unidade_id` scope
**Query Params:**
- `competencia` (string, MM/AAAA, multi-select via `competencia=01/2026&competencia=02/2026`)
- `unidade_id` (UUID, opcional)
- `ordering` (string, opcional) — `-competencia`, `competencia` (default: `-competencia`)
- `page_size` (int, max 100, default 50)
- `cursor` (string, opcional)

**Response 200:**
```json
{
  "results": [
    {
      "competencia": "01/2026",
      "contas_importadas": 1234,
      "valor_apresentado_total": "45200000.00",
      "valor_recebido_total": "42100000.00",
      "percentual_recebido": "93.14",
      "recebimentos_count": 1180
    }
  ],
  "next_cursor": "ghi789...",
  "has_more": true
}
```

#### `GET /api/v1/recebimentos/resumo/`
**Auth/RBAC:** `Authenticated` + `unidade_id` scope
**Query Params:**
- `competencia` (string, MM/AAAA, multi-select)
- `unidade_id` (UUID, opcional)

**Response 200:**
```json
{
  "competencias": [
    {
      "competencia": "01/2026",
      "contas_importadas": 1234,
      "valor_apresentado": "45200000.00",
      "valor_recebido": "42100000.00",
      "valor_pendente": "3100000.00",
      "percentual_recebido": "93.14",
      "recebimentos_count": 1180
    }
  ],
  "totais_gerais": {
    "total_contas": 2456,
    "total_apresentado": "89400000.00",
    "total_recebido": "82300000.00",
    "total_pendente": "7100000.00",
    "percentual_medio_recebido": "92.05"
  }
}
```

### 3.3 Endpoints Alterados (Response Changes)

#### `GET /api/v1/contas/{id}/` — Remover `classificacao_score` do response dos itens
```json
{
  "itens": [
    {
      "codigo_item": "40301002",
      "descricao": "STENT...",
      "tipo_item": "opme",
      "classificacao_origem": "dicionario_usuario",
      "valor_total": "25000.00",
      "valor_glosado": "24500.00",
      "valor_recuperado": "0.00"
      // SEM: "classificacao_score": 85
    }
  ]
}
```

#### `GET /api/v1/glosas/gestao/` — Manter apenas KPIs de consulta (sem ações)
```json
{
  "valor_total_glosado": "45600000.00",
  "valor_total_recuperado": "38200000.00",
  "glosa_liquida": "7400000.00",
  "total_glosas": 1234,
  "percentual_recuperacao": "83.77"
}
```

#### `GET /api/v1/glosas/gestao/pareto/` — Retornar agrupado por `codigo_item` + `descricao`
```json
{
  "results": [
    {
      "codigo_item": "40301002",
      "descricao": "STENT FARMACOLOGICO ELUTANTE",
      "tipo_item": "opme",
      "qtd_ocorrencias": 47,
      "valor_glosado_acumulado": "1250000.00",
      "valor_recuperado_acumulado": "890000.00",
      "indice_recuperabilidade": "71.20"
    }
  ]
}
```

### 3.4 Relatórios — Contratos de Exportação
Todos os 9 tipos mantidos. Mudanças nos exporters:
- **Cabeçalho PDF/XLSX/CSV**: Remover "Sistema OPME", "OPME-XML", nome da empresa
- **Adicionar linha explícita**: `Competência: MM/AAAA` (vinda do filtro `competencia` ou `data_inicio`/`data_fim`)
- **Coluna Paciente**: Se importação não tem nome → `Conta: {numero_conta} | Guia: {numero_guia} | Item: {codigo_item} | Carteira: {carteira_codigo ou 'N/A'}`
- **Sem truncamento** de campos textuais

---

## 4. Regras de Negócio & Invariantes

### INV-01: Glosa é Read-Only Pós-Importação
- `Glosa` só é criada via importação XML TISS / XLSX (parser `importacao`)
- **Nenhum endpoint** permite criar/editar/deletar `Glosa` manualmente
- `status`, `valor_recuperado` só mudam via processamento automático de demonstrativos de pagamento do SERVIR (futuro) — hoje são estáticos

### INV-02: RecebimentoConvenio Vinculado à Competência
- `RecebimentoConvenio.conta.competencia` = competência dos dados importados (ex: `01/2026`)
- `RecebimentoConvenio.referencia_lote` = lote do demonstrativo de pagamento SERVIR
- **Não existe** previsão, velocity, lag médio — apenas registro do que foi efetivamente recebido

### INV-03: Referência de Recebimento em ContaMedica
- `ContaMedica.referencia_recebimento` = `competencia` (MM/AAAA) no momento da importação
- Usado para filtrar recebimentos por competência original dos dados

### INV-04: Campos Sensíveis Só Editáveis pelo Owner
| Campo | Modelos Afetados | Permissão |
| :--- | :--- | :--- |
| `tipo_item` | `ItemConta` | `request.user.eh_raiz == True` |
| `motivo_glosa`, `descricao_motivo` | `Glosa` (se houver edição futura) | `request.user.eh_raiz == True` |
| `classificacao_origem` | `ItemConta` | `request.user.eh_raiz == True` |
| `motivo__codigo`, `motivo__descricao` | `MotivoGlosa` | `request.user.eh_raiz == True` |

**Regra**: Se `!request.user.eh_raiz` → campo `read_only=True` no serializer; frontend desabilita edição (disabled input, tooltip "Apenas Owner pode alterar")

### INV-05: Auditoria Obrigatória em Campos Sensíveis
```python
# Em services.py / signals.py
CAMPOS_SENSIVEIS = {
    'contas.ItemConta': ['tipo_item', 'classificacao_origem'],
    'glosas.Glosa': ['motivo_glosa', 'descricao_motivo'],  # se editável futuro
    'glosas.MotivoGlosa': ['codigo', 'descricao'],
}

def registrar_auditoria(usuario, instancia, campo, valor_anterior, valor_novo):
    AuditLog.objects.create(
        usuario=usuario,
        modelo=f"{instancia._meta.app_label}.{instancia._meta.model_name}",
        objeto_id=instancia.id,
        campo=campo,
        valor_anterior=valor_anterior,
        valor_novo=valor_novo,
        ip=get_client_ip(request),
        user_agent=request.META.get('HTTP_USER_AGENT', '')
    )
```

### INV-06: Usuários Fixos (Seed Idempotente)
| Email | Username | Perfil | `eh_raiz` | Senha (hash) |
| :--- | :--- | :--- | :--- | :--- |
| `adriano.moraes@opme.com` | `adriano.moraes` | `administrador` | `False` | `admin123` |
| `vandilson.junior@opme.com` | `vandilson.junior` | `administrador` | `False` | `admin123` |
| `cleiton.mendes@opme.com` | `cleiton.mendes` | `administrador` | `False` | `admin123` |
| `owner@opme.com` | `ADMIN` | `administrador` | `True` | `admin123` |

> **Regra**: Seed roda em migração `0006_seed_usuarios_iniciais` com `update_or_create` por email. Senha via `set_password('admin123')`.

### INV-07: Convênio SERVIR Hardcoded
- `Convenio.objects.filter(nome='SERVIR').first()` usado como default em todos os seletores
- Seletor de convênio **removido do frontend** (exceto admin Owner para manutenção)
- Filtros internos sempre aplicam `convenio__nome='SERVIR'`

### INV-08: Isolamento por Owner (Multi-tenancy Usuário)
- `Glosa.owner`, `ContaMedica.owner` (via `arquivo_importacao.owner`), `RelatorioExportacao.owner`
- Queries **sempre** filtram por `owner=request.user` (exceto Owner `eh_raiz=True` que vê tudo)
- `selectedUnidadeIdProvider` sincroniza com `unidades` permitidas do usuário

### INV-09: Score de Classificação Apenas Backend/Logs
- `ItemConta.classificacao_score` mantido no BD
- **Removido** de:
  - Serializers de response (`ItemContaSerializer`, `GlosaSerializer` nested)
  - Frontend (aba Itens da Conta, tela Classificação)
  - Relatórios (exporters)
- Disponível apenas em: Django Admin, logs de auditoria, painel de debug interno (futuro)

---

## 5. Conformidade LGPD & Segurança (Zero-Trust)

### 5.1 Mapeamento de Dados Pessoais / Sensíveis
| Modelo | Campo | Classificação | Base Legal (LGPD Art. 7º) | Tratamento |
| :--- | :--- | :--- | :--- | :--- |
| `ContaMedica` | `paciente_ref` | **PII (pseudônimo HMAC-SHA256)** | Legítimo interesse (gestão faturamento) | Hash com `PATIENT_HASH_SALT`; **não exposto no frontend/relatórios** |
| `ContaMedica` | `numero_conta`, `numero_guia` | Público operacional | Execução de contrato | Exposto em relatórios/telas |
| `ItemConta` | `codigo_item`, `descricao` | Dado técnico | Legítimo interesse | Exposto |
| `AuditLog` | `valor_anterior`, `valor_novo` | **Pode conter PII indireta** | Legítimo interesse (auditoria) | Criptografado em repouso (pgcrypto), acesso restrito a Owner |
| `AuditLog` | `ip`, `user_agent` | Metadado técnico | Legítimo interesse | Retenção 1 ano, depois anonimizado |

### 5.2 Mascaramento em Logs
```python
# config/utils.py
def sanitize_log_data(data: dict) -> dict:
    SENSITIVE_KEYS = {'password', 'token', 'secret', 'paciente_ref', 'cpf', 'cnpj', 'email'}
    sanitized = {}
    for k, v in data.items():
        if any(sk in k.lower() for sk in SENSITIVE_KEYS):
            sanitized[k] = '***MASKED***'
        elif isinstance(v, dict):
            sanitized[k] = sanitize_log_data(v)
        else:
            sanitized[k] = v
    return sanitized
```

### 5.3 Anti-BOLA/IDOR
- Todo queryset de artefato de usuário: `.filter(owner=request.user)` (ou `unidade__in=request.user.unidades.all()`)
- `Glosa`, `ContaMedica`, `RecebimentoConvenio`, `RelatorioExportacao` — todos têm `owner` ou `unidade` com permissão verificada
- Deep lookup valida `unidade_id` antes de retornar detalhe

### 5.4 Rate Limiting
- Auth endpoints: `10 req / 15 min` (login, refresh)
- API geral: `100 req / min` por usuário
- Relatórios exportação: `5 req / 10 min` (async Celery)

### 5.5 Headers de Segurança (Nginx + Django)
```nginx
# nginx/conf.d/default.conf
add_header X-Frame-Options "DENY";
add_header X-Content-Type-Options "nosniff";
add_header Referrer-Policy "strict-origin-when-cross-origin";
add_header Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'self';";
add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload";
```

---

## 6. Edge Cases & Modos de Falha

### EC-01: Concorrência na Seed de Usuários
- **Cenário**: Migração roda em múltiplos containers simultaneamente
- **Mitigação**: `RunPython` com `update_or_create` por email único + `select_for_update` na tabela `usuarios` durante seed

### EC-02: Migração de Dados Glosa/Pagamento
- **Cenário**: Dados existentes em `pagamentos_pagamento` e campos removidos de `glosas_glosa`
- **Mitigação**: 
  1. `RenameTable` preserva dados
  2. `RemoveField` só após backup dos dados removidos em tabela `_backup_glosa_removed_fields` (temporária)
  3. Script de rollback incluso na migração

### EC-03: Relatório sem Competência Definida
- **Cenário**: Usuário gera relatório sem filtro de data
- **Comportamento**: Usar `competencia` mais recente dos dados do usuário como default; cabeçalho mostra "Todas as competências" se multiplo

### EC-04: Item Glosado sem Código TUSS / ANVISA
- **Comportamento**: Exibir `codigo_item` + `descricao`; campos opcionais vazios mostram "—"

### EC-05: Frontend - Tabela Virtualizada com 10k+ Linhas
- **Mitigação**: `SliverList` com `IndexedSemantics` + `AutomaticKeepAlive`; carregamento por chunks de 50; skeleton loader durante fetch

### EC-06: Animações Conflitantes (Hover + Press + Focus)
- **Regra**: Um `FadeSlideIn` por seção raiz; `HoverScaleCard` **apenas** em cards clicáveis (KPI, atalhos); **não** em rows de tabela
- Tabela: apenas `highlightColor` na row selecionada + `focus-ring` no checkbox

### EC-07: Usuário Owner Altera Campo Sensível
- **Comportamento**: Frontend habilita edição apenas se `authState.user.eh_raiz == true`; backend valida novamente no serializer (`validate_<field>`)

---

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

### AC-01: Glosa Read-Only — Nenhum Endpoint de Escrita
- **Test Target:** `apps/glosas/tests/test_glosa_readonly.py`
- **Given** usuário autenticado (qualquer perfil)
- **When** tenta `POST /api/v1/glosas/`, `PATCH /api/v1/glosas/{id}/`, `POST /api/v1/glosas/{id}/status/`, `POST /api/v1/glosas/bulk/`
- **Then** response `405 Method Not Allowed` ou `404 Not Found` (endpoints não existem)

### AC-02: Endpoint Itens Mais Glosados — Agrupa por Código Item
- **Test Target:** `apps/glosas/tests/test_itens_mais_glosados.py`
- **Given** 3 glosas do mesmo `codigo_item=40301002` em contas diferentes, competência `01/2026`
- **When** `GET /api/v1/glosas/itens-mais-glosados/?competencia=01/2026`
- **Then** response `200` com 1 item em `results`, `qtd_ocorrencias=3`, `valor_glosado_total` = soma das 3

### AC-03: Endpoint Contas por Item Glosado — Lista Contas Vinculadas
- **Test Target:** `apps/glosas/tests/test_itens_mais_glosados.py`
- **Given** 3 glosas do `codigo_item=40301002` em contas `2026001234`, `2026001256`, `2026001278`
- **When** `GET /api/v1/glosas/itens-mais-glosados/40301002/contas/?competencia=01/2026`
- **Then** response `200` com 3 itens em `results`, cada um com `numero_conta`, `numero_guia`, `carteira_codigo`, `competencia`, `valor_glosado`, `motivo_glosa_codigo`

### AC-04: Recebimentos por Competência — Matriz Baseada em Dados Importados
- **Test Target:** `apps/pagamentos/tests/test_recebimentos_competencia.py` (renomeado de `test_matriz_competencias.py`)
- **Given** 10 contas importadas com `competencia=01/2026`, 5 com `RecebimentoConvenio` totalizando R$ 42.1M
- **When** `GET /api/v1/recebimentos/?competencia=01/2026`
- **Then** response `200` com `competencia=01/2026`, `contas_importadas=10`, `valor_apresentado_total=45.2M`, `valor_recebido_total=42.1M`, `percentual_recebido=93.14`

### AC-05: Relatório PDF/XLSX/CSV — Sem Nome do Sistema, Com Competência Explícita
- **Test Target:** `apps/relatorios/tests/test_exporters_no_company_name.py`
- **Given** exportação de "Itens Glosados" com filtro `competencia=01/2026`
- **When** gera PDF/XLSX/CSV
- **Then** arquivo **não contém** "Sistema OPME", "OPME-XML", nome de empresa; **contém** linha "Competência: 01/2026" no cabeçalho; coluna paciente = `Conta: 2026001234 | Guia: 556677 | Item: 40301002 | Carteira: CARTEIRA_001`

### AC-06: Campo Sensível `tipo_item` — Só Owner Edita
- **Test Target:** `apps/contas/tests/test_campos_sensiveis_permissions.py`
- **Given** usuário Admin Normal (não Owner) autenticado
- **When** `PATCH /api/v1/contas/itens/{id}/` com `{"tipo_item": "opme"}`
- **Then** response `403 Forbidden` ou campo ignorado (read_only); **Given** Owner → `200 OK` + `AuditLog` criado

### AC-07: Score de Classificação — Ausente no Frontend/API Response
- **Test Target:** `apps/contas/tests/test_classificacao_score_hidden.py`
- **Given** `ItemConta` com `classificacao_score=85`
- **When** `GET /api/v1/contas/{id}/` ou `GET /api/v1/glosas/...` com item nested
- **Then** response JSON **não contém** chave `classificacao_score`

### AC-08: Usuários Fixos — Seed Idempotente
- **Test Target:** `apps/accounts/tests/test_seed_usuarios_iniciais.py`
- **Given** banco vazio ou com usuários parciais
- **When** roda migração `0006_seed_usuarios_iniciais` (ou command `seed_usuarios_iniciais`)
- **Then** existem exatamente 4 usuários com emails/senhas/perfis/eh_raiz corretos; rodar novamente não duplica

### AC-09: Convênio SERVIR — Hardcoded no Frontend
- **Test Target:** `frontend/test/servir_convenio_hardcoded_test.dart`
- **Given** tela de importação, relatórios, contas
- **When** renderiza seletores de convênio
- **Then** **não existe** dropdown/seletor de convênio; valor interno sempre `SERVIR`

### AC-10: Animações — Sem Conflitos, 220ms easeOutCubic
- **Test Target:** `frontend/test/animation_consistency_test.dart`
- **Given** hover em KPI card, card clicável, sidebar toggle, tab switch
- **Then** todas usam `Curves.easeOutCubic`, duração 180-220ms; **não há** `FadeSlideIn` aninhado; tabela rows **não** têm `HoverScaleCard`

### AC-11: Performance — Zero N+1 nos Novos Endpoints
- **Test Target:** `apps/glosas/tests/test_itens_mais_glosados_queries.py`, `apps/pagamentos/tests/test_recebimentos_queries.py`
- **Given** 100 itens glosados, 500 contas, 200 recebimentos
- **When** executa endpoints novos
- **Then** `django_assert_max_num_queries` ≤ 5 (select_related + prefetch_related otimizados)

### AC-12: Frontend Build WASM — LCP < 2.5s, INP < 200ms
- **Test Target:** `lighthouse-ci` no CI/CD
- **When** `flutter build web --release --wasm` + deploy preview
- **Then** Lighthouse Performance ≥ 90, LCP ≤ 2.5s, INP ≤ 200ms, CLS ≤ 0.1

### AC-13: Tabela Virtualizada — 10k Linhas sem Travamento
- **Test Target:** `frontend/test/virtualized_table_perf_test.dart`
- **Given** lista de 10.000 itens glosados mockados
- **When** renderiza `/glosas/itens-mais-glosados` com scroll
- **Then** FPS ≥ 55 (sem jank), memória < 150MB, scroll suave

### AC-14: Auditoria — Log Criado em Edição Sensível
- **Test Target:** `apps/auditoria/tests/test_auditlog_creation.py`
- **Given** Owner edita `ItemConta.tipo_item` de `medicamento` para `opme`
- **When** `PATCH` bem-sucedido
- **Then** `AuditLog` criado com `usuario=Owner`, `modelo=contas.ItemConta`, `campo=tipo_item`, `valor_anterior=medicamento`, `valor_novo=opme`

### AC-15: Isolamento Owner — Admin Normal Não Vê Dados de Outro
- **Test Target:** `apps/glosas/tests/test_owner_isolation.py`
- **Given** User A e User B (ambos Admin Normal), cada um com glosas próprias
- **When** User A faz `GET /api/v1/glosas/itens-mais-glosados/`
- **Then** response contém apenas glosas onde `owner=User A` (ou `unidade` permitida)

---

## 8. Comandos de Teste Obrigatórios

```bash
# Backend
cd backend
python -m pytest apps/glosas/tests/test_itens_mais_glosados.py -v
python -m pytest apps/glosas/tests/test_glosa_readonly.py -v
python -m pytest apps/pagamentos/tests/test_recebimentos_competencia.py -v
python -m pytest apps/relatorios/tests/test_exporters_no_company_name.py -v
python -m pytest apps/contas/tests/test_campos_sensiveis_permissions.py -v
python -m pytest apps/accounts/tests/test_seed_usuarios_iniciais.py -v
python -m pytest apps/auditoria/tests/ -v
python -m pytest apps/ -k "queries" --max-num-queries=5 -v
python -m pytest apps/ --cov=apps --cov-report=term-missing

# Frontend
cd frontend
flutter test
flutter test test/animation_consistency_test.dart
flutter test test/virtualized_table_perf_test.dart
flutter test test/servir_convenio_hardcoded_test.dart
flutter analyze
flutter build web --release --wasm

# Lighthouse CI (requires @lhci/cli)
npx --package=@lhci/cli lhci autorun

# Full Stack
docker compose down -v && docker compose build --no-cache && docker compose up -d
docker compose exec backend python manage.py migrate
docker compose exec backend python manage.py seed_usuarios_iniciais
```