# SPEC-010: Reestruturação do Módulo de Liquidação, Inteligência de Glosas, Ingestão Resiliente e Classificação OPME com Aprendizado Contínuo

- **Slug:** `reestruturacao-financeira-glosas-ia`
- **Status:** `CLOSED`
- **Versão:** `2.0.0`
- **Data:** `2026-11-19`
- **Fechada em:** `2026-12-18`
- **Autores:** `Principal Enterprise Architect & SDD Orchestrator (01-tech-lead)`
- **Constituição Vigente:** `specs/constitution.md` (`CONST-001` a `CONST-012`)
- **Arquitetura Alvo:** Django 6.1 (DRF) / Celery 5 / PostgreSQL 16 (pg_trgm + tsvector) / Redis 7 / Flutter 3.x Web (Riverpod)

---

## 1. Contexto & Avaliação Crítica de Viabilidade ("Faz Sentido?")

### 1.1 Análise das Demandas e Diagnóstico Operacional Hospitalar

A gestão de faturamento de OPME (Órteses, Próteses e Materiais Especiais) em hospitais privados (como o Hospital Santa Thereza e Palmas Medical) opera sob forte atrito com as operadoras de saúde (ANS). A análise das 5 frentes solicitadas revela os seguintes diagnósticos:

1. **Eliminação de Inserção Manual de Pagamentos & Ingestão Automatizada:**
   - **Veredito:** **SIM, FAZ TOTAL SENTIDO (CRÍTICO).**
   - **Racional:** No ecossistema hospitalar, repasses de convênios nunca ocorrem como pagamentos avulsos digitados pontualmente por operadores. Eles ocorrem via lotes de liquidação bancária atrelados a Demonstrativos de Retorno TISS (`DEMONSTRATIVO_ANALISE_CONTA` / `DEMONSTRATIVO_PAGAMENTO`) ou planilhas de conciliação das operadoras. A existência de formulários de criação manual (`POST /api/v1/pagamentos/`, `_NovoPagamentoDialog`) gerava:
     1. Quebra da rastreabilidade exigida pela `CONST-003` (o dinheiro não tinha vínculo com o arquivo original).
     2. Risco de duplicidade e desvios de saldo contábil.
     3. Divergência entre faturamento físico e conciliação bancária.
   - **Solução:** Deprecar integralmente inserções manuais de pagamento. Os pagamentos passam a ser derivados deterministicamente a partir da ingestão do demonstrativo de liquidação (quando `valor_liberado > 0`), com vínculo direto a `ArquivoImportacao`.

2. **Data de Referência de Liquidação (Competência de Caixa):**
   - **Veredito:** **SIM, FAZ TOTAL SENTIDO.**
   - **Racional:** Muitas vezes a guia ou procedimento data de Janeiro/2026, mas o lote é liquidado em Maio/2026. Se o sistema não extrair ou receber a data de liquidação do demonstrativo, os relatórios fiscais e de DRE do hospital misturam competência com caixa. O parser deve extrair `<dataEmissao>` / `<dataPagamento>` do demonstrativo ou aceitar competência explícita no upload em lote.

3. **Motor Preditivo de Velocity / Lag de Pagamento:**
   - **Veredito:** **SIM, DIFERENCIAL COMPETITIVO PARA CONTROLADORIA/CFO.**
   - **Racional:** Cada operadora possui um ciclo financeiro distinto (ex: Bradesco liquida em média com 60 dias, Unimed com 90 dias, planos de autogestão/estatais em 120+ dias). Em vez de cadastrar previsões manuais (`_NovaPrevisaoDialog`), o sistema deve computar a velocidade histórica ponderada ($\Delta_{dias} = DataLiquidação - DataProcedimento$) por operadora e unidade, projetando automaticamente o fluxo de caixa esperado para contas faturadas ainda não liquidadas.

4. **Gestão de Glosas como Camada Analítica Passiva (Intelligence Layer):**
   - **Veredito:** **SIM, REALINHAMENTO ARQUITETURAL OBRIGATÓRIO.**
   - **Racional:** Tentar manter um fluxo transacional de peticionamento e envio de recurso de glosa via API com dezenas de operadoras é inexequível e inviável sem um gateway EDI proprietário de clearinghouse (cada plano possui seu portal com CAPTCHA e layouts proprietários). A ferramenta deve atuar como uma **camada de inteligência analítica forense**: quantificar o pareto de glosas, motivos recorrentes (ex: código 1705, 1801, 2111), médicos e operadoras críticas, e taxa real de recuperação líquida.

