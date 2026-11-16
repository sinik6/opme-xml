# Feature 004: Classificação Avançada (OPME vs Materiais vs Medicamentos) — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.

---

## Fase 1: Models + Migrations + Seed Base

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T001** | Criar app `catalogo` (`python manage.py startapp catalogo`) | — | App registrada no `INSTALLED_APPS` |
| **T002** | Implementar models: `CatalogoOPME`, `ClassificacaoRevisao` | RN-001, RN-005, RN-006, RN-007 | `makemigrations` gera SQL correto (PK UUID, indexes, FKs) |
| **T003** | Registrar models no Django Admin com filtros úteis | — | Admin permite ver/editar catálogo e revisões |
| **T004** | Criar migração inicial e aplicar | — | `migrate` roda sem erro; `sqlmigrate` revisado |
| **T005** | Seed Catálogo TUSS base (CSV/JSON ANS) — comando `seed_catalogo_opme` | RN-001, AC-001 | 50+ itens OPME/Material/Medicamento carregados com `codigo_tuss`, `descricao`, `tipo`, `palavras_chave` |
| **T006** | Registrar app `catalogo` no `INSTALLED_APPS` e URLs | — | `python manage.py check` passa |

---

## Fase 2: Regex Engine + Seed Palavras-chave

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T007** | Criar `RegexEngine` em `apps/catalogo/services/regex_engine.py` | RN-002 | Classe com `analisar(descricao) -> (score, matches)` e `mapear_tipo(matches)` |
| **T008** | Seed palavras-chave OPME/Material (50+ termos cada) | RN-002 | Teste: "STENT CORONARIANO" → score ≥80, matches ["STENT"], tipo "opme" |
| **T009** | Testes unitários `test_regex_engine.py`: matches, scores, edge cases | RN-002, AC-002 | 100% cobertura `RegexEngine` |

---

## Fase 3: Similarity Engine (TF-IDF + Embedding)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T010** | Criar `SimilarityEngine` com TF-IDF fallback + Embedding (sentence-transformers) | RN-003 | Classe com `comparar(descricao, top_k) -> (score, top_k)` |
| **T011** | Implementar fallback TF-IDF (sklearn) para quando embeddings não disponíveis | RN-003 | Teste sem `sentence-transformers` instalado |
| **T012** | Integrar `pgvector` para armazenar/buscar embeddings no PostgreSQL | RN-003 | Campo `embedding` em `CatalogoOPME` populado via seed |
| **T013** | Testes `test_similarity_engine.py`: embeddings, TF-IDF fallback, top-k | RN-003, AC-003 | "STENT CORONARIANO" vs catálogo → score ≥85, top-1 = "STENT CORONARIANO FARMACOLOGICO" |

---

## Fase 4: Classificador Principal + Fila Revisão

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T014** | Criar `ClassificadorAvancado` orquestrando: Catalogo → Regex → Similaridade → Revisão | RN-001 a RN-005 | Fluxo completo: catalogo → regex → similaridade → revisão |
| **T015** | Cache do catálogo ativo (TTL 5min) + invalidação | RN-007 | Log mostra "Catálogo carregado: N itens" a cada 5min |
| **T016** | Score breakdown: `{catalogo:100, regex:80, similaridade:70, revisao:0}` | RN-004, RN-006 | `score_breakdown` salvo em `ClassificacaoRevisao` |
| **T017** | Thresholds configuráveis: `AUTO_APROVAR=80`, `SUGERIR=50`, `REVISAO=0` | RN-004 | Settings via `django.conf.settings` |
| **T018** | Fila Revisão: Model `ClassificacaoRevisao` + API `aprovar`/`rejeitar` | RN-005, AC-005 | `POST /revisao/{id}/aprovar/` → atualiza `tipo_confirmado`, `usuario_revisor`, `revisado_em` |
| **T019** | Atualização automática `ItemConta.tipo_item` + `classificacao_origem` ao aprovar | RN-006 | Item atualizado com `tipo_item` confirmado e `classificacao_origem='manual'` |

