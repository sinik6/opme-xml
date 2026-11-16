# Comandos para Rodar o Sistema Localmente

## Pré-requisitos

```bash
# 1. Python 3.11+
# 2. PostgreSQL 15+ (com pgvector)
# 3. Redis 7+ (para Celery)
# 4. Node.js 18+ (para Frontend Flutter web build)
```

---

## 1. Backend (Django + Celery + Redis)

### Opção A: Docker Compose (Recomendado)

```bash
cd C:\Users\24001809\Downloads\OPME_XML

# 1. Subir infraestrutura (PostgreSQL + Redis)
docker-compose up -d postgres redis

# 2. Verificar se subiu
docker-compose ps

# 3. Entrar no container backend
docker-compose exec backend bash

# 4. Dentro do container: migrações + seed
python manage.py migrate
python manage.py seed_catalogo_opme  # Se Feature 004 ativada

# 5. Criar superuser (opcional)
python manage.py createsuperuser

# 6. Rodar servidor
python manage.py runserver 0.0.0.0:8000

# 7. Em outro terminal: Celery worker
docker-compose exec backend celery -A config worker -l info

# 8. Em outro terminal: Celery beat (opcional)
docker-compose exec backend celery -A config beat -l info
```

### Opção B: Nativo (Windows/Linux/macOS)

```bash
cd C:\Users\24001809\Downloads\OPME_XML\backend

# 1. Virtualenv
python -m venv .venv
.venv\Scripts\activate  # Windows
# source .venv/bin/activate  # Linux/macOS

# 2. Dependências
pip install -r requirements.txt

# 2b. Para Feature 004 (quando ativada):
# pip install sentence-transformers scikit-learn pgvector django-pgvector

# 3. PostgreSQL local rodando (porta 5432)
# Configurar .env ou settings local

# 4. Migrações
python manage.py migrate

# 5. Seed catálogo (Feature 004)
# python manage.py seed_catalogo_opme

# 6. Redis local (porta 6379)
# redis-server

# 7. Servidor Django
python manage.py runserver 0.0.0.0:8000

# 7b. Terminal separado: Celery
celery -A config worker -l info

# 7c. Terminal separado: Celery beat
celery -A config beat -l info
```

---

## 2. Frontend (Flutter)

```bash
cd C:\Users\24001809\Downloads\OPME_XML\frontend

# 1. Dependências
flutter pub get

# 2. Gerar código (Riverpod, Freezed, etc.)
dart run build_runner build --delete-conflicting-outputs

# 3. Rodar (Chrome para web)
flutter run -d chrome --web-port 3000

# Ou device físico/emulador
flutter run -d <device_id>
```

---

## 3. Testes

```bash
# Backend
cd C:\Users\24001809\Downloads\OPME_XML\backend

# Todos os testes
python -m pytest apps/relatorios/tests/ apps/importacao/tests/ -v

# Apenas relatorios
python -m pytest apps/relatorios/tests/ -v

# Com coverage
python -m pytest apps/relatorios/tests/ --cov=apps.relatorios --cov-report=html

# Lint
ruff check apps/relatorios/
ruff check --fix apps/relatorios/  # Auto-fix

# Frontend
cd ..\frontend
flutter analyze
flutter test
```

---

## 4. URLs de Acesso (Local)

| Serviço | URL |
|---------|-----|
| **API Django** | http://localhost:8000/api/v1/ |
| **Swagger/OpenAPI** | http://localhost:8000/api/docs/ |
| **Redoc** | http://localhost:8000/api/redoc/ |
| **Admin Django** | http://localhost:8000/admin/ |
| **Flutter Web** | http://localhost:3000 |

### Endpoints Principais (Feature 007)

| Método | Endpoint | Descrição |
|--------|----------|-----------|
| POST | `/api/v1/relatorios/relatorios/` | Upload arquivo (XLSX/XML) |
| GET | `/api/v1/relatorios/relatorios/` | Listar importações |
| GET | `/api/v1/relatorios/relatorios/{id}/` | Detalhe importação |
| GET | `/api/v1/relatorios/relatorios/{id}/conferencia/` | Conferência totais |
| GET | `/api/v1/relatorios/relatorios/{id}/erros/` | Erros de importação |
| GET | `/api/v1/relatorios/relatorios/{id}/download/` | Download PDF |
| GET | `/api/v1/relatorios/relatorios/{id}/preview/` | Preview JSON (100 regs) |
| POST | `/api/v1/relatorios/filtros/` | Criar filtro salvo |
| GET | `/api/v1/relatorios/filtros/` | Listar filtros salvos |
| POST | `/api/v1/relatorios/mapeamentos/detectar/` | Detectar mapeamento automático |

---

