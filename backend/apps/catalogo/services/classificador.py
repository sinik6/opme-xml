"""
Serviço de Classificação Avançada de Itens (Feature 004).

Implementa classificação em camadas:
1. Catálogo Mestre (prioridade máxima) - score 100
2. Regex/Palavras-chave - score configurável (default 80)
3. Similaridade Textual (TF-IDF + Embedding) - score configurável (default 70)
4. Fila de Revisão Humana - score < 50
"""
import logging
import re
from dataclasses import dataclass
from decimal import Decimal
from typing import Any

from django.db.models import Q
from django.utils import timezone

logger = logging.getLogger(__name__)


@dataclass
class ResultadoClassificacao:
    """Resultado da classificação de um item."""
    tipo: str  # TipoItem choice
    score: int  # 0-100
    origem: str  # OrigemClassificacao choice
    evidencias: dict
    precisa_revisao: bool = False


class RegexEngine:
    """
    Motor de regex/palavras-chave para classificação textual.
    Carrega padrões do catálogo OPME e aplica na descrição do item.
    """

    # Palavras-chave seed para OPME (base TUSS + literatura)
    PALAVRAS_CHAVE_OPME = [
        # Próteses e órteses
        r'\bprotese\b', r'\bortese\b', r'\bimplante\b',
        # Cardiovascular
        r'\bstent\b', r'\bvalvula\b', r'\bmarcapasso\b', r'\bdesfibrilador\b',
        r'\beletrodo\b', r'\bcateter\s+cardiac', r'\bbalao\s+coronari',
        # Ortopedia
        r'\bparafuso\b', r'\bplaca\b', r'\bpino\b', r'\bfio\s+guia\b',
        r'\bcage\b', r'\benxerto\s+osseo\b', r'\bsubstituto\s+osseo\b',
        r'\bancora\b', r'\bsutura\s+absorv', r'\bmalha\b',
        # Neuro
        r'\bshunt\b', r'\bvalvula\s+program', r'\bcranio\b',
        # Oftalmologia
        r'\blente\s+intraocular\b', r'\biol\b', r'\banel\s+intracorne',
        # Cirurgia geral
        r'\bgrampeador\b', r'\brecarga\s+grampeador\b', r'\bstapler\b',
        r'\bclip\b', r'\bligasure\b', r'\bharmonic\b',
        # Urologia
        r'\bstent\s+ureter', r'\bduplo\s+j\b', r'\bcateter\s+duplo',
        # Materiais especiais
        r'\bbiotecido\b', r'\bmembrana\b', r'\bcola\s+biologica\b',
        r'\badesivo\s+biologico\b', r'\bselante\b',
    ]

    # Palavras-chave para medicamentos
    PALAVRAS_CHAVE_MEDICAMENTO = [
        r'\bmedicamento\b', r'\bremedio\b', r'\bdroga\b',
        r'\binjetavel\b', r'\bampola\b', r'\bfrasco\b',
        r'\bcomprimido\b', r'\bcapsula\b', r'\bxsarope\b',
        r'\bsolucao\b', r'\bconcentrado\b', r'\bdiluente\b',
    ]

    # Palavras-chave para materiais comuns (não OPME)
    PALAVRAS_CHAVE_MATERIAL_COMUM = [
        r'\bluva\b', r'\bmacara\b', r'\btouca\b', r'\bavent\b',
        r'\bgaze\b', r'\balgodao\b', r'\besparadrap\b', r'\bcurativ\b',
        r'\bseringa\b', r'\bagulha\b', r'\btonel\b', r'\bcateter\s+venoso\b',
        r'\bcateter\s+periferico\b', r'\bequipo\b', r'\bburetrol\b',
        r'\bsoro\b', r'\bsol\b', r'\bsalin\b', r'\bglicose\b',
        r'\btamp\b', r'\bcompressa\b', r'\bfita\s+adesiva\b',
    ]

    def __init__(self):
        self._compilar_padroes()

    def _compilar_padroes(self):
        """Compila os padrões regex."""
        self.padroes_opme = [re.compile(p, re.IGNORECASE) for p in self.PALAVRAS_CHAVE_OPME]
        self.padroes_medicamento = [re.compile(p, re.IGNORECASE) for p in self.PALAVRAS_CHAVE_MEDICAMENTO]
        self.padroes_material_comum = [re.compile(p, re.IGNORECASE) for p in self.PALAVRAS_CHAVE_MATERIAL_COMUM]

    def analisar(self, descricao: str) -> tuple[int, list[str]]:
        """
        Analisa descrição e retorna (score, matches_encontrados).
        Score baseado em matches de OPME vs não-OPME.
        """
        if not descricao:
            return 0, []

        descricao_upper = descricao.upper()
        matches = []

        # Conta matches OPME
        opme_matches = 0
        for padrao in self.padroes_opme:
            if padrao.search(descricao):
                opme_matches += 1
                matches.append(padrao.pattern)

        # Conta matches não-OPME (reduz score)
        nao_opme_matches = 0
        for padrao in self.padroes_material_comum:
            if padrao.search(descricao):
                nao_opme_matches += 1
                matches.append(f"NÃO_OPME:{padrao.pattern}")

        # Score: 10 pontos por match OPME, -5 por match não-OPME, max 80
        score = min(80, max(0, opme_matches * 10 - nao_opme_matches * 5))

        if opme_matches > 0:
            return score, matches
        return 0, []


