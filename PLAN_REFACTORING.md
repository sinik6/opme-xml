# PLANO DE REFACTORING COMPLETO - OPME-XML

## Objetivo
Transformar o sistema em uma aplicação profissional, performática e focada no convênio SERVIR, removendo funcionalidades desnecessárias e aplicando princípios de design de nível enterprise (figma.com/x.ai).

---

## 1. BACKEND - Django 6.1 + DRF

### 1.1 Models & Database (apps/)
| App | Ação | Detalhes |
|-----|------|----------|
| `glosas` | **REMOVER** campos de ação | Remover `justificativa`, `justificativa_operadora`, `data_recurso`, `data_resposta`, `usuario_responsavel`, `anexos` - não haverá "registrar glosa" nem "abrir recurso" |
| `glosas` | **MANTER** apenas consulta | `Glosa` vira read-only: `item`, `conta`, `data_glosa`, `valor_glosado`, `motivo`, `codigo_motivo`, `descricao_motivo`, `status`, `valor_recuperado`, `owner`, `history` |
| `pagamentos` | **RENOMEAR/REFACTOR** | `Pagamento` → `RecebimentoConvenio` (referência de recebimento baseada na data dos dados importados) |
| `pagamentos` | **REMOVER** | `VelocidadePagamentoOperadora`, `PrevisaoPagamento` - não são necessários |
| `contas` | **REMOVER** score | Remover `classificacao_score` de `ItemConta` - info interna do backend/logs |
| `contas` | **ADICIONAR** | Campo `referencia_recebimento` (MM/AAAA) em `ContaMedica` para vincular ao recebimento |
| `accounts` | **REFACTOR** usuários | Criar 4 usuários fixos com permissões específicas (ver seção 1.5) |
| `catalogo` | **MANTER** | Classificação OPME híbrida (determinística + dicionário dinâmico) |
| `importacao` | **MANTER** | Parsers XML TISS / XLSX |

### 1.2 API Endpoints - Remover/Alterar
| Endpoint Atual | Nova Ação |
|----------------|-----------|
| `POST /api/v1/glosas/{id}/status/` | **REMOVER** |
| `POST /api/v1/glosas/bulk/` | **REMOVER** |
| `GET /api/v1/glosas/gestao/` | **MANTER** (apenas KPIs de consulta) |
| `GET /api/v1/glosas/gestao/pareto/` | **MANTER** (Pareto para conferência) |
| `GET /api/v1/pagamentos/matriz-competencias/` | **REMOVER** |
| `GET /api/v1/pagamentos/` | **RENOMEAR** → `GET /api/v1/recebimentos/` |
| `POST /api/v1/contas/{id}/itens/{item_id}/categoria/` | **MANTER** (classificação OPME) |

### 1.3 Novos Endpoints
| Endpoint | Descrição |
|----------|-----------|
| `GET /api/v1/glosas/itens-mais-glosados/` | Agrupado por `codigo_item` + `descricao`: total glosado, qtd ocorrências, contas relacionadas, competência (referência) |
| `GET /api/v1/glosas/itens-mais-glosados/{codigo_item}/contas/` | Lista de contas onde aquele item foi glosado (paciente_ref, numero_conta, competencia, valor_glosado) |
| `GET /api/v1/recebimentos/` | Lista de recebimentos do SERVIR baseada na competência dos dados importados |
| `GET /api/v1/recebimentos/resumo/` | KPIs: total recebido por competência, comparativo apresentado vs recebido |

### 1.4 Relatórios (apps/relatorios/)
- **Remover** nome do sistema/empresa de todos os templates PDF/XLSX/CSV
- **Adicionar** campo explícito `referencia` (ex: "Competência 01/2026") no cabeçalho de todo documento
- **Paciente**: se não há nome na importação → mostrar apenas `numero_conta`, `numero_guia`, `codigo_item`, `codigo_carteira` (se houver) - **sem truncar**
- **Remover** coluna `paciente_ref` (hash) dos relatórios visíveis
- **Tipos de relatório mantidos**: Contas Médicas, Itens Glosados, OPME por Procedimento, Glosa por Motivo, Glosa por Convênio/Unidade, Recuperação de Glosa, Recebimentos (era Pagamentos), Itens a Classificar, Erros de Importação

### 1.5 Usuários e Permissões (apps/accounts/)
Criar 4 usuários fixos via migration/seed:

