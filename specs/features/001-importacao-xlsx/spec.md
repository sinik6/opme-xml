# Feature 001: Importação XLSX com Conferência de Totais

> **Status:** Concluída (Fechada em 2026-12-18).

## Contexto e Objetivo

Permitir que o usuário faça upload de arquivos XLSX de contas médicas (layout "confirmados-itens" do Palmas Medical e futuros layouts), processe-os em background com Celery, grave os dados normalizados no banco e apresente um **resumo de conferência** onde a soma dos valores do arquivo **bata exatamente** com a soma gravada no banco.

> **Princípio:** "Nada é perdido silenciosamente" (CONST-002) + "Todo número exibido tem rastreabilidade" (CONST-003) + "Conferência obrigatória" (CONST-007).

---

## Usuários e Permissões

| Perfil | Permissão |
|--------|-----------|
| **Administrador** | Importar, ver todas as importações, forçar reimportação |
| **Faturamento/Glosa** | Importar, ver importações da sua unidade, ver erros |
| **Consulta** | Apenas visualizar importações concluídas da sua unidade |

---

## Regras de Negócio

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-001** | **Hash impede duplicidade** | Ao receber arquivo, calcula SHA-256. Se já existe `ArquivoImportacao` com mesmo hash → retorna 409 com detalhes da importação anterior. Opção `?force=true` permite reimportar (auditado). |
| **RN-002** | **Unidade obrigatória no upload** | Todo upload exige `unidade_id` (header ou multipart). Valida se usuário tem acesso à unidade. |
| **RN-003** | **Convênio opcional no upload** | `convenio_id` pode vir no upload ou ser inferido pelo mapeamento/coluna. |
| **RN-004** | **Processamento assíncrono obrigatório** | Upload retorna 202 com `importacao_id`. Processamento real roda em task Celery. Progresso via polling `/importacoes/{id}` ou WebSocket. |
| **RN-005** | **Leitura em streaming (memória constante)** | Usar `openpyxl` com `read_only=True` ou `pandas` com `calamine`. **Nunca** carregar planilha inteira na memória. |
| **RN-006** | **Detecção automática de cabeçalho** | Primeira linha não vazia com ≥ 5 colunas preenchidas = cabeçalho. Ignorar linhas de total/subtotal (detectar por palavras-chave: "total", "subtotal", "soma"). |
| **RN-007** | **Mapeamento de colunas por perfil** | Se existe `MapeamentoColuna` ativo para (unidade, convenio, tipo=xlsx), usa ele. Senão, tenta detectar por similaridade de nomes e pede confirmação do usuário (tela de mapeamento). |
| **RN-008** | **Validação por linha** | Cada linha passa por: campos obrigatórios presentes, tipos corretos (data, decimal), códigos como texto. Falha → `LinhaImportacaoErro` com: linha, coluna, motivo, valor_encontrado. |
| **RN-009** | **Normalização** | - Datas: aceita dd/mm/aaaa, aaaa-mm-dd, serial Excel → `date`<br>- Valores: "1.234,56" / "1234.56" → `Decimal`<br>- Códigos: trim, preserva zeros à esquerda → `string`<br>- Descrição: `descricao_normalizada` = upper, sem acento, sem pontuação, espaços únicos |
| **RN-010** | **Classificação mínima na importação** | Aplica camadas 1 e 2 (catálogo + regra tabela/faixa). Camadas 3–5 e fila de revisão ficam para Feature 004. |
| **RN-011** | **Chave de linha para duplicidade** | `chave_linha = hash(conta + senha + codigo_item + quantidade + valor_total + ordem_repeticao)`. Se duplicada → marca `possivel_duplicidade=true` no `ItemConta`, **não remove**. |
| **RN-012** | **Conferência de totais (OBRIGATÓRIA)** | Ao final, calcula no banco:<br>- `soma_valor_processado` = Σ ItemConta.valor_total<br>- `soma_valor_liberado` = Σ ItemConta.valor_liberado (se coluna existe)<br>- `soma_valor_glosa` = Σ ItemConta.valor_glosado<br>Compara com totais lidos do arquivo (somados durante parsing).<br>**Se qualquer soma divergir > R$ 0,01 → status = `concluido_com_erros` + alerta no resumo.** |
| **RN-013** | **Validação cruzada: processado − liberado = glosa** | Para cada linha onde as 3 colunas existem: `valor_processado - valor_liberado` deve igualar `valor_glosa` (tolerância R$ 0,01). Falha → `LinhaImportacaoErro` + sinalizado no resumo. |
| **RN-014** | **Atualização de conta/guia existente** | Se (unidade, convenio, numero_conta, numero_guia) já existe → **atualiza** a `ContaMedica` e seus itens (soft delete itens antigos + recria), mantém histórico via `django-simple-history`. Não duplica. |
| **RN-015** | **Dados brutos preservados** | Colunas não mapeadas + linha original completa → `ItemConta.dados_brutos` (JSONB). **Nada se perde.** |
| **RN-016** | **Resumo de conferência estruturado** | Retorna JSON com: totais arquivo vs banco, contagem linhas (lidas, ok, erro, possivel_duplicidade, agregado_opme), divergências por tipo, tempo de processamento. |

