# Feature 004: Classificação Avançada - Plano Técnico

## Visão Geral

Esta feature estende a classificação atual (Feature 001-003) adicionando camadas inteligentes para separar OPME de Materiais/Medicamentos.

---

## Arquitetura

### Models Novos

```python
# apps/catalogo/models.py

class CatalogoOPME(models.Model):
    id = UUIDField(pk=True, default=uuid4)
    codigo_tuss = CharField(max_length=20, unique=True)
    descricao = TextField()
    tipo = CharField(max_length=20, choices=[('opme','OPME'),('material','Material Comum'),('medicamento','Medicamento')])
    palavras_chave = ArrayField(CharField(max_length=100), blank=True, default=list)
    embedding = ArrayField(FloatField(), blank=True, null=True)  # 384 dims all-MiniLM-L6-v2
    vigencia_inicio = DateField()
    vigencia_fim = DateField(null=True, blank=True)
    ativo = BooleanField(default=True)
    criado_em = DateTimeField(auto_now_add=True)
    atualizado_em = DateTimeField(auto_now=True)

    class Meta:
        db_table = 'catalogo_opme'
        indexes = [
            models.Index(fields=['codigo_tuss']),
            models.Index(fields=['tipo']),
            models.Index(fields=['ativo']),
        ]

class ClassificacaoRevisao(models.Model):
    """Fila de revisão humana"""
    id = UUIDField(pk=True, default=uuid4, editable=False)
    item_conta = ForeignKey('contas.ItemConta', on_delete=CASCADE, related_name='revisoes')
    codigo_item = CharField(max_length=50)
    descricao = TextField()
    codigo_tabela = CharField(max_length=10)
    
    # Evidências
    catalogo_match = ForeignKey('CatalogoOPME', null=True, blank=True, on_delete=SET_NULL, related_name='revisoes')
    regex_matches = ArrayField(CharField(max_length=100), default=list)
    similaridade_score = DecimalField(max_digits=5, decimal_places=2, null=True, blank=True)
    similaridade_top3 = JSONField(default=dict)  # {codigo_tuss: score}
    
    # Decisão
    score_final = IntegerField()  # 0-100
    tipo_sugerido = CharField(max_length=20, choices=[('opme','OPME'),('material','Material'),('medicamento','Medicamento')])
    tipo_confirmado = CharField(max_length=20, choices=[('opme','OPME'),('material','Material'),('medicamento','Medicamento')], null=True, blank=True)
    usuario_revisor = ForeignKey(settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=SET_NULL, related_name='revisoes_classificacao')
    revisado_em = DateTimeField(null=True, blank=True)
    
    # Auditoria
    classificacao_origem = CharField(max_length=30)  # catalogo/regex/similaridade/manual
    score_breakdown = JSONField(default=dict)  # {catalogo:80, regex:60, similaridade:40}
    criado_em = DateTimeField(auto_now_add=True)
    revisado_em = DateTimeField(null=True, blank=True)
    
    class Meta:
        db_table = 'classificacao_revisao'
        ordering = ['-criado_em']
        indexes = [
            models.Index(fields=['tipo_confirmado']),
            models.Index(fields=['score_final']),
            models.Index(fields=['criado_em']),
        ]
```

### Migrações

```bash
python manage.py makemigrations catalogo
python manage.py migrate
```

---

## Serviços

### 1. RegexEngine

