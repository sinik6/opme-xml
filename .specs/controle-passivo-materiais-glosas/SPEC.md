# SPEC: Controle Passivo de Materiais & Glosas — Contrato de 5 Campos (`controle-passivo-materiais-glosas`)

- **Status:** `CLOSED`
- **Data:** `2026-11-29`
- **Fechada em:** `2026-12-18`
- **Arquitetura Alvo:** `Backend (Django 6.1 / DRF) + Frontend Flutter (listagem/exportação)`

## 1. Contexto & Objetivo

- **Problema:** O módulo de glosas ainda expõe conceitos e campos de **auditoria/recurso ativo** (status de workflow, justificativa, valor recuperado, trilha de auditoria). A nova direção de produto migra o módulo para **Controle Passivo de Materiais e Geração de Relatórios**: exibir/exportar apenas 5 informações por item — `codigo_item`, `nome_item`, `valor`, `codigo_glosa`, `valor_glosa` — e remover da UI e da serialização tudo que caracterize "auditoria/contestação/recurso".

- **Regra de Ouro (Preservação de Arquitetura):** NÃO reescrever/alterar estruturalmente o restante do sistema (auth, ingestão/parse XML, pacientes, convênios, guias, dashboard base, infra, layouts globais). Apenas **adaptar** o consumo/exibição de dados, removendo ações/campos de auditoria.

- **Escopo IN:**
  - Remover da API/serializers de leitura os campos de workflow de recurso (sem migrations destrutivas — basta omitir da serialização): não expor `justificativa`, `justificativa_operadora`, `status` de recurso, `valor_recuperado`, `data_recurso`, `data_resposta`, `usuario_responsavel`, `anexos`, `history`/trilha de auditoria.
  - Desativar actions de mutação/tramitação de recurso já inexistentes e garantir que nenhum endpoint de auditoria seja exposto.
  - Prover serializer de **consulta de materiais & glosas** com o contrato estrito de 5 campos + totais (`valor`, `valor_glosa`, e derivado `valor_liquido`).
  - Suporte a filtros (material por código/nome; glosa por `codigo_glosa`; status financeiro `com_glosa`/`sem_glosa`), mantendo filtros contextuais já existentes (período, convênio/operadora, guia, paciente/unidade).
  - Prover exportação (`xlsx`/`csv`) com exatamente as 5 colunas + linha de totais no `.xlsx`, respeitando os mesmos filtros da tela.

- **Escopo OUT:**
  - Reverter/editar dados legados no banco via migrations destrutivas (colunas permanecem; apenas omitidas da serialização).
  - Implementar trilha de auditoria / endpoint `/historico/`.
  - Alterar auth, parse, infra e demais módulos não relacionados.
  - Frente de animações do frontend (spec separada).

## 2. Modelos de Domínio & Persistência

Sem alterações de esquema. Contrato montado por agregação/leitura sobre dados existentes:

| Entidade de origem | Campo consumido | Mapeia para | Regra |
| :--- | :--- | :--- | :--- |
| `contas.ItemConta` | `codigo_item` | `codigo_item` | código do material/OPME |
| `contas.ItemConta` | `descricao` | `nome_item` | descrição conforme XML |
| `contas.ItemConta` | `valor_total` | `valor` | valor total cobrado |
| `glosas.Glosa` | `codigo_motivo` | `codigo_glosa` | código TISS da glosa (exibir `-`/`null` quando não glosado) |
| `glosas.Glosa` | `valor_glosado` | `valor_glosa` | `R$ 0,00` quando não glosado |

- **Nota de modelagem:** um `ItemConta` pode ter 0..n `Glosa`. Para o contrato estrito de 5 campos, a listagem é **por item**: se houver múltiplas glosas no mesmo item, agregar `valor_glosa = SUM(valor_glosado)` e `codigo_glosa` = código da glosa predominante (primeira por `-data_glosa`), ou manter uma linha por item+glosa se o produto exigir — decisão a registrar no AC-01.
- **Migração:** nenhuma (leitura/omissão apenas).

