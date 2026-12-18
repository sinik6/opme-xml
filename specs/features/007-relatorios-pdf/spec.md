# Feature 007: Geração de Relatórios PDF com Filtros Avançados

> **Status:** Concluída (Fechada em 2026-12-18).

## Contexto e Objetivo

Implementar a **geração real de relatórios em PDF** (hoje apenas preview JSON) com **filtros avançados**, permitindo exportar para impressão dados filtrados como:
- Conta médica de um paciente específico + apenas materiais OPME
- Itens glosados por motivo + período + convênio
- Ranking de OPME por procedimento + valor glosado
- Qualquer combinação de filtros sobre `ItemConta`, `ContaMedica`, `Glosa`, `Pagamento`

> **Princípio:** "Todo número exibido tem rastreabilidade até a linha do arquivo original" (CONST-003) + "Nada é perdido silenciosamente" (CONST-002).

---

## Usuários e Permissões

| Perfil | Permissão |
|--------|-----------|
| **Administrador** | Gerar qualquer relatório, todas as unidades, ver histórico de todos |
| **Faturamento/Glosa** | Gerar relatórios da sua unidade, ver histórico da unidade |
| **Consulta** | Visualizar relatórios já gerados da sua unidade (download) |

---

## Regras de Negócio

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-001** | **Geração assíncrona obrigatória** | PDF pode demorar (milhares de linhas). Upload cria `RelatorioExportacao(status=pendente)` → task Celery `gerar_pdf_relatorio` → status `processando` → `concluido` com arquivo no storage. Retorna 202 com `relatorio_id`. |
| **RN-002** | **Filtros dinâmicos por tipo de relatório** | Cada tipo (`TipoRelatorio`) define seus filtros válidos (JSON Schema). Frontend monta UI dinâmica. Backend valida filtros antes de gerar. |
| **RN-003** | **Filtros compostos (AND/OR)** | Suportar: `conta_medica_id` (exato), `paciente_ref` (hash), `tipo_item` (lista: OPME, MEDICAMENTO, etc), `data_inicio`/`data_fim`, `valor_min`/`valor_max`, `motivo_glosa` (lista), `convenio_id`, `status_conta`, `classificacao_origem`, `apenas_com_glosa` (bool). |
| **RN-004** | **Ordenação e paginação no PDF** | PDF pode ter milhares de linhas. Suportar: `order_by` (campo + asc/desc), `page_size` (linhas por página), `max_pages` (limite). Default: 50 linhas/página, max 100 páginas. |
| **RN-005** | **Template PDF por tipo de relatório** | Cada `TipoRelatorio` tem template Jinja2/WeasyPrint específico: cabeçalho (unidade, período, filtros), corpo (tabela com colunas definidas), rodapé (totais, página X de Y, hash do relatório). |
| **RN-006** | **Totais e subtotais no PDF** | Sempre incluir: total geral, subtotais por agrupamento (ex.: por conta, por motivo glosa), contadores (qtd itens, qtd contas). Valores em `Decimal` com 2 casas. |
| **RN-007** | **Rastreabilidade no PDF** | Cada linha do PDF deve ter: `linha_origem` (link para arquivo original), `importacao_id`, `hash_sha256` do arquivo fonte. Rodapé: "Gerado em {data} | Relatório {id} | Fonte: Importação {importacao_id}". |
| **RN-008** | **Filtros salvos (reutilização)** | Usuário salva combinação de filtros como `FiltroSalvo` (nome, descrição, endpoint, parâmetros). Pode ser compartilhado (`compartilhado=true`) para outros da mesma unidade. |
| **RN-009** | **Limites de segurança** | Max 50.000 linhas por PDF (evita OOM). Max 100MB arquivo gerado. Timeout task 10 min. Se exceder → status `erro` com mensagem. |
| **RN-010** | **Histórico de relatórios gerados** | `RelatorioExportacao` guarda: tipo, formato, filtros, unidade, arquivo, status, total_registros, solicitado_por, criado_em, concluido_em. Listável com paginação cursor. |
| **RN-011** | **Download seguro** | Arquivo PDF servido via signed URL (expira em 1h) ou streaming autenticado. Não expor path direto do storage. |
| **RN-012** | **Notificação ao concluir** | WebSocket/push notification quando `status=concluido` ou `erro`. Frontend mostra badge "Pronto para download". |

---

## Tipos de Relatório e Filtros Suportados

