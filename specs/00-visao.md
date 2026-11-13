# Visão Resumida — Sistema de Gestão de Contas Médicas, OPME e Glosas

> Versão resumida da especificação completa (Documentacao.md) para referência rápida nas specs de features.

---

## Problema
Hospitais recebem contas médicas em XLSX/XML de convênios, precisam:
1. **Importar e normalizar** milhares de itens (20k+ linhas/arquivo)
2. **Classificar** cada item: OPME vs Medicamento vs Material Comum vs Taxa/Diária
3. **Controlar glosas** (aplicada, aceita, não aceita, em recurso, recuperada) com motivo, justificativa, anexos
4. **Acompanhar pagamentos** e calcular saldos
5. **Exportar relatórios** auditáveis (XLSX, CSV, PDF)

---

## Unidades (MVP)
- **Kora Hub Norte — Hospital Santa Thereza**
- **Kora Hub Norte — Hospital Palmas Medical**

---

## Entidades-Chave (Resumo)

| Entidade | Identidade | Observação |
|----------|------------|------------|
| `Unidade` | id, nome, cnpj | 2 fixas no MVP |
| `Convenio` | id, nome, registro_ans | Operadoras |
| `ArquivoImportacao` | id, unidade, hash_sha256, status, totais | Imutável, rastreável |
| `ContaMedica` | id, unidade, convenio, numero_conta, numero_guia, datas, valores | Chave única: (unidade, convenio, conta, guia) |
| `Procedimento` | id, conta, codigo_tuss, descricao, valor | 1:N com ContaMedica |
| **`ItemConta`** | id, conta, procedimento?, **linha_origem**, dados_brutos (JSONB), codigo_item, descricao, tipo_item, classificacao_*, registro_anvisa, lote, fabricante, qtd, valores, glosas | **Coração do sistema** |
| `Glosa` | id, item (ou conta), valor, codigo_motivo, status, justificativas, anexos, datas, usuario | Ciclo: aplicada → decisão → recurso → resolução |
| `MotivoGlosa` | codigo (TISS), descricao, categoria | Tabela de apoio editável |
| `Pagamento` | id, conta, data, valor, referencia_lote | Controle de recebidos |
| `CatalogoItem` | id, codigo, descricao_padrao, tipo_item, eh_opme, registro_anvisa, sinonimos | Mestre para classificação/busca |
| `RegraClassificacao` | id, tipo_regra, padrao, tipo_resultado, prioridade | Motor de classificação em camadas |
| `MapeamentoColuna` | id, unidade, convenio, tipo_arquivo, coluna_arquivo → campo_sistema | Perfil por unidade+convênio+tipo |

---

## Fluxo Principal (MVP)

```
Upload XLSX/XML
      ↓
Salva arquivo original + hash + ArquivoImportacao(status=recebido)
      ↓
Celery Task: processa em lotes (1000 linhas/transação)
      ↓
Para cada linha: leitura → mapeamento → validação → normalização → classificação → gravação
      ↓
Erros → LinhaImportacaoErro (nada perdido)
      ↓
Fim: resumo conferência (soma arquivo = soma banco?)
      ↓
Status: concluido | concluido_com_erros | falhou
```

---

## Classificação de Itens (Camadas — da mais forte para a mais fraca)

1. **Catálogo mestre / código exato** → score 100
2. **Regra por tabela/faixa de código** (ex.: TUSS materiais/OPME)
3. **Registro ANVISA** compatível com produto implantável/uso especial
4. **Palavras-chave/regex** editáveis (prótese, stent, parafuso, cage, marcapasso…)
5. **Similaridade textual** (rapidfuzz/pg_trgm) contra catálogo
6. **Fila "A classificar"** (score < limiar) → revisão humana

> **Regra:** Correção manual vira regra/catálogo → sistema aprende.

---

## Tipos de Item (ItemConta.tipo_item)
- `OPME`
- `MEDICAMENTO`
- `MATERIAL_COMUM`
- `TAXA_DIARIA`
- `AGREGADO_MAT_MED_OPME` ← **Novo: linhas "MAT/MED/OPME" (balde agregado)**
- `OUTRO`