## 3. Contratos de API & Interfaces

### `GET /api/v1/glosas/materiais/`
- **Auth / RBAC:** `IsAuthenticated` + `IsFaturamentoOuAdminOrReadOnly` (leitura para `CONSULTA`; escopo por unidade).
- **Query Params (compatíveis com filtros da tela):**
  - `q` — busca por `codigo_item` ou `descricao` (material).
  - `codigo_glosa` — filtro por código TISS de glosa.
  - `status_glosa` — `com_glosa` | `sem_glosa` (derivado de `valor_glosado > 0`).
  - `unidade`, `convenio`, `data_inicio`, `data_fim`, `conta`/`guia`, `page`, `page_size`.
- **Response `200 OK`:**
  ```json
  {
    "totais": { "valor": 18500.00, "valor_glosa": 1200.00, "valor_liquido": 17300.00 },
    "count": 2,
    "items": [
      {
        "codigo_item": "70201054",
        "nome_item": "PROTESE DE QUADRIL NAO CIMENTADA",
        "valor": 15000.00,
        "codigo_glosa": "1702",
        "valor_glosa": 1200.00
      }
    ]
  }
  ```
- **Erros:** `401` não autenticado; `404` recurso inexistente; `403` unidade fora do escopo.

### `GET /api/v1/glosas/materiais/exportar/`
- **Auth / RBAC:** `IsAuthenticated` + `IsFaturamentoOuAdminOrReadOnly` (leitura; escopo por unidade).
- **Query Params:** mesmos da listagem.
- **Responses:**
  - `200 OK` com `Content-Type` adequado (`application/vnd.openxmlformats-officedocument.spreadsheetml.sheet` para `.xlsx`, `text/csv; charset=utf-8` para `.csv`) e `Content-Disposition` com extensão.
  - `.xlsx`: exatamente 5 colunas (`Código do Item`, `Nome do Item`, `Valor`, `Código da Glosa`, `Valor Glosa`) + linha final de totais para `Valor` e `Valor Glosa`.
  - `.csv`: as mesmas 5 colunas, `;` como separador, UTF-8 BOM.
- **Formato:** query param `formato` (`xlsx`|`csv`), default `xlsx`.

## 4. Regras de Negócio & Invariantes

- `INV-01` (**Contrato estrito de 5 campos):** nenhum campo de auditoria/recurso aparece na listagem nem na exportação.
- `INV-02` (**Sem campos de auditoria na serialização):** `GlosaSerializer`/`GlosaListSerializer` e a nova listagem não expõem `justificativa*`, `status` de recurso, `valor_recuperado`, `data_recurso`, `data_resposta`, `usuario_responsavel`, `anexos`, `history`.
- `INV-03` (**Precisão monetária):** `valor`, `valor_glosa`, `valor_liquido` sempre `Decimal` → string serializada (nunca `float`/`double`) (`CONST-001`).
- `INV-04` (**Nulos):** item sem glosa → `codigo_glosa = null` e `valor_glosa = 0.00`.
- `INV-05` (**Anti-BOLA/IDOR):** listagem e exportação respeitam `get_queryset()` escopado por `user.unidades`.
- `INV-06` (**Totais consistentes):** `valor_liquido = valor - valor_glosa`; totais calculados por agregação SQL (`Sum`/`Coalesce`), não em Python linha a linha para volumes grandes.

## 5. Conformidade LGPD & Segurança (Zero-Trust)

- **PII/PHI:** o contrato de 5 campos não expõe dados de paciente (apenas código/nome do material, valores e código de glosa). `PII: NONE`.
- **Base Legal (LGPD Art. 7º, II/IX e Art. 11, II, 'a'/'f'):** execução de obrigação regulatória ANS/TISS e faturamento hospitalar.
- **Mitigação OWASP (BOLA/IDOR):** escopo por `user.unidades` tanto na leitura quanto na exportação; `q` filtrado (sem injeção — ORM).
- **Sem migrations destrutivas:** colunas legadas permanecem no banco, mas não são serializadas (redução de superfície de exposição sem risco de perda de dados).