| Email | Nome | Perfil | Permissões |
|-------|------|--------|------------|
| `adriano.moraes@opme.com` | Adriano Moraes | Admin Normal | Acesso pleno operacional (criar/editar próprios dados, importar, gerar relatórios, classificar OPME) |
| `vandilson.junior@opme.com` | Vandilson Junior | Admin Normal | Idem acima |
| `cleiton.mendes@opme.com` | Cleiton Mendes | Admin Normal | Idem acima |
| `owner@opme.com` | ADMIN (Owner) | **Root** | **Único** que pode: criar/editar usuários, alterar campos sensíveis (tipo material, descrição glosa) - alterações marcadas em log de auditoria sistêmico |

**Regras de permissão:**
- Todos admins normais: acesso pleno operacional igualitário (sem hierarquia)
- Campos sensíveis (`tipo_item`, `motivo_glosa`, `descricao_motivo`, `classificacao_origem`): só Owner pode editar; admins normais veem readonly
- Auditoria: toda edição em campo sensível registra `usuario`, `timestamp`, `valor_anterior`, `valor_novo` em `AuditLog` (nova tabela)
- Cada usuário personaliza sua UI (filtros salvos, colunas, preferências) - isolado por `owner`

### 1.6 Convênio SERVIR (apps/unidades/)
- **Hardcode** apenas convênio SERVIR
- Remover seletor de convênio em todas as telas (exceto se houver dados legados)
- Filtros de convênio tornam-se internos (sempre SERVIR)

### 1.7 Auditoria (Nova App: `auditoria/`)
```python
class AuditLog(models.Model):
    id = UUIDField
    usuario = FK(User)
    modelo = CharField  # ex: 'glosas.Glosa', 'contas.ItemConta'
    objeto_id = UUIDField
    campo = CharField   # ex: 'tipo_item', 'motivo_glosa'
    valor_anterior = JSONField
    valor_novo = JSONField
    ip = GenericIPAddressField
    user_agent = TextField
    criado_em = DateTimeField(auto_now_add=True)
```

---

## 2. FRONTEND - Flutter Web 3.x