---

## Fase 5: API + Views + Permissões

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T020** | `CatalogoOPMEViewSet` (ReadOnly) + `ClassificacaoRevisaoViewSet` (CRUD) | RN-005 | `GET /catalogo/`, `GET/POST /revisao/`, `POST /revisao/{id}/aprovar/` |
| **T021** | Permissões: user vê só sua unidade; admin vê tudo; revisor só seus | RN-005 | `get_queryset` filtra por `user.unidades` / `perfil` |
| **T022** | Endpoint `POST /revisao/{id}/aprovar/` com `tipo_confirmado` | AC-005 | Retorna 200 + atualiza `ItemConta.tipo_item` + `classificacao_origem='manual'` |
| **T023** | Filtros: `tipo_confirmado`, `classificacao_origem`, `score_final`, data | — | `?status=pendente&score_min=30` funciona |
| **T024** | Testes `test_views.py`: CRUD, permissões, aprovar/rejeitar | AC-005 | 100% coverage views |

---

## Fase 6: Frontend Dashboard Revisão (Flutter)

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T025** | `RevisaoListaScreen`: tabela paginada, filtros (status, score, data), pull-to-refresh | Lista carrega, filtros funcionam |
| **T026** | `RevisaoDetalheScreen`: código, descrição, evidências (catalogo/regex/similaridade), score breakdown | Detalhe carrega, painel evidências mostra breakdown |
| **T027** | `AcoesRevisaoWidget`: botões ✅ Aprovar (seletor tipo) / ❌ Rejeitar | Clique → POST `/aprovar/` → SnackBar sucesso → lista atualiza |
| **T028** | `EvidenciasPanel`: abas Catalogo / Regex / Similaridade com scores | Painel mostra breakdown visual |
| **T029** | `FiltroSalvo` integração: salvar filtro de revisão | Filtro salvo reaplica parâmetros |
| **T030** | Testes Flutter: widget tests + integration mock | `flutter test` passa |

---

## Fase 7: Testes + Batch Migração Histórica + Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T031** | Batch job `reprocessar_classificacao_historica` — reprocessa itens `OUTRO`/`MATERIAL_COMUM` | Log mostra "Processados N itens, M para revisão, K automáticos" |
| **T032** | Teste UC-001: paciente X + só OPME → PDF correto | PDF gerado com apenas OPME |
| **T033** | Teste UC-004: filtro salvo "OPME Glosado" → PDF idêntico | Filtro salvo reaplica parâmetros |
| **T034** | Lint: `ruff check backend/apps/catalogo/` + `dart analyze` | Zero erros |
| **T035** | Atualizar `spec.md` se regras mudaram | Spec reflete código final |
| **T036** | Atualizar `openapi.yaml` (`drf-spectacular` build) | Diff limpo |
| **T037** | Marcar feature **Done** no controle de projeto | DoD completo |

---

## Estimativa de Esforço (Revisão)

| Fase | Tasks | Esforço |
|------|-------|---------|
| 1. Models + Seed | 6 | 1.5 dias |
| 2. Regex Engine | 3 | 0.5 dia |
| 3. Similarity Engine | 4 | 1.5 dias |
| 3. Classificador + Fila | 5 | 1.5 dias |
| 4. API + Views | 5 | 1 dia |
| 5. Frontend Dashboard | 6 | 2 dias |
| 5. Validação + Batch | 7 | 1.5 dias |
| **Total** | **31** | **~8 dias** |

---

## Dependências Externas

```toml
# pyproject.toml
sentence-transformers = ">=2.2.0"
scikit-learn = ">=1.3"
pgvector = ">=0.2.0"
django-pgvector = ">=0.1"
```