---

## Fluxo Principal

```mermaid
sequenceDiagram
    actor User
    participant API
    participant Celery
    participant DB

    User->>API: POST /importacoes (multipart: file, unidade_id, convenio_id?)
    API->>API: Calcula SHA-256
    alt Hash já existe
        API-->>User: 409 {hash, importacao_anterior_id, mensagem}
    else Hash novo
        API->>DB: Cria ArquivoImportacao (status=recebido)
        API->>DB: Salva arquivo original (storage)
        API-->>User: 202 {importacao_id, status: "recebido"}
        API->>Celery: Envia task processar_xlsx(importacao_id)
        Celery->>DB: Atualiza status=processando
        loop Para cada lote de 1000 linhas
            Celery->>API: Lê linhas (streaming)
            Celery->>API: Mapeia, valida, normaliza
            Celery->>DB: Bulk create ItemConta + ContaMedica + Procedimento
            Celery->>DB: Erros → LinhaImportacaoErro
        end
        Celery->>DB: Calcula totais, conferência (RN-012, RN-013)
        Celery->>DB: Atualiza ArquivoImportacao (status, totais, linhas_ok, linhas_erro)
        Celery-->>User: (opcional) WebSocket progresso/conclusão
    end
```

---

## Casos de Borda e Erros

| Cenário | Comportamento Esperado |
|---------|------------------------|
| Arquivo vazio (0 linhas de dados) | Status `falhou`, erro "Arquivo sem dados válidos" |
| Cabeçalho não detectado | Status `falhou`, erro "Cabeçalho não encontrado", usuário deve mapear manualmente |
| Linha com valor não numérico em coluna de valor | Vai para `LinhaImportacaoErro`, processamento continua |
| Data inválida (ex.: 31/02/2026) | Vai para `LinhaImportacaoErro`, usa `null` na gravação |
| Código numérico lido como float (ex.: 88888882.0) | Converte para string "88888882" (remove .0) |
| Mesmo arquivo enviado 2x (sem force) | 409 com info da importação anterior |
| Mesmo arquivo com `?force=true` | Reimporta: soft-delete itens antigos, recria, auditoria registra |
| Conta/guia já existe em outro arquivo | Atualiza conta/itens existentes (RN-014), não duplica |
| Arquivo > 100k linhas | Continua funcionando (streaming + lotes), progresso reportado |
| Coluna de data ausente no arquivo | `data_utilizacao` = null; `data_referencia_importacao` = data upload (para filtros) |
| Linha "MAT/MED/OPME" (códigos 88888882/88888883) | `tipo_item = AGREGADO_MAT_MED_OPME`, sinalizado no resumo |

---

## Critérios de Aceite (Dado / Quando / Então)