5. **Ingestão Resiliente, Assistente de Mapeamento & Detecção de Operadora:**
   - **Veredito:** **SIM, IMPRESCINDÍVEL.**
   - **Racional:** XMLs TISS variam brutalmente entre versões (3.03 a 4.03), além de conter namespaces ambíguos. O parser deve ser tolerante a falhas estruturais, detectar automaticamente a operadora pelo Registro ANS (`<registroANS>`) ou CNPJ, e fornecer um fluxo assistido de mapeamento em caso de anomalias estruturais.

6. **Classificação OPME com Aprendizado Contínuo Fechado:**
   - **Veredito:** **SIM, CORREÇÃO DE LACUNA ARQUITETURAL CRÍTICA.**
   - **Racional:** A auditoria revelou que `ClassificacaoAprendida` gravava correções humanas, mas o `ClassificadorAvancado` **não consultava essa tabela** antes de rodar os motores de similaridade. Além disso, nomes de materiais como "PARAFUSO" geram falso-positivos sem o número ANVISA ou tabela de apoio. É imperativo fechar o ciclo de aprendizado determinístico via injeção de regras de alta precedência.

7. **Omnisearch / Command-Palette (`Ctrl+K`) vs Aba Isolada de Busca:**
   - **Veredito:** **SIM, EXCELÊNCIA EM UX HOSPITALAR.**
   - **Racional:** Faturistas e auditores trabalham visualizando detalhes de contas ou tabelas de glosas. Forçá-los a navegar para uma aba dedicada de busca para consultar um item interrompe o raciocínio. A unificação em uma Command Palette global modal (`Ctrl+K` / `Cmd+K`) reduz o atrito e preserva o contexto.

---

## 2. Ajustes de Modelo de Dados & Esquema Relacional (PostgreSQL 16)

### 2.1 Módulo `importacao` (`apps/importacao/models.py`)

Adicionar campos de competência, liquidação e detecção no `ArquivoImportacao`:

```python
class FinalidadeArquivo(models.TextChoices):
    FATURAMENTO = 'faturamento', _('Faturamento / Cobrança Enviada')
    DEMONSTRATIVO_RETORNO = 'demonstrativo_retorno', _('Demonstrativo de Retorno / Liquidação')
    CONCILIACAO_COMPLETA = 'conciliacao_completa', _('Conciliação Completa (Contas + Pagamentos)')

class ArquivoImportacao(models.Model):
    # Campos já existentes preservados...
    finalidade = models.CharField(
        _('finalidade do arquivo'),
        max_length=30,
        choices=FinalidadeArquivo.choices,
        default=FinalidadeArquivo.CONCILIACAO_COMPLETA,
        db_index=True
    )
    data_referencia_liquidacao = models.DateField(
        _('data de referência da liquidação'),
        null=True,
        blank=True,
        help_text=_('Data de pagamento inferida do demonstrativo ou informada no upload')
    )
    competencia_referencia = models.CharField(
        _('competência (AAAA-MM)'),
        max_length=7,
        blank=True,
        help_text=_('Mês/Ano de referência contábil (ex: 2026-05)')
    )
    operadora_detectada = models.ForeignKey(
        'unidades.Convenio',
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='importacoes_detectadas',
        verbose_name=_('operadora detectada automaticamente')
    )
    confianca_deteccao_operadora = models.PositiveSmallIntegerField(
        _('confiança na detecção (%)'),
        default=0
    )
    payload_anomalias_mapeamento = models.JSONField(
        _('anomalias estruturais não mapeadas'),
        default=dict,
        blank=True
    )
```

### 2.2 Módulo `pagamentos` (`apps/pagamentos/models.py`)

Ajustar `Pagamento` para vincular estritamente à ingestão automatizada e eliminar inserção manual:

