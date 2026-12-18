# Feature 003: Importação XML TISS (DEMONSTRATIVO_ANALISE_CONTA)

> **Status:** Concluída (Fechada em 2026-12-18).

## Contexto e Objetivo

Permitir que o usuário faça **upload de arquivos XML no padrão TISS** (DEMONSTRATIVO_ANALISE_CONTA v4.03.00) — o formato oficial da ANS para retorno de análise de contas —, processe-os em background com Celery, grave os dados normalizados no banco e apresente um **resumo de conferência** idêntico ao Feature 001, onde a soma dos valores do arquivo **bata exatamente** com a soma gravada no banco.

> **Princípio:** "Nada é perdido silenciosamente" (CONST-002) + "Todo número exibido tem rastreabilidade" (CONST-003) + "Conferência obrigatória" (CONST-007).
>
> **Reutilização:** Aproveita toda a infraestrutura do Feature 001 (models, tasks, views, conferência, erros, hash SHA-256, status, progresso). Apenas o **parser** é novo (`XMLParser`).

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
| **RN-001** | **Hash impede duplicidade** | Mesma regra do Feature 001: SHA-256 do arquivo. Se já existe → 409 com detalhes. `?force=true` permite reimportar (auditado). |
| **RN-002** | **Unidade obrigatória no upload** | `unidade_id` obrigatório. Valida acesso do usuário. |
| **RN-003** | **Convênio opcional no upload** | `convenio_id` pode vir no upload ou ser inferido. |
| **RN-004** | **Processamento assíncrono obrigatório** | Upload retorna 202 com `importacao_id`. Task Celery `processar_xml`. Progresso via polling. |
| **RN-005** | **Leitura em streaming (memória constante)** | Usar `xml.etree.ElementTree.iterparse` ou `lxml.etree.iterparse`. **Nunca** carregar XML inteiro na memória (arquivos podem ter 100k+ itens). |
| **RN-006** | **Estrutura TISS fixa — sem mapeamento de colunas** | XML TISS tem estrutura padronizada pela ANS. **Não usa `MapeamentoColuna`**. O parser conhece os paths XPath fixos. Endpoint `/mapeamentos/detectar` retorna mapeamento fixo (score 1.0) para XML. |
| **RN-007** | **Validação por item (detalhesGuia)** | Cada item passa por: campos obrigatórios (conta, senha, codigo_item, descricao, valor_total), tipos corretos (data, decimal), códigos como texto. Falha → `LinhaImportacaoErro` com: linha_origem, campo, motivo, valor_encontrado. |
| **RN-008** | **Normalização** | - Datas: ISO 8601 (`YYYY-MM-DD` ou `YYYY-MM-DDTHH:MM:SS`) → `date`<br>- Valores: string decimal (ponto ou vírgula) → `Decimal`<br>- Códigos: trim, preserva zeros à esquerda → `string`<br>- Descrição: `descricao_normalizada` = upper, sem acento, sem pontuação, espaços únicos |
| **RN-009** | **Classificação mínima na importação (camadas 1-2)** | Aplica: código agregado (88888882/83) → tabela (19=material, 20=medicamento) → código interno (0000*) → TUSS 8 dígitos. Camadas 3–5 e fila de revisão ficam para Feature 004. |
| **RN-010** | **Chave de item para duplicidade** | `chave_item = hash(conta + senha + codigo_item + quantidade + valor_total + sequencial_item)`. Se duplicada → marca `possivel_duplicidade=true` no `ItemConta`, **não remove**. |
| **RN-011** | **Glosa explícita do XML (relacaoGlosa)** | Se `<relacaoGlosa>` existe: extrai `valorGlosa` e `tipoGlosa`. **Prioridade sobre cálculo** `valor_processado - valor_liberado`. Salva em `ItemConta.motivo_glosa = tipoGlosa` e `valor_glosado = valorGlosa`. |
| **RN-012** | **Campos contextuais preservados (rastreabilidade total)** | Extrai e salva em cada item: `protocolo`, `lote`, `data_protocolo`, `demonstrativo_numero`, `demonstrativo_data`, `operadora_nome`, `operadora_cnpj`, `prestador_cnpj`, `prestador_cnes`. Disponíveis em `ItemConta.dados_brutos` e campos dedicados. |
| **RN-013** | **Conferência de totais (OBRIGATÓRIA — idêntico Feature 001)** | Ao final, calcula no banco:<br>- `soma_valor_processado` = Σ ItemConta.valor_total<br>- `soma_valor_liberado` = Σ ItemConta.valor_liberado<br>- `soma_valor_glosa` = Σ ItemConta.valor_glosado<br>Compara com totais somados durante parsing.<br>**Se qualquer soma divergir > R$ 0,01 → status = `concluido_com_erros` + alerta no resumo.** |
| **RN-014** | **Validação cruzada: processado − liberado = glosa** | Para cada item onde as 3 colunas existem: `valor_processado - valor_liberado` deve igualar `valor_glosado` (tolerância R$ 0,01). Falha → `LinhaImportacaoErro` + sinalizado no resumo. |
| **RN-015** | **Atualização de conta/guia existente** | Se (unidade, convenio, numero_conta, numero_guia) já existe → **atualiza** a `ContaMedica` e seus itens (soft delete itens antigos + recria), mantém histórico via `django-simple-history`. Não duplica. |
| **RN-016** | **Dados brutos preservados** | Elementos XML não mapeados + item original completo → `ItemConta.dados_brutos` (JSONB). **Nada se perde.** |
| **RN-017** | **Resumo de conferência estruturado (compatível Feature 001)** | Retorna JSON com: totais arquivo vs banco, contagem itens (lidos, ok, erro, possivel_duplicidade, agregado_opme), divergências por tipo, tempo de processamento. Mesmo contrato da API do Feature 001. |