| Tipo (existente) | Descrição | Filtros Principais | Colunas PDF Sugeridas |
|------------------|-----------|-------------------|----------------------|
| `contas_medicas` | Lista contas com totais | unidade, convenio, data_inicio/fim, status_conta, valor_min/max, paciente_ref | Conta, Guia, Paciente, Data, Apresentado, Glosado, Recuperado, Pago, Saldo |
| `itens_glosados` | Itens com glosa > 0 | unidade, convenio, data_inicio/fim, tipo_item, motivo_glosa, apenas_com_glosa, valor_min/max | Conta, Item, Tipo, Valor Total, Liberado, Glosa, Recuperado, Motivo, Justificativa |
| `opme_procedimento` | OPME agrupado por procedimento | unidade, convenio, data_inicio/fim, codigo_procedimento, apenas_agregado | Procedimento (TUSS), Descrição, Qtd Itens, Valor Total, Valor Glosa, % Glosa |
| `glosa_motivo` | Ranking motivos de glosa | unidade, convenio, data_inicio/fim, top_n | Motivo (código+desc), Qtd, Valor Glosa, Valor Recuperado, % Recuperação |
| `glosa_convenio_unidade` | Comparativo convênio/unidade | data_inicio/fim, top_n | Unidade, Convênio, Qtd, Valor Glosa, Valor Recuperado |
| `recuperacao_glosa` | Evolução recuperação | unidade, convenio, data_inicio/fim, status | Status, Qtd, Valor Glosa, Valor Recuperado, Perda Líquida |
| `pagamentos` | Pagamentos realizados | unidade, convenio, data_inicio/fim, referencia_lote | Conta, Unidade, Convênio, Data Pagto, Valor, Lote |
| `itens_classificar` | Fila de revisão | unidade, convenio, classificacao_origem, score_min/max | Conta, Item, Descrição, Origem Classif., Score, Motivo |
| `erros_importacao` | Erros de importação | unidade, arquivo_id, data_inicio/fim | Arquivo, Linha, Coluna, Campo, Motivo, Valor Encontrado |

---

## Fluxo Principal

```mermaid
sequenceDiagram
    actor User
    participant Frontend
    participant API
    participant Celery
    participant Storage
    participant DB

    User->>Frontend: Seleciona tipo "itens_glosados", filtros: paciente=X, tipo_item=OPME
    Frontend->>API: POST /api/v1/relatorios/ {tipo, formato:pdf, filtros, unidade_id}
    API->>DB: Cria RelatorioExportacao(status=pendente)
    API-->>Frontend: 202 {relatorio_id, status: pendente}
    API->>Celery: gerar_pdf_relatorio.delay(relatorio_id)
    Celery->>DB: status=processando
    Celery->>DB: Query Itens filtrados (cursor, streaming)
    Celery->>PDF: Renderiza template HTML → PDF (WeasyPrint)
    Celery->>Storage: Salva PDF (relatorios/YYYY/MM/{uuid}.pdf)
    Celery->>DB: status=concluido, arquivo=path, total_registros=N, concluido_em=now
    Celery->>Frontend: WebSocket notificação "relatorio_pronto"
    Frontend->>User: Badge "Pronto para download"
    User->>Frontend: Clica download
    Frontend->>API: GET /api/v1/relatorios/{id}/download/
    API->>Storage: Stream PDF (signed URL ou FileResponse)
    API-->>User: PDF download
```

---

## Casos de Uso Principais (Exemplos)

| # | Cenário | Filtros Aplicados | Resultado Esperado |
|---|---------|-------------------|-------------------|
| **UC-001** | **Conta médica paciente X + só OPME** | `tipo=itens_glosados`, `paciente_ref=hash123`, `tipo_item=[OPME, AGREGADO_MAT_MED_OPME]`, `apenas_com_glosa=true` | PDF com itens OPME glosados daquele paciente, totais por conta |
| **UC-002** | **Ranking OPME por valor glosado (Mês)** | `tipo=opme_procedimento`, `data_inicio=2026-01-01`, `data_fim=2026-01-31`, `order_by=-valor_glosado` | PDF rank: Procedimento, Qtd, Valor Total, Valor Glosa, % |
| **UC-003** | **Todos itens glosados de um convênio** | `tipo=itens_glosados`, `convenio_id=42`, `data_inicio=2026-01-01`, `data_fim=2026-12-31` | PDF paginado (50 linhas/pág), subtotais por conta |
| **UC-004** | **Filtro salvo: "OPME Glosado Santa Thereza"** | `tipo=itens_glosados`, `filtro_salvo_id=uuid-123` (unidade=1, tipo_item=OPME, apenas_com_glosa=true) | PDF idêntico a UC-001 mas para Santa Thereza |
| **UC-005** | **Erros de importação de arquivo específico** | `tipo=erros_importacao`, `arquivo_id=uuid-abc` | PDF: Linha, Coluna, Campo, Motivo, Valor Encontrado |

