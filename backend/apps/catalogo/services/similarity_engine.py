import logging
from dataclasses import dataclass
from datetime import date
from typing import Any

from django.db import DatabaseError, connection
from django.db.models import Count, Max, Q
from rapidfuzz import fuzz

try:
    from config.utils import normalizar_descricao
except ImportError:  # pragma: no cover - fallback defensivo
    import re
    import unicodedata

    def normalizar_descricao(descricao: str | None) -> str:
        if not descricao:
            return ""
        texto = unicodedata.normalize("NFD", str(descricao).upper())
        texto = "".join(ch for ch in texto if unicodedata.category(ch) != "Mn")
        texto = re.sub(r"[^\w\s]", " ", texto)
        texto = re.sub(r"\s+", " ", texto)
        return texto.strip()


logger = logging.getLogger(__name__)

_STOPWORDS_PT: frozenset[str] = frozenset(
    {
        "A",
        "AO",
        "AOS",
        "AS",
        "COM",
        "DA",
        "DAS",
        "DE",
        "DO",
        "DOS",
        "E",
        "EM",
        "NA",
        "NAS",
        "NO",
        "NOS",
        "O",
        "OS",
        "OU",
        "PARA",
        "PELA",
        "PELAS",
        "PELO",
        "PELOS",
        "POR",
        "SEM",
        "UM",
        "UMA",
    }
)


def _normalizar_tipo_catalogo(tipo: str | None) -> str:
    if not tipo:
        return "outro"
    valor = str(tipo).strip().lower()
    if valor == "material":
        return "material_comum"
    return valor


def _remover_stopwords(texto_norm: str) -> str:
    tokens = [tok for tok in texto_norm.split() if tok and tok not in _STOPWORDS_PT]
    return " ".join(tokens) if tokens else texto_norm


@dataclass(frozen=True)
class _CatalogoEntry:
    codigo_tuss: str
    descricao: str
    descricao_norm: str
    descricao_sem_stop: str
    tipo: str