---

## Fluxo Principal

```mermaid
sequenceDiagram
    actor User
    participant API
    participant Celery
    participant DB

    User->>API: POST /importacoes (multipart: file.xml, unidade_id, convenio_id?)
    API->>API: Calcula SHA-256
    alt Hash já existe
        API-->>User: 409 {hash, importacao_anterior_id, mensagem}
    else Hash novo
        API->>DB: Cria ArquivoImportacao (status=recebido, tipo_arquivo=xml)
        API->>DB: Salva arquivo original (storage)
        API-->>User: 202 {importacao_id, status: "recebido", tipo_arquivo: "xml"}
        API->>Celery: Envia task processar_xml(importacao_id)
        Celery->>DB: Atualiza status=processando
        loop Para cada lote de 1000 itens (streaming iterparse)
            Celery->>API: Lê itens (XMLParser)
            Celery->>API: Valida, normaliza, classifica
            Celery->>DB: Bulk create ItemConta + ContaMedica + Procedimento
            Celery->>DB: Erros → LinhaImportacaoErro
        end
        Celery->>DB: Calcula totais, conferência (RN-013, RN-014)
        Celery->>DB: Atualiza ArquivoImportacao (status, totais, contadores)
        Celery-->>User: (opcional) WebSocket progresso/conclusão
    end
```

---

## Casos de Borda e Erros

| Cenário | Comportamento Esperado |
|---------|------------------------|
| Arquivo vazio (0 `detalhesGuia`) | Status `falhou`, erro "Arquivo sem itens válidos" |
| XML malformado (tag não fechada) | Status `falhou`, erro "XML inválido: ..." |
| Item sem `valorProcessado` (ex.: valorInformado=0) | Usa `valorInformado` como fallback; se ambos 0 → `valor_total=0` (válido) |
| Item com `valorLiberado` ausente | Assume `0` (glosa total) |
| Data inválida no XML | Vai para `LinhaImportacaoErro`, usa `null` na gravação |
| Código numérico (ex.: 88888883) | Mantém como string "88888883" |
| Mesmo arquivo enviado 2x (sem force) | 409 com info da importação anterior |
| Mesmo arquivo com `?force=true` | Reimporta: soft-delete itens antigos, recria, auditoria registra |
| Conta/guia já existe em outro arquivo | Atualiza conta/itens existentes (RN-015), não duplica |
| Arquivo > 100k itens | Continua funcionando (streaming + lotes), progresso reportado |
| Item `relacaoGlosa` com `tipoGlosa` não numérico | Salva string original em `motivo_glosa` |
| `detalhesGuia` fora de `relacaoGuias` (estrutura inesperada) | Ignorado (parser segue estrutura esperada) |

