# Feature 007: Geração de Relatórios PDF — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.

---

## Fase 1: Filter Engine + Schemas

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T001** | Criar `backend/apps/relatorios/filters.py` com `FilterField`, `FilterEngine`, `FILTER_SCHEMAS` | RN-002, RN-003 | Schemas definidos para 9 tipos; `validate()` e `build_queryset()` funcionando |
| **T002** | Implementar lookups: `exact`, `in`, `range` (min/max), `gte/lte`, `isnull`, `icontains` | RN-003 | Todos lookups testados unitariamente |
| **T003** | Adicionar campos de filtro por tipo: `itens_glosados` (paciente_ref, tipo_item, motivo_glosa, valor_glosado range, data range, convenio, unidade, apenas_com_glosa) | RN-002, AC-002 | Filtros UC-001 (paciente + OPME) validados |
| **T004** | Adicionar campos para demais tipos: `opme_procedimento`, `glosa_motivo`, `contas_medicas`, `pagamentos`, `erros_importacao` | RN-002 | Cada tipo tem schema completo |
| **T005** | Integrar `FilterEngine` na view `RelatorioExportacaoViewSet.preview` (retorna 100 registros filtrados) | RN-002, AC-012 | `GET /relatorios/{id}/preview/` retorna dados filtrados |
| **T006** | Testes unitários `tests/test_filters.py`: validação, query building, edge cases (valor nulo, lista vazia, range invertido) | RN-002 | 100% cobertura `filters.py` |

---

## Fase 2: PDF Renderer + Templates

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T007** | Criar `backend/apps/relatorios/pdf_renderer.py` com `PDFRenderer` (Jinja2 + WeasyPrint) | RN-005 | `render(tipo, context)` retorna bytes PDF válido |
| **T008** | Criar `backend/apps/relatorios/templates/base.html` (layout A4 landscape, CSS base, cabeçalho/rodapé com numeração) | RN-005, RN-007 | PDF tem cabeçalho fixo, rodapé "Página X de Y", fonte DejaVu Sans |
| **T009** | Criar template `itens_glosados.html` com agrupamento por conta, subtotais, total geral, colunas formatadas (currency) | RN-005, RN-006, AC-005 | PDF mostra grupos por conta + subtotais + total geral |
| **T010** | Criar templates dos demais 8 tipos: `opme_procedimento.html`, `glosa_motivo.html`, `contas_medicas.html`, `glosa_convenio_unidade.html`, `recuperacao_glosa.html`, `pagamentos.html`, `itens_classificar.html`, `erros_importacao.html` | RN-005 | Cada tipo tem template próprio com colunas apropriadas |
| **T011** | Implementar `build_context_*` para cada tipo (agrupamentos, totais, colunas, meta) | RN-006 | Context builders retornam dict completo para template |
| **T012** | Testes `tests/test_pdf_renderer.py`: render básico, totais corretos, subtotais, formatação moeda, rastreabilidade no rodapé | RN-005, RN-006, RN-007, AC-001, AC-006 | PDFs gerados abrem no browser, totais batem com dados de entrada |

---

## Fase 3: Celery Task + Progresso

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T013** | Criar `backend/apps/relatorios/tasks.py` com `gerar_pdf_relatorio(relatorio_id)` | RN-001 | Task registrada, roda assíncrona |
| **T014** | Implementar fluxo: valida filtros → monta QuerySet → aplica FilterEngine → ordena → conta total → valida limite 50k | RN-001, RN-009, AC-009 | Limite 50k excedido → status=erro com mensagem clara |
| **T015** | Buscar dados com `.iterator(chunk_size=1000)` para memória constante; montar `rows` list | RN-001, RN-009 | Processa 10k linhas sem estourar memória (<200MB) |
| **T016** | Atualizar progresso no `RelatorioExportacao` a cada chunk (`total_registros` = linhas processadas) | RN-001, AC-007 | Frontend polling mostra progresso real |
| **T017** | Chamar `PDFRenderer.render()`, salvar PDF no storage (`relatorio.arquivo.save()`), atualizar status=concluido | RN-001, RN-010 | Arquivo salvo em `relatorios/YYYY/MM/`, status=concluido |
| **T018** | Implementar `_notify_completion` (WebSocket placeholder) + logging estruturado | RN-012 | Log mostra "Relatório {id} gerado: N linhas, M bytes" |
| **T019** | Testes `tests/test_tasks.py`: sucesso, limite linhas, erro validação, erro render, progresso atualizado | RN-001, RN-009, AC-007, AC-009 | Task completa fluxo ponta-a-ponta |

---

## Fase 4: Views - Download + Preview

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T020** | Adicionar `@action detail=True methods=['get'] download` em `RelatorioExportacaoViewSet` | RN-011, AC-008 | `GET /relatorios/{id}/download/` → FileResponse PDF, headers corretos |
| **T021** | Adicionar `@action detail=True methods=['get'] preview` (usa FilterEngine, retorna 100 registros) | RN-002, AC-012 | `GET /relatorios/{id}/preview/` → JSON com preview + total estimado |
| **T022** | Validar permissões: usuário só baixa relatórios da sua unidade (exceto admin) | RN-011 | 403 se tentar baixar de outra unidade |
| **T023** | Testes `tests/test_views.py`: download sucesso, download não concluído, preview, permissões | RN-011, AC-008, AC-012 | Endpoints funcionando com auth |

