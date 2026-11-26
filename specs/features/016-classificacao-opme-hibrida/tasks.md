# Feature 016: Classificação de OPME — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.

---

## Fase 1: Dicionário Dinâmico (Camada 2)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T016-01** | Criar `apps/catalogo/services/dicionario_dinamico.py` com `registrar_regra_dicionario()` (upsert `RegraClassificacao` `origem_regra='dicionario_usuario'` + `ClassificacaoAprendida`, `transaction.atomic` + `select_for_update`) | RN-016-02, AC-016-02 | Cria regra + aprendida; upsert/incremento idempotente; Não-OPME → `bloqueio_falso_positivo=True` |
| **T016-02** | Criar `aplicar_regras()` (Camada 2 — consulta regras por owner/scope; match por código exato ou descrição normalizada; aplica score 100 com precedência sobre determinística) | RN-016-01/05, AC-016-01/02 | Match por código/descrição aplica `tipo_item` score 100; sem match → `False` |
| **T016-03** | Testes unitários do serviço `dicionario_dinamico.py` | RN-016-01/02/05 | Cobertura 100% de `registrar_regra_dicionario` e `aplicar_regras` |

---

## Fase 2: Endpoints do Dicionário

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T016-04** | Criar `GET /api/v1/catalogo/dicionario/` (lista regras do dicionário por `owner`; filtros `scope`/`q`) | RN-016-06, AC-016-06 | Lista apenas regras do owner autenticado |
| **T016-05** | Criar `POST /api/v1/catalogo/dicionario/` (`{codigo_item, descricao_normalizada, tipo_item, scope}`; duplicado → `409`; sem código/descrição → `422`) | RN-016-03, AC-016-03 | Cadastro cria regra; combinação repetida → `409` |
| **T016-06** | Testes dos endpoints do dicionário | RN-016-03/06, AC-016-03/06 | `test_dicionario_endpoint` e `test_isolamento_owner` passam |

---

## Fase 3: Hook de Persistência no Categoria + OPME-first

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T016-07** | Integrar hook `registrar_regra_dicionario` no endpoint `POST /contas/{id}/itens/{item_id}/categoria/` (Feature 012) — fecha o ciclo | RN-016-02, AC-016-02 | Correção manual persiste regra; reaplicada em contas atuais/próximas importações |
| **T016-08** | Implementar ordenação default OPME-first nas listagens de contas/itens (queryset `opme_first` + flag `eh_opme` no serializer) | RN-016-04, AC-016-04 | Itens OPME em primeiro lugar ao abrir a página; toggle alterna para demais itens |
| **T016-09** | Testes do hook + OPME-first | RN-016-02/04, AC-016-02/04 | `test_hook_categoria` e `test_opme_first` passam |

---

## Fase 4: Testes TDD (Completude)

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T016-10** | Teste Camada 1 determinística/XML (tabela TISS OPME e palavra-chave) | RN-016-01, AC-016-01 | Item TISS OPME classificado score 100 origem `catalogo` |
| **T016-11** | Teste de reaplicação em importação futura | RN-016-02, AC-016-02 | Novo XML com mesmo código/descrição classificado conforme dicionário |
| **T016-12** | Teste de falso-positivo (Não-OPME com forte similaridade a OPME) | RN-016-05, AC-016-05 | `bloqueio_falso_positivo=True` prevalece em contas futuras |
| **T016-13** | Teste de corrida/atomicidade (`select_for_update` sob concorrência) | RN-016-02 | Inserções concorrentes não duplicam regras |

---

## Fase 5: Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T016-14** | Lint `ruff check apps/catalogo apps/contas` + `dart analyze` | Zero erros |
| **T016-15** | Atualizar `openapi.yaml` (endpoints do dicionário) | Diff limpo |
| **T016-16** | Testes E2E de aceite | AC-016-01 a 06 verdes |

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-016-01 (Motor híbrido) | T016-02, T016-10 | `test_dicionario_aplicar`, `test_dicionario_registrar` |
| RN-016-02 (Fechamento do ciclo) | T016-01, T016-07, T016-11, T016-13 | `test_dicionario_registrar`, `test_hook_categoria` |
| RN-016-03 (Cadastro manual do dicionário) | T016-05 | `test_dicionario_endpoint` |
| RN-016-04 (OPME-first) | T016-08 | `test_opme_first` |
| RN-016-05 (Confiança da regra) | T016-02, T016-12 | `test_dicionario_aplicar` |
| RN-016-06 (Isolamento por owner) | T016-04, T016-06 | `test_isolamento_owner` |

---

## Arquivos a Criar/Modificar

```
backend/apps/catalogo/
├── services/__init__.py
├── services/dicionario_dinamico.py   # NOVO
├── views.py                           # MODIFICAR (DicionarioViewSet + flag eh_opme)
├── serializers.py                     # MODIFICAR (DicionarioSerializer, eh_opme)
├── urls.py                            # MODIFICAR (rota dicionario)
├── models.py                          # MODIFICAR (se preciso: origem_regra, owner, scope)
├── migrations/                        # MODIFICAR (nova migration, se AddField)
└── tests/
    ├── test_dicionario_registrar.py   # NOVO
    ├── test_dicionario_aplicar.py     # NOVO
    ├── test_dicionario_endpoint.py    # NOVO
    ├── test_isolamento_owner.py       # NOVO

backend/apps/contas/
├── views.py                           # MODIFICAR (hook registrar_regra_dicionario no set_categoria)
├── models.py                          # MODIFICAR (QuerySet opme_first + flag eh_opme)
└── tests/
    ├── test_hook_categoria.py         # NOVO
    ├── test_opme_first.py             # NOVO
```