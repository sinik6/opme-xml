# Feature 003: Importação XML TISS — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.
> **Reutiliza 100% da infraestrutura do Feature 001** — apenas parser, task e endpoints específicos são novos.

---

## Fase 1: Parser XML TISS (Streaming + Validação + Normalização)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T001** | Criar `XMLParser` em `backend/apps/importacao/parsers/xml_parser.py` com `iterparse` streaming | RN-005 | Lê 4.121 itens do fixture 1 sem estourar memória (memória < 50MB constante) |
| **T002** | Implementar extração de contexto global (`cabecalhoDemonstrativo`, `dadosPrestador`) | RN-012 | Contexto tem: `demonstrativo_numero=5443639`, `operadora_nome="SERVIR PLANO DE SAUDE"`, `prestador_cnpj`, `prestador_cnes` |
| **T003** | Implementar parsing de `dadosProtocolo` → `relacaoGuias` → `detalhesGuia` com XPath + NS | RN-006 | Extrai todos os 4.121 itens do fixture 1; cada item tem conta, senha, paciente, procedimento, valores, data |
| **T004** | Implementar extração de `relacaoGlosa` (valorGlosa, tipoGlosa) — prioridade sobre cálculo | RN-011 | 9 itens com `motivo_glosa="2003"` e `valor_glosado` vindo do XML (não calculado) no fixture 1 |
| **T005** | Implementar normalização: datas ISO 8601, Decimal (ponto/vírgula), códigos (string preserva zeros), descrição_normalizada | RN-008 | Valores normalizados corretamente: `Decimal('136000')`, `date(2026,5,30)`, `'88888883'` (string) |
| **T006** | Implementar validação por item + geração de `ValidationError` (campos obrigatórios, tipos) | RN-007 | Item sem `valorProcessado` usa fallback `valorInformado`; item com `valorLiberado` ausente → 0; data inválida → erro + null |
| **T007** | Implementar classificação camadas 1-2: código agregado (88888882/83) → tabela (19/20) → código interno (0000*) → TUSS 8d | RN-009 | Fixture 1: 9 AGREGADO, 1.829 MEDICAMENTO (tabela 20), 1.317 MATERIAL_COMUM (tabela 19), 883 TAXA_DIARIA (8 dígitos), 83 OUTRO |
| **T008** | Implementar chave de item para duplicidade (hash conta+senha+codigo+qtd+valor+sequencialItem) | RN-010 | `possivel_duplicidade` detectada corretamente (0 no fixture 1, mas lógica testável) |
| **T009** | Implementar detecção de campos contextuais em cada item (protocolo, lote, demonstrativo, operadora, prestador) | RN-012 | Todo item tem: `protocolo`, `lote`, `data_protocolo`, `demonstrativo_numero`, `operadora_nome`, `prestador_cnpj`, etc. |
| **T010** | Exportar `XMLParser` em `parsers/__init__.py` | — | `from apps.importacao.parsers import XMLParser` funciona |

---

## Fase 2: Task Celery `processar_xml`

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T011** | Criar task `processar_xml(importacao_id)` em `tasks.py` (espelha `processar_xlsx`) | RN-004 | Task registrada no Celery, roda assincronamente |
| **T012** | Usar `XMLParser` + reutilizar helpers: `_get_or_create_conta`, `_get_or_create_procedimento`, `_criar_item_conta`, `_salvar_lote` | RN-004, RN-015 | Processa fixture 1: cria ContaMedica, Procedimento, ItemConta corretamente |
| **T013** | Implementar contadores de qualidade idênticos ao XLSX (agregado_opme, glosa, duplicidades, sem RRG, sem justificativa) | AC-006 a AC-010 | Contadores batem com golden files dos 3 fixtures |
| **T014** | Implementar conferência de totais final (RN-013) + status `concluido`/`concluido_com_erros`/`falhou` | RN-013, AC-002 a AC-005 | Fixture 1: processado=49825245.00, liberado=48124334.00, glosa=1688158.00; regra processado-liberado=glosa passa 4121/4121 |
| **T015** | Atualizar progresso a cada lote (1000 itens) em `ArquivoImportacao.linhas_ok/linhas_erro` | AC-015 | `GET /importacoes/{id}` retorna `progresso_percentual` durante processamento |

---