```python
class OrigemPagamento(models.TextChoices):
    INGESTAO_XML_TISS = 'xml_tiss', _('Demonstrativo XML TISS')
    INGESTAO_PLANILHA = 'planilha', _('Planilha de Retorno de Operadora')
    SISTEMA_RECONCILIACAO = 'reconciliacao_auto', _('Reconciliação Automática')

class Pagamento(models.Model):
    # Campos já existentes...
    arquivo_importacao = models.ForeignKey(
        'importacao.ArquivoImportacao',
        on_delete=models.PROTECT,
        related_name='pagamentos_gerados',
        verbose_name=_('arquivo de origem'),
        null=True, # Nullable temporário para retrocompatibilidade
        blank=True
    )
    origem = models.CharField(
        _('origem do pagamento'),
        max_length=30,
        choices=OrigemPagamento.choices,
        default=OrigemPagamento.INGESTAO_XML_TISS
    )
    linha_origem = models.PositiveIntegerField(
        _('linha/sequencial de origem no arquivo'),
        default=1
    )
    # Bloqueio arquitetural: Pagamentos não podem ser criados sem vínculo de arquivo
    # A view retornará HTTP 405 Method Not Allowed para POST manual avulso.
```

### 2.3 Motor de Velocity e Previsão Preditiva (`apps/pagamentos/models.py`)

Tabela agregada para armazenamento do lag histórico por convênio e unidade:

```python
class VelocidadePagamentoOperadora(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    unidade = models.ForeignKey('unidades.Unidade', on_delete=models.CASCADE, related_name='velocidades_pagamento')
    convenio = models.ForeignKey('unidades.Convenio', on_delete=models.CASCADE, related_name='velocidades_historicas')
    lag_medio_dias = models.DecimalField(_('lag médio (dias)'), max_digits=6, decimal_places=2, default=60.0)
    lag_mediano_dias = models.PositiveIntegerField(_('lag mediano (dias)'), default=60)
    desvio_padrao_dias = models.DecimalField(_('desvio padrão'), max_digits=6, decimal_places=2, default=0.0)
    total_amostras = models.PositiveIntegerField(_('total de contas analisadas'), default=0)
    percentil_25_dias = models.PositiveIntegerField(_('percentil 25 (otimista)'), default=45)
    percentil_75_dias = models.PositiveIntegerField(_('percentil 75 (conservador)'), default=90)
    atualizado_em = models.DateTimeField(_('última calibração'), auto_now=True)

    class Meta:
        db_table = 'velocidade_pagamento_operadora'
        unique_together = ('unidade', 'convenio')
        indexes = (
            models.Index(fields=['unidade', 'convenio']),
        )
```

E no `PrevisaoPagamento`:
```python
class OrigemPrevisao(models.TextChoices):
    MOTOR_VELOCITY = 'velocity_historico', _('Inference Engine (Histórico Operadora)')
    OVERRIDE_IMPORTACAO = 'override_importacao', _('Override Informado no Lote')
    REGRA_CONTRATUAL = 'contratual', _('Prazo Contratual Cadastrado')

class PrevisaoPagamento(models.Model):
    # Campos existentes...
    origem = models.CharField(
        _('origem da previsão'),
        max_length=30,
        choices=OrigemPrevisao.choices,
        default=OrigemPrevisao.MOTOR_VELOCITY
    )
    dias_lag_aplicados = models.PositiveIntegerField(_('dias de lag aplicados'), default=60)
    confianca_predicao = models.DecimalField(_('confiança estatística (%)'), max_digits=5, decimal_places=2, default=85.00)
```

### 2.4 Motor de Regras Determinísticas OPME (`apps/catalogo/models.py`)

Aprimoramento de `RegraClassificacao` e integração com `ClassificacaoAprendida`:

```python
class RegraClassificacao(models.Model):
    # Campos existentes: id, tipo_regra, padrao, tipo_resultado, prioridade, ativo...
    termo_especifico = models.CharField(
        _('termo específico (ex: marca, modelo, tamanho)'),
        max_length=150,
        blank=True
    )
    anvisa_exato = models.CharField(
        _('registro ANVISA restrito'),
        max_length=50,
        blank=True,
        db_index=True
    )
    peso_heuristicas = models.SmallIntegerField(
        _('ajuste de peso (-100 a +100)'),
        default=100
    )
    bloqueio_falso_positivo = models.BooleanField(
        _('regra de negação (impede classificação como OPME)'),
        default=False
    )
```

---

## 3. Pipeline de Ingestão de Dados, Normalização & Resiliência

