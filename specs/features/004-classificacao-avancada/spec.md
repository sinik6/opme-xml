# Feature 004: Classificação Avançada de Itens (OPME vs Materiais vs Medicamentos)

> **Status:** Concluída (Fechada em 2026-12-18).

## Contexto e Objetivo

Implementar classificação inteligente e automatizada de itens médicos para distinguir **OPME** (Órteses, Próteses e Materiais Especiais) de **Materiais Comuns** e **Medicamentos**, baseada em múltiplas fontes de evidência.

> **Princípio:** "Classificação em camadas com fallback humano" (CONST-002) + "Rastreabilidade total" (CONST-003).

---

## Estado Atual (Herança Feature 001-003)

### Classificação Atual (Feature 001-003 - Já Implementada)

| Camada | Critério | Resultado | Código |
|--------|----------|-----------|--------|
| 1. Código Agregado | `codigo_item IN (88888882, 88888883)` | `AGREGADO_MAT_MED_OPME` | `pdf_renderer.py:367` |
| 2. Tabela TUSS 20 | `codigo_tabela == '20'` | `MEDICAMENTO` | `pdf_renderer.py:371` |
| 3. Tabela TUSS 19 | `codigo_tabela == '19'` | `MATERIAL_COMUM` | `pdf_renderer.py:374` |
| 4. Tabela TUSS 22 | `codigo_tabela == '22'` + 8 dígitos | `TAXA_DIARIA` | `pdf_renderer.py:377` |
| 5. Código Interno | `codigo_item LIKE '0000%'` (10 dígitos) | `MATERIAL_COMUM` | `pdf_renderer.py:380` |
| 6. TUSS 8 dígitos | `len(codigo) == 8 AND isdigit()` | `TAXA_DIARIA` | `pdf_renderer.py:383` |
| 7. Fallback | Demais | `OUTRO` | `pdf_renderer.py:386` |

**Limitação Atual**: Tabela 19 agrupa **OPME individuais** + **Materiais Comuns** → ambos classificados como `MATERIAL_COMUM`.

---

## Objetivo Feature 004

Separar **OPME individuais** (tabela 19) de **Materiais Comuns** usando:

1. **Catálogo Mestre OPME** (Tabela `catalogo_opme`) - Fonte primária
2. **Regras Regex/Palavras-chave** em `descricao` - Evidência textual
3. **Similaridade Textual** (Embedding/TF-IDF) - Evidência semântica
4. **Fila de Revisão Humana** - Validação manual para casos `OUTRO`

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-001** | **Catálogo Mestre é fonte primária** | Se `codigo_item` existe em `catalogo_opme` → usa `tipo` do catálogo (OPME/MATERIAL/MEDICAMENTO) |
| **RN-002** | **Regex/Palavras-chave como evidência secundária** | Se não há catálogo → aplica regex em `descricao` (ex: "STENT", "PRÓTESE", "STENT", "PARAFUSO", "PLACA") |
| **RN-003** | **Similaridade textual como evidência terciária** | Se regex inconclusivo → calcula similaridade (TF-IDF/Embedding) vs descrições do catálogo |
| **RN-004** | **Score de confiança** | Cada camada gera score (0-100). ≥80 = automático; 50-79 = sugestão; <50 = fila revisão |
| **RN-005** | **Fila de revisão humana** | Itens com score <50 ou conflitos → fila dashboard para revisão manual |
| **RN-006** | **Auditoria total** | Toda decisão (automática ou manual) registrada com `classificacao_origem`, `score`, `usuario_revisor` |
| **RN-007** | **Catálogo versionado** | `catalogo_opme` versionado (validade `vigencia_inicio`/`vigencia_fim`) |

---

## Arquitetura Técnica

### Novos Models

