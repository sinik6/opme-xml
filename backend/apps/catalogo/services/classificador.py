import logging
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from typing import Any

from django.conf import settings
from django.db import DatabaseError, models, transaction
from django.db.models import Count, Max, Q
from django.utils import timezone

from .regex_engine import RegexEngine
from .similarity_engine import SimilarityEngine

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

_SHARED_REGEX_ENGINE: RegexEngine | None = None
_SHARED_SIMILARITY_ENGINE: SimilarityEngine | None = None
_SHARED_CATALOGO_SIGNATURE: tuple[Any, ...] | None = None

_TIPOS_ITEM_VALIDOS: frozenset[str] = frozenset(
    {
        "opme",
        "medicamento",
        "material_comum",
        "taxa_diaria",
        "agregado_mat_med_opme",
        "outro",
    }
)

_ORIGENS_ITEM_CONTA_VALIDAS: frozenset[str] = frozenset(
    {
        "catalogo",
        "regra_tabela",
        "regra_anvisa",
        "regra_palavra_chave",
        "regra_similaridade",
        "manual",
        "regra_codigo_agregado",
        "regra_codigo_interno",
        "regra_codigo_procedimento",
        "nao_classificado",
    }
)

_CODIGOS_AGREGADO_OPME: frozenset[str] = frozenset({"88888882", "88888883"})


class _InstanceOrClassMethod:
    """Permite invocar `classificar_lote` tanto na instância quanto diretamente na classe."""

    def __init__(self, func: Any) -> None:
        self.func = func

    def __get__(self, instance: Any, owner: type | None = None) -> Any:
        if instance is None and owner is not None:
            instance = owner()
        return self.func.__get__(instance, owner)


@dataclass
class ClassificationResult:
    tipo: str
    score: int
    origem: str
    evidencias: dict[str, Any]
    precisa_revisao: bool


def _get_shared_engines() -> tuple[RegexEngine, SimilarityEngine]:
    global _SHARED_REGEX_ENGINE, _SHARED_SIMILARITY_ENGINE
    if _SHARED_REGEX_ENGINE is None:
        _SHARED_REGEX_ENGINE = RegexEngine()
    if _SHARED_SIMILARITY_ENGINE is None:
        _SHARED_SIMILARITY_ENGINE = SimilarityEngine()
    return _SHARED_REGEX_ENGINE, _SHARED_SIMILARITY_ENGINE