---

## Fase 5: Frontend - Integração Real

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T024** | Atualizar `relatorios_screen.dart`: `_generateReport()` faz POST → polling `GET /relatorios/{id}/` a cada 2s até `status=concluido` ou `erro` | RN-001, AC-007 | UI mostra progress bar real (baseado em `total_registros`) |
| **T025** | Exibir notificação/ SnackBar quando relatório concluído; habilitar botão "Download PDF" | RN-012, AC-007 | UX fluida: gerar → aguardar → notificação → download |
| **T026** | Botão "Download PDF" chama `GET /relatorios/{id}/download/` → `launchUrl` ou `open_file` | RN-011, AC-008 | PDF abre no visualizador do SO / navegador |
| **T027** | Tela "Histórico de Relatórios" (aba na lista): tabela com tipo, formato, status, data, download, filtros por tipo/status/data | RN-010, AC-012 | Lista paginada, filtros funcionando |
| **T028** | Integração `FiltroSalvo`: botão "Salvar Filtros Atuais" → modal nome/descrição → POST `/filtros/`; dropdown "Meus Filtros" pré-preenche UI | RN-008, AC-010 | Filtro salvo reaplica todos os parâmetros corretamente |
| **T029** | Testes Flutter: widget tests tela relatórios, integração mock API | AC-007, AC-010 | `flutter test` passa |

---

## Fase 6: Validação Final + DoD

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T030** | Rodar suíte completa: `pytest backend/apps/relatorios/tests/ -v` | Todos testes passam |
| **T031** | Testar geração PDF dos 3 fixtures (XML 1, 2, 3 + XLSX) com filtros variados | PDFs abrem, totais batem, rastreabilidade presente |
| **T032** | Testar UC-001: paciente X + só OPME → PDF correto | AC-002 validado |
| **T033** | Testar UC-004: filtro salvo "OPME Glosado" → PDF idêntico | AC-010 validado |
| **T034** | Lint: `ruff check backend/apps/relatorios/` + `dart analyze` | Zero erros |
| **T035** | Atualizar `spec.md` se regras mudaram | Spec reflete código final |
| **T036** | Atualizar `openapi.yaml` (`drf-spectacular` build) | Diff limpo |
| **T037** | Marcar feature **Done** no controle de projeto | DoD completo |

---

## Estimativa de Esforço (Referência)

| Fase | Tasks | Estimativa |
|------|-------|------------|
| 1. Filter Engine | 6 | 1 dia |
| 2. PDF Renderer + Templates | 6 | 1.5 dias |
| 3. Celery Task | 7 | 1 dia |
| 4. Views | 4 | 0.5 dia |
| 5. Frontend | 6 | 1 dia |
| 6. Validação | 8 | 1 dia |
| **Total** | **37** | **~6 dias** |

---

## Dependências Externas (Adicionar ao projeto)

```toml
# pyproject.toml / requirements.txt
weasyprint = ">=60.0"
jinja2 = ">=3.1"
# Dockerfile: libcairo2 libpango-1.0-0 libgdk-pixbuf2.0-0 libffi-dev
```

---

## Arquivos a Criar/Modificar

```
backend/
├── apps/relatorios/
│   ├── filters.py              # NOVO - FilterEngine + FILTER_SCHEMAS
│   ├── pdf_renderer.py         # NOVO - PDFRenderer + build_context_*
│   ├── tasks.py                # NOVO - gerar_pdf_relatorio task
│   ├── views.py                # + download, preview actions
│   ├── templates/              # NOVO DIRETÓRIO
│   │   ├── base.html
│   │   ├── itens_glosados.html
│   │   ├── opme_procedimento.html
│   │   ├── glosa_motivo.html
│   │   ├── contas_medicas.html
│   │   ├── glosa_convenio_unidade.html
│   │   ├── recuperacao_glosa.html
│   │   ├── pagamentos.html
│   │   ├── itens_classificar.html
│   │   └── erros_importacao.html
│   └── tests/
│       ├── test_filters.py
│       ├── test_pdf_renderer.py
│       ├── test_tasks.py
│       └── test_views.py

frontend/
└── lib/features/relatorios/
    ├── presentation/screens/relatorios_screen.dart  # + polling, download, filtros salvos
    └── domain/repositories/relatorio_repository.dart  # + download, preview methods

docker/
└── Dockerfile.backend  # + libs sistema para WeasyPrint
```

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-001 (async) | T013-T018 | T019 |
| RN-002 (filtros dinâmicos) | T001-T005 | T006, T005 (preview) |
| RN-003 (filtros compostos) | T002, T003 | T006 |
| RN-004 (paginação) | T009 (template) | T012 |
| RN-005 (template por tipo) | T008-T011 | T012 |
| RN-006 (totais/subtotais) | T011 (`build_context`) | T012 (AC-005) |
| RN-007 (rastreabilidade) | T008 (base.html rodapé) | T012 (AC-006) |
| RN-008 (filtros salvos) | T028 | T033 (AC-010) |
| RN-009 (limites) | T014 (MAX_LINHAS) | T019 (AC-009) |
| RN-010 (histórico) | T020, T027 | T031 |
| RN-011 (download seguro) | T020 | T023 (AC-008) |
| RN-012 (notificação) | T018, T025 | T032 |