```python
# apps/catalogo/services/regex_engine.py

class RegexEngine:
    def __init__(self):
        # Palavras-chave OPME (seed inicial)
        self.opme_keywords = [
            r'\bSTENT\b', r'\bPR[ÓO]TESE\b', r'\bPARAFUSO\b', r'\bPLACA\b',
            r'\bHASTE\b', r'\bFIO\s+GUIA\b', r'\bCATHETER\b', r'\bCATETER\b',
            r'\bINTRODUTOR\b', r'\bGUIA\b', r'\bMANDRIL\b', r'\bANCORA\b',
            r'\bSUTURA\b', r'\bCLIP\b', r'\bGRAMPO\b', r'\bANEL\b',
            r'\bVALVULA\b', r'\bPROTESE\b', r'\bORTOPE[DDE]\b', r'\bNEURO\b',
            r'\bCARDIO\b', r'\bVASCULAR\b', r'\bORTOP[EÉ]DIC\b',
        ]
        self.material_keywords = [
            r'\bGAZE\b', r'\bALGOD[ÃA]O\b', r'\bBANDAGEM\b', r'\bESPARADRAPO\b',
            r'\bLUVA\b', r'\bMASCARA\b', r'\bTOUCA\b', r'\bPROP[EÉ]\b',
            r'\bSERINGA\b', r'\bAGULHA\b', r'\bEQUIPO\b', r'\bSORO\b',
        ]
        
        self.opme_pattern = re.compile('|'.join(self.opme_keywords), re.IGNORECASE)
        self.material_pattern = re.compile('|'.join(self.material_keywords), re.IGNORECASE)
    
    def analisar(self, descricao: str) -> tuple[int, list[str]]:
        """Retorna (score_0_100, lista_matches)"""
        if not descricao:
            return 0, []
        
        desc = descricao.upper()
        opme_matches = self.opme_pattern.findall(desc)
        material_matches = self.material_pattern.findall(desc)
        
        all_matches = opme_matches + material_matches
        
        if not all_matches:
            return 0, []
        
        # Score baseado em matches OPME (peso maior)
        opme_score = len(opme_matches) * 30
        material_score = len(material_matches) * 20
        score = min(100, opme_score + material_score)
        
        return min(score, 100), all_matches
    
    def mapear_tipo(self, matches: list) -> str:
        if any('STENT' in m or 'PRÓTESE' in m or 'PROTESE' in m for m in matches):
            return 'opme'
        return 'material'
```

### 2. SimilarityEngine

```python
# apps/catalogo/services/similarity_engine.py

class SimilarityEngine:
    def __init__(self):
        self.model = None
        self._carregar_modelo()
        self._cache_embeddings = {}
    
    def _carregar_modelo(self):
        try:
            from sentence_transformers import SentenceTransformer
            self.model = SentenceTransformer('all-MiniLM-L6-v2')  # 384 dims, rápido
        except ImportError:
            logger.warning('sentence-transformers não instalado, usando TF-IDF fallback')
            from sklearn.feature_extraction.text import TfidfVectorizer
            from sklearn.metrics.pairwise import cosine_similarity
            self.vectorizer = TfidfVectorizer(max_features=5000, ngram_range=(1,2))
            self._tfidf_fitted = False
    
    def _get_embedding(self, texto: str) -> np.ndarray:
        if self.model:
            return self.model.encode(texto, normalize_embeddings=True)
        else:
            # TF-IDF fallback
            if not self._tfidf_fitted:
                # Precisa fit com corpus do catálogo
                pass
            return self.vectorizer.transform([texto]).toarray()[0]
    
    def comparar(self, descricao: str, top_k: int = 3) -> tuple[float, list]:
        """
        Retorna (score_max, lista_top_k)
        Cada item: {codigo_tuss, descricao, tipo, score}
        """
        if not self.model and not hasattr(self, 'vectorizer'):
            return 0.0, []
        
        from apps.catalogo.models import CatalogoOPME
        from django.db.models import Q
        from django.utils import timezone
        
        now = timezone.now().date()
        catalogo = CatalogoOPME.objects.filter(
            ativo=True,
            vigencia_inicio__lte=timezone.now().date(),
            Q(vigencia_fim__gte=timezone.now().date()) | Q(vigencia_fim__isnull=True)
        ).values('codigo_tuss', 'descricao', 'tipo', 'embedding')
        
        if not catalogo.exists():
            return 0.0, []
        
        query_emb = self._get_embedding(descricao)
        
        resultados = []
        for item in catalogo:
            if item['embedding']:
                item_emb = np.array(item['embedding'])
                score = float(np.dot(query_emb, item_emb))  # cosine similarity (normalizados)
            else:
                score = 0.0
            
            resultados.append({
                'codigo_tuss': item['codigo_tuss'],
                'descricao': item['descricao'],
                'tipo': item['tipo'],
                'score': score
            })
        
        resultados.sort(key=lambda x: x['score'], reverse=True)
        top_k = resultados[:top_k]
        score_max = top_k[0]['score'] * 100 if top_k else 0.0
        
        return min(score_max, 100), top_k
```