## 6. Edge Cases & Modos de Falha

- `EC-01` (**Item sem glosa):** `codigo_glosa = null`, `valor_glosa = 0.00`; aparece na exportação com `-`.
- `EC-02` (**Item com múltiplas glosas):** agregar `valor_glosa` por `SUM`; `codigo_glosa` predominante; documentar e testar a regra.
- `EC-03` (**Filtros combinados):** `status_glosa` (com/sem) funciona em conjunto com `q`, `codigo_glosa`, `convenio`, `data_*`.
- `EC-04` (**Exportação vazia):** retorna cabeçalho das 5 colunas + linha de totais zerados; nunca quebra com dataset vazio.
- `EC-05` (**Concorrência/volumetria):** totais por agregação SQL; exportação assíncrona se `MAX_LINHAS` excedido (reuso do padrão de `relatorios/exporters`).

## 7. Critérios de Aceite & Matriz TDD (Gherkin)

### `AC-01`: Contrato estrito de 5 campos na listagem
- **Test Target:** `backend/apps/glosas/tests/test_materiais_contrato.py`
- **Given** um usuário `administrador` autenticado, `ItemConta` com e sem glosa e um item com múltiplas glosas
- **When** ele executa `GET /api/v1/glosas/materiais/`
- **Then** cada item contém **exatamente** `codigo_item`, `nome_item`, `valor`, `codigo_glosa`, `valor_glosa`; item sem glosa tem `codigo_glosa = null` e `valor_glosa = 0.00`; e `totais.{valor,valor_glosa,valor_liquido}` conferem por agregação SQL

### `AC-02`: Ausência total de campos de auditoria na serialização
- **Test Target:** `backend/apps/glosas/tests/test_materiais_contrato.py`
- **Given** uma `Glosa` com `justificativa`, `valor_recuperado`, `data_recurso`, `data_resposta`, `usuario_responsavel`, `anexos` preenchidos
- **When** a listagem `materiais/` e os serializers `GlosaSerializer`/`GlosaListSerializer` são consultados
- **Then** nenhum desses campos aparece no payload JSON

### `AC-03`: Filtros de material, glosa e status financeiro
- **Test Target:** `backend/apps/glosas/tests/test_materiais_contrato.py`
- **Given** itens com códigos/nomes distintos, alguns glosados e outros não, e com códigos de glosa TISS distintos
- **When** `q` (código/nome), `codigo_glosa` e `status_glosa` (`com_glosa`/`sem_glosa`) são aplicados em conjunto com `convenio`/`data_*`
- **Then** o resultado reflete a interseção dos filtros e respeita o escopo de unidade

### `AC-04`: Exportação `.xlsx` e `.csv` com 5 colunas + totais
- **Test Target:** `backend/apps/glosas/tests/test_materiais_contrato.py`
- **Given** os mesmos dados de `AC-01` e filtros aplicados
- **When** `GET /api/v1/glosas/materiais/exportar/?formato=xlsx` e `?formato=csv` são chamados
- **Then** o `.xlsx` contém estritamente as 5 colunas + linha de totais de `Valor`/`Valor Glosa`; o `.csv` contém as 5 colunas separadas por `;` com UTF-8 BOM; ambos respeitam os filtros

### `AC-05`: Sem regressão — demais endpoints de glosas e fluxo de importação intactos
- **Test Target:** `backend/apps/glosas/tests/test_materiais_contrato.py` + suíte existente `apps/glosas/tests/`
- **Given** a suíte atual de glosas e o pipeline de importação
- **When** a suite completa de `apps/glosas` é executada
- **Then** não há novas falhas introduzidas por esta mudança (falhas pré-existentes de `analytics`/`pareto` documentadas e fora do escopo)