# Feature 007: Geração de Relatórios PDF — Fase 3: Celery Task (T013-T019)

> Documentação SDD da implementação da task Celery assíncrona para geração de PDFs.

---

## Contexto

Esta fase implementa a **task Celery assíncrona** (`gerar_pdf_relatorio`) que processa a geração de PDFs em background com:
- Streaming de dados (memória constante)
- Progresso em tempo real
- Limites de segurança (50k linhas)
- Notificação WebSocket na conclusão

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-001** | **Geração assíncrona obrigatória** | Upload cria `RelatorioExportacao(status=pendente)` → task Celery → status `processando` → `concluido` com arquivo no storage. Retorna 202 com `relatorio_id`. |
| **RN-002** | **Validação de filtros** | Usa `FilterEngine` existente. Filtros inválidos → status `erro` com mensagem. |
| **RN-003** | **QuerySet otimizado por tipo** | Cada tipo tem QuerySet base com `select_related`/`prefetch_related` e `only()` para campos necessários. |
| **RN-004** | **Limite de 50.000 linhas** | Se query exceder 50k → status `erro` com mensagem "Aplique mais filtros". |
| **RN-005** | **Streaming com iterator** | Usa `.iterator(chunk_size=1000)` para memória constante. Não carrega tudo em RAM. |
| **RN-006** | **Progresso em tempo real** | Atualiza `RelatorioExportacao.total_registros` a cada 500 linhas processadas. Frontend faz polling. |
| **RN-007** | **Renderização PDF** | Usa `PDFRenderer.build_context(tipo, rows, filtros, meta)` + `render()` → bytes → salva no storage. |
| **RN-008** | **Status final** | `concluido` com arquivo salvo + `total_registros` real + `concluido_em`. Erros → status `erro` com `erro_mensagem`. |
| **RN-009** | **Notificação WebSocket** | Placeholder para notificar frontend via Django Channels quando concluído. |
| **RN-010** | **Retry/Backoff** | Task com `max_retries=2`, `retry_backoff=True`, `retry_backoff_max=300s`. |

---

## Fluxo Principal

```mermaid
sequenceDiagram
    participant API
    participant Celery
    participant DB
    participant Storage
    participant PDFRenderer
    participant WS

    API->>DB: POST /relatorios/ → Cria RelatorioExportacao(status=pendente)
    API-->>Client: 202 {relatorio_id}
    API->>Celery: gerar_pdf_relatorio.delay(relatorio_id)
    Celery->>DB: status=processando
    Celery->>DB: Valida filtros (FilterEngine)
    Celery->>DB: Monta QuerySet + filtros + order_by
    Celery->>DB: Conta total (count) → valida ≤ 50k
    loop Streaming (iterator chunk_size=1000)
        Celery->>DB: Busca chunk (1000 linhas)
        Celery->>Celery: Serializa rows
        Celery->>DB: Atualiza total_registros (progresso)
    end
    Celery->>PDFRenderer: build_context + render()
    Celery->>Storage: Salva PDF (relatorios/YYYY/MM/uuid.pdf)
    Celery->>DB: status=concluido, arquivo, total_registros, concluido_em
    Celery->>WS: Notifica "relatorio_pronto"
```

---

## Casos de Borda e Erros

| Cenário | Comportamento |
|---------|---------------|
| Filtros inválidos | Status `erro`, `erro_mensagem` com detalhes |
| Query > 50k linhas | Status `erro`, mensagem "Aplique mais filtros" |
| QuerySet vazio | Gera PDF com mensagem "Nenhum dado encontrado" |
| Erro no WeasyPrint | Status `erro`, mensagem "Erro ao gerar PDF" |
| Erro de storage | Status `erro`, retry automático (max 2) |
| Timeout (>10 min) | Celery mata task, retry com backoff |
| WebSocket indisponível | Log warning, não falha a task |

---

## Estrutura de Arquivos

```
backend/apps/relatorios/
├── tasks.py                    # ← NOVO: gerar_pdf_relatorio task
├── filters.py                  # (existente) FilterEngine
├── pdf_renderer.py             # (existente) PDFRenderer
├── models.py                   # (existente) RelatorioExportacao
└── tests/
    ├── test_tasks.py           # ← NOVO: testes da task
    ├── test_filters.py         # (existente)
    └── test_pdf_renderer.py    # (existente)
```

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-001** | **Task executa com sucesso** | Dado relatório válido, quando task roda, então status=concluido, arquivo salvo, total_registros > 0 |
| **AC-002** | **Progresso visível** | Durante execução, `GET /relatorios/{id}` retorna `total_registros` atualizado a cada ~500 linhas |
| **AC-003** | **Limite 50k** | Dado query com 51k linhas, quando task roda, então status=erro com mensagem "Limite excedido" |
| **AC-004** | **Filtros inválidos** | Dado filtro inválido, então status=erro com mensagem detalhada |
| **AC-005** | **Streaming memória** | Processa 10k linhas sem estourar memória (<200MB) |
| **AC-006** | **Arquivo salvo** | PDF salvo em `relatorios/YYYY/MM/relatorio_{tipo}_{uuid}.pdf` |
| **AC-007** | **Notificação** | WebSocket recebe evento `relatorio_pronto` com `relatorio_id` e `arquivo_url` |
| **AC-008** | **Retry em erro** | Erro transitório → retry com backoff exponencial (max 2 tentativas) |
| **AC-009** | **Logs estruturados** | Logs com `relatorio_id`, linhas processadas, tempo, bytes gerados |
| **AC-010** | **Order_by seguro** | Apenas campos permitidos por tipo são aceitos no `order_by` |

---

## Dados de Teste

| Fixture | Descrição |
|---------|-----------|
| `test_fixtures_relatorios.json` | 3 relatórios de teste (1 válido, 1 >50k, 1 filtros inválidos) |
| `test_rows_itens_glosados.json` | 1000 rows mock para teste de streaming |
| `test_rows_opme_procedimento.json` | 500 rows mock agrupados por procedimento |

---

## Perguntas em Aberto

1. **WebSocket**: Já existe infraestrutura Django Channels no projeto? Se não, implementar apenas log por enquanto.
2. **Storage**: PDFs no mesmo bucket dos arquivos originais ou bucket separado `relatorios/`?
3. **Permissões**: Task roda como usuário `solicitado_por` ou system user? Afeta visibilidade do arquivo.
4. **Cleanup**: Política de retenção de PDFs gerados (ex: 90 dias)?

---

## Próximos Passos (Fase 4)

- [ ] T020: Endpoint `GET /relatorios/{id}/download/` (FileResponse streaming)
- [ ] T021: Endpoint `GET /relatorios/{id}/preview/` (JSON 100 registros)
- [ ] T022: Permissões de download (só unidade do usuário)
- [ ] T023: Testes de views