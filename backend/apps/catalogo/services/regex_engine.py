import logging
import re
from typing import Any, ClassVar

from django.db import DatabaseError
from django.db.models import Count, Max

try:
    from config.utils import normalizar_descricao
except ImportError:  # pragma: no cover - fallback defensivo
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


def _normalizar_termo(termo: str | None) -> str:
    """Normaliza termo ou descrição para lowercase sem acentos e espaços colapsados."""
    return normalizar_descricao(termo).lower()


class RegexEngine:
    """
    Motor determinístico de classificação baseado em regex/palavras-chave disjuntas.
    Retorna categorias estritamente em `TipoItem` lowercase:
    `'opme'`, `'material_comum'` ou `'medicamento'`.
    """

    PALAVRAS_CHAVE_OPME: ClassVar[list[str]] = [
        "stent",
        "protese",
        "endoprotese",
        "parafuso",
        "placa",
        "cage",
        "marcapasso",
        "valvula",
        "anel valvular",
        "implante",
        "expansor",
        "fixador",
        "ancora",
        "malha",
        "tela",
        "enxerto",
        "pino",
        "haste",
        "barra",
        "gancho",
        "espiral",
        "coil",
        "oclusor",
        "oclusao",
        "desviador",
        "shunt",
        "port a cath",
        "picc",
        "titanio",
        "cromo cobalto",
        "cimento osseo",
        "substituto osseo",
        "matriz ossea",
        "desfibrilador",
        "ressincronizador",
        "cdi",
        "neuroestimulador",
        "grampeador cirurgico",
        "carga grampeador",
        "clip aneurisma",
        "clipe titanio",
        "pedicular",
        "intramedular",
        "canulado",
        "cerclagem",
        "fio kirschner",
        "pino kirschner",
        "osteossintese",
        "endovascular",
        "cateter balao",
        "balao farmacologico",
        "microcateter",
        "microguia",
        "introdutor vascular",
    ]

    PALAVRAS_CHAVE_MATERIAL_COMUM: ClassVar[list[str]] = [
        "gaze",
        "compressa",
        "algodao",
        "esteril",
        "seringa",
        "luva",
        "curativo",
        "equipo",
        "atadura",
        "esparadrapo",
        "bandagem",
        "micropore",
        "fita micropore",
        "sonda",
        "sonda vesical",
        "sonda foley",
        "sonda nasogastrica",
        "cateter nasal",
        "jelco",
        "abocath",
        "scalp",
        "agulha descartavel",
        "agulha hipodermica",
        "mascara descartavel",
        "gorro",
        "avental",
        "prope",
        "campo cirurgico",
        "luer",
        "torneirinha",
        "extensor",
        "fralda",
        "coletor urina",
        "bolsa coletora",
        "urostomia",
        "colostomia",
        "ileostomia",
        "gastrostomia",
        "traqueostomia",
        "tubo endotraqueal",
        "mascara laringea",
        "lamina bisturi",
        "fio cirurgico",
        "fio sutura",
        "fio nylon",
        "vicryl",
        "prolene",
        "monocryl",
        "catgut",
        "swab",
        "lanceta",
        "abaixador lingua",
        "eletrodo descartavel",
    ]

    # Alias de retrocompatibilidade apontando para a lista higienizada sem termos OPME
    PALAVRAS_CHAVE_MATERIAL: ClassVar[list[str]] = PALAVRAS_CHAVE_MATERIAL_COMUM

    PALAVRAS_CHAVE_MEDICAMENTO: ClassVar[list[str]] = [
        "medicamento",
        "remedio",
        "farmaco",
        "antibiotico",
        "antiinflamatorio",
        "anti inflamatorio",
        "analgesico",
        "anestesico",
        "sedativo",
        "hipnotico",
        "antiemetico",
        "anticoagulante",
        "antitrombotico",
        "heparina",
        "enoxaparina",
        "sodica",
        "cefalosporina",
        "cefazolina",
        "ceftriaxona",
        "cefuroxima",
        "cefepima",
        "dipirona",
        "paracetamol",
        "tramadol",
        "morfina",
        "fentanil",
        "remifentanil",
        "propofol",
        "midazolam",
        "cetamina",
        "rocuronio",
        "ondansetrona",
        "metoclopramida",
        "omeprazol",
        "pantoprazol",
        "ranitidina",
        "warfarina",
        "rivaroxabana",
        "apixabana",
        "dabigatrana",
        "insulina",
        "metformina",
        "glicazida",
        "glimepirida",
        "sitagliptina",
        "linagliptina",
        "empagliflozina",
        "dapagliflozina",
        "corticoide",
        "dexametasona",
        "prednisona",
        "metilprednisolona",
        "hidrocortisona",
        "betametasona",
        "antihipertensivo",
        "anti hipertensivo",
        "losartana",
        "valsartana",
        "candesartana",
        "olmesartana",
        "telmisartana",
        "irbesartana",
        "amlodipina",
        "nifedipina",
        "felodipina",
        "lercanidipina",
        "hidroclorotiazida",
        "clortalidona",
        "indapamida",
        "furosemida",
        "bumetanida",
        "torasemida",
        "espironolactona",
        "eplerenona",
        "betabloqueador",
        "beta bloqueador",
        "carvedilol",
        "metoprolol",
        "bisoprolol",
        "nebivolol",
        "atenolol",
        "propranolol",
        "statina",
        "sinvastatina",
        "atorvastatina",
        "rosuvastatina",
        "pravastatina",
        "ezetimiba",
        "fenofibrato",
        "gemfibrozil",
        "acido acetilsalicilico",
        "aspirina",
        "clopidogrel",
        "ticagrelor",
        "prasugrel",
        "dipyridamol",
        "cilostazol",
        "meropenem",
        "vancomicina",
        "piperacilina",
        "tazobactam",
        "ciprofloxacino",
        "levofloxacino",
        "amoxicilina",
        "azitromicina",
        "cloridrato",
        "sulfato",
    ]

    CATEGORIAS: tuple[str, str, str] = ("opme", "material_comum", "medicamento")

    def __init__(self) -> None:
        self._palavras_cache: dict[str, list[str]] | None = None
        self._termo_para_tipo: dict[str, str] = {}
        self._compiled_patterns: dict[str, re.Pattern[str]] = {}
        self._db_signature: tuple[Any, ...] | None = None

    @staticmethod
    def _normalizar_categoria(tipo: str | None) -> str | None:
        if not tipo:
            return None
        t = str(tipo).strip().lower()
        if t == "opme":
            return "opme"
        if t in ("material", "material_comum"):
            return "material_comum"
        if t == "medicamento":
            return "medicamento"
        return None

    def _obter_assinatura_db(self) -> tuple[Any, ...]:
        from apps.catalogo.models import CatalogoOPME

        agg = CatalogoOPME.objects.filter(ativo=True).aggregate(
            total=Count("id"),
            max_att=Max("atualizado_em"),
        )
        return (agg["total"] or 0, agg["max_att"])

    def _get_palavras_chave(self, *, check_db: bool = True) -> dict[str, list[str]]:
        """Carrega palavras-chave normalizadas e estritamente disjuntas (seed + CatalogoOPME)."""
        if self._palavras_cache is not None:
            if not check_db:
                return self._palavras_cache
            try:
                sig = self._obter_assinatura_db()
                if sig == self._db_signature:
                    return self._palavras_cache
            except (DatabaseError, LookupError, RuntimeError):
                return self._palavras_cache

        palavras: dict[str, list[str]] = {
            "opme": [],
            "material_comum": [],
            "medicamento": [],
        }
        termo_para_tipo: dict[str, str] = {}

        seeds = (
            ("opme", self.PALAVRAS_CHAVE_OPME),
            ("material_comum", self.PALAVRAS_CHAVE_MATERIAL_COMUM),
            ("medicamento", self.PALAVRAS_CHAVE_MEDICAMENTO),
        )

        for categoria, lista_seed in seeds:
            for termo_bruto in lista_seed:
                termo = _normalizar_termo(termo_bruto)
                if termo and termo not in termo_para_tipo:
                    palavras[categoria].append(termo)
                    termo_para_tipo[termo] = categoria

        try:
            from apps.catalogo.models import CatalogoOPME

            sig = self._obter_assinatura_db()
            if sig[0] > 0:
                catalogo_ativo = CatalogoOPME.objects.filter(ativo=True).only(
                    "tipo", "palavras_chave"
                )
                for item in catalogo_ativo:
                    tipo_key = self._normalizar_categoria(item.tipo)
                    if not tipo_key or not isinstance(item.palavras_chave, list):
                        continue
                    for palavra_bruta in item.palavras_chave:
                        termo = _normalizar_termo(str(palavra_bruta))
                        if termo and termo not in termo_para_tipo:
                            palavras[tipo_key].append(termo)
                            termo_para_tipo[termo] = tipo_key
            self._db_signature = sig
        except (DatabaseError, LookupError, RuntimeError) as exc:  # pragma: no cover
            logger.debug("Não foi possível consultar CatalogoOPME no RegexEngine: %s", exc)

        self._palavras_cache = palavras
        self._termo_para_tipo = termo_para_tipo
        return palavras

    def _get_compiled_pattern(self, palavra: str) -> re.Pattern[str]:
        """Compila regex com word boundary sobre termo normalizado."""
        pattern_obj = self._compiled_patterns.get(palavra)
        if pattern_obj is None:
            pattern_obj = re.compile(r"\b" + re.escape(palavra) + r"\b", re.IGNORECASE)
            self._compiled_patterns[palavra] = pattern_obj
        return pattern_obj

    def analisar(self, descricao: str, *, check_db: bool = True) -> tuple[int, list[str]]:
        """
        Analisa descrição normalizada e retorna `(score, matches)`.
        Score: 0..100 baseado nos matches encontrados na categoria dominante.
        """
        descricao_norm = _normalizar_termo(descricao)
        if not descricao_norm:
            return 0, []

        palavras = self._get_palavras_chave(check_db=check_db)
        matches: list[str] = []
        scores: dict[str, int] = {
            "opme": 0,
            "material_comum": 0,
            "medicamento": 0,
        }

        for tipo, lista_palavras in palavras.items():
            peso = 30 if tipo == "opme" else 25
            for palavra in lista_palavras:
                if self._get_compiled_pattern(palavra).search(descricao_norm):
                    matches.append(palavra)
                    scores[tipo] += peso

        max_score = max(scores.values(), default=0)
        return min(max_score, 100), matches

    def mapear_tipo(self, matches: list[str]) -> str:
        """Determina o `TipoItem` lowercase (`'opme'`, `'material_comum'`, `'medicamento'` ou `'outro'`)."""
        if not matches:
            return "outro"

        self._get_palavras_chave(check_db=False)
        tipo_contagem: dict[str, int] = {
            "opme": 0,
            "material_comum": 0,
            "medicamento": 0,
        }

        for match in matches:
            termo = _normalizar_termo(match)
            categoria = self._termo_para_tipo.get(termo)
            if categoria in tipo_contagem:
                tipo_contagem[categoria] += 1

        melhor_tipo = max(tipo_contagem, key=lambda k: tipo_contagem[k])
        if tipo_contagem[melhor_tipo] == 0:
            return "outro"
        return melhor_tipo

    def invalidate_cache(self) -> None:
        """Invalida cache em memória de palavras-chave e padrões compilados."""
        self._palavras_cache = None
        self._termo_para_tipo.clear()
        self._compiled_patterns.clear()
        self._db_signature = None