> **Fixture:** `tests/fixtures/auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx` (491 linhas, Palmas Medical)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-001** | **Importação básica** | Dado o arquivo fixture, quando importado, então 491 linhas lidas, 0 na fila de erros, status `concluido` |
| **AC-002** | **Conferência: Valor Processado** | Então a soma de `valor_total` no banco = **R$ 478.391,86** (igual ao arquivo) |
| **AC-003** | **Conferência: Valor Liberado** | Então a soma de `valor_liberado` no banco = **R$ 80.679,85** (igual ao arquivo) |
| **AC-004** | **Conferência: Valor Glosa** | Então a soma de `valor_glosado` no banco = **R$ 397.712,01** (igual ao arquivo) |
| **AC-005** | **Regra processado − liberado = glosa** | Então a regra passa em **491 de 491 linhas** (tolerância R$ 0,01) |
| **AC-006** | **Possíveis duplicidades** | Então **114 linhas** marcadas como `possivel_duplicidade=true` (68 excedentes), nenhuma removida |
| **AC-007** | **Itens agregados OPME** | Então **20 linhas** com `tipo_item = AGREGADO_MAT_MED_OPME`, somando **R$ 363.620,90 de glosa** |
| **AC-008** | **Divergência código operadora/motivo** | Então **9 linhas** com divergência aparecem no resumo de conferência (campos multivalor "1705\|1702" e motivo 1705 com código 2111) |
| **AC-009** | **Divergência recuperada + mantida ≠ glosa** | Então **5 linhas** com divergência aparecem no resumo (diff pequenas, ex.: 21,45 vs 20,85) |
| **AC-010** | **Linhas sem RRG / sem justificativa** | Então **114 linhas** sem valor RRG e **313 sem justificativa** — apenas registradas, não erro |
| **AC-011** | **Reimportação mesmo arquivo (sem force)** | Dado o mesmo arquivo reenviado, então retorna **409** com hash e ID da importação anterior |
| **AC-012** | **Reimportação com force=true** | Dado o mesmo arquivo com `?force=true`, então reimporta, atualiza contas/itens, auditoria registra ação |
| **AC-013** | **Progresso visível** | Durante processamento, `GET /importacoes/{id}` retorna `progresso_percentual`, `linhas_processadas`, `status=processando` |
| **AC-014** | **Resumo de conferência completo** | `GET /importacoes/{id}/conferencia` retorna JSON com todos os totais, contagens, divergências listadas |
| **AC-015** | **Performance 20k linhas** | Importação de 20.000 linhas conclui em **< 5 minutos** com progresso reportado a cada ~1000 linhas |

---

## Dados de Teste (Fixtures)

| Arquivo | Descrição | Totais Esperados (Golden File) |
|---------|-----------|--------------------------------|
| `auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx` | Palmas Medical — confirmados-itens (491 linhas, 21 colunas) | `tests/fixtures/golden/confirmados-itens_totais.json` |

**golden/confirmados-itens_totais.json:**
```json
{
  "linhas_lidas": 491,
  "linhas_ok": 491,
  "linhas_erro": 0,
  "possivel_duplicidade": 114,
  "agregado_opme_linhas": 20,
  "agregado_opme_glosa_total": "363620.90",
  "soma_valor_processado": "478391.86",
  "soma_valor_liberado": "80679.85",
  "soma_valor_glosa": "397712.01",
  "regra_processado_menos_liberado_igual_glosa_ok": 491,
  "divergencias_codigo_operadora": 9,
  "divergencias_rrg_soma": 5,
  "linhas_sem_rrg": 114,
  "linhas_sem_justificativa": 313
}
```

---

## Fora de Escopo (Esta Feature)

- Interface de mapeamento de colunas (Feature 002)
- Classificação avançada camadas 3–5 + fila revisão (Feature 004)
- Importação XML (Feature 006)
- Abertura do agregado MAT/MED/OPME em itens (Feature 005)
- Autenticação/perfis (Feature 003 — base)

---

## Perguntas em Aberto

1. **Coluna "Atendimento" (número 6 dígitos):** Como converter para data? É `YYMMDD`? `DDMMYY`? Precisa de amostra com data conhecida para inferir.
2. **Coluna "Senha":** É o identificador do paciente (carteirinha)? Confirmar para LGPD (guardar hash, não valor direto).
3. **Valor unitário:** Não existe no arquivo. Calcular como `valor_total / quantidade` quando quantidade > 0?
4. **Convênio:** Não vem no arquivo. Virá no upload (usuário seleciona) ou inferido por mapeamento?