---

## Critérios de Aceite (Dado / Quando / Então)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-001** | **Geração PDF básica** | Dado relatório `itens_glosados` sem filtros, quando gerado, então PDF válido abre no browser, tem cabeçalho, tabela, rodapé com totais |
| **AC-002** | **Filtro por paciente + OPME (UC-001)** | Dado `paciente_ref=hashX` + `tipo_item=[OPME, AGREGADO_MAT_MED_OPME]`, quando gerado, então PDF contém **apenas** itens desse paciente e tipos, total bate com query |
| **AC-003** | **Filtro por período + ordenação** | Dado `data_inicio=2026-01-01`, `data_fim=2026-01-31`, `order_by=-valor_glosado`, quando gerado, então PDF ordenado decrescente por valor glosa, apenas janeiro |
| **AC-004** | **Paginação no PDF** | Dado 500 itens, `page_size=50`, quando gerado, então PDF tem 10 páginas, cada com 50 linhas + cabeçalho repetido, rodapé "Página X de 10" |
| **AC-005** | **Subtotais por grupo** | Dado `tipo=itens_glosados` agrupado por `conta`, quando gerado, então PDF mostra subtotal por conta + total geral no final |
| **AC-006** | **Rastreabilidade no rodapé** | Quando PDF gerado, então rodapé contém: "Relatório {id} | Importação {importacao_id} | Hash {sha256[:16]} | Gerado em {datetime}" |
| **AC-007** | **Assíncrono + notificação** | Quando POST /relatorios/, então retorna 202 imediato; task Celery processa; WebSocket notifica conclusão; status vai pendente → processando → concluido |
| **AC-008** | **Download seguro** | Quando GET /relatorios/{id}/download/, então retorna PDF stream (Content-Type: application/pdf), headers `Content-Disposition: attachment; filename="relatorio_{id}.pdf"` |
| **AC-009** | **Limite 50k linhas** | Dado query com 60k linhas, quando gerado, então status=erro, mensagem "Limite de 50.000 linhas excedido. Aplique mais filtros." |
| **AC-010** | **Filtro salvo** | Dado `FiltroSalvo` com nome "OPME Glosado", quando selecionado no frontend, então pré-preenche todos os filtros; ao gerar, PDF idêntico a montagem manual |
| **AC-011** | **Template customizado por tipo** | Cada `TipoRelatorio` tem template próprio (cabeçalho, colunas, agrupamentos). PDF de `opme_procedimento` difere de `itens_glosados` |
| **AC-012** | **Histórico listável** | GET /relatorios/ retorna paginação cursor, filtros por tipo/status/unidade/data, ordenação -criado_em |

---

## Dados de Teste

| Fixture | Descrição |
|---------|-----------|
| `demonstrativo_servicos_1.xml` | 4.121 itens, 9 OPME agregados, 221 com glosa — ideal para testar filtros paciente+OPME |
| `auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx` | 491 linhas, 20 OPME agregados, 114 duplicidades — testar XLSX + PDF |

---

## Fora de Escopo (Esta Feature)

- Criação de novos tipos de relatório (usar os 9 existentes)
- Dashboard/gráficos no PDF (apenas tabelas + totais)
- Agendamento recorrente de relatórios (cron) — Feature futura
- Assinatura digital do PDF — Feature futura
- Merge de múltiplos PDFs — Feature futura

---

## Perguntas em Aberto

1. **Biblioteca PDF:** `WeasyPrint` (HTML/CSS → PDF, suporte bom a tabelas) vs `reportlab` (baixo nível, mais controle)? Recomendo **WeasyPrint** por templates Jinja2 + CSS.
2. **Fonts:** Incluir DejaVu Sans (suporte PT-BR, acentos) no container Docker?
3. **Storage:** PDFs no mesmo storage dos arquivos originais (`relatorios/%Y/%m/`) ou bucket separado?
4. **Assinatura do relatório:** Incluir hash do conteúdo PDF no rodapé para verificação de integridade?
5. **Exportação paralela:** Permitir gerar mesmo relatório em XLSX + PDF simultâneo?