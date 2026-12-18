# SPEC: Importação de Catálogo Servir para Classificação OPME (`import-servir-catalogo`)

- **Status:** `CLOSED`
- **Data:** `2026-11-29`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** `Backend (Django 6.1 / DRF / PostgreSQL 16)` — management command + serviços de classificação

## 1. Contexto & Objetivo

- **Problema:** O motor híbrido de classificação OPME usa 4 camadas. As camadas 2 (match exato por código TUSS via `RegraClassificacao`) e 3 (match fuzzy por descrição via `SimilarityEngine`/`CatalogoOPME`) precisam ser populadas com o catálogo Servir (CSV com ~126.000 itens: código TUSS, descrição, tipo, valor) para permitir classificação determinística em massa dos itens de contas importados.

- **Escopo IN:**
  - Management command `python manage.py import_servir_catalogo <arquivo.csv>`.
  - População de `RegraClassificacao` (Camada 2 — `dicionario_dinamico`, `CODIGO_EXATO`).
  - População de `CatalogoOPME` (Camada 3 — similarity).
  - Mapeamento de tipos CSV → `TipoItem`/`CatalogoOPME.tipo`.
  - Validação/limpeza, `--dry-run`, idempotência (upsert), performance (bulk em lotes).
  - Suíte TDD para AC-01..AC-05.

- **Escopo OUT:**
  - Alterar o motor de classificação (camadas 1 e 4) ou os serviços existentes.
  - Alterar models existentes (sem migrations novas além do necessário).
  - Rodar importação em produção automaticamente (fica a cargo do operador).

## 2. Modelos de Domínio & Persistência

### 2.1 Mapeamento de tipos (divergência real corrigida)

| CSV `tipo` | `RegraClassificacao.tipo_resultado` (TipoItem) | `CatalogoOPME.tipo` | Observação |
| :--- | :--- | :--- | :--- |
| `opme` | `OPME` | `opme` | ✅ |
| `material_comum` / `material` | `MATERIAL_COMUM` | `material_comum` | ✅ |
| `medicamento` / `med` | `MEDICAMENTO` | `medicamento` | ✅ |
| `taxa_diaria` / `taxa` | `TAXA_DIARIA` | *(não suportado)* | ✅ em `RegraClassificacao`; **skip/log** em `CatalogoOPME` |
| `agregado_mat_med_opme` | `AGREGADO_MAT_MED_OPME` | *(não suportado)* | ✅ em `RegraClassificacao`; **skip/log** em `CatalogoOPME` |
| demais | `OUTRO` | *(não suportado)* | ✅ em `RegraClassificacao`; **skip/log** em `CatalogoOPME` |

> **Nota de arquitetura:** `CatalogoOPME.tipo` (models.py:161-170) só aceita `opme`, `material_comum`, `material`, `medicamento`. Tipos `taxa_diaria`/`agregado_mat_med_opme`/`outro` não são gravados em `CatalogoOPME` — são **logados e ignorados** nessa tabela (mas persistem normalmente em `RegraClassificacao`, cujo `tipo_resultado` usa `TipoItem.choices` completos).

### 2.2 Upsert

| Tabela | Chave de upsert | Campos gravados |
| :--- | :--- | :--- |
| `RegraClassificacao` | `(padrao=codigo, tipo_regra=CODIGO_EXATO, origem_regra='dicionario_usuario', dicionario_dinamico=True)` | `tipo_resultado`, `prioridade=100`, `ativo=True`, `descricao` |
| `CatalogoOPME` | `(codigo_tuss)` | `descricao`, `tipo`, `ativo=True`, `vigencia_inicio=hoje`, `palavras_chave=[]` |

- **Sem migrations destrutivas.** Os índices requeridos (`RNF-03`) já existem em `models.py`.

## 3. Contratos de API & Interfaces

### `python manage.py import_servir_catalogo <arquivo.csv>`
- **Argumentos posicionais:** `arquivo.csv` — caminho do CSV.
- **Parâmetros obrigatórios:**
  - `--codigo-col` — nome da coluna do código TUSS.
  - `--desc-col` — nome da coluna da descrição.
  - `--tipo-col` — nome da coluna do tipo.
- **Parâmetros opcionais:**
  - `--valor-col` — coluna do valor (usado só para log/validação).
  - `--batch-size` — default `1000`.
  - `--dry-run` — apenas reporta contadores, não persiste.
- **Encoding:** auto-detect via `chardet`; fallback `utf-8` → `latin-1`.

### Saída (stdout)
- Contadores: `linhas_lidas`, `linhas_ok`, `linhas_erro`, `regras_criadas`, `regras_atualizadas`, `catalogo_criados`, `catalogo_atualizados`, `skipped_sem_codigo`, `skipped_tipo_nao_suportado_catalogo`, `tempo_segundos`.
- `--dry-run` imprime os mesmos contadores previstos **sem gravar no banco**.