### 3. Classificador Principal

```python
# apps/catalogo/services/classificador.py

class ClassificadorAvancado:
    def __init__(self):
        self.regex_engine = RegexEngine()
        self.similarity_engine = SimilarityEngine()
        self._catalogo_cache = None
        self._cache_timestamp = None
    
    def _carregar_catalogo_ativo(self):
        """Cache do catálogo ativo (TTL 5min)"""
        from apps.catalogo.models import CatalogoOPME
        from django.utils import timezone
        now = timezone.now()
        
        if self._catalogo_cache and self._cache_timestamp and (timezone.now() - self._cache_timestamp).seconds < 300:
            return self._catalogo_cache
        
        now_date = timezone.now().date()
        self._catalogo_cache = list(CatalogoOPME.objects.filter(
            ativo=True,
            vigencia_inicio__lte=timezone.now().date(),
            Q(vigencia_fim__gte=timezone.now().date()) | Q(vigencia_fim__isnull=True)
        ).values('codigo_tuss', 'descricao', 'tipo', 'palavras_chave', 'embedding'))
        
        self._cache_timestamp = timezone.now()
        return self._catalogo_cache
    
    def classificar(self, item_conta) -> dict:
        """
        Retorna:
        {
            'tipo': 'opme'|'material'|'medicamento',
            'score': 0-100,
            'origem': 'catalogo'|'regex'|'similaridade'|'manual',
            'evidencias': {...},
            'precisa_revisao': bool
        }
        """
        # 1. Catálogo Mestre (prioridade máxima)
        match = self._buscar_catalogo_exato(item_conta.codigo_item)
        if match:
            return self._resultado('catalogo', 100, match['tipo'], {'catalogo': match['codigo_tuss']})
        
        # 2. Regex/Palavras-chave
        regex_score, matches = self.regex_engine.analisar(item_conta.descricao)
        if regex_score >= 80:
            tipo = self._mapear_tipo_regex(matches)
            return self._resultado('regex', regex_score, tipo, {'regex_matches': matches})
        
        # 3. Similaridade Textual
        sim_score, top_matches = self.similarity_engine.comparar(item_conta.descricao)
        if sim_score >= 70:
            return self._resultado('similaridade', sim_score, top_matches[0]['tipo'], {'similaridade': top_matches})
        
        # 4. Fallback → Fila Revisão
        return self._resultado('revisao', 0, 'outro', {'revisao_necessaria': True})
    
    def _buscar_catalogo_exato(self, codigo_item):
        for item in self._carregar_catalogo_ativo():
            if item['codigo_tuss'] == codigo_item:
                return item
        return None
    
    def _mapear_tipo_regex(self, matches):
        for m in matches:
            if any(k in m.upper() for m in ['STENT', 'PRÓTESE', 'PROTESE', 'PARAFUSO', 'PLACA', 'HASTE']):
                return 'opme'
        return 'material'
    
    def _resultado(self, origem, score, tipo, evidencias):
        return {
            'tipo': tipo,
            'score': score,
            'origem': origem,
            'evidencias': evidencias,
            'precisa_revisao': score < 50
        }
```

---

## API Endpoints