class ClassificadorAvancado:
    """
    Orquestra classificação determinística em camadas com cache singleton em módulo:
    1. Catálogo Mestre (`CatalogoOPME` vigente e fallback `CatalogoItem` ativo) - Score 100
    2. Preservação de códigos/descrições de agregado OPME (`88888882`/`88888883`/`MAT/MED/OPME`) - Score 100
    3. Regex/Palavras-chave + Similaridade Textual (`pg_trgm` + `rapidfuzz`)
    4. Fila de Revisão Humana (`score < THRESHOLD_SUGERIR` ou `tipo == 'outro'`)
    """

    THRESHOLD_AUTO_APROVAR: int = max(
        int(getattr(settings, "CLASSIFICACAO_AUTO_APROVAR", 80)),
        75,
    )
    THRESHOLD_SUGERIR: int = max(
        int(getattr(settings, "CLASSIFICACAO_SUGERIR", 50)),
        50,
    )
    THRESHOLD_REVISAO: int = int(getattr(settings, "CLASSIFICACAO_REVISAO", 0))

    def __init__(self) -> None:
        self._catalogo_cache = None
        self._cache_timestamp = None
        self._cache_ttl = 300
        self.regex_engine, self.similarity_engine = _get_shared_engines()

    @staticmethod
    def _normalizar_tipo(tipo: str | None) -> str:
        if not tipo:
            return "outro"
        valor = str(tipo).strip().lower()
        if valor == "material":
            return "material_comum"
        if valor in _TIPOS_ITEM_VALIDOS:
            return valor
        return "outro"

    @staticmethod
    def _mapear_origem_item_conta(origem: str | None) -> str:
        if not origem:
            return "nao_classificado"
        valor = str(origem).strip().lower()
        if valor in _ORIGENS_ITEM_CONTA_VALIDAS:
            return valor
        if valor.startswith("regex"):
            return "regra_palavra_chave"
        if valor.startswith("similaridade"):
            return "regra_similaridade"
        if valor == "revisao":
            return "nao_classificado"
        return "nao_classificado"

    @staticmethod
    def _calcular_assinatura_catalogo() -> tuple[Any, ...]:
        from apps.catalogo.models import CatalogoOPME

        hoje = date.today()
        agg = CatalogoOPME.objects.filter(ativo=True).aggregate(
            total=Count("id"),
            max_att=Max("atualizado_em"),
        )
        return (hoje, agg["total"] or 0, agg["max_att"])

    def _sync_shared_cache_if_changed(self) -> None:
        global _SHARED_CATALOGO_SIGNATURE
        try:
            sig = self._calcular_assinatura_catalogo()
        except (DatabaseError, LookupError, RuntimeError):
            return

        if _SHARED_CATALOGO_SIGNATURE is not None and sig != _SHARED_CATALOGO_SIGNATURE:
            self.regex_engine.invalidate_cache()
            self.similarity_engine.invalidate_cache()
            self._catalogo_cache = None
            self._cache_timestamp = None
        _SHARED_CATALOGO_SIGNATURE = sig

    def _get_catalogo_ativo(self):
        """Retorna QuerySet de itens ativos e vigentes em `CatalogoOPME`."""
        from apps.catalogo.models import CatalogoOPME

        self._sync_shared_cache_if_changed()
        now = timezone.now()
        if (
            self._catalogo_cache is not None
            and self._cache_timestamp is not None
            and (now - self._cache_timestamp).total_seconds() < self._cache_ttl
        ):
            return self._catalogo_cache

        hoje = date.today()
        self._catalogo_cache = CatalogoOPME.objects.filter(
            ativo=True,
            vigencia_inicio__lte=hoje,
        ).filter(Q(vigencia_fim__gte=hoje) | Q(vigencia_fim__isnull=True))
        self._cache_timestamp = now
        return self._catalogo_cache

    @staticmethod
    def _evidencias_padrao(
        *,
        regex_score: int = 0,
        regex_matches: list[str] | None = None,
        tipo_regex: str = "outro",
        sim_score: float = 0.0,
        sim_top: list[dict[str, Any]] | None = None,
        tipo_sim: str = "outro",
        extra: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        evidencias: dict[str, Any] = {
            "regex": {
                "score": int(regex_score),
                "matches": list(regex_matches or []),
                "tipo": tipo_regex,
            },
            "similaridade": {
                "score": float(sim_score),
                "top_matches": list(sim_top or []),
                "tipo": tipo_sim,
            },
        }
        if extra:
            evidencias.update(extra)
        return evidencias

    def _classificar_texto(
        self,
        descricao: str,
        *,
        check_db: bool = True,
    ) -> ClassificationResult:
        regex_score, regex_matches = self.regex_engine.analisar(descricao, check_db=check_db)
        tipo_regex = (
            self._normalizar_tipo(self.regex_engine.mapear_tipo(regex_matches))
            if regex_matches
            else "outro"
        )

        sim_score, sim_top = self.similarity_engine.comparar(
            descricao,
            top_k=3,
            check_db=check_db,
        )
        tipo_sim = self._normalizar_tipo(sim_top[0]["tipo"]) if sim_top else "outro"

        base_score = max(float(regex_score), float(sim_score))
        if regex_score > 0 and sim_score > 0 and tipo_regex != "outro" and tipo_regex == tipo_sim:
            bonus = min(float(regex_score), float(sim_score)) * 0.15
        else:
            bonus = 0.0
        score_combinado = min(round(base_score + bonus), 100)

        if sim_score > regex_score and tipo_sim != "outro":
            tipo_principal = tipo_sim
            origem_principal = "regra_similaridade"
        elif regex_score > 0 and tipo_regex != "outro":
            tipo_principal = tipo_regex
            origem_principal = "regra_palavra_chave"
        elif sim_score > 0 and tipo_sim != "outro":
            tipo_principal = tipo_sim
            origem_principal = "regra_similaridade"
        else:
            tipo_principal = "outro"
            origem_principal = "nao_classificado"

        precisa_revisao = score_combinado < self.THRESHOLD_SUGERIR or tipo_principal == "outro"
        origem_final = (
            "nao_classificado" if (precisa_revisao and score_combinado == 0) else origem_principal
        )

        evidencias = self._evidencias_padrao(
            regex_score=regex_score,
            regex_matches=regex_matches,
            tipo_regex=tipo_regex,
            sim_score=sim_score,
            sim_top=sim_top,
            tipo_sim=tipo_sim,
            extra={"revisao_necessaria": precisa_revisao} if precisa_revisao else None,
        )

        return self._resultado(
            origem=origem_final,
            score=score_combinado,
            tipo=tipo_principal,
            evidencias=evidencias,
            precisa_revisao=precisa_revisao,
        )

    def classificar(self, item_conta: Any) -> ClassificationResult:
        """Classifica um `ItemConta` e retorna `ClassificationResult` estruturado."""
        self._sync_shared_cache_if_changed()

        codigo_item = str(getattr(item_conta, "codigo_item", "") or "").strip()
        descricao = str(getattr(item_conta, "descricao", "") or "").strip()
        desc_norm = getattr(item_conta, "descricao_normalizada", "") or normalizar_descricao(
            descricao
        )

        # 0. Aprendizado Contínuo derivado de revisões humanas prévias (Camada 0 - Score 100)
        if codigo_item and desc_norm:
            from apps.catalogo.models import ClassificacaoAprendida

            aprendido = (
                ClassificacaoAprendida.objects.filter(
                    codigo_item=codigo_item,
                    contador_usos__gte=1,
                )
                .filter(
                    models.Q(descricao_normalizada=desc_norm) | models.Q(descricao_normalizada="")
                )
                .first()
            )
            if aprendido is not None:
                tipo_norm = self._normalizar_tipo(aprendido.tipo_item)
                return self._resultado(
                    origem="aprendizado_manual",
                    score=100,
                    tipo=tipo_norm,
                    evidencias=self._evidencias_padrao(
                        extra={
                            "aprendido": {
                                "id": str(aprendido.id),
                                "contador_usos": aprendido.contador_usos,
                                "origem": aprendido.origem,
                            }
                        }
                    ),
                    precisa_revisao=False,
                )

        # 0.5a. Regras Determinísticas Administrativas (ANVISA / Palavra-chave / Bloqueio)
        # IMPORTANTE: exclui `codigo_exato` (~132k regras do catálogo SERVIR) para evitar
        # full scan em Python por item — `codigo_exato` é consultado via índice O(1) abaixo.
        from apps.catalogo.models import RegraClassificacao

        regras_qs = (
            RegraClassificacao.objects.filter(ativo=True)
            .exclude(tipo_regra="codigo_exato")
            .order_by("-prioridade")
        )
        for regra in regras_qs:
            match = False
            padrao = (regra.padrao or "").strip().upper()
            if regra.anvisa_exato:
                reg_anvisa = str(getattr(item_conta, "registro_anvisa", "") or "").strip()
                if reg_anvisa and reg_anvisa == regra.anvisa_exato:
                    match = True
            elif padrao and (padrao in descricao.upper() or padrao in desc_norm):
                match = True

            if match:
                tipo_norm = self._normalizar_tipo(regra.tipo_resultado)
                return self._resultado(
                    origem="regra_palavra_chave",
                    score=100,
                    tipo=tipo_norm,
                    evidencias=self._evidencias_padrao(
                        extra={"regra_id": str(regra.id), "bloqueio": regra.bloqueio_falso_positivo}
                    ),
                    precisa_revisao=False,
                )

        # 0.5b. Dicionário SERVIR / Regras por Código Exato (consulta indexada O(1) com/sem zeros à esquerda)
        if codigo_item:
            candidatos_cod = self._variantes_codigo(codigo_item)
            regra_cod = (
                RegraClassificacao.objects.filter(
                    ativo=True,
                    tipo_regra="codigo_exato",
                    padrao__in=candidatos_cod,
                )
                .order_by("-prioridade")
                .first()
            )
            if regra_cod is not None:
                tipo_norm = self._normalizar_tipo(regra_cod.tipo_resultado)
                return self._resultado(
                    origem="catalogo",
                    score=100,
                    tipo=tipo_norm,
                    evidencias=self._evidencias_padrao(
                        extra={"regra_id": str(regra_cod.id), "padrao": regra_cod.padrao}
                    ),
                    precisa_revisao=False,
                )

        # 1a. Catálogo OPME vigente por código exato
        if codigo_item:
            catalogo_match = self._buscar_catalogo_exato(codigo_item)
            if catalogo_match is not None:
                tipo_norm = self._normalizar_tipo(catalogo_match.tipo)
                return self._resultado(
                    origem="catalogo",
                    score=100,
                    tipo=tipo_norm,
                    evidencias=self._evidencias_padrao(
                        extra={
                            "catalogo": {
                                "codigo_tuss": catalogo_match.codigo_tuss,
                                "descricao": catalogo_match.descricao,
                                "tipo": tipo_norm,
                            }
                        }
                    ),
                    precisa_revisao=False,
                )

            # 1b. Fallback Catálogo Mestre geral (`CatalogoItem`) ativo por código exato
            catalogo_item_match = self._buscar_catalogo_item_exato(codigo_item)
            if catalogo_item_match is not None:
                tipo_norm = self._normalizar_tipo(catalogo_item_match.tipo_item)
                return self._resultado(
                    origem="catalogo",
                    score=100,
                    tipo=tipo_norm,
                    evidencias=self._evidencias_padrao(
                        extra={
                            "catalogo_item": {
                                "codigo": catalogo_item_match.codigo,
                                "descricao": catalogo_item_match.descricao_padrao,
                                "tipo": tipo_norm,
                            }
                        }
                    ),
                    precisa_revisao=False,
                )

        # 2. Preservação de agregados MAT/MED/OPME
        if codigo_item in _CODIGOS_AGREGADO_OPME or "MAT/MED/OPME" in descricao.upper():
            return self._resultado(
                origem="regra_codigo_agregado",
                score=100,
                tipo="agregado_mat_med_opme",
                evidencias=self._evidencias_padrao(
                    extra={
                        "agregado": {
                            "codigo_item": codigo_item,
                            "motivo": "Código 88888882/88888883 ou descrição MAT/MED/OPME",
                        }
                    }
                ),
                precisa_revisao=False,
            )

        # 3 & 4. Camadas RegexEngine + SimilarityEngine -> Auto-aprovação / Sugestão / Revisão
        return self._classificar_texto(descricao, check_db=False)

    @_InstanceOrClassMethod
    def classificar_lote(self, itens: Iterable[Any]) -> dict[str, int]:
        """
        Classifica uma coleção de `ItemConta` em lote sem N+1:
        - Pré-carrega `CatalogoOPME` e `CatalogoItem` em 2 queries.
        - Nunca sobrescreve itens já marcados como `'agregado_mat_med_opme'`
          (a menos que exista match exato em `CatalogoOPME`).
        - Atualiza `ItemConta` via `bulk_update` e registra `ClassificacaoRevisao` quando aplicável.
        """
        from apps.catalogo.models import CatalogoItem, CatalogoOPME
        from apps.contas.models import ItemConta

        itens_lista = list(itens or [])
        if not itens_lista:
            return {"total": 0, "atualizados": 0, "revisao": 0, "preservados": 0}

        self._sync_shared_cache_if_changed()
        # Pré-aquece caches dos motores uma única vez para todo o lote
        self.regex_engine._get_palavras_chave(check_db=True)
        self.similarity_engine._ensure_catalog_fresh(check_db=True)

        codigos = {
            str(getattr(it, "codigo_item", "") or "").strip()
            for it in itens_lista
            if str(getattr(it, "codigo_item", "") or "").strip()
        }

        hoje = date.today()
        opme_map: dict[str, CatalogoOPME] = {}
        catalogo_item_map: dict[str, CatalogoItem] = {}

        if codigos:
            opme_qs = CatalogoOPME.objects.filter(
                codigo_tuss__in=codigos,
                ativo=True,
                vigencia_inicio__lte=hoje,
            ).filter(Q(vigencia_fim__gte=hoje) | Q(vigencia_fim__isnull=True))
            opme_map = {obj.codigo_tuss: obj for obj in opme_qs}

            cat_item_qs = CatalogoItem.objects.filter(codigo__in=codigos, ativo=True)
            catalogo_item_map = {obj.codigo: obj for obj in cat_item_qs}

        memo_texto: dict[str, ClassificationResult] = {}
        para_atualizar: list[Any] = []
        revisao_count = 0
        preservados_count = 0
        agora = timezone.now()

        for item in itens_lista:
            codigo_item = str(getattr(item, "codigo_item", "") or "").strip()
            descricao = str(getattr(item, "descricao", "") or "").strip()
            tipo_atual_norm = self._normalizar_tipo(getattr(item, "tipo_item", "outro"))
            score_atual = int(getattr(item, "classificacao_score", 0) or 0)

            # Match exato em CatalogoOPME tem precedência máxima (mesmo sobre agregado)
            cat_opme = opme_map.get(codigo_item)
            if cat_opme is not None:
                tipo_cat = self._normalizar_tipo(cat_opme.tipo)
                resultado = self._resultado(
                    origem="catalogo",
                    score=100,
                    tipo=tipo_cat,
                    evidencias=self._evidencias_padrao(
                        extra={
                            "catalogo": {
                                "codigo_tuss": cat_opme.codigo_tuss,
                                "descricao": cat_opme.descricao,
                                "tipo": tipo_cat,
                            }
                        }
                    ),
                    precisa_revisao=False,
                )
            elif tipo_atual_norm == "agregado_mat_med_opme":
                if getattr(item, "tipo_item", "") != "agregado_mat_med_opme":
                    item.tipo_item = "agregado_mat_med_opme"
                    item.classificacao_origem = self._mapear_origem_item_conta(
                        getattr(item, "classificacao_origem", "regra_codigo_agregado")
                    )
                    item.atualizado_em = agora
                    para_atualizar.append(item)
                preservados_count += 1
                continue
            elif codigo_item in _CODIGOS_AGREGADO_OPME or "MAT/MED/OPME" in descricao.upper():
                resultado = self._resultado(
                    origem="regra_codigo_agregado",
                    score=100,
                    tipo="agregado_mat_med_opme",
                    evidencias=self._evidencias_padrao(
                        extra={"agregado": {"codigo_item": codigo_item}}
                    ),
                    precisa_revisao=False,
                )
            elif codigo_item in catalogo_item_map:
                cat_item = catalogo_item_map[codigo_item]
                tipo_ci = self._normalizar_tipo(cat_item.tipo_item)
                resultado = self._resultado(
                    origem="catalogo",
                    score=100,
                    tipo=tipo_ci,
                    evidencias=self._evidencias_padrao(
                        extra={
                            "catalogo_item": {
                                "codigo": cat_item.codigo,
                                "descricao": cat_item.descricao_padrao,
                                "tipo": tipo_ci,
                            }
                        }
                    ),
                    precisa_revisao=False,
                )
            else:
                chave_desc = normalizar_descricao(descricao)
                resultado = memo_texto.get(chave_desc)
                if resultado is None:
                    resultado = self._classificar_texto(descricao, check_db=False)
                    memo_texto[chave_desc] = resultado

            if not resultado.precisa_revisao and (
                resultado.score > score_atual or tipo_atual_norm == "outro"
            ):
                item.tipo_item = self._normalizar_tipo(resultado.tipo)
                item.classificacao_origem = self._mapear_origem_item_conta(resultado.origem)
                item.classificacao_score = int(resultado.score)
                item.classificacao_motivo = self._gerar_motivo(resultado)
                item.atualizado_em = agora
                para_atualizar.append(item)
            else:
                # Garante que tipo_item legado em uppercase seja normalizado se necessário
                if getattr(item, "tipo_item", "") != tipo_atual_norm:
                    item.tipo_item = tipo_atual_norm
                    item.atualizado_em = agora
                    para_atualizar.append(item)

                if resultado.precisa_revisao and score_atual < self.THRESHOLD_SUGERIR:
                    if not getattr(item._state, "adding", False):
                        self.criar_ou_atualizar_revisao(item, resultado)
                    revisao_count += 1

        persistidos = [it for it in para_atualizar if not getattr(it._state, "adding", False)]
        if persistidos:
            ItemConta.objects.bulk_update(
                persistidos,
                [
                    "tipo_item",
                    "classificacao_origem",
                    "classificacao_score",
                    "classificacao_motivo",
                    "atualizado_em",
                ],
                batch_size=500,
            )

        return {
            "total": len(itens_lista),
            "atualizados": len(para_atualizar),
            "revisao": revisao_count,
            "preservados": preservados_count,
        }

    @staticmethod
    def _gerar_motivo(resultado: ClassificationResult) -> str:
        if resultado.origem == "catalogo":
            return "Classificado automaticamente pelo Catálogo Mestre (score 100)"
        if resultado.origem == "regra_codigo_agregado":
            return "Código de agregado OPME (88888882/88888883) ou descrição MAT/MED/OPME"
        if resultado.origem == "regra_palavra_chave":
            matches = resultado.evidencias.get("regex", {}).get("matches", [])
            termos = ", ".join(matches[:5])
            return f"Classificado por palavras-chave ({termos}) [score {resultado.score}]"
        if resultado.origem == "regra_similaridade":
            top = resultado.evidencias.get("similaridade", {}).get("top_matches", [])
            ref = top[0].get("codigo_tuss", "") if top else ""
            return f"Classificado por similaridade textual ({ref}) [score {resultado.score}]"
        return f"Classificação automática ({resultado.origem}) [score {resultado.score}]"

    @staticmethod
    def _variantes_codigo(codigo_item: str) -> list[str]:
        """Gera variantes de código (bruto, sem zeros à esquerda e 10 dígitos SERVIR)."""
        cod = (codigo_item or "").strip()
        if not cod:
            return []
        variantes = [cod]
        sem_zeros = cod.lstrip("0")
        if sem_zeros and sem_zeros != cod:
            variantes.append(sem_zeros)
        if cod.isdigit() and len(cod) < 10:
            padded = cod.zfill(10)
            if padded not in variantes:
                variantes.append(padded)
        return variantes

    def _buscar_catalogo_exato(self, codigo_item: str):
        """Busca em `CatalogoOPME` por código TUSS exato vigente (com/sem zeros à esquerda)."""
        from apps.catalogo.models import CatalogoOPME

        hoje = date.today()
        candidatos = self._variantes_codigo(codigo_item)
        if not candidatos:
            return None
        return (
            CatalogoOPME.objects.filter(
                codigo_tuss__in=candidatos,
                ativo=True,
                vigencia_inicio__lte=hoje,
            )
            .filter(Q(vigencia_fim__gte=hoje) | Q(vigencia_fim__isnull=True))
            .first()
        )

    @staticmethod
    def _buscar_catalogo_item_exato(codigo_item: str):
        """Fallback de busca exata no `CatalogoItem` geral ativo."""
        from apps.catalogo.models import CatalogoItem

        return CatalogoItem.objects.filter(codigo=codigo_item, ativo=True).first()

    def _resultado(
        self,
        origem: str,
        score: int,
        tipo: str,
        evidencias: dict[str, Any],
        precisa_revisao: bool,
    ) -> ClassificationResult:
        return ClassificationResult(
            tipo=self._normalizar_tipo(tipo),
            score=int(score),
            origem=origem,
            evidencias=evidencias,
            precisa_revisao=precisa_revisao,
        )

    def criar_ou_atualizar_revisao(
        self,
        item_conta: Any,
        resultado: ClassificationResult,
    ):
        """Cria ou atualiza registro em `ClassificacaoRevisao`."""
        from apps.catalogo.models import CatalogoOPME, ClassificacaoRevisao

        catalogo_match = None
        if resultado.origem == "catalogo" and "catalogo" in resultado.evidencias:
            catalogo_match = CatalogoOPME.objects.filter(
                codigo_tuss=resultado.evidencias["catalogo"]["codigo_tuss"]
            ).first()

        regex_data = resultado.evidencias.get("regex") or {}
        sim_data = resultado.evidencias.get("similaridade") or {}
        regex_matches = list(regex_data.get("matches") or [])
        top_matches = list(sim_data.get("top_matches") or [])

        raw_sim_score = top_matches[0].get("score") if top_matches else sim_data.get("score")
        sim_decimal = (
            Decimal(str(round(float(raw_sim_score), 2)))
            if raw_sim_score is not None and float(raw_sim_score) > 0
            else None
        )

        revisao, _ = ClassificacaoRevisao.objects.update_or_create(
            item_conta=item_conta,
            defaults={
                "codigo_item": str(getattr(item_conta, "codigo_item", "") or "")[:50],
                "descricao": str(getattr(item_conta, "descricao", "") or ""),
                "codigo_tabela": str(getattr(item_conta, "codigo_tabela", "") or "")[:10],
                "catalogo_match": catalogo_match,
                "regex_matches": regex_matches,
                "similaridade_score": sim_decimal,
                "similaridade_top3": top_matches,
                "score_final": int(resultado.score),
                "tipo_sugerido": self._normalizar_tipo(resultado.tipo),
                "classificacao_origem": str(resultado.origem)[:30],
                "score_breakdown": {
                    "catalogo": 100 if resultado.origem == "catalogo" else 0,
                    "regex": regex_matches,
                    "similaridade": top_matches,
                },
                "status": (
                    ClassificacaoRevisao.StatusRevisao.PENDENTE
                    if resultado.precisa_revisao
                    else ClassificacaoRevisao.StatusRevisao.APROVADO
                ),
            },
        )
        return revisao

    def aprovar_revisao(
        self,
        revisao_id: str,
        tipo_confirmado: str,
        usuario: Any,
        observacao: str = "",
    ) -> bool:
        """Aprova revisão manual atomicamente e atualiza `ItemConta` + aprendizado."""
        from apps.catalogo.models import ClassificacaoRevisao

        tipo_norm = self._normalizar_tipo(tipo_confirmado)

        with transaction.atomic():
            try:
                revisao = (
                    ClassificacaoRevisao.objects.select_for_update()
                    .select_related("item_conta")
                    .get(id=revisao_id)
                )
            except ClassificacaoRevisao.DoesNotExist:
                return False

            revisao.tipo_confirmado = tipo_norm
            revisao.usuario_revisor = usuario
            revisao.revisado_em = timezone.now()
            revisao.status = ClassificacaoRevisao.StatusRevisao.APROVADO
            revisao.observacao_revisor = observacao
            revisao.classificacao_origem = "manual"
            revisao.save()

            item = revisao.item_conta
            item.tipo_item = tipo_norm
            item.classificacao_origem = "manual"
            item.classificacao_score = 100
            nome_revisor = usuario.get_full_name() or usuario.username
            item.classificacao_motivo = f"Aprovado manualmente por {nome_revisor}"
            item.save(
                update_fields=[
                    "tipo_item",
                    "classificacao_origem",
                    "classificacao_score",
                    "classificacao_motivo",
                    "atualizado_em",
                ]
            )

            self._adicionar_classificacao_aprendida(item)

        return True

    def rejeitar_revisao(
        self,
        revisao_id: str,
        usuario: Any,
        observacao: str = "",
    ) -> bool:
        """Rejeita revisão na fila humana."""
        from apps.catalogo.models import ClassificacaoRevisao

        with transaction.atomic():
            try:
                revisao = ClassificacaoRevisao.objects.select_for_update().get(id=revisao_id)
            except ClassificacaoRevisao.DoesNotExist:
                return False

            revisao.usuario_revisor = usuario
            revisao.revisado_em = timezone.now()
            revisao.status = ClassificacaoRevisao.StatusRevisao.REJEITADO
            revisao.observacao_revisor = observacao
            revisao.save()
        return True

    def _adicionar_classificacao_aprendida(self, item_conta: Any) -> None:
        """Registra ou incrementa uso em `ClassificacaoAprendida`."""
        from apps.catalogo.models import ClassificacaoAprendida

        desc_norm = getattr(item_conta, "descricao_normalizada", "") or normalizar_descricao(
            getattr(item_conta, "descricao", "")
        )
        obj, created = ClassificacaoAprendida.objects.get_or_create(
            codigo_item=item_conta.codigo_item,
            descricao_normalizada=desc_norm,
            tipo_item=self._normalizar_tipo(item_conta.tipo_item),
            defaults={"origem": "manual", "contador_usos": 1},
        )
        if not created:
            ClassificacaoAprendida.objects.filter(pk=obj.pk).update(
                contador_usos=models.F("contador_usos") + 1
            )

    def invalidate_cache(self) -> None:
        """Invalida todos os caches locais e singletons compartilhados do módulo."""
        global _SHARED_CATALOGO_SIGNATURE
        _SHARED_CATALOGO_SIGNATURE = None
        self._catalogo_cache = None
        self._cache_timestamp = None
        self.regex_engine.invalidate_cache()
        self.similarity_engine.invalidate_cache()