```dockerfile
# Dockerfile.backend (adição)
RUN apt-get update && apt-get install -y --no-install-recommends \
    libcairo2 libpango-1.0-0 libgdk-pixbuf2.0-0 libffi-dev \
    && rm -rf /var/lib/apt/lists/*
```

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-001 (Catálogo primário) | T005, T014, T015 | `test_classificar_catalogo_exato` |
| RN-002 (Regex secundário) | T007-T009 | `test_regex_engine_matches_opme` |
| RN-003 (Similaridade terciária) | T010-T013 | `test_similarity_engine_topk` |
| RN-004 (Thresholds) | T017 | `test_thresholds_auto_sugerir_revisao` |
| RN-005 (Fila revisão) | T018, T021, T026 | `test_revisao_aprovar_atualiza_item` |
| RN-006 (Auditoria) | T016 | `test_score_breakdown_salvo` |
| RN-007 (Versionamento catálogo) | T005, T015 | `test_catalogo_vigencia` |
| AC-001 a AC-007 | T005-T023 | Testes de integração E2E |

---

## Arquivos a Criar/Modificar

```
backend/
├── apps/catalogo/                    # NOVO APP
│   ├── __init__.py
│   ├── apps.py
│   ├── models.py                     # CatalogoOPME, ClassificacaoRevisao
│   ├── migrations/0001_initial.py
│   ├── management/commands/seed_catalogo_opme.py
│   ├── services/
│   │   ├── __init__.py
│   │   ├── regex_engine.py
│   │   ├── similarity_engine.py
│   │   └── classificador.py
│   ├── views.py                      # CatalogoOPMEViewSet, ClassificacaoRevisaoViewSet
│   ├── serializers.py
│   ├── urls.py
│   ├── admin.py
│   ├── management/commands/seed_catalogo_opme.py
│   └── tests/
│       ├── test_models.py
│       ├── test_regex_engine.py
│       ├── test_similarity_engine.py
│       ├── test_classificador.py
│       └── test_views.py
│
├── apps/relatorios/
│   ├── pdf_renderer.py               # + import ClassificadorAvancado no build_context_itens_glosados
│   └── tasks.py                      # + chamada classificador no loop de processamento
│
├── apps/contas/models.py             # + campo classificacao_origem (já existe)
│
frontend/
└── lib/features/catalogo/            # NOVO MÓDULO FRONTEND
    ├── presentation/
    │   ├── screens/
    │   │   ├── revisao_lista_screen.dart
    │   │   ├── revisao_detalhe_screen.dart
    │   │   └── catalogo_lista_screen.dart
    │   └── widgets/
    │       ├── revisao_card.dart
    │       ├── evidencias_panel.dart
    │       └── acoes_revisao.dart
    └── domain/
        ├── repositories/catalogo_repository.dart
        └── models/revisao_model.dart

docker/
└── Dockerfile.backend                # + libs sistema para WeasyPrint + pgvector
```

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-001 (Catálogo primário) | T005, T014, T015 | `test_classificar_catalogo_exato` |
| RN-002 (Regex secundário) | T007-T009 | `test_regex_engine_matches_opme` |
| RN-003 (Similaridade terciária) | T010-T013 | `test_similarity_engine_topk` |
| RN-004 (Thresholds) | T017 | `test_thresholds_auto_sugerir_revisao` |
| RN-005 (Fila revisão) | T018, T021, T026 | `test_revisao_aprovar_atualiza_item` |
| RN-006 (Auditoria) | T016 | `test_score_breakdown_salvo` |
| RN-007 (Versionamento catálogo) | T005, T015 | `test_catalogo_vigencia` |
| AC-001 a AC-007 | T005-T023 | Testes E2E |

---

## Status: 📋 **Planejado — Aguardando Priorização**

> **Próximo**: Aguardar validação com stakeholders e priorização no backlog.  
> **Branco**: `feature/004-classificacao-avancada` (criar quando iniciar).