```python
# apps/catalogo/models.py

class CatalogoOPME(models.Model):
    id = UUIDField(pk=True, default=uuid4)
    codigo_tuss = CharField(max_length=20, unique=True)  # TUSS oficial
    descricao = TextField()
    tipo = CharField(choices=[('opme','OPME'),('material','Material Comum'),('medicamento','Medicamento')])
    palavras_chave = ArrayField(CharField(max_length=100), blank=True, default=list)  # regex extras
    embedding = ArrayField(FloatField(), blank=True, null=True)  # embedding vetor
    vigencia_inicio = DateField()
    vigencia_fim = DateField(null=True, blank=True)
    ativo = BooleanField(default=True)
    criado_em = DateTimeField(auto_now_add=True)
    atualizado_em = DateTimeField(auto_now=True)

class ClassificacaoRevisao(models.Model):
    """Fila de revisão humana"""
    id = UUIDField(pk=True, default=uuid4)
    item_conta = ForeignKey('contas.ItemConta', on_delete=CASCADE)
    codigo_item = CharField(max_length=50)
    descricao = TextField()
    codigo_tabela = CharField(max_length=10)
    
    # Evidências
    catalogo_match = ForeignKey('CatalogoOPME', null=True, blank=True, on_delete=SET_NULL)
    regex_matches = ArrayField(CharField(max_length=100), default=list)
    similaridade_score = DecimalField(max_digits=5, decimal_places=2, null=True)
    similaridade_top3 = JSONField(default=dict)  # {codigo_tuss: score}
    
    # Decisão
    score_final = IntegerField()  # 0-100
    tipo_sugerido = CharField(choices=[('opme','OPME'),('material','Material'),('medicamento','Medicamento')])
    tipo_confirmado = CharField(choices=[('opme','OPME'),('material','Material'),('medicamento','Medicamento')], null=True)
    usuario_revisor = ForeignKey(settings.AUTH_USER_MODEL, null=True, on_delete=SET_NULL)
    revisado_em = DateTimeField(null=True)
    
    # Auditoria
    classificacao_origem = CharField(max_length=30)  # catalogo/regex/similaridade/manual
    score_breakdown = JSONField(default=dict)  # {catalogo:80, regex:60, similaridade:40}
    criado_em = DateTimeField(auto_now_add=True)
    revisado_em = DateTimeField(null=True, blank=True)
```

### Novos Serviços

```python
# apps/catalogo/services/classificador.py

class ClassificadorAvancado:
    def __init__(self):
        self.catalogo = self._carregar_catalogo_ativo()
        self.regex_engine = RegexEngine()
        self.similarity_engine = SimilarityEngine()
    
    def classificar(self, item_conta) -> dict:
        """
        Retorna: {
            'tipo': 'opme'|'material'|'medicamento',
            'score': 0-100,
            'origem': 'catalogo'|'regex'|'similaridade'|'manual',
            'evidencias': {...},
            'precisa_revisao': bool
        }
        """
        # 1. Catálogo Mestre (prioridade máxima)
        if match := self._buscar_catalogo(item_conta.codigo_item):
            return self._resultado('catalogo', 100, match.tipo, {'catalogo': match})
        
        # 2. Regex/Palavras-chave
        regex_score, matches = self.regex_engine.analisar(item_conta.descricao)
        if regex_score >= 80:
            return self._resultado('regex', regex_score, self._mapear_tipo(matches), {'regex': matches})
        
        # 3. Similaridade Textual
        sim_score, top_matches = self.similarity_engine.comparar(item_conta.descricao)
        if sim_score >= 70:
            return self._resultado('similaridade', sim_score, top_matches[0].tipo, {'similaridade': top_matches})
        
        # 4. Fallback → Fila Revisão
        return self._resultado('revisao', 0, 'outro', {'revisao_necessaria': True})

    def _buscar_catalogo(self, codigo_item):
        now = date.today()
        return CatalogoOPME.objects.filter(
            codigo_tuss=codigo_item,
            ativo=True,
            vigencia_inicio__lte=date.today(),
            vigencia_fim__gte=date.today() | Q(vigencia_fim__isnull=True)
        ).first()
```

---

## Fluxo de Classificação

```mermaid
flowchart TD
    A[Item Chega para Classificação] --> B{Existe no Catálogo Mestre?}
    B -->|Sim| C[Score 100 - Automático]
    B -->|Não| D{Regex/Palavras-chave ≥ 80?}
    D -->|Sim| E[Score Regex - Automático]
    D -->|Não| F{Similaridade ≥ 70?}
    F -->|Sim| G[Score Similaridade - Automático]
    F -->|Não| H[Score < 50 - Fila Revisão]
    H --> I[Dashboard Revisão Humana]
    I --> J[Validação Manual]
    J --> K[Atualiza Catálogo/Score]
```