class SimilarityEngine:
    """
    Motor de similaridade textual usando TF-IDF (fallback) e Embeddings (preferencial).
    Compara descrição do item contra catálogo OPME vigente.
    """

    def __init__(self):
        self._tfidf_vectorizer = None
        self._tfidf_matrix = None
        self._catalogo_textos = []
        self._catalogo_items = []
        self._embedding_model = None
        self._embeddings_cache = {}
        self._carregar_modelo_embedding()

    def _carregar_modelo_embedding(self):
        """Tenta carregar sentence-transformers para embeddings locais."""
        try:
            from sentence_transformers import SentenceTransformer
            self._embedding_model = SentenceTransformer('all-MiniLM-L6-v2')
            logger.info("Modelo de embedding carregado: all-MiniLM-L6-v2")
        except ImportError:
            logger.warning("sentence-transformers não instalado. Usando TF-IDF como fallback.")
            self._embedding_model = None

    def _reconstruir_indice(self, catalogo_queryset):
        """Reconstrói índice TF-IDF e embeddings do catálogo."""
        from sklearn.feature_extraction.text import TfidfVectorizer
        import numpy as np

        self._catalogo_items = list(catalogo_queryset)
        self._catalogo_textos = [item.descricao_normalizada for item in self._catalogo_items if item.descricao_normalizada]

        if not self._catalogo_textos:
            self._tfidf_vectorizer = None
            self._tfidf_matrix = None
        else:
            # TF-IDF
            self._tfidf_vectorizer = TfidfVectorizer(
                ngram_range=(1, 2),
                max_features=5000,
                stop_words=None,
                min_df=1,
            )
            try:
                self._tfidf_matrix = self._tfidf_vectorizer.fit_transform(self._catalogo_textos)
            except ValueError:
                self._tfidf_vectorizer = None
                self._tfidf_matrix = None

        # Embeddings (se disponível)
        if self._embedding_model and self._catalogo_items:
            self._embeddings_cache = {}
            for item in self._catalogo_items:
                if item.descricao_normalizada:
                    embedding = self._embedding_model.encode(item.descricao_normalizada)
                    self._embeddings_cache[item.codigo_tuss] = embedding

    def comparar(self, descricao: str, catalogo_queryset=None) -> tuple[Decimal, list[dict]]:
        """
        Compara descrição com catálogo e retorna (score_max, top3_matches).
        Score 0-100 baseado em similaridade cosseno.
        """
        from decimal import Decimal
        import numpy as rend

        if catalogo_queryset is None:
            from apps.catalogo.models import CatalogoOPME
            from datetime import date
            catalogo_queryset = CatalogoOPME.objects.filter(
                ativo=True,
                vigencia_inicio__lte=date.today()
            ).filter(
                Q(vigencia_fim__isnull=True) | Q(vigencia_fim__gte=date.today())
            )

        # Reconstrói índice se necessário
        if self._tfidf_matrix is None or len(self._catalogo_items) != catalogo_queryset.count():
            self._reconstruir_indice(catalogo_queryset)

        if not self._catalogo_textos:
            return Decimal('0'), []

        descricao_norm = self._normalizar_texto(descricao)

        # Tenta embedding primeiro
        if self._embedding_model and self._embeddings_cache:
            return self._comparar_embedding(descricao_norm)

        # Fallback TF-IDF
        return self._comparar_tfidf(descricao_norm)

    def _normalizar_texto(self, texto: str) -> str:
        """Normaliza texto para comparação."""
        import unicodedata
        if not texto:
            return ''
        texto = texto.upper()
        texto = unicodedata.normalize('NFD', texto)
        texto = ''.join(c for c in texto if unicodedata.category(c) != 'Mn')
        texto = re.sub(r'[^\w\s]', ' ', texto)
        texto = re.sub(r'\s+', ' ', texto)
        return texto.strip()

    def _comparar_embedding(self, descricao_norm: str) -> tuple[Decimal, list[dict]]:
        """Compara usando embeddings vetoriais."""
        import numpy as np
        from decimal import Decimal

        query_embedding = self._embedding_model.encode(descricao_norm)
        top_matches = []

        for item in self._catalogo_items:
            if item.codigo_tuss in self._embeddings_cache:
                item_embedding = self._embeddings_cache[item.codigo_tuss]
                # Similaridade cosseno
                sim = np.dot(query_embedding, item_embedding) / (
                    np.linalg.norm(query_embedding) * np.linalg.norm(item_embedding)
                )
                if sim > 0.3:  # Threshold mínimo
                    top_matches.append({
                        'codigo_tuss': item.codigo_tuss,
                        'descricao': item.descricao[:100],
                        'tipo': item.tipo,
                        'score': round(float(sim) * 100, 1)
                    })

        top_matches.sort(key=lambda x: x['score'], reverse=True)
        top3 = top_matches[:3]

        if top3:
            return Decimal(str(top3[0]['score'])), top3
        return Decimal('0'), []

    def _comparar_tfidf(self, descricao_norm: str) -> tuple[Decimal, list[dict]]:
        """Compara usando TF-IDF (fallback)."""
        from sklearn.metrics.pairwise import cosine_similarity
        from decimal import Decimal

        query_vec = self._tfidf_vectorizer.transform([descricao_norm])
        sims = cosine_similarity(query_vec, self._tfidf_matrix).flatten()

        top_indices = sims.argsort()[-3:][::-1]
        top_matches = []

        for idx in top_indices:
            if sims[idx] > 0.1:
                item = self._catalogo_items[idx]
                top_matches.append({
                    'codigo_tuss': item.codigo_tuss,
                    'descricao': item.descricao[:100],
                    'tipo': item.tipo,
                    'score': round(float(sims[idx]) * 100, 1)
                })

        if top_matches:
            return Decimal(str(top_matches[0]['score'])), top_matches
        return Decimal('0'), []