```
  ┌────────────────────────────────────────────────────────┐
  │ Upload Arquivo (XML TISS / Planilha XLSX)              │
  │ Metadados: Unidade, [Convenio Opcional], Override Lag  │
  └───────────────────────────┬────────────────────────────┘
                              │
                              ▼
  ┌────────────────────────────────────────────────────────┐
  │ Etapa 1: Inspeção & Detecção Automática da Operadora   │
  │ • Leitura Segura de Metadados (Registro ANS / CNPJ)    │
  │ • Match trigram em Convenio com threshold de 80%       │
  │ • Se ambíguo -> Solicita Confirmação Instantânea       │
  └───────────────────────────┬────────────────────────────┘
                              │
                              ▼
  ┌────────────────────────────────────────────────────────┐
  │ Etapa 2: Resilient Tag-Local Parsing com AST Streaming │
  │ • defusedxml iterparse tolerante a namespaces e version│
  │ • Extração de Data de Emissão/Liquidação de Referência │
  │ • Detecção de Anomalias Estruturais                    │
  └───────────────────────────┬────────────────────────────┘
                              │
               ┌──────────────┴──────────────┐
       [Tags Desconhecidas]            [Tags Válidas]
               │                             │
               ▼                             ▼
  ┌──────────────────────────┐  ┌──────────────────────────┐
  │ Assistente de Mapeamento │  │ Normalização Sanitizada  │
  │ Fallback Interativo      │  │ • Limpeza de PII (HMAC)  │
  │ Salva MapeamentoColuna   │  │ • Parse Monetário Decimal│
  └──────────────────────────┘  └────────────┬─────────────┘
                                             │
                                             ▼
  ┌────────────────────────────────────────────────────────┐
  │ Etapa 3: Classificação em Camadas com Aprendizado      │
  │ 0. Regras Aprendidas Humanas (ClassificacaoAprendida)  │
  │ 1. Regras Determinísticas Injetadas (RegraClassificacao│
  │ 2. Catálogo Mestre TUSS/ANVISA (CatalogoOPME)          │
  │ 3. Heurística Ponderada Regex + pg_trgm + rapidfuzz    │
  │ 4. Fila de Revisão Humana se score < 75                │
  └───────────────────────────┬────────────────────────────┘
                              │
                              ▼
  ┌────────────────────────────────────────────────────────┐
  │ Etapa 4: Liquidação Automatizada & Previsão Preditiva  │
  │ • Se valor_liberado > 0 -> Gera Pagamento vinculado    │
  │ • Se valor_glosado > 0 -> Gera Glosa Analítica (BI)    │
  │ • Se conta em aberto -> Gera PrevisaoPagamento         │
  │   baseada no Motor de Velocity Histórico da Operadora  │
  └────────────────────────────────────────────────────────┘
```

### 3.1 Detecção Automática da Operadora de Saúde
1. **No XML TISS (`demonstrativoAnaliseConta` / `cabecalho`):**
   - Extrai `<registroANS>` do cabeçalho.
   - Faz lookup exato: `Convenio.objects.filter(registro_ans=registro_ans, ativo=True)`.
   - Se ausente ou vazio, busca por `<numeroCNPJ>` / `<cnpjContratado>` em `Convenio.cnpj`.
   - Se ausente, busca por `<nomeOperadora>` usando `similarity` do `pg_trgm`:
     `Convenio.objects.annotate(sim=TrigramSimilarity('nome', nome_operadora)).filter(sim__gte=0.8).order_by('-sim')`.
2. **Na Planilha XLSX:**
   - Analisa as primeiras 5 linhas de cabeçalho metadata buscando "Convênio", "Operadora" ou padrões de 6 dígitos numéricos (Registro ANS).
3. **Comportamento em Ambiguidade:**
   - Se score de similaridade < 0.80 ou mais de 1 candidato for encontrado, o arquivo é suspenso com status `aguardando_confirmacao_operadora` e a UI exibe um modal de resolução em 1 clique com os 3 palpites mais prováveis.

### 3.2 Lógica de Data de Referência da Liquidação
- O parser TISS extrai `<ans:dataEmissao>` ou `<ans:dataPagamento>` do demonstrativo.
- Caso o arquivo seja uma planilha sem coluna explícita de data de liquidação, o campo `data_referencia_liquidacao` fornecido no payload de upload passa a reger todos os pagamentos e quitações contidas naquele lote.
- Isso garante que qualquer item liquidado em Maio/2026 tenha seu evento financeiro de caixa reconhecido estritamente em Maio/2026.

