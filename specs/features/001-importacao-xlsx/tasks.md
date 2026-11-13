# Feature 001: Importação XLSX — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.

---

## Fase 1: Fundação Backend (Models, Migrações, Admin)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T001** | Criar app `importacao` no Django (`python manage.py startapp importacao`) | — | App registrada no `INSTALLED_APPS` |
| **T002** | Implementar models: `ArquivoImportacao`, `LinhaImportacaoErro`, `MapeamentoColuna` | RN-001, RN-002, RN-007, RN-008, RN-011, RN-015 | `makemigrations` gera SQL correto (PK UUID, índices, FKs) |
| **T003** | Registrar models no Django Admin com filtros úteis | — | Admin permite ver importações, erros, buscar por hash/unidade |
| **T004** | Criar migração inicial e aplicar | — | `migrate` roda sem erro; `sqlmigrate` revisado |

---

## Fase 2: Parser XLSX (Streaming + Validação + Normalização)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T005** | Criar `XLSXParser` com `openpyxl read_only=True` | RN-005 | Lê 491 linhas do fixture sem estourar memória |
| **T006** | Implementar detecção automática de cabeçalho (linha com ≥5 células preenchidas) | RN-006 | Detecta cabeçalho correto no fixture |
| **T007** | Implementar pular linhas de total/subtotal (palavras-chave) | RN-006 | Linhas "Total", "Subtotal" ignoradas |
| **T008** | Implementar mapeamento coluna_arquivo → campo_sistema (usa `MapeamentoColuna` se existe) | RN-007 | Mapeia 21 colunas do fixture para campos do sistema |
| **T009** | Implementar normalização: datas (dd/mm/aaaa, serial Excel), Decimal (1.234,56), códigos (string, preserva zeros), descrição_normalizada | RN-009 | Valores normalizados corretamente no fixture |
| **T010** | Implementar validação por linha + geração de `LinhaImportacaoErro` | RN-008 | Linha com valor "abc" → erro gravado com linha, coluna, motivo, valor |
| **T011** | Implementar chave de linha para detectar possível duplicidade (hash conta+senha+codigo+qtd+valor+ordem) | RN-011 | 114 linhas marcadas `possivel_duplicidade=true` no fixture |
| **T012** | Implementar detecção de linhas "MAT/MED/OPME" (códigos 88888882, 88888883) → `tipo_item = AGREGADO_MAT_MED_OPME` | RN-016, AC-007 | 20 linhas classificadas corretamente |

---

## Fase 3: Task Celery + Processamento em Lotes

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T013** | Configurar Celery + Redis no `docker-compose.yml` | RN-004 | `celery -A config worker` sobe e processa tasks |
| **T014** | Criar task `processar_xlsx(importacao_id)` com retry/backoff | RN-004 | Task roda assincronamente, atualiza status |
| **T015** | Implementar processamento em lotes de 1000 linhas (bulk_create) | RN-005, RN-004 | 491 linhas processadas em 1 lote; progresso atualizado |
| **T016** | Implementar atualização de contadores na `ArquivoImportacao` a cada lote (progresso) | AC-013 | `GET /importacoes/{id}` retorna `progresso_percentual`, `linhas_processadas` |
| **T017** | Implementar conferência de totais ao final (RN-012, RN-013) | RN-012, RN-013, AC-002 a AC-005 | Somas batem: processado=478391.86, liberado=80679.85, glosa=397712.01; regra processado-liberado=glosa passa 491/491 |
| **T018** | Implementar status final: `concluido` | `concluido_com_erros` | `falhou` baseado em divergências | RN-012 | Status correto no fixture (deve ser `concluido_com_erros` pelas divergências) |
| **T019** | Popular contadores de qualidade: duplicidades, agregado OPME, divergências código operadora, divergências RRG, sem RRG, sem justificativa | AC-006 a AC-010 | Todos contadores batem com golden file |

---

## Fase 4: API Endpoints + Serializers

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T020** | Criar `ArquivoImportacaoSerializer` com campos de conferência e progresso | AC-013, AC-014 | Serializa todos os campos + `conferencia` computed |
| **T021** | Criar `ImportacaoUploadSerializer` (multipart: file, unidade_id, convenio_id?, force?) | RN-001, RN-002, RN-003 | Valida upload corretamente |
| **T022** | Implementar `ImportacaoUploadView` (POST /importacoes) | RN-001, RN-004 | Retorna 202 + importacao_id; 409 se hash duplicado |
| **T023** | Implementar `ImportacaoViewSet` (GET list, retrieve, erros, conferência) | AC-013, AC-014 | Endpoints funcionando com paginação cursor |
| **T024** | Configurar filtros: unidade, convenio, status, tipo_arquivo, data | — | `?unidade=...&status=concluido` funciona |
| **T025** | Gerar/atualizar `openapi.yaml` com drf-spectacular | CONST-009 | `openapi.yaml` commitado com endpoints novos |

---