class ClassificadorAvancado:
    """
    Classificador principal que orquestra as camadas de classificação.
    """

    # Thresholds (configuráveis via settings futuramente)
    THRESHOLD_CATALOGO = 100
    THRESHOLD_REGEX_AUTO = 80
    THRESHOLD_REGEX_SUGESTAO = 60
    THRESHOLD_SIMILARIDADE_AUTO = 70
    THRESHOLD_SIMILARIDADE_SUGESTAO = 50
    THRESHOLD_REVISAO = 50

    def __init__(self):
        self.regex_engine = RegexEngine()
        self.similarity_engine = SimilarityEngine()

    def classificar(self, item_conta) -> ResultadoClassificacao:
        """
        Classifica um ItemConta usando as camadas em ordem de prioridade.

        Returns:
            ResultadoClassificacao com tipo, score, origem, evidências
        """
        from apps.catalogo.models import CatalogoOPME, OrigemClassificacao, TipoItem
        from datetime import date

        codigo_item = item_conta.codigo_item or ''
        descricao = item_conta.descricao or ''
        codigo_tabela = item_conta.codigo_tabela or ''

        # CAMADA 1: Catálogo Mestre (código exato + vigência)
        catalogo_match = self._buscar_catalogo_exato(codigo_item, item_conta.data_utilizacao)
        if catalogo_match:
            return ResultadoClassificacao(
                tipo=catalogo_match.tipo,
                score=self.THRESHOLD_CATALOGO,
                origem=OrigemClassificacao.CATALOGO,
                evidencias={'catalogo': {
                    'codigo_tuss': catalogo_match.codigo_tuss,
                    'descricao': catalogo_match.descricao[:100],
                    'tipo': catalogo_match.tipo,
                }},
                precisa_revisao=False
            )

        # CAMADA 2: Regex/Palavras-chave na descrição
        regex_score, regex_matches = self.regex_engine.analisar(descricao)
        if regex_score >= self.THRESHOLD_REGEX_AUTO:
            tipo = self._mapear_tipo_por_matches(regex_matches)
            return ResultadoClassificacao(
                tipo=tipo,
                score=regex_score,
                origem=OrigemClassificacao.REGEX,
                evidencias={'regex': {'matches': regex_matches, 'score': regex_score}},
                precisa_revisao=False
            )

        # CAMADA 3: Similaridade textual
        sim_score, top_matches = self.similarity_engine.comparar(descricao)
        if sim_score >= self.THRESHOLD_SIMILARIDADE_AUTO:
            tipo_sugerido = top_matches[0]['tipo'] if top_matches else TipoItem.OUTRO
            return ResultadoClassificacao(
                tipo=tipo_sugerido,
                score=int(sim_score),
                origem=OrigemClassificacao.SIMILARIDADE,
                evidencias={'similaridade': {'top3': top_matches, 'score': float(sim_score)}},
                precisa_revisao=False
            )

        # CAMADA 4: Score médio - sugerir mas pedir revisão
        if regex_score >= self.THRESHOLD_REGEX_SUGESTAO or sim_score >= self.THRESHOLD_SIMILARIDADE_SUGESTAO:
            tipo_sugerido = self._determinar_tipo_sugerido(regex_matches, top_matches, codigo_tabela)
            score_final = max(regex_score, int(sim_score))
            return ResultadoClassificacao(
                tipo=tipo_sugerido,
                score=score_final,
                origem=OrigemClassificacao.REGEX if regex_score >= sim_score else OrigemClassificacao.SIMILARIDADE,
                evidencias={
                    'regex': {'matches': regex_matches, 'score': regex_score},
                    'similaridade': {'top3': top_matches, 'score': float(sim_score)}
                },
                precisa_revisao=True
            )

        # CAMADA 5: Fallback - fila de revisão
        tipo_fallback = self._classificar_fallback(codigo_item, codigo_tabela)
        return ResultadoClassificacao(
            tipo=tipo_fallback,
            score=0,
            origem=OrigemClassificacao.NAO_CLASSIFICADO,
            evidencias={
                'regex': {'matches': regex_matches, 'score': regex_score},
                'similaridade': {'top3': top_matches, 'score': float(sim_score)},
                'fallback': True
            },
            precisa_revisao=True
        )

    def _buscar_catalogo_exato(self, codigo_item: str, data_utilizacao=None):
        """Busca item no catálogo OPME por código exato e vigência."""
        from apps.catalogo.models import CatalogoOPME
        from datetime import date

        if not codigo_item:
            return None

        if data_utilizacao is None:
            data_utilizacao = date.today()

        return CatalogoOPME.objects.filter(
            codigo_tuss=codigo_item,
            ativo=True,
            vigencia_inicio__lte=data_utilizacao
        ).filter(
            Q(vigencia_fim__isnull=True) | Q(vigencia_fim__gte=data_utilizacao)
        ).first()

    def _mapear_tipo_por_matches(self, matches: list[str]) -> str:
        """Determina tipo baseado nos matches regex encontrados."""
        from apps.catalogo.models import TipoItem

        matches_str = ' '.join(matches).lower()
        if any('nao_opme' in m.lower() for m in matches):
            return TipoItem.MATERIAL_COMUM
        return TipoItem.OPME

    def _determinar_tipo_sugerido(self, regex_matches, top_matches, codigo_tabela):
        """Determina tipo sugerido combinando evidências."""
        from apps.catalogo.models import TipoItem

        # Se tem matches OPME fortes
        if any('stent' in m.lower() or 'protese' in m.lower() or 'ortese' in m.lower()
               for m in regex_matches):
            return TipoItem.OPME

        # Se similaridade sugere OPME
        if top_matches and top_matches[0]['tipo'] == TipoItem.OPME:
            return TipoItem.OPME

        # Por tabela
        if codigo_tabela == '19':
            return TipoItem.MATERIAL_COMUM  # Será refinado na revisão
        elif codigo_tabela == '20':
            return TipoItem.MEDICAMENTO
        elif codigo_tabela == '22':
            return TipoItem.TAXA_DIARIA

        return TipoItem.OUTRO

    def _classificar_fallback(self, codigo_item: str, codigo_tabela: str) -> str:
        """Classificação fallback baseada em regras simples (camadas 1-2 original)."""
        from apps.catalogo.models import TipoItem

        if codigo_item in ['88888882', '88888883']:
            return TipoItem.AGREGADO_MAT_MED_OPME
        elif codigo_tabela == '20':
            return TipoItem.MEDICAMENTO
        elif codigo_tabela == '19':
            return TipoItem.MATERIAL_COMUM
        elif codigo_tabela == '22' and len(codigo_item) == 8 and codigo_item.isdigit():
            return TipoItem.TAXA_DIARIA
        elif codigo_item.startswith('0000') and len(codigo_item) == 10:
            return TipoItem.MATERIAL_COMUM
        elif len(codigo_item) == 8 and codigo_item.isdigit():
            return TipoItem.TAXA_DIARIA
        return TipoItem.OUTRO

    def criar_ou_atualizar_revisao(self, item_conta, resultado: ResultadoClassificacao):
        """Cria ou atualiza registro na fila de revisão."""
        from apps.catalogo.models import ClassificacaoRevisao, StatusRevisao

        # Verifica se já existe revisão pendente para este item
        revisao, created = ClassificacaoRevisao.objects.update_or_create(
            item_conta=item_conta,
            status__in=[StatusRevisao.PENDENTE, StatusRevisao.EM_ANALISE],
            defaults={
                'codigo_item': item_conta.codigo_item or '',
                'descricao': item_conta.descricao or '',
                'descricao_normalizada': item_conta.descricao_normalizada or '',
                'codigo_tabela': item_conta.codigo_tabela or '',
                'catalogo_match': resultado.evidencias.get('catalogo', {}).get('codigo_tuss') and
                    self._buscar_catalogo_exato(resultado.evidencias['catalogo']['codigo_tuss']),
                'regex_matches': resultado.evidencias.get('regex', {}).get('matches', []),
                'similaridade_score': resultado.evidencias.get('similaridade', {}).get('score'),
                'similaridade_top3': resultado.evidencias.get('similaridade', {}).get('top3', {}),
                'score_final': resultado.score,
                'tipo_sugerido': resultado.tipo,
                'classificacao_origem': resultado.origem,
                'score_breakdown': {
                    'regex': resultado.evidencias.get('regex', {}).get('score', 0),
                    'similaridade': resultado.evidencias.get('similaridade', {}).get('score', 0),
                    'catalogo': 100 if resultado.origem == 'catalogo' else 0,
                },
            }
        )
        return revisao, created


# Instância singleton para uso nos tasks/parsers
classificador = ClassificadorAvancado()