## Fase 3: Views / Endpoints — Detecção de Tipo + Detectar XML

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T016** | Adicionar `_detectar_tipo_arquivo(nome)` em `views.py` (`.xml` → `'xml'`, `.xlsx` → `'xlsx'`) | RN-001, RN-002 | Detecta corretamente pelos 3 fixtures + arquivo XLSX |
| **T017** | Modificar `ImportacaoUploadView.create` para salvar `tipo_arquivo` detectado e disparar task correta | RN-004, RN-001 | Upload `.xml` → `tipo_arquivo='xml'` + `processar_xml.delay`; Upload `.xlsx` → `tipo_arquivo='xlsx'` + `processar_xlsx.delay` |
| **T018** | Resposta do upload inclui `tipo_arquivo` | AC-017 | `202 {importacao_id, status, tipo_arquivo: "xml", message}` |
| **T019** | Implementar `MapeamentoColunaViewSet._detectar_xml_tiss()` — retorna mapeamento fixo TISS (score 1.0) | RN-006, AC-017 | `POST /mapeamentos/detectar/ {tipo_arquivo: "xml", unidade_id}` → `score: 1.0`, `mapeamento_sugerido` com 14 campos TISS, `campos_contexto` listados, `observacao` |
| **T020** | Busca mapeamento salvo para XML (se existir) antes de retornar fixo | RN-006 | Se `MapeamentoColuna(unidade, convenio, tipo=xml, ativo=True)` existe → retorna ele |

---

## Fase 4: Testes Automatizados (Pytest + Golden Files)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T021** | Criar `tests/fixtures/golden/tiss_1_totais.json`, `tiss_2_totais.json`, `tiss_3_totais.json` | AC-001 a AC-012 | 3 arquivos JSON com totais exatos (ver `spec.md`) |
| **T022** | Teste `test_parse_demonstrativo_servicos_1` — 4.121 itens, primeiros itens corretos | AC-001 | Passa: `len(items)==4121`, item 0 conta=3722700, valor=4278, tipo=TAXA_DIARIA |
| **T023** | Teste `test_parse_demonstrativo_servicos_2` — 3.966 itens, 0 agregado OPME | AC-011 | Passa: `len(items)==3966`, `agregado_opme == 0` |
| **T024** | Teste `test_parse_demonstrativo_servicos_3` — 932 itens, 5 agregado OPME com glosa | AC-012 | Passa: `len(items)==932`, `agregado_opme == 5`, todos com glosa > 0 |
| **T025** | Teste `test_itens_com_glosa_explicita` — tipoGlosa=2003 → motivo_glosa="2003", valor_glosado do XML | AC-008 | Passa: 9 itens com `motivo_glosa=="2003"`, `valor_glosado` igual ao XML |
| **T026** | Teste `test_classificacao_por_tabela` — tabela 20→MEDICAMENTO, 19→MATERIAL_COMUM, 8d→TAXA_DIARIA | AC-010 | Passa: contagens batem exatamente (1829, 1317, 883) |
| **T027** | Teste `test_valor_zero_valido` — itens com valor_total=0 não geram erro | AC-005 (borda) | Passa: itens com valor 0 processados sem erro |
| **T028** | Teste `test_campos_contexto_extraidos` — protocolo, lote, demonstrativo, operadora, prestador | AC-009 | Passa: todos 9 campos contextuais presentes no 1º item |
| **T029** | Teste `test_upload_xml_cria_importacao_tipo_xml` — integração completa upload XML | AC-001, AC-013 | Passa: 202, tipo_arquivo=xml, task processar_xml disparada |
| **T030** | Teste `test_upload_xlsx_cria_importacao_tipo_xlsx` — regressão XLSX ainda funciona | AC-011 (regressão) | Passa: 202, tipo_arquivo=xlsx, task processar_xlsx disparada |
| **T031** | Teste `test_detectar_xml_retorna_mapeamento_fixo` — endpoint detectar para XML | AC-017 | Passa: 200, score=1.0, mapeamento_sugerido tem 14 chaves TISS, campos_contexto listados |
| **T032** | Teste integração `test_conferencia_totais_batem_fixture_1` — AC-002 a AC-005 | AC-002 a AC-005 | Passa: somas batem, regra processado-liberado=glosa 4121/4121 |
| **T033** | Teste integração `test_conferencia_totais_batem_fixture_2` | AC-011 | Passa: fixture 2 totais batem |
| **T034** | Teste integração `test_conferencia_totais_batem_fixture_3` | AC-012 | Passa: fixture 3 totais batem, 5 agregado OPME |
| **T035** | Teste `test_duplicidade_hash_xml` — mesmo arquivo XML 2x → 409 | AC-013 | Passa: 2º upload mesmo XML → 409 com hash e ID anterior |
| **T036** | Teste `test_force_true_xml` — reimportação XML com force=true | AC-014 | Passa: force=true → reimporta, auditoria registra |

---