## Fase 5: Testes Automatizados (Pytest + Golden File)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T026** | Criar fixture pytest: `confirmados_itens_xlsx` → caminho do arquivo real | — | Fixture disponível nos testes |
| **T027** | Criar `golden/confirmados-itens_totais.json` com totais esperados | AC-001 a AC-010 | Arquivo JSON com valores exatos da seção 20 |
| **T028** | Teste `test_importacao_xlsx_basica` (AC-001 a AC-005) | AC-001 a AC-005 | Passa: 491 linhas, status ok, totais batem |
| **T029** | Teste `test_importacao_duplicidade_hash` (AC-011) | AC-011 | Passa: 2º upload mesmo arquivo → 409 |
| **T030** | Teste `test_importacao_force_true` (AC-012) | AC-012 | Passa: force=true → reimporta + auditoria |
| **T031** | Teste `test_linha_erro_valor_invalido` | RN-008 | Passa: valor "abc" → LinhaImportacaoErro |
| **T032** | Teste `test_possivel_duplicidade_marcada` (AC-006) | AC-006 | Passa: 114 marcadas, 0 removidas |
| **T033** | Teste `test_agregado_opme_tipo_correto` (AC-007) | AC-007 | Passa: 20 linhas AGREGADO_MAT_MED_OPME |
| **T034** | Teste `test_divergencias_sinalizadas` (AC-008, AC-009) | AC-008, AC-009 | Passa: 9 divergências código operadora, 5 RRG |
| **T035** | Teste `test_conferencia_endpoint` (AC-014) | AC-014 | `GET /importacoes/{id}/conferencia` retorna JSON completo |

---

## Fase 6: Frontend Flutter (Mínimo para Validar)

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T036** | Criar `ImportacaoRepository` (Dio + endpoints) | Consegue fazer upload e ler progresso |
| **T037** | Tela "Importar Arquivo": FilePicker, dropdown unidade/convênio, botão upload | Upload dispara, mostra progress bar (polling 2s) |
| **T038** | Tela "Lista Importações": tabela paginada, filtros, status colorido | Lista carrega, filtra por unidade/status |
| **T039** | Tela "Detalhe Importação": cards totais, abas Resumo/Erros/Conferência | Conferência mostra arquivo vs banco, divergências listadas |
| **T040** | Integrar seletor de unidade global (persistido) | Unidade selecionada fica no header e filtra importações |

---

## Fase 7: Validação Final + DoD

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T041** | Rodar suíte completa: `pytest backend/apps/importacao/tests/ -v` | Todos verdes |
| **T042** | Verificar `openapi.yaml` atualizado e commitado | Diff limpo, apenas endpoints novos |
| **T043** | Testar importação manual do fixture via Flutter | Progresso visível, conferência bate, erros zero |
| **T044** | Lint: `ruff check backend/` + `dart analyze` | Zero erros |
| **T045** | Atualizar `spec.md` se alguma regra mudou durante implementação | Spec reflete código final |
| **T046** | Marcar feature como **Done** no controle de projeto | DoD completo (seção 5 da constitution.md) |

---

## Estimativa de Esforço (Referência)

| Fase | Tasks | Estimativa |
|------|-------|------------|
| 1. Models | 4 | 0.5 dia |
| 2. Parser | 8 | 1.5 dias |
| 3. Celery + Processamento | 7 | 1.5 dias |
| 4. API | 6 | 1 dia |
| 5. Testes | 10 | 1 dia |
| 6. Flutter Mínimo | 5 | 1.5 dias |
| 7. Validação | 6 | 0.5 dia |
| **Total** | **46** | **~7.5 dias** |

---

## Dependências Externas

- `openpyxl` (backend) — `pip install openpyxl`
- `pandas` + `calamine` (opcional, para XLSX mais rápido) — `pip install pandas calamine`
- `celery` + `redis` — no `docker-compose.yml`
- `django-filter`, `drf-spectacular`, `django-simple-history` — já no requirements base
- Flutter: `dio`, `file_picker`, `flutter_riverpod` (ou bloc), `go_router`

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-001 (hash duplicidade) | T022 | T029, T030 |
| RN-002 (unidade obrigatória) | T021 | T028 |
| RN-004 (async Celery) | T013, T014 | T028 (integração) |
| RN-005 (streaming) | T005, T015 | T028 (20k linhas mock) |
| RN-006 (cabeçalho/totais) | T006, T007 | T028 |
| RN-007 (mapeamento) | T008 | T028 |
| RN-008 (validação/erros) | T010 | T031 |
| RN-009 (normalização) | T009 | T028 |
| RN-011 (duplicidade) | T011 | T032 |
| RN-012 (conferência totais) | T017 | T028, T035 |
| RN-013 (processado-liberado=glosa) | T017 | T028 (AC-005) |
| RN-014 (atualiza conta existente) | T015 | (teste separado futuro) |
| RN-015 (dados brutos JSONB) | T009, T015 | (verificar `dados_brutos` populado) |
| RN-016 (agregado OPME) | T012 | T033 |