## 4. Regras de Negócio & Invariantes

- `INV-01` (**Skip linha sem código):** linhas com `codigo_tuss` vazio são contabilizadas e ignoradas.
- `INV-02` (**Valor monetário BR):** `--valor-col`, quando presente, é parseado `1.234,56 → Decimal`; erro não interrompe a linha (apenas log).
- `INV-03` (**Idempotência):** rodar 2x o mesmo CSV produz `counts` idênticos (upsert, nunca duplicado).
- `INV-04` (**Transação atômica por lote):** cada lote de `--batch-size` roda em `transaction.atomic()`; falha reverte apenas o lote.
- `INV-05` (**Precisão dos tipos):** `RegraClassificacao` aceita todos os tipos do CSV; `CatalogoOPME` aceita apenas os 4 suportados (demais são skip+log).
- `INV-06` (**Performance):** 126k linhas em `< 5 min`, usando `bulk_create` + `bulk_update` em lotes; memória `< 200 MB`.
- `INV-07` (**Cache):** ao final, chama `SimilarityEngine.invalidate_cache()` (RNF-04).

## 5. Conformidade LGPD & Segurança (Zero-Trust)

- `PII: NONE` — dados são de catálogo de materiais (código TUSS, descrição, tipo, valor), sem dados pessoais de paciente.
- **Sem campos sensíveis** em logs; valores monetários são tratados como `Decimal` (sem `float`).

## 6. Edge Cases & Modos de Falha

- `EC-01` (**Encoding inesperado):** `chardet` detecta; fallback `utf-8` → `latin-1`; linhas ilegíveis são contadas como erro.
- `EC-02` (**Tipo não mapeado):** vira `OUTRO` em `RegraClassificacao` e é logado como warning; em `CatalogoOPME` é skip+log.
- `EC-03` (**Código duplicado no CSV):** upsert (2ª ocorrência atualiza).
- `EC-04` (**Arquivo inexistente/ilegível):** comando falha com mensagem clara e exit != 0.
- `EC-05` (**`--dry-run`):** não persiste; `objects.count()` inalterado.
- `EC-06` (**Concorrência import vs classificação):** lote atômico evita estado parcial; `bulk_update`/`bulk_create` não travam leituras.

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

### `AC-01`: Importação completa e mapeamento de tipos
- **Test Target:** `backend/apps/catalogo/tests/test_import_servir_catalogo.py`
- **Given** um CSV sintético com linhas de todos os tipos (opme, material_comum, material, medicamento, taxa_diaria, agregado_mat_med_opme, outro) e uma linha sem código
- **When** `import_servir_catalogo` é executado (não dry-run)
- **Then** `RegraClassificacao` é criada para todas as linhas com tipo (contando `taxa_diaria`/`agregado`/`outro`); `CatalogoOPME` é criado **apenas** para os 4 tipos suportados; linha sem código é skipped; `prioridade=100`, `dicionario_dinamico=True`, `origem_regra='dicionario_usuario'`

### `AC-02`: Match exato (Camada 2) funciona
- **Test Target:** `backend/apps/catalogo/tests/test_import_servir_catalogo.py`
- **Given** um `ItemConta` com `codigo_item='40901012'` e `tipo_item='outro'` e o catálogo importado com esse código
- **When** `aplicar_regras_dicionario(queryset)` é chamado
- **Then** o item é atualizado para `tipo_item='opme'`, `classificacao_origem='dicionario_usuario'`, `classificacao_score=100`

### `AC-03`: Match fuzzy (Camada 3) funciona
- **Test Target:** `backend/apps/catalogo/tests/test_import_servir_catalogo.py`
- **Given** `CatalogoOPME` populado com o catálogo Servir
- **When** `SimilarityEngine().comparar("PROTESE DE QUADRIL CIMENTADA TITANIO", top_k=3)` é chamado
- **Then** retorna um match com `score >= 85.0` e `tipo == 'opme'` para o código esperado do CSV

### `AC-04`: Dry-run não persiste
- **Test Target:** `backend/apps/catalogo/tests/test_import_servir_catalogo.py`
- **Given** o mesmo CSV
- **When** `import_servir_catalogo --dry-run` é executado
- **Then** reporta contadores corretos e `RegraClassificacao.objects.count()` e `CatalogoOPME.objects.count()` permanecem inalterados

### `AC-05`: Idempotência
- **Test Target:** `backend/apps/catalogo/tests/test_import_servir_catalogo.py`
- **Given** o CSV já importado uma vez
- **When** o comando é executado uma segunda vez
- **Then** os `counts` de `RegraClassificacao` e `CatalogoOPME` permanecem idênticos (upsert, sem duplicatas)