### 3.3 Assistente Dinâmico de Mapeamento (Dynamic Mapping Assistant)
- Se um nó mandatório (ex: `valor_processado`, `valor_liberado`, `codigo_item`) não puder ser resolvido através dos aliases canônicos:
  1. O nó é salvo em `ArquivoImportacao.payload_anomalias_mapeamento` com uma amostra das tags filhas e valores textuais.
  2. O status transiciona para `StatusImportacao.CONCLUIDO_COM_ERROS` com `motivo="anomalia_mapeamento"`.
  3. A API disponibiliza `GET /api/v1/importacoes/{id}/assistente-mapeamento/` retornando as tags não mapeadas e seus valores de amostra.
  4. O administrador associa `tag_operadora -> campo_sistema` na UI. Ao submeter `POST /api/v1/importacoes/{id}/aplicar-mapeamento-assistido/`, o sistema persiste um `MapeamentoColuna` vinculado ao `Convenio` e reprocessa o arquivo via Celery.

---

## 4. Motor Preditivo de Velocity / Lag de Pagamento (Forecasting Engine)

### 4.1 Formulação Matemática do Prazo Médio de Recebimento (PMR)

Para cada par `(unidade, convenio)`, o sistema computa periodicamente (ou após cada importação de liquidação):

$$\Delta_i = DataPagamento_i - DataProcedimento_i \quad (\text{em dias corridos})$$

Para evitar distorções por outliers (ex: contas judiciais ou auditorias excepcionais de 500 dias), o motor aplica um **Trimmed Interquartile Mean (Média Aparada Interquartil)**:
1. Ordenam-se os deltas históricos dos últimos 12 meses: $\{ \Delta_1 \le \Delta_2 \le \dots \le \Delta_n \}$.
2. Removem-se os $10\%$ extremos inferiores e superiores.
3. Computa-se a Mediana ($Lag_{mediano}$) e o Desvio Padrão ($\sigma$).
4. Armazena-se na tabela `velocidade_pagamento_operadora`.

### 4.2 Geração Preditiva de Caixa
Quando uma conta médica é importada sem dados de quitação (ex: lote de faturamento):
$$DataPrevista = DataAtendimento + Lag_{mediano}(\text{operadora})$$
$$ValorPrevisto = ValorApresentado - (ValorApresentado \times TaxaGlosaHistorica(\text{operadora}))$$

O financeiro do hospital obtém uma curva de projeção de entradas de caixa com precisão atuarial, permitindo planejamento seguro de compras e antecipações.

---

## 5. Gestão de Glosas: Camada Analítica de Inteligência Passiva (BI Forense)

### 5.1 Descontinuação de Workflows Transacionais de Recurso
- **Remoção:** Excluir fluxos de abertura manual de recurso de glosa direto para operadora (`POST /glosas/{id}/recurso/`) e interfaces de upload de anexos de tréplica externa.
- **Transição de Status:** Os status de `Glosa` passam a refletir o estado forense apurado nos arquivos de demonstrativo:
  - `APLICADA`: Glosa descontada pela operadora no demonstrativo.
  - `RECUPERADA_TOTAL`: Glosa que retornou paga integralmente em demonstrativo posterior de recurso.
  - `RECUPERADA_PARCIAL`: Glosa revertida em parte.
  - `MANTIDA / PERDA_DEFINITIVA`: Glosa com recusa final da operadora.

### 5.2 Camada de Inteligência & KPIs Analíticos
A API expõe o endpoint `GET /api/v1/glosas/analytics/` com agregações SQL instantâneas:
1. **Índice de Glosa Global (%):** $\frac{\Sigma \text{Valor Glosado}}{\Sigma \text{Valor Apresentado}} \times 100$
2. **Ranking de Motivos TISS (Pareto 80/20):** Agrupamento por `codigo_motivo` e `categoria` (ex: 1705 - Valor Superior à Tabela, 1801 - Falta de Guia de Autorização).
3. **Radar de Itens OPME Mais Glosados:** Identificação dos códigos TUSS com maior volume financeiro retido pelas operadoras.
4. **Matriz de Efetividade de Recuperação por Operadora:** Comparativo de quanto cada convênio reverte após os recursos internos do hospital.

---

## 6. Classificação OPME com Aprendizado Contínuo & Human-in-the-Loop

