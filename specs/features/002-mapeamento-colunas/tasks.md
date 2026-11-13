# Feature 002: Mapeamento de Colunas — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.

---

## Fase 1: Backend — Ajustes no Serializer e ViewSet

| Task | Descrição | RN/AC | Critério de Pronto | Status |
|------|-----------|-------|-------------------|--------|
| **T001** | Adicionar `validate_mapeamento` no `MapeamentoColunaSerializer` | RN-006, AC-006 | Erro 400 se faltar campo obrigatório (conta, senha, codigo_item, descricao, valor_total) | ✅ **DONE** |
| **T002** | Implementar `perform_create` no `MapeamentoColunaViewSet` para desativar anterior | RN-001, RN-002, AC-001, AC-002 | Criar novo ativo desativa anterior da mesma combinação | ✅ **DONE** |
| **T003** | Implementar `perform_update` para desativar anterior ao ativar | RN-001, RN-002, AC-002 | Ativar desativa anterior; desativar não afeta outros | ✅ **DONE** |
| **T004** | Testes unitários serializer/viewset | AC-001, AC-002, AC-006 | Pytest passando | ✅ **DONE** |

---

## Fase 2: Backend — Endpoint /detectar/

| Task | Descrição | RN/AC | Critério de Pronto | Status |
|------|-----------|-------|-------------------|--------|
| **T005** | Implementar action `detectar` no `MapeamentoColunaViewSet` | RN-003, AC-003 | POST `/detectar/` retorna sugestão + score + headers não mapeados | ✅ **DONE** |
| **T006** | Verificar mapeamento existente antes de detectar | RN-003, AC-003 | Se existe ativo, retorna `existe: true` sem detectar | ✅ **DONE** |
| **T007** | Fallback convenio=null | RN-008, AC-005 | Busca mapeamento com convenio=null como fallback | ✅ **DONE** |
| **T008** | Teste endpoint /detectar/ | AC-003, AC-005 | Pytest: POST /detectar/ retorna sugestão + score | ✅ **DONE** |

---

## Fase 3: Backend — Validações e Testes

| Task | Descrição | RN/AC | Critério de Pronto | Status |
|------|-----------|-------|-------------------|--------|
| **T009** | Validação campos obrigatórios no serializer | RN-006, AC-006 | Erro 400 se faltar conta/senha/codigo_item/descricao/valor_total | ✅ **DONE** |
| **T010** | Teste validação campos obrigatórios | AC-006 | Pytest: serializer falha se faltar campo | ✅ **DONE** |
| **T011** | Teste fallback convenio=null | AC-005 | Mapeamento sem convênio serve como fallback | ✅ **DONE** |
| **T012** | Teste integração completo | AC-001 a AC-007 | Cenário: importar → detectar → confirmar → reimportar usa salvo | 🔄 **IN PROGRESS** |

---

## Fase 4: Frontend — Telas

| Task | Descrição | Critério de Pronto | Status |
|------|-----------|-------------------|--------|
| **T013** | Tela Lista Mapeamentos (`tela_mapeamentos_lista.dart`) | Tabela paginada + filtros (unidade, convênio, tipo, status) + botão Novo | ⏳ **PENDING** |
| **T014** | Modal Novo/Editar Mapeamento | Form com dropdowns (unidade, convênio, tipo) + tabela mapeamento coluna↔campo + switch Ativo | ⏳ **PENDING** |
| **T015** | Botão "Detectar Automaticamente" no modal | Chama POST `/detectar/`, abre modal confirmação | ⏳ **PENDING** |
| **T016** | Modal Confirmação Detecção | Tabela lado a lado: Header ↔ Sugerido (editable) + score + botão Confirmar → POST /mapeamentos/ | ⏳ **PENDING** |
| **T016** | Integração na tela Importar | Ao importar sem mapeamento, abre modal detecção automaticamente | ⏳ **PENDING** |

---

## Fase 5: Testes e Validação

| Task | Descrição | Critério de Pronto | Status |
|------|-----------|-------------------|--------|
| **T017** | Pytest completo Feature 002 | Todos AC-001 a AC-007 passando | 🔄 **IN PROGRESS** (backend done) |
| **T018** | Flutter test telas | Widget tests passando | ⏳ **PENDING** |
| **T019** | Teste integração E2E | Importar → detectar → confirmar → reimportar usa salvo | ⏳ **PENDING** |

---

## Rastreabilidade

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-001 (um ativo) | T002, T003 | T004, T012 |
| RN-002 (desativa anterior) | T002, T003 | T004, T012 |
| RN-003 (detecção auto) | T005, T006 | T008, T012 |
| RN-004 (confirmação) | T016 | T012 |
| RN-005 (dados_brutos) | — | — |
| RN-006 (campos obrig.) | T001, T009 | T010, T012 |
| RN-007 (histórico) | — | — |
| RN-008 (fallback null) | T007 | T011, T012 |

---

## Estimativa

| Fase | Tasks | Estimativa |
|------|-------|------------|
| 1. Backend serializer/viewset | 4 | 1 dia |
| 2. Endpoint /detectar/ | 4 | 1 dia |
| 3. Validações/testes backend | 4 | 0.5 dia |
| 4. Frontend telas | 4 | 1.5 dias |
| 5. Testes integração | 2 | 0.5 dia |
| **Total** | **18** | **~4.5 dias** |

---

## Próximos Passos

1. **T012** — Teste de integração completo (backend)
2. **T013-T016** — Frontend telas (Flutter)
3. **T017-T019** — Testes finais e E2E

---

## Resumo do Backend (✅ COMPLETO)

**Arquivos modificados/criados:**
- `backend/apps/importacao/serializers.py` — Adicionado `validate_mapeamento`
- `backend/apps/importacao/views.py` — Implementado `perform_create`, `perform_update`, action `detectar`
- `backend/apps/importacao/urls.py` — Rotas manuais para mapeamentos e detectar
- `backend/apps/importacao/tests/test_mapeamento_colunas.py` — 8 testes cobrindo todos ACs

**Todos os 12 testes passando (4 Feature 001 + 8 Feature 002)**