```python
# apps/catalogo/views.py

class CatalogoOPMEViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = CatalogoOPME.objects.filter(ativo=True)
    serializer_class = CatalogoOPMESerializer
    filterset_fields = ['tipo', 'ativo']
    search_fields = ['codigo_tuss', 'descricao', 'palavras_chave']


class ClassificacaoRevisaoViewSet(viewsets.ModelViewSet):
    serializer_class = ClassificacaoRevisaoSerializer
    permission_classes = [permissions.IsAuthenticated]
    filterset_fields = ['tipo_confirmado', 'classificacao_origem', 'score_final']
    ordering = ['-criado_em']
    
    def get_queryset(self):
        user = self.request.user
        qs = self.queryset.select_related('usuario_revisor', 'item_conta')
        if user.perfil == 'administrador':
            return qs
        return qs.filter(Q(item_conta__conta__unidade__in=user.unidades.all()) | Q(usuario_revisor=user))
    
    @action(detail=True, methods=['post'])
    def aprovar(self, request, pk=None):
        revisao = self.get_object()
        tipo = request.data.get('tipo_confirmado')
        if tipo not in ['opme', 'material', 'medicamento']:
            return Response({'error': 'Tipo inválido'}, status=400)
        
        revisao.tipo_confirmado = tipo
        revisao.usuario_revisor = request.user
        revisao.revisado_em = timezone.now()
        revisao.classificacao_origem = 'manual'
        revisao.save()
        
        # Opcional: atualizar ItemConta
        revisao.item_conta.tipo_item = tipo.upper()
        revisao.item_conta.classificacao_origem = 'manual'
        revisao.item_conta.save(update_fields=['tipo_item', 'classificacao_origem'])
        
        return Response({'status': 'aprovado', 'tipo': tipo})
    
    @action(detail=True, methods=['post'])
    def rejeitar(self, request, pk=None):
        revisao = self.get_object()
        revisao.tipo_confirmado = 'rejeitado'
        revisao.usuario_revisor = request.user
        revisao.revisado_em = timezone.now()
        revisao.classificacao_origem = 'rejeitado'
        revisao.save()
        return Response({'status': 'rejeitado'})
```

---

## Seed Catálogo TUSS (Inicial)

