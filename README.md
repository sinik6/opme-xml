<div align="center">

# 🧾 OPME-XML

### Sistema de Gestão de Contas Médicas, OPME e Glosas

Inteligência financeira hospitalar para **auditoria de faturamento**, **classificação de OPME**, **controle de glosas**, **BI analítico** e **pagamentos**, com foco no convênio **Servir**.

![Django](https://img.shields.io/badge/Django-6.1-092E20?logo=django&logoColor=white)
![DRF](https://img.shields.io/badge/DRF-REST-A30000)
![Celery](https://img.shields.io/badge/Celery-5-37814A?logo=celery&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)
![Redis](https://img.shields.io/badge/Redis-7-DC382D?logo=redis&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-3.x%20Web-02569B?logo=flutter&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![SDD](https://img.shields.io/badge/método-Spec--Driven%20Development-8A2BE2)
![LGPD](https://img.shields.io/badge/LGPD-pseudonimização%20HMAC-success)

</div>

---

## 📑 Sumário

1. [Visão geral](#-visão-geral)
2. [Arquitetura e stack](#-arquitetura-e-stack)
3. [Fluxo de dados ponta a ponta](#-fluxo-de-dados-ponta-a-ponta)
4. [Regras de negócio centrais](#-regras-de-negócio-centrais)
5. [Pré-requisitos](#-pré-requisitos)
6. [Início rápido (Docker Compose)](#-início-rápido-docker-compose)
7. [Execução nativa](#-execução-nativa)
8. [Variáveis de ambiente](#-variáveis-de-ambiente)
9. [Migrações e dados iniciais](#-migrações-e-dados-iniciais)
10. [Testes](#-testes)
11. [Funcionalidades por feature](#-funcionalidades-por-feature)
12. [Modelo de dados conceitual](#-modelo-de-dados-conceitual)
13. [Endpoints da API](#-endpoints-da-api)
14. [Especificações (SDD)](#-especificações-sdd)
15. [Segurança e LGPD](#-segurança-e-lgpd)
16. [Estrutura do repositório](#-estrutura-do-repositório)
17. [Roadmap e ordem de execução](#️-roadmap-e-ordem-de-execução)
18. [Solução de problemas](#-solução-de-problemas)
19. [Suporte](#-suporte)

---

## 🎯 Visão geral

O **OPME-XML** consome demonstrativos **XML TISS** e planilhas **XLSX**, classifica automaticamente os itens como **OPME** ou **demais itens** (com aprendizado contínuo *human-in-the-loop*), detecta glosas, calcula KPIs contábeis no padrão TISS, gera relatórios analíticos exportáveis e garante **isolamento estrito de dados** por usuário e por unidade hospitalar.

### Principais capacidades

| Módulo | O que faz |
|---|---|
| **Contas Médicas** | Deep lookup por nº da conta, busca temporal (`MM/AAAA`), KPIs reativos ao filtro, fórmula TISS, filtro OPME vs. demais itens |
| **Gestão de Glosas** | KPIs macro (glosado bruto, recuperado, glosa líquida), Pareto por código/motivo, índice de recuperabilidade, contas por causa-raiz |
| **BI / Relatórios** | Ranking de ofensores (volume e R$), ranking de motivos, contas glosadas, métricas estatísticas, relatório mestre XLSX/CSV |
| **Multi-tenancy / Usuários** | Acesso pleno igualitário, isolamento por `owner`, apenas o Admin raiz cria contas, isolamento por hospital (`unidade_id`) |
| **Classificação OPME** | Motor híbrido: determinístico (TISS + palavras-chave) + dicionário dinâmico persistente; OPME-first em todas as telas |
| **Pagamentos Servir** | Matriz de competências: volume faturado/pago e glosas por mês de referência |
| **UI Corporativa** | Sobriedade visual, ícones monocromáticos, avatar vetorial, micro-interações `easeOutCubic` (~180–220 ms) |

---

## 🧱 Arquitetura e stack

```mermaid
flowchart LR
    U["👤 Usuário<br/>(navegador)"] --> FE["Flutter Web"]
    FE -->|"HTTP /api/v1"| NG["Nginx<br/>proxy reverso"]
    NG --> API["Django 6.1 + DRF<br/>JWT, OpenAPI 3.1"]
    API --> PG[("PostgreSQL 16<br/>pg_trgm, tsvector")]
    API -->|"enfileira tasks"| RD[("Redis 7<br/>broker")]
    RD --> CW["Celery Worker<br/>importação, exportação"]
    CB["Celery Beat<br/>agendamentos"] --> RD
    CW --> PG
    CW --> MEDIA[("Mídia protegida<br/>relatórios XLSX/CSV")]
    API --> MEDIA
```

| Camada | Tecnologia | Detalhes |
|---|---|---|
| **Backend API** | Django 6.1 + Django REST Framework | CBV/ViewSets, serializers, django-filter, drf-spectacular (OpenAPI 3.1) |
| **Autenticação** | SimpleJWT | Access (2h) + refresh (7d), rotate + blacklist |
| **Banco** | PostgreSQL 16 | `pg_trgm`, `tsvector` (português), UUID PK, índices compostos |
| **Assíncrono** | Celery 5 + Redis 7 | Tasks idempotentes, retry com backoff, importação em lotes |
| **Frontend** | Flutter 3.x (Web) | Riverpod, go_router, Material 3, `decimal` para dinheiro |
| **Infra** | Docker + Compose + Nginx | Healthcheck em `/health`, proxy reverso, portas 8080/8443 |
| **Testes** | pytest + flutter_test | Fixtures reais anonimizadas, golden files |

### Containers do Docker Compose

```mermaid
flowchart TB
    subgraph compose["docker compose"]
        nginx["nginx :8080 / :8443"]
        backend["backend (Django) :8000"]
        worker["celery_worker"]
        beat["celery_beat"]
        pg[("postgres :5432")]
        redis[("redis :6379")]
    end
    nginx --> backend
    backend --> pg
    backend --> redis
    worker --> redis
    worker --> pg
    beat --> redis
```

---

## 🔄 Fluxo de dados ponta a ponta

```mermaid
flowchart TD
    A["📥 Upload XML TISS / XLSX"] --> B["Parser de importação"]
    B --> C["Pseudonimização do paciente<br/>HMAC-SHA256 + salt"]
    C --> D["Persistência: conta, itens, glosas<br/>vinculados a owner e unidade"]
    D --> E{"Classificação OPME<br/>híbrida"}
    E --> F["Camada 1: regras TISS<br/>+ palavras-chave"]
    E --> G["Camada 2: dicionário<br/>dinâmico do usuário"]
    F --> H["Item classificado<br/>+ score de confiança"]
    G --> H
    H --> I["KPIs TISS reativos"]
    I --> J["Gestão de Glosas<br/>Pareto"]
    I --> K["BI / Relatórios"]
    I --> L["Matriz de competências Servir"]
    K --> M["📤 Exportação XLSX/CSV<br/>assíncrona via Celery"]
```

### Importação assíncrona

```mermaid
sequenceDiagram
    actor U as Usuário
    participant FE as Flutter Web
    participant API as Django API
    participant R as Redis
    participant W as Celery Worker
    participant DB as PostgreSQL

    U->>FE: Envia XML/XLSX
    FE->>API: POST /importacao (JWT)
    API->>DB: Registra importação (owner, unidade)
    API->>R: Enfileira task
    API-->>FE: 202 Accepted (id da importação)
    R->>W: Entrega task
    W->>W: Parse, pseudonimização, classificação
    W->>DB: Grava contas, itens e glosas em lotes
    W-->>DB: Atualiza status da importação
    FE->>API: Consulta status
    API-->>FE: Concluída
```

> O endpoint exato de importação não consta na lista de endpoints principais abaixo; confirme no Swagger (`/api/docs/`).

---

## 📐 Regras de negócio centrais

### Fórmula TISS

```
V_pago = (V_apresentado − V_glosado) + V_recuperado
```

```mermaid
flowchart LR
    AP["Valor apresentado"] --> MINUS(("−"))
    GL["Valor glosado"] --> MINUS
    MINUS --> PLUS(("+"))
    RC["Valor recuperado"] --> PLUS
    PLUS --> PG["✅ Valor pago"]
```

Indicadores derivados: **glosa líquida (perda efetiva)** = glosado bruto − recuperado; **% recuperação** = recuperado ÷ glosado bruto; **% glosa** = glosado ÷ faturamento.

### Classificação OPME híbrida

```mermaid
flowchart TD
    I["Item da conta"] --> D1{"Existe regra do usuário<br/>no dicionário dinâmico?"}
    D1 -->|"Sim"| R1["Aplica regra<br/>origem: dicionario_usuario"]
    D1 -->|"Não"| D2{"Grupo/tabela TISS<br/>ou palavra-chave OPME?"}
    D2 -->|"Sim"| R2["Classifica como OPME"]
    D2 -->|"Não"| R3["Demais itens"]
    R1 --> S{"Score de confiança"}
    R2 --> S
    R3 --> S
    S -->|"maior ou igual a 60"| A1["Aprovação automática"]
    S -->|"30 a 59"| A2["Sugestão ao usuário"]
    S -->|"abaixo de 30"| A3["Fila de revisão"]
    A2 --> H["Correção manual<br/>(human-in-the-loop)"]
    A3 --> H
    H --> P["Persiste nova regra<br/>aplicada às contas atuais<br/>e próximas importações"]
    P --> D1
```

Os limiares são configuráveis via `CLASSIFICACAO_AUTO_APROVAR`, `CLASSIFICACAO_SUGERIR` e `CLASSIFICACAO_REVISAO` (valores padrão acima são os do exemplo do `.env`).

### Gestão de glosas: do macro à causa-raiz

```mermaid
flowchart LR
    K["KPIs macro<br/>glosado bruto, recuperado,<br/>glosa líquida"] --> P["Pareto<br/>código + motivo"]
    P --> C["Contas e itens<br/>por causa-raiz"]
    C --> A["Auditoria em lote<br/>e recurso"]
```

### Multi-tenancy e isolamento

```mermaid
flowchart TD
    REQ["Requisição + JWT"] --> AUTH["Autentica usuário"]
    AUTH --> OWN["Filtro owner = request.user<br/>importações, relatórios, filtros salvos,<br/>regras de dicionário, revisões, edições de glosa"]
    AUTH --> UNI["Filtro unidade_id<br/>dados de domínio por hospital"]
    OWN --> RESP["Resposta isolada"]
    UNI --> RESP
    AUTH --> RAIZ{"eh_raiz = true?"}
    RAIZ -->|"Sim"| ADM["Pode criar e listar usuários"]
    RAIZ -->|"Não"| OP["Acesso pleno operacional,<br/>sem criar contas"]
```

---

## ✅ Pré-requisitos

- **Docker** e **Docker Compose** (recomendado)
- Para execução nativa: Python 3.11+, PostgreSQL 15+ (com `pg_trgm`), Redis 7+, Flutter 3.x SDK, Node.js 18+ *(somente se necessário para o build web)*

---

## 🚀 Início rápido (Docker Compose)

```bash
# 1. Entre no diretório do projeto
cd opme-xml

# 2. Copie o template de ambiente e ajuste os segredos
cp .env.example .env
# Edite: DJANGO_SECRET_KEY, DB_PASSWORD, PATIENT_HASH_SALT, etc.

# 3. Suba a infraestrutura (PostgreSQL, Redis, Backend, Celery, Nginx)
docker compose up -d

# 4. Verifique a saúde dos containers
docker compose ps

# 5. Migrações
docker compose exec backend python manage.py migrate

# 6. (Opcional) Seed do catálogo OPME base (TUSS)
docker compose exec backend python manage.py seed_catalogo_opme

# 7. Crie o Admin raiz
docker compose exec backend python manage.py createsuperuser
```

### Endereços

| Serviço | URL |
|---|---|
| Frontend (via Nginx) | http://localhost:8080 |
| API | http://localhost:8000/api/v1/ |
| Swagger / OpenAPI | http://localhost:8000/api/docs/ |
| Healthcheck | http://localhost:8000/health/ |

### Comandos úteis

```bash
docker compose logs -f backend            # logs do backend
docker compose logs -f celery_worker      # logs do worker
docker compose exec backend bash          # shell do backend
docker compose exec backend python -m pytest --cov=apps --cov-report=term-missing
docker compose down                       # parar tudo
```

---

## 🖥️ Execução nativa

### Backend (Django)

```bash
cd backend

python -m venv .venv
source .venv/bin/activate        # Linux/macOS
# .venv\Scripts\activate         # Windows

pip install -r requirements.txt

# Configure o .env (a partir de .env.example) com PostgreSQL e Redis locais ativos
python manage.py migrate
python manage.py seed_catalogo_opme
python manage.py runserver 0.0.0.0:8000
```

Em terminais separados:

```bash
celery -A config worker -l info    # worker
celery -A config beat -l info      # agendador
```

### Frontend (Flutter Web)

```bash
cd frontend

flutter pub get
dart run build_runner build --delete-conflicting-outputs   # Riverpod e geração de código
flutter run -d chrome --web-port 3000
```

> No modo web o frontend usa o caminho relativo `/api/v1/` via Nginx; fora disso, usa a `API_BASE_URL` configurada.

---

## 🔑 Variáveis de ambiente

Copie `.env.example` para `.env`:

| Variável | Descrição | Exemplo |
|---|---|---|
| `DJANGO_SECRET_KEY` | Chave secreta do Django | string aleatória de 50+ caracteres |
| `DEBUG` | Modo debug | `False` em produção |
| `ALLOWED_HOSTS` | Hosts permitidos | `localhost,127.0.0.1,backend` |
| `PATIENT_HASH_SALT` | Salt da pseudonimização HMAC de pacientes (LGPD) | salt de 32 bytes |
| `DB_HOST` / `DB_PORT` / `DB_NAME` / `DB_USER` / `DB_PASSWORD` | Conexão PostgreSQL | ver `.env.example` |
| `CELERY_BROKER_URL` / `CELERY_RESULT_BACKEND` | Redis para Celery | `redis://localhost:6379/0` |
| `CLASSIFICACAO_AUTO_APROVAR` | Limiar de aprovação automática (0–100) | `60` |
| `CLASSIFICACAO_SUGERIR` | Limiar de sugestão (0–100) | `30` |
| `CLASSIFICACAO_REVISAO` | Limiar da fila de revisão (0–100) | `0` |

> ⚠️ Nunca faça commit do `.env`. Trocar o `PATIENT_HASH_SALT` depois de importar dados quebra a correlação dos pseudônimos existentes.

---

## 🗃️ Migrações e dados iniciais

```bash
python manage.py makemigrations        # se alterou models
python manage.py migrate
python manage.py seed_catalogo_opme    # catálogo OPME base (TUSS)
python manage.py createsuperuser       # Admin raiz
```

> O Admin raiz (`eh_raiz=True`) é o **único** autorizado a criar/listar usuários (`POST/GET /api/v1/auth/usuarios/`). Os demais têm acesso pleno operacional, sem criar contas.

---

## 🧪 Testes

### Backend (pytest)

```bash
cd backend
python -m pytest --cov=apps --cov-report=term-missing

# Por app
python -m pytest apps/contas/tests/ -v
python -m pytest apps/glosas/tests/ -v
python -m pytest apps/relatorios/tests/ -v
python -m pytest apps/catalogo/tests/ -v
python -m pytest apps/accounts/tests/ -v

# Cobertura em HTML (abra htmlcov/index.html)
python -m pytest --cov=apps --cov-report=html
```

### Frontend (Flutter)

```bash
cd frontend
flutter test
flutter analyze
```

### Ciclo por feature

```mermaid
flowchart LR
    R["🔴 TDD-RED<br/>testes falhando"] --> B["🔨 BUILD<br/>implementação"]
    B --> G["🟢 TDD-GREEN<br/>testes passando"]
    G --> S["🔒 Auditoria<br/>SEC / LGPD"]
```

---

## 🧩 Funcionalidades por feature

<details>
<summary><b>Feature 015 — Multi-tenancy e arquitetura de usuários</b></summary>

- Abolição da hierarquia de perfis operacionais (acesso pleno igualitário)
- Campo `eh_raiz`: só o Admin raiz cria/lista contas de usuário
- Isolamento por `owner` (workspace): importações, relatórios, filtros salvos, regras de dicionário, revisões de classificação e edições manuais de glosa são privados
- Isolamento por hospital (`unidade_id`) nos dados de domínio
</details>

<details>
<summary><b>Feature 012 — Contas médicas e contabilidade TISS</b></summary>

- Fórmula TISS: `V_pago = (V_apresentado − V_glosado) + V_recuperado`
- KPIs reativos: recalculam sobre o recorte filtrado (competência, busca, status)
- Deep lookup por número da conta, com vínculos (paciente, senha, competência, datas) e status individual dos itens
- Busca temporal: normaliza `01/2026`, `01/26`, `15/01/2026`, `31/01/26` para competência `MM/AAAA`
- Filtro de categoria: `OPME` vs `Demais Itens`
- Sem filtro "Não Recebida" (a base são demonstrativos já pagos); `Em Recurso` espelha itens glosados
</details>

<details>
<summary><b>Feature 013 — Gestão de glosas (Pareto)</b></summary>

- Visão macro: glosado bruto, recuperado, glosa líquida, volumetria, % recuperação
- Pareto agrupado por código + motivo, ordenado por impacto (frequência e valor acumulado)
- Correlação automática: repetições, representatividade (%), recuperabilidade histórica
- Listagem vinculada para auditoria em lote por causa-raiz
</details>

<details>
<summary><b>Feature 014 — BI / relatórios analíticos</b></summary>

- Ranking de ofensores por volume e por impacto financeiro (R$)
- Ranking de motivos de glosa por competência
- Contas glosadas (`valor_glosado > 0`) com filtros por competência, data e status de recuperação
- Métricas: ticket médio da glosa (conta e item), % glosa sobre faturamento, taxa de recuperação
- Relatório mestre tudo-em-um (XLSX/CSV, assíncrono) cruzando conta, paciente, senha, competência, datas, itens, classificação OPME, valores, motivo e status de recuperação
</details>

<details>
<summary><b>Feature 016 — Classificação OPME híbrida</b></summary>

- Camada 1 (determinística): grupos TISS de OPME + palavras-chave técnicas
- Camada 2 (dicionário dinâmico): toda correção manual vira regra (`origem_regra='dicionario_usuario'`, `owner`) e é aplicada às contas atuais e importações futuras
- Cadastro manual de termos/códigos via `POST /api/v1/catalogo/dicionario/`
- OPME-first: itens OPME aparecem primeiro em toda listagem
</details>

<details>
<summary><b>Feature 017 — Pagamentos Servir</b></summary>

- Escopo de convênio único (Servir), sem conciliação bancária nem recebíveis complexos
- Matriz de competências: linha do tempo (Mês 1, Mês 2, ...) com volume faturado/pago e qtd/valor de glosas por referência
</details>

<details>
<summary><b>Feature 018 — Refinamento de UI (sobriedade corporativa)</b></summary>

- Sem alteração da estrutura espacial do layout
- Ícones monocromáticos, sem gradientes decorativos
- Cor de destaque restrita a indicadores críticos (glosa vs recuperado)
- Avatar vetorial minimalista (substitui o placeholder "AD")
- Micro-interações com `easeOutCubic` (~180–220 ms): drawers, KPIs, abas, hover
</details>

---

## 🗄️ Modelo de dados conceitual

> Diagrama **conceitual**, derivado das funcionalidades descritas. Nomes de campos e tabelas podem diferir dos models reais em `backend/apps/*/models.py`.

```mermaid
erDiagram
    USUARIO ||--o{ IMPORTACAO : "owner"
    USUARIO ||--o{ REGRA_DICIONARIO : "owner"
    USUARIO ||--o{ FILTRO_SALVO : "owner"
    UNIDADE ||--o{ CONTA : possui
    IMPORTACAO ||--o{ CONTA : gera
    CONTA ||--|{ ITEM_CONTA : contem
    ITEM_CONTA ||--o{ GLOSA : sofre
    ITEM_CONTA }o--|| CATALOGO_OPME : "classificado por"
    REGRA_DICIONARIO }o--o| CATALOGO_OPME : refina

    USUARIO {
        uuid id PK
        boolean eh_raiz
    }
    UNIDADE {
        uuid id PK
        string nome
    }
    IMPORTACAO {
        uuid id PK
        uuid owner FK
        string status
    }
    CONTA {
        uuid id PK
        string numero_conta
        string paciente_ref "hash HMAC"
        string senha
        string competencia "MM/AAAA"
        uuid unidade_id FK
        decimal valor_apresentado
        decimal valor_glosado
        decimal valor_recuperado
    }
    ITEM_CONTA {
        uuid id PK
        string codigo
        string descricao
        string categoria "OPME ou DEMAIS"
        string origem_regra
        decimal valor
    }
    GLOSA {
        uuid id PK
        string codigo_motivo
        decimal valor_glosado
        decimal valor_recuperado
        string status
    }
    CATALOGO_OPME {
        uuid id PK
        string termo_ou_codigo
        string categoria
    }
    REGRA_DICIONARIO {
        uuid id PK
        uuid owner FK
        string termo
        string categoria
    }
    FILTRO_SALVO {
        uuid id PK
        uuid owner FK
    }
```

---

## 🛣️ Endpoints da API

Prefixo `/api/v1/`. Autenticação: `Authorization: Bearer <access_token>`. Documentação interativa em `/api/docs/`.

### Autenticação e usuários

| Método | Endpoint | Descrição |
|---|---|---|
| `POST` | `/auth/login/` | Login (access + refresh) |
| `POST` | `/auth/refresh/` | Renova o access token |
| `POST` | `/auth/logout/` | Logout (blacklist do refresh) |
| `GET/POST` | `/auth/usuarios/` | Listar/criar usuários (**só Admin raiz**) |
| `GET/PATCH` | `/auth/usuarios/me/` | Perfil do usuário autenticado |

### Contas médicas

| Método | Endpoint | Descrição |
|---|---|---|
| `GET` | `/contas/` | Lista com filtros (`numero_conta`, `competencia`, `categoria`, `status`, `unidade_id`, `q`) + `totais` reativos |
| `GET` | `/contas/{id}/` | Detalhe completo (itens, vínculos, status individual) |
| `POST` | `/contas/{id}/itens/{item_id}/categoria/` | Marca item como OPME/Não-OPME e persiste regra no dicionário |
| `GET` | `/contas/parser-competencia/?texto=...` | Normaliza data para `MM/AAAA` |

### Gestão de glosas

| Método | Endpoint | Descrição |
|---|---|---|
| `GET` | `/glosas/gestao/` | KPIs macro |
| `GET` | `/glosas/gestao/pareto/` | Pareto por código/motivo |
| `GET` | `/glosas/gestao/pareto/{codigo}/contas/` | Contas/itens por causa-raiz |

### BI / relatórios analíticos

| Método | Endpoint | Descrição |
|---|---|---|
| `GET` | `/relatorios/analiticos/rank-ofensores/` | Itens/OPMEs mais glosados (volume e R$) |
| `GET` | `/relatorios/analiticos/rank-motivos/` | Motivos de glosa por competência |
| `GET` | `/relatorios/analiticos/contas-glosadas/` | Contas com glosa, com filtros |
| `GET` | `/relatorios/analiticos/metricas/` | Ticket médio, % glosa, taxa de recuperação |
| `POST` | `/relatorios/analiticos/mestre/exportar/` | Relatório mestre (XLSX/CSV, assíncrono) |

### Classificação OPME e pagamentos

| Método | Endpoint | Descrição |
|---|---|---|
| `GET/POST` | `/catalogo/dicionario/` | Dicionário dinâmico OPME/Não-OPME |
| `GET` | `/pagamentos/matriz-competencias/` | Matriz de competências Servir |

### Exemplo: consulta de contas com filtros

```http
GET /api/v1/contas/?competencia=01/2026&categoria=OPME&q=stent
Authorization: Bearer <access_token>
```

```json
{
  "count": 42,
  "totais": {
    "apresentado": "125430.90",
    "glosado": "8120.00",
    "recuperado": "2400.00",
    "pago": "119710.90"
  },
  "results": [ { "id": "uuid", "numero_conta": "123456", "competencia": "01/2026" } ]
}
```

*(Formato ilustrativo; o contrato real está no Swagger.)*

---

## 📜 Especificações (SDD)

Projeto em **Spec-Driven Development**: arquitetura, contratos JSON, regras de negócio e cenários de teste nascem na SPEC antes do código.

| Especificação | Caminho | Status |
|---|---|---|
| **SPEC-011** — Inteligência Analítica, Multi-tenancy e UI | `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` | ✅ APPROVED |
| DAG de tarefas da SPEC-011 | `.specs/inteligencia-analitica-multi-tenancy-ui/dag.json` | ✅ Validado (gate SDD) |
| SPEC-010 — Reestruturação Financeira (base) | `.specs/reestruturacao-financeira-glosas-ia/SPEC.md` | ✅ APPROVED |
| Constituição (regras fixas) | `specs/constitution.md` | ✅ Vigente |
| Visão resumida | `specs/00-visao.md` | ✅ Vigente |

Cada feature possui `spec.md`, `plan.md` e `tasks.md` em `specs/features/012-018/`.

---

## 🔒 Segurança e LGPD

```mermaid
flowchart LR
    IN["Dado do paciente<br/>(XML/XLSX)"] --> H["HMAC-SHA256<br/>+ PATIENT_HASH_SALT"]
    H --> REF["paciente_ref<br/>(pseudônimo)"]
    IN -.->|"nome/CPF NÃO persistidos"| X["❌ descartados"]
    REF --> DB[("PostgreSQL")]
    LOGS["Logs e payloads"] --> SAN["Sanitização de PII"]
```

- **PII:** pacientes apenas como pseudônimo (`paciente_ref`, HMAC-SHA256 com `PATIENT_HASH_SALT`). Nome/CPF **não** são persistidos em claro.
- **Autenticação:** JWT (access 2h, refresh 7d, rotate + blacklist). Senhas com Argon2/PBKDF2 do Django.
- **Anti-IDOR/BOLA:** todo queryset de artefato de usuário filtrado por `owner=request.user`; deep lookup valida `unidade_id`; mídia protegida com JWT + unidade/owner.
- **Logs:** PII sanitizada antes de gravar `dados_brutos`/`payload_anomalias`; tokens e e-mails fora dos logs.
- **Base legal (LGPD, Art. 7º):** legítimo interesse (gestão de faturamento médico-hospitalar) e execução de contrato com a operadora.

---

## 📁 Estrutura do repositório

```
opme-xml/
├── .specs/                                  # Especificações SDD (programas de trabalho)
│   └── inteligencia-analitica-multi-tenancy-ui/
│       ├── SPEC.md                          # SPEC-011 consolidada
│       └── dag.json                         # DAG de tarefas validadas
├── specs/                                   # Features detalhadas (SDD)
│   ├── constitution.md                      # Constituição (regras fixas)
│   ├── 00-visao.md                          # Visão resumida
│   └── features/
│       ├── 012-contas-tiss/
│       ├── 013-gestao-glosas/
│       ├── 014-bi-relatorios/
│       ├── 015-multi-tenancy-usuarios/
│       ├── 016-classificacao-opme-hibrida/
│       ├── 017-pagamentos-servir/
│       └── 018-refinamento-ui/              # cada pasta: spec.md, plan.md, tasks.md
├── backend/                                 # Django 6.1 + DRF
│   ├── apps/
│   │   ├── accounts/                        # Usuários, JWT, isolamento
│   │   ├── contas/                          # Contas médicas, itens, KPIs TISS
│   │   ├── glosas/                          # Glosas, Pareto, gestão
│   │   ├── relatorios/                      # BI, analíticos, exportação
│   │   ├── catalogo/                        # Classificação OPME, dicionário
│   │   ├── importacao/                      # Parsers XML TISS / XLSX
│   │   ├── pagamentos/                      # Pagamentos Servir
│   │   └── unidades/                        # Hospitais e convênios
│   ├── config/                              # Settings, URLs, permissions, paginação
│   ├── requirements.txt
│   └── manage.py
├── frontend/                                # Flutter 3.x Web
│   └── lib/
│       ├── core/                            # Router, tema, rede, auth
│       ├── features/                        # Telas (contas, glosas, relatórios...)
│       └── shared/widgets/                  # KPI cards, tabelas, filtros, animações
├── docker-compose.yml
├── .env.example
├── COMANDOS_LOCAL.md                        # Comandos operacionais locais
├── Documentacao.md                          # Documentação mestre
└── README.md
```

---

## 🗺️ Roadmap e ordem de execução

Ordem do DAG da SPEC-011, respeitando dependências:

```mermaid
flowchart TD
    F015["015 Multi-tenancy<br/>fundação: eh_raiz, owner"] --> F012["012 Contas Médicas / TISS"]
    F012 --> F013["013 Gestão de Glosas"]
    F012 --> F016["016 Classificação OPME"]
    F015 --> F016
    F012 --> F017["017 Pagamentos Servir"]
    F012 --> F014["014 BI / Relatórios"]
    F013 --> F014
    F013 --> F018["018 Refinamento de UI"]
    F014 --> F018
    F016 --> F018
    F017 --> F018
```

| # | Feature | Depende de |
|---|---|---|
| 1 | **015** Multi-tenancy por usuário | — |
| 2 | **012** Contas Médicas / Contabilidade TISS | 015 |
| 3 | **013** Gestão de Glosas / Pareto | 012 |
| 4 | **014** BI / Relatórios Analíticos | 012, 013 |
| 5 | **016** Classificação OPME Híbrida | 015, 012 |
| 6 | **017** Pagamentos Servir | 012 |
| 7 | **018** Refinamento de UI | todas as telas |

---

## 🩺 Solução de problemas

| Sintoma | Causa provável | Solução |
|---|---|---|
| `docker compose ps` mostra backend *unhealthy* | Migrações pendentes ou banco indisponível | `docker compose logs -f backend` e rode `migrate` |
| Importação fica em "processando" | Worker parado ou Redis inacessível | `docker compose logs -f celery_worker`; confira `CELERY_BROKER_URL` |
| Busca por texto lenta/sem resultado | Extensão `pg_trgm` ausente (execução nativa) | `CREATE EXTENSION pg_trgm;` no banco |
| `401` logo após logar | Access token expirado (2h) | Usar `/auth/refresh/` |
| `403` ao criar usuário | Usuário não é Admin raiz | Usar a conta com `eh_raiz=True` |
| Pseudônimos de pacientes "mudaram" | `PATIENT_HASH_SALT` alterado | Restaurar o salt original; evite trocá-lo após importar |
| Frontend não alcança a API | Nginx fora do ar ou `API_BASE_URL` errada | `docker compose ps` e revisar a configuração |

---

## 💬 Suporte

Para dúvidas de execução, consulte `COMANDOS_LOCAL.md` e `Documentacao.md`. Para especificações detalhadas, veja `.specs/` e `specs/features/`.