### 6.1 Fechamento do Ciclo de Aprendizado (Closed Feedback Loop)
A lacuna identificada no código atual é sanada:
1. No `ClassificadorAvancado.classificar()`, a **Camada 0 (Regras Aprendidas)** passa a ser consultada prioritariamente:
   ```python
   # Camada 0: Aprendizado Contínuo derivado de revisões manuais humanas
   aprendido = ClassificacaoAprendida.objects.filter(
       codigo_item=codigo_item,
       descricao_normalizada=desc_norm
   ).first()
   if aprendido and aprendido.contador_usos >= 1:
       return ClassificationResult(
           tipo=aprendido.tipo_item,
           score=100,
           origem='aprendizado_manual',
           evidencias={'aprendido_id': str(aprendido.id), 'usos': aprendido.contador_usos},
           precisa_revisao=False
       )
   ```
2. **Injeção de Regras Determinísticas Administrativas:**
   - Administradores podem definir regras do tipo `bloqueio_falso_positivo` (ex: "se contiver 'PARAFUSO' mas o código da tabela for 20 (medicamentos) -> NÃO é OPME").
   - Regras com `anvisa_exato` possuem precedência absoluta sobre semelhança textual.

---

## 7. Navegação Global & Otimização de UX: Command Palette (`Ctrl+K`)

### 7.1 Racional de Decisão de UX
- **Diagnóstico:** Manter uma tela inteira dedicada a "Busca Rápida de Itens" fragmenta o fluxo de trabalho dos faturistas. Em 90% dos casos, o faturista precisa buscar uma guia, lote ou item OPME enquanto está conferindo um relatório ou detalhando uma conta.
- **Decisão:**
  1. **Deprecar a aba/rota isolada `/itens-busca` como destino primário de navegação.**
  2. Implementar uma **Command Palette Global (`Ctrl+K` / `Cmd+K`)** acessível a partir do `AppShell` em qualquer tela do sistema.
  3. A Command Palette oferece:
     - **Busca Unificada Multi-Entidade:** Contas Médicas, Guias de Paciente, Itens OPME por Código/ANVISA/Descrição, e Lotes de Importação.
     - **Comandos de Ação Rápida:** "Importar Novo Lote", "Visualizar Glosas de Maio", "Exportar Relatório Financeiro", "Alternar Tema Claro/Escuro".
  4. As listagens principais (Contas, Glosas, Pagamentos) mantêm seus filtros contextuais no próprio grid através de chips reativos e barra de pesquisa inline com debounce.

---

## 8. Definição de Pronto (Definition of Done) & Critérios de Aceite

1. **AC-01 (Sem Inserção Manual de Pagamentos):** Não existe nenhum formulário, botão ou modal de inserção avulsa de pagamentos na interface Flutter. A rota `POST /api/v1/pagamentos/` rejeita requisições avulsas com `405 Method Not Allowed`, permitindo criação apenas pelo pipeline interno de ingestão.
2. **AC-02 (Pagamento Automático por Ingestão):** Ao importar um XML TISS ou planilha de liquidação, cada guia/item com `valor_liberado > 0` gera atomicamente seu registro em `Pagamento`, com `arquivo_importacao` preenchido e saldo da conta atualizado.
3. **AC-03 (Data de Referência Contábil):** A data de liquidação do demonstrativo rege a conciliação financeira do lote, sem misturar datas de atendimento de meses distintos.
4. **AC-04 (Previsão Preditiva por Velocity):** Contas faturadas sem demonstrativo recebem automaticamente uma `PrevisaoPagamento` calculada a partir do $\Delta_{dias}$ mediano histórico do convênio.
5. **AC-05 (BI Analítico de Glosas):** O módulo de glosas entrega dashboards e consultas analíticas de pareto de motivos e taxa de recuperação sem rotinas de envio transacional de recursos a operadoras.
6. **AC-06 (Detecção Automática de Operadora):** O pipeline reconhece o convênio pelo Registro ANS ou CNPJ com fallback de confirmação inteligente caso haja ambiguidade.
7. **AC-07 (Ciclo Fechado de Aprendizado OPME):** Toda revisão aprovada em `ClassificacaoRevisao` atualiza `ClassificacaoAprendida` e é reconhecida com Score 100 na próxima importação do mesmo item.
8. **AC-08 (Command Palette `Ctrl+K`):** Atalho `Ctrl+K` / `Cmd+K` abre modal de busca global instantânea em qualquer tela da aplicação.