---

## Interface de Revisão (Dashboard)

| Componente | Descrição |
|------------|-----------|
| **Fila Pendente** | Lista itens `score < 50` ordenados por data |
| **Detalhe Item** | Código, descrição, tabela, evidências (catálogo/regex/similaridade) |
| **Ações** | ✅ Confirmar OPME / ✅ Confirmar Material / ✅ Confirmar Medicamento / ❌ Rejeitar |
| **Histórico** | Log de decisões por usuário |
| **Estatísticas** | Taxa automática vs manual, tempo médio revisão |

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-001** | Item com código no catálogo | Classificação automática score 100, origem `catalogo` |
| **AC-002** | Item sem catálogo, regex "STENT" na descrição | Score ≥80, origem `regex`, tipo `opme` |
| **AC-003** | Item sem catálogo/regex, similaridade 85% com "STENT CORONARIANO" | Score 85, origem `similaridade`, tipo `opme` |
| **AC-004** | Item sem evidências fortes | Score <50, vai para fila revisão, status `pendente_revisao` |
| **AC-005** | Revisor aprova "OPME" na fila | Item atualizado, `tipo_confirmado=opme`, `usuario_revisor` preenchido |
| **AC-006** | Catálogo versionado | Itens usam catálogo vigente na data do item (`vigencia_inicio` ≤ data ≤ `vigencia_fim`) |
| **AC-007** | Auditoria completa | Toda decisão registrada em `ClassificacaoRevisao` com `classificacao_origem`, `score_breakdown` |

---

## Fora de Escopo (Esta Feature)

- Treinamento de modelo ML customizado (usar TF-IDF/embedding pré-treinado)
- Integração com catálogos externos (GS1, ANVISA) via API
- ML ativo contínuo (retrain automático) — Feature futura
- API pública de classificação

---

## Perguntas em Aberto

1. **Embedding**: Usar `sentence-transformers` (local) ou API OpenAI? → Recomendação: `all-MiniLM-L6-v2` local (privacidade, custo zero)
2. **Regex Inicial**: Lista seed de 50-100 palavras-chave OPME — fonte? TUSS + literatura + especialistas
3. **Thresholds**: 80/70/50 fixos ou configuráveis por tenant? → Começar fixos, tornar configurável depois
4. **Migração Dados Existentes**: Re-processar itens `OUTRO`/`MATERIAL_COMUM` da base histórica? → Batch job pós-deploy

---

## Dependências

| Dependência | Versão | Uso |
|-------------|--------|-----|
| `sentence-transformers` | ≥2.2.0 | Embeddings locais (all-MiniLM-L6-v2) |
| `scikit-learn` | ≥1.3 | TF-IDF fallback / cosine similarity |
| `pgvector` | ≥0.2.0 | Armazenar/buscar embeddings no PostgreSQL |
| `django-pgvector` | ≥0.1 | Integração Django ORM + pgvector |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Models + Migrations | 3 | 0.5 dia |
| Catálogo Seed (TUSS) | 2 | 1 dia |
| Classificador Service | 5 | 1.5 dias |
| Regex Engine + Seed | 3 | 0.5 dia |
| Similarity Engine (TF-IDF + Embedding) | 4 | 1 dia |
| Fila Revisão (Models + Views + API) | 5 | 1 dia |
| Dashboard Revisão (Frontend) | 6 | 2 dias |
| Testes + Seed Catálogo TUSS | 6 | 1 dia |
| **Total** | **31** | **~7 dias** |

---

## Próximos Passos (Quando Ativar)

1. **Criar branch** `feature/004-classificacao-avancada`
2. **Implementar Models + Migrations** (T001-T003)
3. **Seed Catálogo TUSS** (T004) — CSV oficial ANS
4. **Implementar Classificador Service** (T005-T008)
5. **API + Views Revisão** (T009-T012)
6. **Frontend Dashboard Revisão** (T013-T015)
6. **Testes + Batch Migração Histórica** (T016-T018)
7. **Validação + DoD** (T019-T020)

---

> **Nota**: Esta feature está **documentada e pronta para implementação**. Não iniciar desenvolvimento até validação com stakeholders e priorização no backlog.