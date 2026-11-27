# OPME-XML — Sistema de Gestão de Contas Médicas, OPME e Glosas

Sistema de inteligência financeira hospitalar para gestão de contas médicas, classificação de OPME (Órteses, Próteses e Materiais Especiais), controle de glosas, relatórios analíticos (BI) e pagamentos — focado no convênio Serpram.

> **Arquitetura:** Django 6.1 + DRF + Celery 5 + PostgreSQL 16 + Redis 7 (backend) · Flutter 3.x Web (frontend) · Docker + Nginx (infra)

---

## Sumário

1. [Visão Geral](#visão-geral)
2. [Arquitetura e Stack](#arquitetura-e-stack)
3. [Pré-requisitos](#pré-requisitos)
4. [Rodando com Docker Compose (recomendado)](#rodando-com-docker-compose-recomendado)
5. [Rodando de forma nativa](#rodando-de-forma-nativa)
6. [Variáveis de Ambiente (.env)](#variáveis-de-ambiente-env)
7. [Migrações e Dados Iniciais](#migrações-e-dados-iniciais)
8. [Testes](#testes)
9. [Funcionalidades por Feature](#funcionalidades-por-feature)
10. [Endpoints da API Principais](#endpoints-da-api-principais)
11. [Especificações (SPEC)](#especificações-spec)
12. [Segurança e LGPD](#segurança-e-lgpd)
13. [Estrutura do Repositório](#estrutura-do-repositório)
14. [Roadmap / Ordem de Execução](#roadmap-ordem-de-execução)

---

## Visão Geral

O **OPME-XML** é uma plataforma hospitalar para auditoria financeira de faturamento junto a convênios de saúde. Ele consome demonstrativos XML TISS e planilhas XLSX, classifica automaticamente itens como OPME vs. materiais/medicamentos (com aprendizado contínuo human-in-the-loop), detecta glosas, calcula KPIs contábeis rigorosos (padrão TISS), gera relatórios analíticos exportáveis e oferece isolamento estrito de dados por usuário e por unidade hospitalar.

### Principais capacidades

| Módulo | O que faz |
|--------|-----------|
| **Contas Médicas** | Deep lookup por nº da conta, busca temporal (`MM/AAAA`), KPIs reativos ao filtro, fórmula TISS `V_pago = (apresentado − glosado) + recuperado`, filtro OPME vs. demais itens |
| **Gestão de Glosas** | KPIs macro (glosado bruto, recuperado, glosa líquida), drill-down de Pareto por código/motivo, índice de recuperabilidade, listagem vinculada de contas por causa-raiz |
| **BI / Relatórios** | Ranking de ofensores (itens/OPMEs mais glosados por volume e R$), ranking de motivos, contas glosadas, métricas estatísticas (ticket médio, % glosa, taxa de recuperação), relatório mestre tudo-em-um exportável XLSX/CSV |
| **Multi-tenancy / Usuários** | Acesso pleno igualitário (sem hierarquia de perfis operacionais), isolamento estrito por `owner` (workspace do usuário), apenas o Admin raiz cria contas, isolamento por hospital (`unidade_id`) |
| **Classificação OPME** | Motor híbrido: determinístico (tabelas TISS + palavras-chave) + dicionário dinâmico persistente (aprendizado contínuo), foco global OPME-first em todas as telas |
| **Pagamentos Serpram** | Matriz de competências em escopo de convênio único (Serpram): linha do tempo de referências com volume faturado/pago e glosas por mês |
| **UI Corporativa** | Sobriedade visual, ícones monocromáticos, avatar vetorial, micro-interações suaves (`easeOutCubic` ~180–220 ms) |

---

## Arquitetura e Stack

```
┌─────────────┐      ┌─────────────┐      ┌─────────────┐
│   Flutter   │────▶│   Nginx     │────▶│   Django    │
│   (Web)     │      │   (proxy)   │     │  (DRF 6.1)  │
└─────────────┘      └─────────────┘     └──────┬──────┘
                                                │
                              ┌─────────────────┴─────────────────┐
                              │                                     │
                              ▼                                     ▼
                         PostgreSQL 16                          Redis 7 + Celery 5
                         (pg_trgm, tsvector)                  (tasks assíncronas)
```

| Camada | Tecnologia | Detalhes |
|--------|-----------|----------|
| **Backend API** | Django 6.1 + Django REST Framework | CBV/ViewSets, serializers, django-filter, drf-spectacular (OpenAPI 3.1) |
| **Autenticação** | SimpleJWT | Access token (2h) + refresh (7d), rotate + blacklist |
| **Banco** | PostgreSQL 16 | `pg_trgm`, `tsvector` (português), UUID PK, índices compostos |
| **Processamento assíncrono** | Celery 5 + Redis 7 | Tasks idempotentes, retry com backoff, importação em lotes |
| **Frontend** | Flutter 3.x (Web) | Riverpod, go_router, Material 3, `decimal` para dinheiro |
| **Infra** | Docker + Docker Compose + Nginx | Healthcheck em `/health`, proxy reverso, porta 8080/8443 |
| **Testes** | pytest + flutter_test | Fixtures reais anonimizados, golden files |

---

## Pré-requisitos

- **Docker** e **Docker Compose** (opção recomendada)
- Ou, para execução nativa: Python 3.11+, PostgreSQL 15+ (com `pg_trgm`), Redis 7+, Node.js 18+ (build do Flutter web), Flutter 3.x SDK

---

## Rodando com Docker Compose (recomendado)

```bash
# 1. Clone/entre no diretório do projeto
cd /home/junior/opme-xml

# 2. Copie o template de ambiente e ajuste os segredos
cp .env.example .env
# Edite .env com DJANGO_SECRET_KEY, DB_PASSWORD, PATIENT_HASH_SALT, etc.

# 3. Suba toda a infraestrutura (PostgreSQL, Redis, Backend, Celery, Nginx)
docker compose up -d

# 4. Verifique se os containers estão saudáveis
docker compose ps

# 5. Dentro do container backend, rode as migrações
docker compose exec backend python manage.py migrate

# 6. (Opcional) Seed do catálogo OPME base (TUSS)
docker compose exec backend python manage.py seed_catalogo_opme

# 7. (Opcional) Crie um superusuário/admin raiz
docker compose exec backend python manage.py createsuperuser

# 8. Acesse o sistema
#   - API: http://localhost:8000/api/v1/
#   - Documentação (Swagger): http://localhost:8000/api/docs/
#   - Frontend (via Nginx): http://localhost:8080
#   - Healthcheck: http://localhost:8000/health/
```

### Comandos úteis no Docker

```bash
# Ver logs do backend
docker compose logs -f backend

# Ver logs do Celery worker
docker compose logs -f celery_worker

# Entrar no shell do backend
docker compose exec backend bash

# Rodar testes do backend
docker compose exec backend python -m pytest --cov=apps --cov-report=term-missing

# Parar tudo
docker compose down
```

---

## Rodando de forma nativa

### Backend (Django)

```bash
cd backend

# 1. Virtualenv
python -m venv .venv
source .venv/bin/activate   # Linux/macOS
# .venv\Scripts\activate    # Windows

# 2. Dependências
pip install -r requirements.txt

# 3. Configure o .env (copie de .env.example) e deixe PostgreSQL + Redis rodando localmente

# 4. Migrações
python manage.py migrate

# 5. Seed do catálogo OPME
python manage.py seed_catalogo_opme

# 6. Servidor Django
python manage.py runserver 0.0.0.0:8000

# 7. (Terminal separado) Celery worker
celery -A config worker -l info

# 8. (Terminal separado) Celery beat
celery -A config beat -l info
```

### Frontend (Flutter Web)

```bash
cd frontend

# 1. Dependências
flutter pub get

# 2. Gerar código (Riverpod, etc.)
dart run build_runner build --delete-conflicting-outputs

# 3. Rodar no Chrome (web)
flutter run -d chrome --web-port 3000
```

> O frontend se conecta ao backend via Nginx (relativo `/api/v1/`) no modo web, ou à `API_BASE_URL` configurada.

---

## Variáveis de Ambiente (.env)

Copie `.env.example` para `.env` e preencha:

| Variável | Descrição | Exemplo |
|----------|-----------|---------|
| `DJANGO_SECRET_KEY` | Chave secreta do Django | `generate uma string aleatória de 50+ chars` |
| `DEBUG` | Modo debug | `False` em produção |
| `ALLOWED_HOSTS` | Hosts permitidos | `localhost,127.0.0.1,backend` |
| `PATIENT_HASH_SALT` | Salt para pseudonimização HMAC de pacientes (LGPD) | `salt de 32 bytes` |
| `DB_HOST` / `DB_PORT` / `DB_NAME` / `DB_USER` / `DB_PASSWORD` | Conexão PostgreSQL | veja `.env.example` |
| `CELERY_BROKER_URL` / `CELERY_RESULT_BACKEND` | Redis para Celery | `redis://localhost:6379/0` |
| `CLASSIFICACAO_AUTO_APROVAR` | Limiar aprovação automática (0–100) | `60` |
| `CLASSIFICACAO_SUGERIR` | Limiar sugestão (0–100) | `30` |
| `CLASSIFICACAO_REVISAO` | Limiar fila de revisão (0–100) | `0` |

---

## Migrações e Dados Iniciais

```bash
# Criar migrações (se alterou models)
python manage.py makemigrations

# Aplicar migrações
python manage.py migrate

# Seed do catálogo OPME (TUSS base)
python manage.py seed_catalogo_opme

# Criar superusuário (Admin raiz — único que pode criar outros usuários)
python manage.py createsuperuser
```

> O Admin raiz (`eh_raiz=True`) é o único usuário autorizado a criar/listar contas de usuário (`POST/GET /api/v1/auth/usuarios/`). Todos os outros usuários têm acesso pleno operacional, mas não podem criar contas.

---

## Testes

### Backend (pytest + Django)

```bash
# Dentro do container ou ambiente nativo
cd backend

# Todos os testes
python -m pytest --cov=apps --cov-report=term-missing

# Apenas uma app específica
python -m pytest apps/contas/tests/ -v
python -m pytest apps/glosas/tests/ -v
python -m pytest apps/relatorios/tests/ -v
python -m pytest apps/catalogo/tests/ -v
python -m pytest apps/accounts/tests/ -v

# Relatório de cobertura em HTML
python -m pytest --cov=apps --cov-report=html
# Abra htmlcov/index.html no navegador
```

### Frontend (Flutter)

```bash
cd frontend
flutter test
flutter analyze
```

---

## Funcionalidades por Feature

A seguir, as funcionalidades implementadas, organizadas pelas features do plano SDD:

### Feature 015 — Multi-tenancy e Arquitetura de Usuários
- Abolição da hierarquia de perfis operacionais (todos têm acesso pleno igualitário)
- Campo `eh_raiz`: apenas o Admin raiz cria/listar contas de usuário
- Isolamento estrito por `owner` (workspace do usuário): importações, relatórios, filtros salvos, regras de dicionário, revisões de classificação, edições manuais de glosa são privados por usuário
- Isolamento por hospital (`unidade_id`): dados de domínio isolados por unidade

### Feature 012 — Contas Médicas e Contabilidade TISS
- Fórmula TISS rigorosa: `V_pago = (V_apresentado − V_glosado) + V_recuperado`
- KPIs reativos: recalculam sobre o recorte filtrado (competência, busca, status)
- Deep lookup por número da conta: visão completa com vínculos (paciente, senha, competência, datas) e todos os itens com status individual
- Busca temporal: parser normaliza qualquer formato de data para competência `MM/AAAA` (ex: `01/2026`, `01/26`, `15/01/2026`, `31/01/26`)
- Filtro de categoria: `OPME` vs `Demais Itens` dentro da conta e nas listagens gerais
- Sem filtro "Não Recebida" (base = demonstrativos já pagos); `Em Recurso` espelha itens glosados

### Feature 013 — Gestão de Glosas (Pareto)
- Visão principal minimalista: Total Glosado Bruto, Total Recuperado, Glosa Líquida/Perda Efetiva, volumetria, % recuperação
- Drill-down de Pareto: agrupado por Código + Motivo, ordenado por maior impacto (frequência e valor acumulado)
- Correlação automática: nº de repetições, representatividade (%), índice de recuperabilidade histórica
- Listagem vinculada: todas as contas/itens que sofreram exatamente aquele motivo de glosa (auditoria em lote por causa-raiz)

### Feature 014 — BI / Relatórios Analíticos
- Ranking de ofensores: itens/OPMEs mais glosados por volume (frequência) e por impacto financeiro (R$)
- Ranking de motivos de glosa por competência (mês/ano)
- Relatório de contas glosadas: apenas contas com `valor_glosado > 0`, filtros por competência/data/status de recuperação
- Métricas estatísticas: ticket médio da glosa (por conta e por item), % glosa sobre faturamento, taxa de recuperação financeira
- Relatório mestre ("tudo-em-um"): exportação assíncrona XLSX/CSV cruzando conta, paciente, senha, competência, datas, itens, classificação OPME, valores, motivo da glosa e status de recuperação

### Feature 016 — Classificação OPME Híbrida
- Camada 1 (determinística): tabelas/grupos padrão TISS de OPME + palavras-chave técnicas
- Camada 2 (dicionário dinâmico): toda correção manual (OPME/Não-OPME) persiste como regra (`origem_regra='dicionario_usuario'`, `owner`) e é aplicada automaticamente em contas atuais e próximas importações
- Cadastro manual de termos/códigos via `POST /api/v1/catalogo/dicionario/`
- Foco global OPME-first: itens OPME aparecem primeiro em toda listagem de contas/detalhamento

### Feature 017 — Pagamentos Serpram
- Escopo de convênio único (Serpram): sem conciliação bancária nem recebíveis complexos
- Matriz de competências: linha do tempo/tabela sequencial de referências (Mês 1, Mês 2, ...) com volume faturado/pago, qtd e valor de glosas por referência

### Feature 018 — Refinamento de UI (Sobriedade Corporativa)
- Sem alteração da arquitetura de layout/estrutura espacial
- Ícones monocromáticos (slate/neutro ou primária em baixa opacidade), sem gradientes decorativos
- Destaque cromático restrito a indicadores críticos (glosa vs recuperado)
- Avatar vetorial minimalista (substitui placeholder textual "AD")
- Micro-interações com curva `easeOutCubic` (~180–220 ms): drawers, atualização de KPIs, troca de abas, hover

---

## Endpoints da API Principais

Todos sob o prefixo `/api/v1/`. Autenticação via JWT Bearer (`Authorization: Bearer <access_token>`).

### Autenticação e Usuários
| Método | Endpoint | Descrição |
|--------|----------|-----------|
| `POST` | `/api/v1/auth/login/` | Login (obtém access + refresh token) |
| `POST` | `/api/v1/auth/refresh/` | Renova access token |
| `POST` | `/api/v1/auth/logout/` | Logout (blacklist do refresh) |
| `GET/POST` | `/api/v1/auth/usuarios/` | Listar/criar usuários (apenas Admin raiz) |
| `GET/PATCH` | `/api/v1/auth/usuarios/me/` | Perfil do usuário autenticado |

### Contas Médicas
| Método | Endpoint | Descrição |
|--------|----------|-----------|
| `GET` | `/api/v1/contas/` | Lista contas com filtros (`numero_conta`, `competencia`, `categoria`, `status`, `unidade_id`, `q`) + `totais` reativos |
| `GET` | `/api/v1/contas/{id}/` | Detalhe completo da conta (itens, vínculos, status individual) |
| `POST` | `/api/v1/contas/{id}/itens/{item_id}/categoria/` | Marca item como OPME/Não-OPME + persiste regra no dicionário |
| `GET` | `/api/v1/contas/parser-competencia/?texto=...` | Normaliza qualquer formato de data para `MM/AAAA` |

### Gestão de Glosas
| Método | Endpoint | Descrição |
|--------|----------|-----------|
| `GET` | `/api/v1/glosas/gestao/` | KPIs macro (glosado bruto, recuperado, glosa líquida, % recuperação) |
| `GET` | `/api/v1/glosas/gestao/pareto/` | Pareto por código/motivo (frequência, representatividade, recuperabilidade) |
| `GET` | `/api/v1/glosas/gestao/pareto/{codigo}/contas/` | Contas/itens vinculados por causa-raiz |

### BI / Relatórios Analíticos
| Método | Endpoint | Descrição |
|--------|----------|-----------|
| `GET` | `/api/v1/relatorios/analiticos/rank-ofensores/` | Itens/OPMEs mais glosados (volume e R$) |
| `GET` | `/api/v1/relatorios/analiticos/rank-motivos/` | Principais motivos de glosa por competência |
| `GET` | `/api/v1/relatorios/analiticos/contas-glosadas/` | Contas com glosa, filtros por competência/data/status |
| `GET` | `/api/v1/relatorios/analiticos/metricas/` | Ticket médio, % glosa, taxa de recuperação |
| `POST` | `/api/v1/relatorios/analiticos/mestre/exportar/` | Relatório mestre tudo-em-um (XLSX/CSV, assíncrono via Celery) |

### Classificação OPME
| Método | Endpoint | Descrição |
|--------|----------|-----------|
| `GET/POST` | `/api/v1/catalogo/dicionario/` | Catálogo de termos OPME/Não-OPME do dicionário dinâmico |

### Pagamentos (Serpram)
| Método | Endpoint | Descrição |
|--------|----------|-----------|
| `GET` | `/api/v1/pagamentos/matriz-competencias/` | Matriz de competências Serpram (volume faturado/pago, glosas por referência) |

---

## Especificações (SPEC)

O projeto segue **Spec-Driven Development (SDD)**. Toda decisão de arquitetura, contrato JSON, regra de negócio e cenário de teste nasce na SPEC antes de qualquer código.

| Especificação | Caminho | Status |
|---------------|---------|--------|
| **SPEC-011** — Inteligência Analítica, Multi-tenancy e UI | `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` | ✅ APPROVED |
| DAG de tarefas SPEC-011 | `.specs/inteligencia-analitica-multi-tenancy-ui/dag.json` | ✅ Validado (gate SDD) |
| SPEC-010 — Reestruturação Financeira (base) | `.specs/reestruturacao-financeira-glosas-ia/SPEC.md` | ✅ APPROVED |
| Constituição (regras fixas) | `specs/constitution.md` | ✅ Vigente |
| Visão resumida | `specs/00-visao.md` | ✅ Vigente |

Cada feature detalhada possui `spec.md`, `plan.md` e `tasks.md` em `specs/features/012-018/`.

---

## Segurança e LGPD

- **PII:** Pacientes armazenados apenas como pseudônimo (`paciente_ref`, hash HMAC-SHA256 com `PATIENT_HASH_SALT`). Nome/CPF de paciente **não** são persistidos em claro.
- **Autenticação:** JWT com SimpleJWT (access 2h, refresh 7d, rotate + blacklist). Senhas com Argon2/PBKDF2 do Django.
- **Anti-IDOR/BOLA:** Todo queryset de artefato de usuário filtrado por `owner=request.user`; deep lookup valida `unidade_id`; mídia protegida com JWT + unidade/owner.
- **Logs:** sanitização de PII antes de gravar `dados_brutos`/`payload_anomalias`; tokens e e-mails não expostos em logs.
- **Base legal (LGPD Art. 7º):** legítimo interesse (gestão de faturamento médico-hospitalar) e execução de contrato com operadora.

---

## Estrutura do Repositório

```
opme-xml/
├── .specs/                              # Especificações SDD (programas de trabalho)
│   └── inteligencia-analitica-multi-tenancy-ui/
│       ├── SPEC.md                      # SPEC-011 consolidada
│       └── dag.json                     # DAG de tarefas validadas
├── specs/                               # Features detalhadas (SDD)
│   ├── constitution.md                  # Constituição (regras fixas)
│   ├── 00-visao.md                      # Visão resumida
│   └── features/
│       ├── 012-contas-tiss/             # spec.md, plan.md, tasks.md
│       ├── 013-gestao-glosas/           # spec.md, plan.md, tasks.md
│       ├── 014-bi-relatorios/           # spec.md, plan.md, tasks.md
│       ├── 015-multi-tenancy-usuarios/  # spec.md, plan.md, tasks.md
│       ├── 016-classificacao-opme-hibrida/  # spec.md, plan.md, tasks.md
│       ├── 017-pagamentos-serpram/      # spec.md, plan.md, tasks.md
│       └── 018-refinamento-ui/          # spec.md, plan.md, tasks.md
├── backend/                             # Django 6.1 + DRF
│   ├── apps/
│   │   ├── accounts/                    # Usuários, perfis, JWT, RBAC
│   │   ├── contas/                      # Contas médicas, itens, KPIs TISS
│   │   ├── glosas/                      # Glosas, Pareto, gestão
│   │   ├── relatorios/                  # BI, relatórios analíticos, exportação
│   │   ├── catalogo/                    # Classificação OPME, dicionário dinâmico
│   │   ├── importacao/                  # Parsers XML TISS / XLSX
│   │   ├── pagamentos/                  # Pagamentos Serpram, matriz competências
│   │   └── unidades/                    # Unidades (hospitais) e convênios
│   ├── config/                          # Settings, URLs, permissions, pagination
│   ├── requirements.txt
│   └── manage.py
├── frontend/                            # Flutter 3.x Web
│   └── lib/
│       ├── core/                        # Router, tema, rede, auth
│       ├── features/                    # Telas (contas, glosas, relatórios, etc.)
│       └── shared/widgets/              # KPI cards, tabelas, filtros, animações
├── docker-compose.yml                   # Infra: postgres, redis, backend, celery, nginx
├── .env.example                         # Template de variáveis de ambiente
├── COMANDOS_LOCAL.md                    # Comandos operacionais locais
├── Documentacao.md                      # Documentação mestre do projeto
└── README.md                            # Este arquivo
```

---

## Roadmap / Ordem de Execução

A execução segue a ordem do DAG da SPEC-011 (respeitando dependências):

1. **Feature 015** — Multi-tenancy por usuário (fundação: `eh_raiz`, campos `owner`, isolamento de workspace)
2. **Feature 012** — Contas Médicas / Contabilidade TISS (depende de 015)
3. **Feature 013** — Gestão de Glosas / Drill-down Pareto (depende de 012)
4. **Feature 014** — BI / Relatórios Analíticos (depende de 012, 013)
5. **Feature 016** — Classificação OPME Híbrida (depende de 015, 012)
6. **Feature 017** — Pagamentos Serpram / Matriz de Competências (depende de 012)
7. **Feature 018** — Refinamento de UI Corporativa (depende de todas as telas)

Cada feature segue o fluxo SDD: **TDD-RED → BUILD → TDD-GREEN → Auditoria SEC/LGPD**.

---

## Suporte

Para dúvidas sobre execução, consulte `COMANDOS_LOCAL.md` e `Documentacao.md`. Para especificações detalhadas, consulte os arquivos em `.specs/` e `specs/features/`.

---