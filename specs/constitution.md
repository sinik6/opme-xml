# Constituição do Projeto — Sistema de Gestão de Contas Médicas, OPME e Glosas

> **Regras fixas que valem para TODAS as features.** Toda spec, plano, tarefa e código deve obedecer a estas regras. Em caso de conflito, a constituição prevalece.

---

## 1. Stack e Padrões Técnicos Obrigatórios

| Camada | Tecnologia | Regra |
|--------|------------|-------|
| Backend API | Django 5.x + Django REST Framework | CBV/ViewSets, serializers, django-filter |
| Processamento assíncrono | Celery 5.x + Redis | Tasks idempotentes, retry com backoff |
| Banco de dados | PostgreSQL 16+ | `pg_trgm`, `tsvector` (portuguese), UUID PK |
| Arquivos | Disco local (dev) / S3/MinIO (prod) | Arquivo original **imutável**, hash SHA-256 |
| Frontend | Flutter 3.x (Dart) | Riverpod ou Bloc, go_router, Material 3 |
| Infra | Docker + docker-compose, Nginx | `docker-compose.yml` na raiz, saúde em `/health` |
| Documentação API | drf-spectacular | OpenAPI 3.1, `openapi.yaml` versionado no Git |
| Testes | pytest (backend), flutter_test (frontend) | Fixtures reais anonimizados + golden files |

---

## 2. Regras de Ouro (Não Negociáveis)

| ID | Regra | Descrição |
|----|-------|-----------|
| **CONST-001** | **Decimal para dinheiro** | Todo valor monetário usa `decimal.Decimal` (Python) / `Decimal` (Dart `decimal` package). **Nunca** `float`/`double`. |
| **CONST-002** | **Nenhuma linha perdida** | Linha inválida → `LinhaImportacaoErro` (tabela de erros). **Nunca** descartar silenciosamente. |
| **CONST-003** | **Rastreabilidade total** | Todo número exibido tem `linha_origem` + `arquivo_importacao_id` até o arquivo original. |
| **CONST-004** | **Código é texto** | Códigos de item (TUSS, TNUMM, CBHPM, próprio) são **string**, preservam zeros à esquerda. Nunca número. |
| **CONST-005** | **Classificação explicável** | Todo `ItemConta` classificado como OPME guarda `classificacao_origem`, `classificacao_score`, `classificacao_motivo`. |
| **CONST-006** | **LGPD / Minimização** | Paciente: apenas identificador/senha (hash). Nome/CPF **não** salvos ou mascarados na UI. |
| **CONST-007** | **Conferência obrigatória** | Importação: soma do arquivo = soma do banco. Se não bater → status `concluido_com_erros` + alerta. |
| **CONST-008** | **Hash de arquivo** | `ArquivoImportacao.hash_sha256` impede reimportação acidental. Reimportar exige confirmação explícita. |
| **CONST-009** | **API versionada** | Prefixo `/api/v1/`. Quebra de contrato = nova versão. `openapi.yaml` commitado. |
| **CONST-010** | **Auditoria** | `django-simple-history` em todas as entidades de negócio. Log: usuário, ação, antes, depois, timestamp. |
| **CONST-011** | **Paginação por cursor** | Listas grandes (>1000 itens): cursor pagination, não offset. |
| **CONST-012** | **Unidade sempre visível** | Seletor de unidade no header (Flutter) e `unidade_id` em todo filtro/query (API). |

---

## 3. Convenções de Nomenclatura

| Elemento | Padrão | Exemplo |
|----------|--------|---------|
| Models Django | `PascalCase`, singular | `ItemConta`, `RegraClassificacao` |
| Campos Django | `snake_case` | `valor_total`, `data_utilizacao` |
| Serializers | `ModelNameSerializer` | `ItemContaSerializer` |
| ViewSets | `ModelNameViewSet` | `ItemContaViewSet` |
| URLs | `kebab-case`, plural | `/itens-conta/`, `/regras-classificacao/` |
| Tabelas PG | `snake_case`, plural | `itens_conta`, `regras_classificacao` |
| Enums/Choices | `UPPER_SNAKE_CASE` | `StatusGlosa.APLICADA`, `TipoItem.OPME` |
| Flutter Widgets | `PascalCase` | `ItensTable`, `GlosaCard` |
| Riverpod Providers | `lowerCamelCase` + `Provider` | `itensProvider`, `unidadeSelecionadaProvider` |
| Constantes Dart | `lowerCamelCase` | `defaultPageSize`, `currencyFormat` |

---

## 4. Estrutura de Branches e Commits

- `main` = produção (protegida, PR obrigatório)
- `develop` = integração contínua
- Feature branches: `feat/NNN-nome-curto` (ex.: `feat/001-importacao-xlsx`)
- Fix branches: `fix/NNN-descricao`
- Commits: **Conventional Commits** (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`)
- PR title = Conventional Commit. Description linka a spec (`specs/features/001-importacao-xlsx/spec.md`).

---

## 5. Definition of Done (DoD) por Feature

Uma feature só está **Done** quando **TODOS** forem verdadeiros:

1. ✅ `spec.md` atualizada e aprovada
2. ✅ `plan.md` com modelos, endpoints, telas, migrações
3. ✅ `tasks.md` todas marcadas como concluídas
4. ✅ Testes de aceite (`acceptance.md`) **passando** contra fixtures reais
5. ✅ Migrações Django revisadas (`makemigrations` + `sqlmigrate` inspecionado)
6. ✅ `openapi.yaml` atualizado e commitado
7. ✅ Resumo de conferência batendo (soma arquivo = soma banco)
8. ✅ Lint passando (`ruff`, `dart analyze`)
9. ✅ CI verde (GitHub Actions: lint + testes + build)

---

## 6. Métricas de Qualidade Mínimas

| Métrica | Alvo |
|---------|------|
| Cobertura de testes (backend) | ≥ 80% nas rules de negócio |
| Tempo de importação 20k linhas | < 5 min (com progresso) |
| Latência busca (1M itens) | < 300 ms (p95) |
| Conferência de totais | 100% das importações |
| Zero linhas descartadas | 100% (todas em banco ou fila erro) |

---

## 7. Glossário de Siglas

| Sigla | Significado |
|-------|-------------|
| OPME | Órteses, Próteses e Materiais Especiais |
| TUSS | Terminologia Unificada da Saúde Suplementar |
| TNUMM | Tabela Nacional de Materiais e Medicamentos |
| CBHPM | Classificação Brasileira Hierárquica de Procedimentos Médicos |
| TISS | Troca de Informação na Saúde Suplementar |
| RRG | Recurso de Glosa (termo interno do hospital) |
| LGPD | Lei Geral de Proteção de Dados (Lei 13.709/2018) |
| ANVISA | Agência Nacional de Vigilância Sanitária |
| CNPJ | Cadastro Nacional da Pessoa Jurídica |
| ANS | Agência Nacional de Saúde Suplementar |