```python
# apps/catalogo/management/commands/seed_catalogo_opme.py

CATALOGO_SEED = [
    # OPME
    {'codigo_tuss': '88888882', 'descricao': 'MAT/MED/OPME AGREGADO', 'tipo': 'opme', 'palavras_chave': ['AGREGADO', 'OPME']},
    {'codigo_tuss': '88888883', 'descricao': 'OPME AGREGADO', 'tipo': 'opme', 'palavras_chave': ['AGREGADO', 'OPME']},
    {'codigo_tuss': '40901035', 'descricao': 'STENT CORONARIANO FARMACOLOGICO', 'tipo': 'opme', 'palavras_chave': ['STENT', 'CORONARIANO', 'FARMACOLOGICO']},
    {'codigo_tuss': '40901036', 'descricao': 'STENT CORONARIANO CONVENCIONAL', 'tipo': 'opme', 'palavras_chave': ['STENT', 'CORONARIANO']},
    {'codigo_tuss': '40901037', 'descricao': 'STENT PERIFERICO', 'tipo': 'opme', 'palavras_chave': ['STENT', 'PERIFERICO']},
    {'codigo_tuss': '40901038', 'descricao': 'STENT BILIAR', 'tipo': 'opme', 'palavras_chave': ['STENT', 'BILIAR']},
    {'codigo_tuss': '40901039', 'descricao': 'STENT UROLOGICO', 'tipo': 'opme', 'palavras_chave': ['STENT', 'UROLOGICO']},
    {'codigo_tuss': '40901040', 'descricao': 'PRÓTESE DE JOELHO TOTAL', 'tipo': 'opme', 'palavras_chave': ['PROTESE', 'JOELHO', 'TOTAL']},
    {'codigo_tuss': '40901041', 'descricao': 'PRÓTESE DE QUADRIL TOTAL', 'tipo': 'opme', 'palavras_chave': ['PROTESE', 'QUADRIL', 'TOTAL']},
    {'codigo_tuss': '40901042', 'descricao': 'PRÓTESE DE OMBRO', 'tipo': 'opme', 'palavras_chave': ['PROTESE', 'OMBRO']},
    {'codigo_tuss': '40901043', 'descricao': 'PARAFUSO PEDICULAR', 'tipo': 'opme', 'palavras_chave': ['PARAFUSO', 'PEDICULAR']},
    {'codigo_tuss': '40901044', 'descricao': 'PLACA DE FIXACAO', 'tipo': 'opme', 'palavras_chave': ['PLACA', 'FIXACAO']},
    {'codigo_tuss': '40901045', 'descricao': 'HASTE INTRAMEDULAR', 'tipo': 'opme', 'palavras_chave': ['HASTE', 'INTRAMEDULAR']},
    {'codigo_tuss': '40901046', 'descricao': 'ANCORA DE SUTURA', 'tipo': 'opme', 'palavras_chave': ['ANCORA', 'SUTURA']},
    {'codigo_tuss': '40901047', 'descricao': 'CLIP HEMOSTATICO', 'tipo': 'opme', 'palavras_chave': ['CLIP', 'HEMOSTATICO']},
    {'codigo_tuss': '40901048', 'descricao': 'STENT URETERAL', 'tipo': 'opme', 'palavras_chave': ['STENT', 'URETERAL']},
    {'codigo_tuss': '40901049', 'descricao': 'CATHETER VASCULAR', 'tipo': 'opme', 'palavras_chave': ['CATHETER', 'VASCULAR']},
    {'codigo_tuss': '40901050', 'descricao': 'INTRODUTOR VASCULAR', 'tipo': 'opme', 'palavras_chave': ['INTRODUTOR', 'VASCULAR']},
    
    # Materiais Comuns (Tabela 19)
    {'codigo_tuss': '0000171520', 'descricao': 'FIO VICRYL PLUS FECH.GERAL', 'tipo': 'material', 'palavras_chave': ['FIO', 'VICRYL', 'SUTURA']},
    {'codigo_tuss': '0000093689', 'descricao': 'FIO VICRYL PLUS UROLOGIA', 'tipo': 'material', 'palavras_chave': ['FIO', 'VICRYL', 'UROLOGIA']},
    {'codigo_tuss': '0000025900', 'descricao': 'CATETER PERIFERICO', 'tipo': 'material', 'palavras_chave': ['CATETER', 'PERIFERICO']},
    {'codigo_tuss': '0000167413', 'descricao': 'EQUIPO MACRO C/FILTRO', 'tipo': 'material', 'palavras_chave': ['EQUIPO', 'FILTRO']},
    {'codigo_tuss': '0000767285', 'descricao': 'EQUIPO P/INFUSAO MULTIPLA 2VIAS', 'tipo': 'material', 'palavras_chave': ['EQUIPO', 'INFUSAO']},
    {'codigo_tuss': '0000296545', 'descricao': 'LUVA CIRURGICA LATEX C/PO', 'tipo': 'material', 'palavras_chave': ['LUVA', 'CIRURGICA', 'LATEX']},
    {'codigo_tuss': '0000102393', 'descricao': 'LAMINA BISTURI', 'tipo': 'material', 'palavras_chave': ['LAMINA', 'BISTURI']},
    {'codigo_tuss': '0000000117', 'descricao': 'TORNEIRA 3VIAS', 'tipo': 'material', 'palavras_chave': ['TORNEIRA', '3VIAS']},
    {'codigo_tuss': '0000053254', 'descricao': 'SONDA ENDOTRAQUEAL ARAMADA PVC', 'tipo': 'material', 'palavras_chave': ['SONDA', 'ENDOTRAQUEAL', 'PVC']},
    {'codigo_tuss': '0000089931', 'descricao': 'SERINGA 20ML', 'tipo': 'material', 'palavras_chave': ['SERINGA', '20ML']},
    {'codigo_tuss': '0000064646', 'descricao': 'SERINGA C/AG.LATERAL', 'tipo': 'material', 'palavras_chave': ['SERINGA', 'AGULHA']},
    {'codigo_tuss': '0000157813', 'descricao': 'SERINGA DESC.10ML', 'tipo': 'material', 'palavras_chave': ['SERINGA', '10ML']},
    {'codigo_tuss': '0000043863', 'descricao': 'SONDA ASPIRACAO', 'tipo': 'material', 'palavras_chave': ['SONDA', 'ASPIRACAO']},
    
    # Medicamentos (Tabela 20)
    {'codigo_tuss': '2000060829', 'descricao': 'AGUA P/INJECAO', 'tipo': 'medicamento', 'palavras_chave': ['AGUA', 'INJECAO']},
    {'codigo_tuss': '2000080013', 'descricao': 'SULFATO DE MAGNESIO', 'tipo': 'medicamento', 'palavras_chave': ['SULFATO', 'MAGNESIO']},
    {'codigo_tuss': '0000075119', 'descricao': 'CLORIDRATO DEXMEDETOMIDINA', 'tipo': 'medicamento', 'palavras_chave': ['DEXMEDETOMIDINA']},
    {'codigo_tuss': '0000075028', 'descricao': 'DIPIRONA SODICA', 'tipo': 'medicamento', 'palavras_chave': ['DIPIRONA', 'SODICA']},
    {'codigo_tuss': '2000061962', 'descricao': 'TRAMAL 50MG', 'tipo': 'medicamento', 'palavras_chave': ['TRAMAL', '50MG']},
]

def seed_catalogo():
    from apps.catalogo.models import CatalogoOPME
    from django.utils import timezone
    from datetime import date
    
    for item in CATALOGO_SEED:
        CatalogoOPME.objects.update_or_create(
            codigo_tuss=item['codigo_tuss'],
            defaults={
                'descricao': item['descricao'],
                'tipo': item['tipo'],
                'palavras_chave': item.get('palavras_chave', []),
                'vigencia_inicio': date(2020, 1, 1),
                'ativo': True,
            }
        )
```