## 5. Variáveis de Ambiente (.env)

```bash
# backend/.env
DEBUG=True
SECRET_KEY=dev-secret-key-change-in-production
DATABASE_URL=postgres://postgres:postgres@localhost:5432/opme_xml
REDIS_URL=redis://localhost:6379/0
CELERY_BROKER_URL=redis://localhost:6379/0
CELERY_RESULT_BACKEND=redis://localhost:6379/0
MEDIA_ROOT=/app/media
STATIC_ROOT=/app/static
ALLOWED_HOSTS=localhost,127.0.0.1,0.0.0.0
CORS_ALLOWED_ORIGINS=http://localhost:3000,http://127.0.0.1:3000
```

---

## 6. Docker Compose (Referência)

```yaml
# docker-compose.yml (resumo)
services:
  postgres:
    image: pgvector/pgvector:pg16
    environment:
      POSTGRES_DB: opme_xml
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
    volumes:
      - postgres_data:/var/lib/postgresql/data
    ports: ["5432:5432"]
    healthcheck: test: ["CMD-SHELL", "pg_isready -U postgres"]; interval: 10s; timeout: 5s; retries: 5

  redis:
    image: redis:7-alpine
    ports: ["6379:6379"]
    healthcheck: test: ["CMD", "redis-cli", "ping"]; interval: 10s; timeout: 5s; retries: 5

  backend:
    build: ./backend
    command: python manage.py runserver 0.0.0.0:8000
    volumes:
      - ./backend:/app
      - ./media:/app/media
    ports: ["8000:8000"]
    depends_on:
      postgres: {condition: service_healthy}
      redis: {condition: service_healthy}
    environment:
      - DATABASE_URL=postgres://postgres:postgres@postgres:5432/opme_xml
      - REDIS_URL=redis://redis:6379/0
      - CELERY_BROKER_URL=redis://redis:6379/0
      - CELERY_RESULT_BACKEND=redis://redis:6379/0

  celery_worker:
    build: ./backend
    command: celery -A config worker -l info
    volumes:
      - ./backend:/app
      - ./media:/app/media
    depends_on:
      postgres: {condition: service_healthy}
      redis: {condition: service_healthy}
    environment:
      - DATABASE_URL=postgres://postgres:postgres@postgres:5432/opme_xml
      - REDIS_URL=redis://redis:6379/0

  celery_beat:
    build: ./backend
    command: celery -A config beat -l info
    volumes:
      - ./backend:/app
    depends_on:
      postgres: {condition: service_healthy}
      redis: {condition: service_healthy}
    environment:
      - DATABASE_URL=postgres://postgres:postgres@postgres:5432/opme_xml
      - REDIS_URL=redis://redis:6379/0

volumes:
  postgres_data:
```

---

## 7. Verificação Rápida (Smoke Test)

```bash
# 1. Health check API
curl http://localhost:8000/api/v1/relatorios/relatorios/

# 2. Upload teste (arquivo XML de exemplo)
curl -X POST http://localhost:8000/api/v1/relatorios/relatorios/ \
  -H "Authorization: Bearer <token>" \
  -F "file=@backend/tests/fixtures/demonstrativo_servicos_1.xml" \
  -F "unidade_id=<uuid>" \
  -F "formato=xml"

# 3. Verificar status
curl -H "Authorization: Bearer <token>" \
  http://localhost:8000/api/v1/relatorios/relatorios/<uuid>/

# 4. Preview
curl -H "Authorization: Bearer <token>" \
  http://localhost:8000/api/v1/relatorios/relatorios/<uuid>/preview/

# 5. Download PDF
curl -H "Authorization: Bearer <token>" \
  http://localhost:8000/api/v1/relatorios/relatorios/<uuid>/download/ \
  --output relatorio.pdf
```

---

## 🎯 Resumo: Sistema Pronto para Rodar

| Componente | Status |
|------------|--------|
| Backend Django | ✅ Testes passando, lint clean |
| Celery + Redis | ✅ Configurado |
| PostgreSQL + pgvector | ✅ Pronto (Docker) |
| Redis | ✅ Configurado |
| Flutter Frontend | ✅ `flutter pub get` pronto |
| Testes | ✅ 84 passing |

**Para rodar agora:**
```bash
# Terminal 1: Infra
docker-compose up -d postgres redis

# Terminal 2: Backend
docker-compose exec backend bash
python manage.py migrate
python manage.py runserver 0.0.0.0:8000

# Terminal 3: Celery
docker-compose exec backend celery -A config worker -l info

# Terminal 4: Frontend
cd frontend && flutter pub get && flutter run -d chrome --web-port 3000
```

**Acessar:** http://localhost:8000/api/docs/ (Swagger) | http://localhost:3000 (Flutter)