---

## Critérios de Aceite (Dado / Quando / Então)

> **Fixtures (3 arquivos reais do Palmas Medical — SERVIR Plano de Saúde):**
> - `demonstrativo_servicos_1.xml` — 4.121 itens, 2 protocolos, glosas OPME (tipoGlosa=2003)
> - `demonstrativo_servicos_2.xml` — 3.966 itens, sem OPME agregado
> - `demonstrativo_servicos_3.xml` — 932 itens, 5 OPME agregados com glosa

| # | Cenário | Critério |
|---|---------|----------|
| **AC-001** | **Importação básica (arquivo 1)** | Dado `demonstrativo_servicos_1.xml`, quando importado, então 4.121 itens lidos, 0 na fila de erros, status `concluido_com_erros` (pelas divergências esperadas) |
| **AC-002** | **Conferência: Valor Processado (arquivo 1)** | Então a soma de `valor_total` no banco = **R$ 49.825.245,00** (igual ao arquivo) |
| **AC-003** | **Conferência: Valor Liberado (arquivo 1)** | Então a soma de `valor_liberado` no banco = **R$ 48.124.334,00** (igual ao arquivo) |
| **AC-004** | **Conferência: Valor Glosa (arquivo 1)** | Então a soma de `valor_glosado` no banco = **R$ 1.688.158,00** (igual ao arquivo) |
| **AC-005** | **Regra processado − liberado = glosa (arquivo 1)** | Então a regra passa em **4.121 de 4.121 itens** (tolerância R$ 0,01) |
| **AC-006** | **Possíveis duplicidades (arquivo 1)** | Então itens marcados como `possivel_duplicidade=true` ≥ 0, nenhuma removida |
| **AC-007** | **Itens agregados OPME (arquivo 1)** | Então **9 itens** com `tipo_item = AGREGADO_MAT_MED_OPME` (código 88888883), somando glosa total ~R$ 166.460,00 |
| **AC-008** | **Glosa explícita tipoGlosa=2003 (arquivo 1)** | Então **9 itens** com `motivo_glosa = "2003"` e `valor_glosado` vindo do XML (não calculado) |
| **AC-009** | **Campos contextuais (arquivo 1)** | Então todo item tem `protocolo`, `lote`, `data_protocolo`, `demonstrativo_numero=5443639`, `operadora_nome="SERVIR PLANO DE SAUDE"` |
| **AC-010** | **Classificação por tabela (arquivo 1)** | Então: tabela 20 → **1.829 MEDICAMENTO**, tabela 19 → **1.317 MATERIAL_COMUM**, TUSS 8d → **883 TAXA_DIARIA** |
| **AC-011** | **Importação arquivo 2** | Dado `demonstrativo_servicos_2.xml`, então 3.966 itens, **0 AGREGADO_MAT_MED_OPME**, status `concluido` ou `concluido_com_erros` |
| **AC-012** | **Importação arquivo 3** | Dado `demonstrativo_servicos_3.xml`, então 932 itens, **5 AGREGADO_MAT_MED_OPME** com glosa |
| **AC-013** | **Reimportação mesmo arquivo (sem force)** | Dado o mesmo arquivo reenviado, então retorna **409** com hash e ID da importação anterior |
| **AC-014** | **Reimportação com force=true** | Dado o mesmo arquivo com `?force=true`, então reimporta, atualiza contas/itens, auditoria registra ação |
| **AC-015** | **Progresso visível** | Durante processamento, `GET /importacoes/{id}` retorna `progresso_percentual`, `linhas_processadas`, `status=processando` |
| **AC-016** | **Resumo de conferência completo** | `GET /importacoes/{id}/conferencia` retorna JSON com todos os totais, contagens, divergências listadas (mesmo formato Feature 001) |
| **AC-017** | **Endpoint detectar para XML** | `POST /importacoes/mapeamentos/detectar/ {tipo_arquivo: "xml", unidade_id}` retorna `score: 1.0`, mapeamento fixo TISS, `campos_contexto` listados |