---

## Templates Frontend (Dashboard Revisão)

```
frontend/lib/features/catalogo/
├── presentation/
│   ├── screens/
│   │   ├── revisao_lista_screen.dart      # Lista paginada com filtros
│   │   ├── revisao_detalhe_screen.dart    # Detalhe + ações aprovar/rejeitar
│   │   └── catalogo_lista_screen.dart     # Gerenciamento catálogo
│   └── widgets/
│       ├── revisao_card.dart
│       ├── evidencias_panel.dart          # Mostra regex/similaridade/catalogo
│       └── acoes_revisao.dart             # Botões aprovar/rejeitar
```

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `test_models.py` | Criação, validação, indexes |
| `test_regex_engine.py` | Matches, scores, mapeamento tipo |
| `test_similarity_engine.py` | Embeddings, TF-IDF fallback, top-k |
| `test_classificador.py` | Fluxo completo (catalogo→regex→similariade→revisao) |
| `test_views.py` | CRUD revisão, aprovar/rejeitar, permissões |
| `test_seed.py` | Seed carrega catálogo base |

---

## Estimativa de Esforço (Revisão)

| Fase | Tasks | Esforço |
|------|-------|---------|
| Models + Migrations | 4 | 0.5 dia |
| Seed Catálogo TUSS (CSV ANS) | 2 | 1 dia |
| RegexEngine + Seed | 3 | 0.5 dia |
| SimilarityEngine (TF-IDF + Embedding) | 4 | 1.5 dias |
| Classificador Service | 5 | 1.5 dias |
| Models Revisão + API | 5 | 1 dia |
| Dashboard Frontend | 6 | 2 dias |
| Testes + Seed TUSS Completo | 6 | 1.5 dias |
| **Total** | **32** | **~8 dias** |

---

## Próximos Passos (Quando Ativar)

1. `git checkout -b feature/004-classificacao-avancada`
2. `python manage.py startapp catalogo`
3. Implementar Models + Migrations (T001-T003)
4. Seed Catálogo TUSS (T004) — CSV oficial ANS
5. Implementar Serviços (T005-T008)
6. API + Views Revisão (T009-T012)
6. Frontend Dashboard (T013-T015)
7. Testes + Batch Migração Histórica (T016-T018)
7. Validação + DoD (T019-T020)

---

> **Status**: 📋 **Documentado e pronto para implementação**. Aguardando priorização no backlog.