## Fase 5: Frontend Flutter (Ajustes Mínimos — Reutiliza Feature 001)

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T037** | `FilePicker` aceita `.xml` além de `.xlsx` (extensão permitida) | Selecionar arquivo XML abre e faz upload |
| **T038** | Tela "Importar Arquivo" mostra `tipo_arquivo` no card de progresso/resumo | "Arquivo XML recebido" / "Arquivo XLSX recebido" |
| **T039** | Tela "Lista Importações" — coluna/filtro `tipo_arquivo` (XML/XLSX) | Filtro dropdown funciona, mostra badge colorido |
| **T040** | Tela "Detalhe Importação" — conferência funciona idêntico para XML | Cards totais batem, aba divergências lista igual |

---

## Fase 6: Validação Final + DoD

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T041** | Rodar suíte completa: `pytest backend/apps/importacao/tests/ -v` | 22 testes passam (12 originais + 10 novos XML) |
| **T042** | Verificar `openapi.yaml` atualizado (`tipo_arquivo` no upload, detectar XML) | `drf-spectacular` gera spec correta, diff limpo |
| **T043** | Testar importação manual dos 3 fixtures via Flutter | Progresso visível, conferência bate, erros zero |
| **T044** | Lint: `ruff check backend/` + `dart analyze` | Zero erros |
| **T045** | Atualizar `spec.md` se alguma regra mudou durante implementação | Spec reflete código final |
| **T046** | Marcar feature como **Done** no controle de projeto | DoD completo (constitution.md seção 5) |

---

## Estimativa de Esforço (Referência)

| Fase | Tasks | Estimativa |
|------|-------|------------|
| 1. Parser XML | 10 | 1.5 dias |
| 2. Task Celery | 5 | 0.5 dia |
| 3. Views/Endpoints | 5 | 0.5 dia |
| 4. Testes + Golden Files | 15 | 1 dia |
| 5. Frontend Mínimo | 4 | 0.5 dia |
| 6. Validação | 6 | 0.5 dia |
| **Total** | **45** | **~4.5 dias** |

---

## Dependências Externas

- `lxml` (opcional, recomendado para performance) — `pip install lxml`
- Stack base Feature 001 já instalada: `celery`, `redis`, `openpyxl`, `django-filter`, `drf-spectacular`, `django-simple-history`

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-001 (hash duplicidade) | T016, T017 | T035, T036 |
| RN-004 (async Celery) | T011, T012 | T029, T043 |
| RN-005 (streaming iterparse) | T001 | T022 (memória constante implícita) |
| RN-006 (estrutura fixa TISS) | T002, T003, T019 | T022, T023, T024, T031 |
| RN-007 (validação item) | T006 | T027, T022 (sem erros) |
| RN-008 (normalização) | T005 | T022 (Decimal, date, string, normalizada) |
| RN-009 (classificação camadas 1-2) | T007 | T025, T026 |
| RN-010 (duplicidade) | T008 | (teste unitário separado) |
| RN-011 (glosa explícita) | T004 | T025 |
| RN-012 (campos contextuais) | T002, T009 | T028 |
| RN-013 (conferência totais) | T014 | T032, T033, T034 |
| RN-014 (validação cruzada) | T014 | T032 (AC-005) |
| RN-015 (atualiza conta) | T012 (herdado) | T036 |
| RN-016 (dados brutos) | T003, T012 | (verificar `dados_brutos` no ItemConta) |
| RN-017 (resumo compatível) | T014, T017 | T032 (formato igual XLSX) |

---

## Arquivos Criados/Modificados (Resumo)

```
backend/
├── apps/importacao/
│   ├── parsers/
│   │   ├── __init__.py              # + export XMLParser
│   │   ├── xlsx_parser.py           # (inalterado)
│   │   └── xml_parser.py            # NOVO — parser TISS streaming
│   ├── tasks.py                     # + processar_xml task
│   ├── views.py                     # + detectar tipo, detectar XML, task routing
│   ├── models.py                    # (inalterado — já suporta tipo_arquivo=xml)
│   ├── serializers.py               # (inalterado — já valida .xml)
│   └── tests/
│       ├── test_importacao_xml.py   # NOVO — 10 testes
│       ├── test_importacao_xlsx.py  # (inalterado)
│       └── test_mapeamento_colunas.py # (inalterado)
└── config/urls.py                   # (inalterado)

frontend/
└── lib/features/importacao/
    ├── tela_importar.dart           # + aceita .xml, mostra tipo_arquivo
    ├── tela_lista.dart              # + filtro/coluna tipo_arquivo
    └── tela_detalhe.dart            # (compatível — sem mudanças)

specs/features/003-importacao-xml/
├── spec.md                          # NOVO
├── plan.md                          # NOVO
└── tasks.md                         # NOVO (este arquivo)

tests/fixtures/golden/
├── tiss_1_totais.json               # NOVO
├── tiss_2_totais.json               # NOVO
└── tiss_3_totais.json               # NOVO
```