### 2.1 Design System (design-taste-frontend principles)
- **Uma paleta**: Slate/Blue executivo (primary #0B4A8C), Teal recuperação (#0F766E), Amber atenção (#D97706), Red glosa (#DC2626)
- **Uma tipografia**: Inter + JetBrains Mono (tabular figures para valores)
- **Um raio**: `soft` (12px cards, 10px inputs, 6px chips)
- **Um par de botões**: Filled (primária) + Outlined (secundária) + Text (terciária/link)
- **Um estilo de card**: elevation 0, border 1px outlineVariant, shadow elevation1/2 no hover
- **Micro-interações**: 220ms easeOutCubic - hover lift 2px, press scale 0.98, focus ring 2px primary
- **Sem gradientes decorativos** (Feature 018 - sobriedade corporativa)
- **Ícones monocromáticos** semânticos (material_ui + custom)

### 2.2 Telas - Reorganização de Navegação
| Rota Atual | Nova Rota | Descrição |
|------------|-----------|-----------|
| `/dashboard` | `/dashboard` | KPIs executivos + acesso rápido |
| `/contas` | `/contas` | Lista + detalhe (sem aba "score") |
| `/glosas` | `/glosas` | **REDESENHADA** - Conferência de itens mais glosados |
| `/glosas/pareto` | `/glosas/itens-mais-glosados` | Nova tela principal de glosas |
| `/pagamentos` | `/recebimentos` | Referência de recebimento SERVIR por competência |
| `/relatorios` | `/relatorios` | Central de relatórios (declutter) |
| `/classificacao` | `/classificacao` | Fila de revisão OPME |
| `/importar` | `/importar` | Importação XML/XLSX |
| `/importacoes` | `/importacoes` | Histórico de importações |
| `/mapeamentos` | `/mapeamentos` | Mapeamento de colunas |
| `/busca` | `/busca` | Busca rápida de itens |
| `/configuracoes` | `/configuracoes` | Preferências por usuário + admin de usuários (só Owner) |

### 2.3 Tela de Glosas - Redesign Completo (`/glosas/itens-mais-glosados`)
**Conceito**: "Conferência de Itens Mais Glosados" - não gestão de glosas individuais

**Layout (Desktop 1440px):**
```
┌─────────────────────────────────────────────────────────────────────┐
│ Header: "Itens Mais Glosados — SERVIR" + Seletor Competência (MM/AAAA) │
├─────────────────────────────────────────────────────────────────────┤
│ KPIs: Total Itens Únicos | Total Ocorrências | Valor Glosado Total │
├─────────────────────────────────────────────────────────────────────┤
│ 🔍 Busca: "Código TUSS, descrição, registro ANVISA..."              │
├─────────────────────────────────────────────────────────────────────┤
│ TABELA PRINCIPAL (virtualizada, sticky header)                      │
│ ┌────┬──────────┬─────────────────┬────────┬─────────┬────────┬─────┐ │
│ │ #  │ Código   │ Descrição       │ Tipo   │ Ocorr.  │ Vl.    │ Ação│ │
│ │    │ Item     │                 │ Item   │ Glosas  │ Glosado│     │ │
│ ├────┼──────────┼─────────────────┼────────┼─────────┼────────┼─────┤ │
│ │ 1  │ 40301002 │ STENT FARMACOL. │ OPME   │    47   │ R$1.2M │  ▸  │ │
│ │ 2  │ 40301005 │ VALVULA CARD.   │ OPME   │    32   │ R$890K │  ▸  │ │
│ └────┴──────────┴─────────────────┴────────┴─────────┴────────┴─────┘ │
├─────────────────────────────────────────────────────────────────────┤
│ DETAIL DRAWER (ao clicar ▸) - "Contas onde STENT 40301002 foi glosado"│
│ ┌─────────────────────────────────────────────────────────────────┐ │
│ │ Conta      │ Guia   │ Paciente │ Competência │ Vl. Glosado │ Motivo│
│ │ 2026001234 │ 556677 │ A1B2C3D4 │ 01/2026     │ R$ 24.500   │ 12345 │
│ │ 2026001256 │ 556689 │ E5F6G7H8 │ 01/2026     │ R$ 23.800   │ 12345 │
│ └─────────────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────┘
```

**Mobile (390px):** Cards empilhados, drawer vira bottom sheet.

### 2.4 Tela de Recebimentos (`/recebimentos`)
**Conceito**: "Referência de Recebimento SERVIR" - matriz por competência dos dados importados

```
┌─────────────────────────────────────────────────────────────────────┐
│ Header: "Recebimentos SERVIR — Competência dos Dados Importados"    │
├─────────────────────────────────────────────────────────────────────┤
│ Filtro: Competência (MM/AAAA) - Multi-select                        │
├─────────────────────────────────────────────────────────────────────┤
│ TABELA: Competência │ Contas Importadas │ Vl. Apresentado │ Vl. Recebido │ % Recebido │
│ 01/2026            │ 1.234             │ R$ 45.2M        │ R$ 42.1M     │ 93.1%      │
│ 02/2026            │ 1.189             │ R$ 43.8M        │ R$ 40.2M     │ 91.8%      │
└─────────────────────────────────────────────────────────────────────┘
```
- Dados vêm da importação: `competencia` da `ContaMedica` + `Pagamento` (renomeado `RecebimentoConvenio`)
- Sem previsão, sem velocity engine, sem reconciliação complexa

### 2.5 Tela de Relatórios (`/relatorios`) - Declutter
**Remover:** Filtros excessivos, tipos não usados, preview complexo
**Manter:** 9 tipos essenciais, formato (PDF/XLSX/CSV), período, unidade
**Layout:** 2 colunas (config | resumo) → mobile: stacked
**PDF/XLSX/CSV:** Sem nome do sistema, com "Competência MM/AAAA" explícito, paciente = conta/guia/item/carteira

### 2.6 Tela de Contas (`/contas`) - Remover Score
- Remover coluna `classificacao_score` / "Score" da aba Itens
- Manter: código item, descrição, tipo, classificação, valores, glosa

### 2.7 Animações - Correção de Conflitos
- **Um `FadeSlideIn` por seção** (não aninhado)
- **`HoverScaleCard`** apenas em cards clicáveis (não em toda linha de tabela)
- **Tabela**: sem hover scale - apenas `highlightColor` na row selecionada
- **Sidebar**: 220ms easeOutCubic (já OK)
- **KPI cards**: 180ms hover lift (já OK)
- **Remover** `AnimatedKpiValue` de 520ms se causar travamento - usar 300ms

### 2.8 Performance Frontend
- **Virtualização** em tabelas grandes (`PaginatedTable` → `SliverList` + `IndexedSemantics`)
- **Debounce** busca: 300ms (não 420ms)
- **Riverpod**: `family` providers com chaves imutáveis (já OK), evitar `ref.watch` em loops
- **Imagens**: nenhuma (app corporativo sem fotos)
- **Bundle**: `flutter build web --release --wasm` para produção

---

## 3. ORDEM DE EXECUÇÃO (DAG)

```
Fase 1: Backend Foundation
├── 1.1 Migration: Remover campos glosas, renomear pagamentos→recebimentos
├── 1.2 Migration: Adicionar referencia_recebimento em ContaMedica
├── 1.3 Migration: Criar AuditLog + seed 4 usuários
├── 1.4 Models: Ajustar Glosa (readonly), RecebimentoConvenio
├── 1.5 Services/Selectors: Novas queries otimizadas (zero N+1)
├── 1.6 Views/Serializers: Novos endpoints glosas itens-mais-glosados, recebimentos
├── 1.7 Relatórios: Atualizar exporters/pdf_renderer (sem empresa, com referencia)
├── 1.8 Tests: Atualizar testes backend

Fase 2: Frontend Core
├── 2.1 Design System: Atualizar app_theme.dart (paleta, tipografia, raios, sombras)
├── 2.2 Animations: Corrigir conflitos, unificar durações
├── 2.3 Router: Novas rotas, remover /pagamentos, /glosas (velho)
├── 2.4 Providers: Novos providers para endpoints otimizados

Fase 3: Telas Principais
├── 3.1 Glosas: Nova tela /glosas/itens-mais-glosados (tabela + drawer)
├── 3.2 Recebimentos: Nova tela /recebimentos (matriz competência)
├── 3.3 Relatórios: Declutter /relatorios
├── 3.4 Contas: Remover score da aba itens
├── 3.5 Dashboard: Atualizar KPIs e atalhos
├── 3.6 Configurações: Admin usuários (só Owner), preferências por usuário

Fase 4: Polish & Performance
├── 4.1 Virtualização tabelas grandes
├── 4.2 Build WASM + testar
├── 4.3 Auditoria visual (design-taste-frontend checklist)
├── 4.4 Testes E2E críticos
├── 4.5 Deploy Docker Compose
```

---

## 4. CHECKLIST DE QUALIDADE (Definition of Done)

### Backend
- [ ] Zero N+1 em todos os novos endpoints (`select_related`/`prefetch_related` validado)
- [ ] Migrações zero-downtime (expand → migrate → contract)
- [ ] Testes passando (pytest --cov=apps --cov-report=term-missing)
- [ ] OpenAPI/Swagger atualizado
- [ ] Auditoria funcionando para campos sensíveis

### Frontend
- [ ] `flutter analyze` sem erros
- [ ] `flutter test` 100% passing
- [ ] `flutter build web --release --wasm` < 60s
- [ ] LCP < 2.5s, INP < 200ms, CLS < 0.1 (Lighthouse CI)
- [ ] Design-taste-frontend gate: PASS (consistency.mjs, copy-lint, perf.mjs)
- [ ] Acessibilidade: WCAG 2.2 AA (focus ring, aria-labels, contraste)

### UX
- [ ] Uma seção por tela (hero sozinho na primeira dobra)
- [ ] Bordas iguais esquerda/direita em todos os breakpoints
- [ ] Micro-interações 220ms easeOutCubic consistentes
- [ ] Copy direta: headings nomeiam, botões = verbo + objeto
- [ ] Sem gradientes decorativos, sem sombras excessivas

---

## 5. RISCOS E MITIGAÇÕES

| Risco | Probabilidade | Impacto | Mitigação |
|-------|---------------|---------|-----------|
| Migração de dados glosas/pagamentos | Alta | Alto | Backup + testar em staging primeiro; migração em 2 steps (add → copy → drop) |
| Quebra de relatórios existentes | Média | Alto | Manter compatibilidade de campos no exporter; versionar templates PDF |
| Performance frontend tabelas grandes | Média | Médio | Virtualização + paginação cursor backend; testar com 10k+ rows |
| Permissões Owner vs Admin | Baixa | Alto | Testes automatizados de autorização (RBAC matrix) |
| Convênio SERVIR hardcoded | Baixa | Médio | Config via env var `CONVENIO_PADRAO=SERVIR` para futuro |

---

## 6. COMANDOS ÚTEIS

```bash
# Backend
cd backend
python manage.py makemigrations --name refactor_glosas_pagamentos
python manage.py migrate
python manage.py seed_usuarios_iniciais  # custom command
python -m pytest apps/ -v --cov=apps --cov-report=html

# Frontend
cd frontend
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
flutter build web --release --wasm

# Full Stack
docker compose down -v
docker compose build --no-cache
docker compose up -d
docker compose exec backend python manage.py migrate
docker compose exec backend python manage.py seed_usuarios_iniciais
```

---

**Próximo passo**: Iniciar Fase 1.1 - Migrações de banco de dados