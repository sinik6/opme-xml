# Feature 017: Pagamentos — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.
> Escopo convênio único Serpram: regra de apresentação/filtragem, sem novo modelo.

---

## Fase 1: Serviço de Matriz de Competências

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|--------------------|
| **T017-01** | Criar `apps/pagamentos/services/matriz_competencias.py` com `convenio_padrao_serpram()` (lê `CONVENIO_PADRAO_SERRAM`, default `serpram`) | RN-017-05 | Retorna constante do convênio padrão; `env` sobrescreve default |
| **T017-02** | Implementar `montar_matriz_competencias()` — agrega por competência (mês/ano de `data_atendimento` via `ExtractYear/ExtractMonth`), volume faturado=pago (Count), glosas qtd/valor (Sum `valor_glosado`), ordem contínua crescente | RN-017-01/02/03/04 | Retorna `[{competencia, volume_faturado, volume_pago, qtd_glosas, valor_glosas}]`; `Decimal`, sem float; ordenado por mês/ano |
| **T017-03** | Testes unitários do serviço | RN-017-01 a 05, AC-017-01/03/04 | Cobertura dos casos de ordem, glosas e isolamento |

---

## Fase 2: Endpoint e Filtro de Convênio

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|--------------------|
| **T017-04** | Expor `GET /pagamentos/matriz-competencias/?convenio=serpram&unidade_id=<uuid>` via `@action` no `PagamentoViewSet` | RN-017-05, AC-017-02 | Rota registrada no router; responde lista da matriz |
| **T017-05** | Aplicar filtro de convênio (default Serpram) + validação de `unidade_id` obrigatório | RN-017-05, AC-017-02 | Sem `unidade_id` → `400 UNIDADE_OBRIGATORIA`; `convenio` ausente usa Serpram |
| **T017-06** | Testes de view/endpoint (filtro convênio, isolamento por unidade, validação de param) | RN-017-05, AC-017-02/03 | `test_matriz_competencias` cobre endpoint |

---

## Fase 3: Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|--------------------|
| **T017-07** | Lint `ruff check apps/pagamentos` | Zero erros |
| **T017-08** | Atualizar `openapi.yaml` (rota `matriz-competencias`) | Diff limpo |
| **T017-09** | Testes E2E de aceite | AC-017-01 a 04 verdes |

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-017-01 (Competência derivada) | T017-02 | `test_matriz_competencias` |
| RN-017-02 (Matriz cronológica contínua) | T017-02 | `test_matriz_competencias` |
| RN-017-03 (Volume faturado = pago) | T017-02 | `test_matriz_competencias` |
| RN-017-04 (Glosas por referência) | T017-02 | `test_matriz_competencias` |
| RN-017-05 (Escopo convênio único) | T017-01, T017-04, T017-05 | `test_matriz_competencias` |

---

## Arquivos a Criar/Modificar

```
backend/apps/pagamentos/
├── services/__init__.py
├── services/matriz_competencias.py   # NOVO (agregação + constante convênio)
├── views.py                          # MODIFICAR (action matriz-competencias)
├── urls.py                           # CONFERIR (rota via router @action)
├── settings.py                       # MODIFICAR (CONVENIO_PADRAO_SERRAM env)
└── tests/
    └── test_matriz_competencias.py   # NOVO
```

---

## Status: 📋 **Planejado — Aguardando Priorização**