---

## Status de Glosa (Glosa.status)
| Status | Significado |
|--------|-------------|
| `APLICADA` | Veio da operadora, pendente de decisão |
| `ACEITA` | Hospital assume a perda (não contesta) |
| `NAO_ACEITA` | Hospital vai contestar |
| `EM_RECURSO` | Recurso protocolado, aguardando resposta |
| `RECUPERADA_PARCIAL` | Valor parcialmente revertido |
| `RECUPERADA_TOTAL` | Valor totalmente revertido |
| `ENCERRADA` | Recurso negado definitivamente |

---

## Fórmulas de Glosa (Backend = Fonte da Verdade)

| Métrica | Fórmula |
|---------|---------|
| Valor Apresentado | Σ itens.valor_total (ou conta.valor_apresentado) |
| Glosa Aplicada | Σ glosas.valor_glosado (status ≠ ACEITA) |
| Glosa Aceita | Σ glosas.valor_glosado (status = ACEITA) |
| Glosa Não Aceita | Σ glosas.valor_glosado (status ∈ {NAO_ACEITA, EM_RECURSO}) |
| Glosa Recuperada | Σ glosas.valor_recuperado |
| **Glosa Líquida (Perda Real)** | **Glosa Aplicada − Glosa Recuperada** |
| % Glosa | Glosa Aplicada / Valor Apresentado |
| % Recuperação | Glosa Recuperada / Glosa Não Aceita (configurável) |

---

## Busca (Meta: < 300ms em 1M itens)
1. Código exato (B-tree) → imediato
2. Prefixo de código
3. Full-text `tsvector` (portuguese) em `descricao_normalizada`
4. Similaridade `pg_trgm` (tolera typos/abreviações)
5. Ranking: exato > prefixo > full-text > trigram
6. Filtros combinados: tipo_item, unidade, convênio, período, status_glosa
7. Paginação por cursor

---

## Relatórios MVP (9)
1. Contas médicas (apresentado, glosado, recuperado, pago, saldo)
2. Itens glosados (item, tipo, valor, motivo, justificativa, status)
3. OPME por procedimento/período
4. Glosa por motivo (ranking + evolução mensal)
5. Glosa por convênio/unidade
5. Recuperação (aplicada × recuperada × perda líquida)
7. Pagamentos (previsto × pago × em aberto)
8. Itens a classificar (fila de revisão)
9. Erros de importação por arquivo

---

## Arquitetura Técnica

```
┌─────────────┐     ┌─────────────┐     ┌─────────────┐
│   Flutter   │────▶│   Django    │────▶│ PostgreSQL  │
│  (Web/App)  │     │  REST API   │     │  + pg_trgm  │
└─────────────┘     └──────┬──────┘     └─────────────┘
                           │
                    ┌──────▼──────┐
                    │   Celery    │
                    │  + Redis    │
                    └─────────────┘
```

---

## Perguntas Fechadas (para iniciar)

| Pergunta | Resposta |
|----------|----------|
| Arquivos de exemplo? | ✅ Sim (XLSX do Palmas Medical já na pasta) |
| Padrão XML? | ✅ TISS + NF-e (suportar ambos) |
| Regra OPME? | ✅ Combinação: TUSS + lista interna + ANVISA |
| Origem glosas? | ✅ Mesmo arquivo da conta |
| Hospedagem? | ✅ Dev local → VPS futura |

---

## Próximos Passos (Ordem das Features)

1. **001** Importação XLSX com conferência de totais
2. **002** Perfis de mapeamento de colunas
3. **003** Cadastros base: unidades, convênios, motivos de glosa
4. **004** Classificação de itens (camadas 1–5) + fila de revisão
5. **005** Agregado MAT/MED/OPME + abertura em itens
6. **006** Importação XML (TISS + NF-e)
7. **007** Gestão de glosas (ciclo, justificativa, lote)
8. **008** Busca rápida (full-text + trigram)
9. **009** Filtros avançados + relatórios + exportação
10. **010** Pagamentos
11. **011** Dashboard