---

## Dados de Teste (Fixtures)

| Arquivo | Descrição | Totais Esperados |
|---------|-----------|------------------|
| `demonstrativo_servicos_1.xml` | SERVIR — demonstrativo 5443639 (4.121 itens, 2 protocolos, 9 OPME agregados) | `tests/fixtures/golden/tiss_1_totais.json` |
| `demonstrativo_servicos_2.xml` | SERVIR — demonstrativo 5443650 (3.966 itens, sem OPME agregado) | `tests/fixtures/golden/tiss_2_totais.json` |
| `demonstrativo_servicos_3.xml` | SERVIR — demonstrativo 5443662 (932 itens, 5 OPME agregados) | `tests/fixtures/golden/tiss_3_totais.json` |

**golden/tiss_1_totais.json:**
```json
{
  "linhas_lidas": 4121,
  "linhas_ok": 4121,
  "linhas_erro": 0,
  "possivel_duplicidade": 0,
  "agregado_opme_linhas": 9,
  "agregado_opme_glosa_total": "166460.00",
  "soma_valor_processado": "49825245.00",
  "soma_valor_liberado": "48124334.00",
  "soma_valor_glosa": "1688158.00",
  "regra_processado_menos_liberado_igual_glosa_ok": 4121,
  "divergencias_codigo_operadora": 0,
  "divergencias_rrg_soma": 0,
  "linhas_sem_rrg": 4121,
  "linhas_sem_justificativa": 4121
}
```

**golden/tiss_2_totais.json:**
```json
{
  "linhas_lidas": 3966,
  "linhas_ok": 3966,
  "linhas_erro": 0,
  "possivel_duplicidade": 0,
  "agregado_opme_linhas": 0,
  "agregado_opme_glosa_total": "0.00",
  "soma_valor_processado": "42672447.00",
  "soma_valor_liberado": "42454647.00",
  "soma_valor_glosa": "222093.00",
  "regra_processado_menos_liberado_igual_glosa_ok": 3966,
  "divergencias_codigo_operadora": 0,
  "divergencias_rrg_soma": 0,
  "linhas_sem_rrg": 3966,
  "linhas_sem_justificativa": 3966
}
```

**golden/tiss_3_totais.json:**
```json
{
  "linhas_lidas": 932,
  "linhas_ok": 932,
  "linhas_erro": 0,
  "possivel_duplicidade": 0,
  "agregado_opme_linhas": 5,
  "agregado_opme_glosa_total": "3307194.00",
  "soma_valor_processado": "22168523.00",
  "soma_valor_liberado": "18860329.00",
  "soma_valor_glosa": "3307447.00",
  "regra_processado_menos_liberado_igual_glosa_ok": 932,
  "divergencias_codigo_operadora": 0,
  "divergencias_rrg_soma": 0,
  "linhas_sem_rrg": 932,
  "linhas_sem_justificativa": 932
}
```

---

## Fora de Escopo (Esta Feature)

- Interface de mapeamento de colunas (Feature 002 — não se aplica a XML)
- Classificação avançada camadas 3–5 + fila revisão (Feature 004)
- Abertura do agregado MAT/MED/OPME em itens detalhados via NF/Nota Fiscal (Feature 005)
- Autenticação/perfis/unidades/convênios (Features 000/001 base)
- Frontend Flutter específico (reutiliza telas Feature 001 — apenas filtro `tipo_arquivo`)

---

## Perguntas em Aberto

1. **Outras versões TISS:** Suportar apenas v4.03.00 ou preparar para v3/v4 genérico?
2. **Outros tipos de transação TISS:** Só `DEMONSTRATIVO_ANALISE_CONTA` ou também `RECIBO_PAGAMENTO`, `SOLICITACAO_PROCEDIMENTO`?
3. **Convênio no XML:** O XML traz `registroANS` da operadora. Deve casar com `Convenio.registro_ans` automaticamente?
4. **Valores em centavos vs reais:** Todos os fixtures usam reais (ex.: 136000 = R$ 136.000,00). Confirmar se sempre virá assim.
5. **Namespace xsi/schemaLocation:** Validar contra XSD oficial da ANS na importação?