class SimilarityEngine:
    """
    Motor determinístico leve de similaridade textual combinando PostgreSQL `pg_trgm`
    (`TrigramSimilarity`) e `rapidfuzz.fuzz` sobre texto normalizado de `CatalogoOPME`.
    Zero dependência de PyTorch ou modelos vetoriais pesados.
    """

    MIN_SCORE_FLOOR: float = 40.0

    def __init__(self) -> None:
        self._catalogo_entries: dict[str, _CatalogoEntry] = {}
        self._db_signature: tuple[Any, ...] | None = None

    @staticmethod
    def _vigentes_queryset(hoje: date | None = None):
        from apps.catalogo.models import CatalogoOPME

        ref_date = hoje or date.today()
        return CatalogoOPME.objects.filter(
            ativo=True,
            vigencia_inicio__lte=ref_date,
        ).filter(Q(vigencia_fim__gte=ref_date) | Q(vigencia_fim__isnull=True))

    def _obter_assinatura(self, hoje: date) -> tuple[Any, ...]:
        qs = self._vigentes_queryset(hoje)
        agg = qs.aggregate(total=Count("id"), max_att=Max("atualizado_em"))
        return (hoje, agg["total"] or 0, agg["max_att"])

    def _ensure_catalog_fresh(self, *, check_db: bool = True) -> None:
        hoje = date.today()
        if self._db_signature is not None and not check_db:
            return

        sig = self._obter_assinatura(hoje)
        if sig == self._db_signature:
            return

        entries: dict[str, _CatalogoEntry] = {}
        if sig[1] > 0:
            rows = self._vigentes_queryset(hoje).values_list("codigo_tuss", "descricao", "tipo")
            for codigo_tuss, descricao, tipo in rows:
                desc_str = str(descricao or "")
                desc_norm = normalizar_descricao(desc_str)
                entries[str(codigo_tuss)] = _CatalogoEntry(
                    codigo_tuss=str(codigo_tuss),
                    descricao=desc_str,
                    descricao_norm=desc_norm,
                    descricao_sem_stop=_remover_stopwords(desc_norm),
                    tipo=_normalizar_tipo_catalogo(tipo),
                )

        self._catalogo_entries = entries
        self._db_signature = sig

    @staticmethod
    def _calcular_fuzzy_score(
        query_norm: str,
        query_sem_stop: str,
        entry: _CatalogoEntry,
    ) -> float:
        if not entry.descricao_norm:
            return 0.0
        if query_norm == entry.descricao_norm:
            return 100.0

        t_set = float(fuzz.token_set_ratio(query_sem_stop, entry.descricao_sem_stop))
        t_sort = float(fuzz.token_sort_ratio(query_sem_stop, entry.descricao_sem_stop))
        w_ratio = float(fuzz.WRatio(query_norm, entry.descricao_norm))

        return (0.45 * t_set) + (0.25 * t_sort) + (0.30 * w_ratio)

    def _buscar_trigram_postgres(self, query_norm: str, limit: int) -> dict[str, float]:
        if connection.vendor != "postgresql":
            return {}
        try:
            from django.contrib.postgres.search import TrigramSimilarity

            qs = (
                self._vigentes_queryset()
                .annotate(trgm_sim=TrigramSimilarity("descricao", query_norm))
                .order_by("-trgm_sim", "codigo_tuss")
                .values_list("codigo_tuss", "trgm_sim")[:limit]
            )
            return {
                str(cod): float(sim or 0.0) * 100.0
                for cod, sim in qs
                if sim is not None and sim > 0
            }
        except (
            DatabaseError,
            ImportError,
            LookupError,
            RuntimeError,
            ValueError,
        ) as exc:  # pragma: no cover
            logger.debug("Fallback para rapidfuzz puro em SimilarityEngine: %s", exc)
            return {}

    def comparar(
        self,
        descricao: str,
        top_k: int = 5,
        *,
        check_db: bool = True,
    ) -> tuple[float, list[dict[str, Any]]]:
        """
        Compara `descricao` com itens ativos e vigentes de `CatalogoOPME`.
        Retorna `(score_maximo, top_k_matches)` onde cada match possui:
        `{'codigo_tuss', 'descricao', 'tipo', 'score'}`.
        """
        query_norm = normalizar_descricao(descricao)
        if not query_norm or len(query_norm) < 2 or top_k <= 0:
            return 0.0, []

        self._ensure_catalog_fresh(check_db=check_db)
        if not self._catalogo_entries:
            return 0.0, []

        query_sem_stop = _remover_stopwords(query_norm)
        candidate_limit = max(top_k * 8, 30)
        trgm_scores = self._buscar_trigram_postgres(query_norm, candidate_limit)

        # Avalia candidatos retornados pelo pg_trgm + varredura rápida sobre o cache em memória
        if len(self._catalogo_entries) <= 1000 or not trgm_scores:
            candidate_codes = list(self._catalogo_entries.keys())
        else:
            candidate_codes = list(trgm_scores.keys())

        scored_matches: list[dict[str, Any]] = []
        for codigo_tuss in candidate_codes:
            entry = self._catalogo_entries.get(codigo_tuss)
            if entry is None:
                continue

            fuzzy_score = self._calcular_fuzzy_score(query_norm, query_sem_stop, entry)
            trgm_pct = trgm_scores.get(codigo_tuss, 0.0)

            if trgm_pct > 0.0:
                score_final = max(
                    fuzzy_score * 0.92,
                    (0.30 * trgm_pct) + (0.70 * fuzzy_score),
                )
            else:
                score_final = (
                    fuzzy_score * 0.92 if connection.vendor == "postgresql" else fuzzy_score
                )

            score_final = min(round(score_final, 2), 100.0)
            if score_final >= self.MIN_SCORE_FLOOR:
                scored_matches.append(
                    {
                        "codigo_tuss": entry.codigo_tuss,
                        "descricao": entry.descricao,
                        "tipo": entry.tipo,
                        "score": score_final,
                    }
                )

        if not scored_matches:
            return 0.0, []

        scored_matches.sort(key=lambda m: (-m["score"], m["codigo_tuss"]))
        top_matches = scored_matches[:top_k]
        return float(top_matches[0]["score"]), top_matches

    def invalidate_cache(self) -> None:
        """Invalida cache em memória do catálogo."""
        self._catalogo_entries.clear()
        self._db_signature = None
