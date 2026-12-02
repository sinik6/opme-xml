"""Management command: importa o catálogo Servir (CSV) para a classificação OPME.

Popula as Camadas 2 e 3 do motor híbrido:
  - Camada 2: RegraClassificacao (dicionário dinâmico, match exato por código TUSS)
  - Camada 3: CatalogoOPME (similarity engine, match fuzzy por descrição)

Uso:
    python manage.py import_servir_catalogo servir.csv \
        --codigo-col codigo --desc-col descricao --tipo-col tipo --valor-col valor

SPEC: .specs/import-servir-catalogo/SPEC.md
"""

import csv
import io
import re
import time
import unicodedata
from datetime import date, datetime, timezone
from decimal import Decimal, InvalidOperation
from typing import Optional

from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from apps.catalogo.models import CatalogoOPME, RegraClassificacao
from apps.contas.models import TipoItem

# Léxico cirúrgico/implantável para promover OPMEs classificados genericamente como
# 'MATERIAL' na tabela SERVIR, mantendo descartáveis comuns em 'material_comum'.
_RE_OPME_EXCLUSAO = re.compile(
    r"\b("
    r"SERINGA|LUVA|GAZE|ALGODAO|ESPARADRAPO|ATADURA|COMPRESSA|FRALDA|"
    r"NPT|DIETA|SOLUCAO\s+FISIOLOG|CLORETO\s+DE\s+SODIO|GLICOSE|AGUA\s+P/|"
    r"EQUIPO\s+MACRO|EQUIPO\s+MICRO|SCALP|JELCO|CATETER\s+NASAL|"
    r"SONDA\s+(?:NASOGASTR|VESICAL|FOLEY|URETRAL|ASPIRACAO)|"
    r"COLETOR\s+URINA|CURATIVO\s+SIMPLES|FITA\s+MICROPOR|TOUCA|AVENTAL|"
    r"MASCARA\s+DESC|PRO[- ]?PE|SAPATILHA"
    r")\b"
)

_RE_OPME_POSITIVO = re.compile(
    r"\b("
    r"STENT|PROTES|ORTES|ENDOPROTES|MARCAPASSO|DESFIBRILADOR|RESSINCRONIZADOR|"
    r"VALVULA|TROCARTE|TROCAR|CLIPS?\b|HEM[- ]?O[- ]?LOK|GRAMPEADOR|"
    r"CARGA\s+.*GRAMP|BAINHA\s+ACESSO|"
    r"INTRODUTOR\s+(?:VASCULAR|VALVULADO|PERCUTANEO|PEEL)|"
    r"CATETER\s+(?:BALAO|GUIA|EPIDURAL|SWAN|DUPLO\s+J|DJ|ANGIO|ABLACAO|"
    r"EMBOLECTOMIA|FOGARTY|PIGTAIL|MULTIPROPOSITO|THERMOCOOL)|"
    r"FIO\s+GUIA|MICROCATETER|SELANTE\s+DURAL|"
    r"PARAFUSO\s+(?:CANULADO|PEDICULAR|CORTICAL|ESPONJOSO|INTERFERENCIA|"
    r"BLOQUEIO|TITANIO|BIODEGRADAVEL)|"
    r"PLACA\s+(?:BLOQUEADA|RECONSTRUCAO|TITANIO|ORTOPED|LCP|DCP|CLAVICULA|"
    r"RADIO|TIBIA|FEMUR|UMERO|COLUNA)|"
    r"HASTE\s+(?:INTRAMEDULAR|FEMORAL|TIBIAL|PFN|GAMMA)|"
    r"ANCORA\s+(?:SUTURA|TITANIO|PEEK|BIODEGRADAVEL)|"
    r"CAGE\s+(?:CERVICAL|LOMBAR|PEEK|TITANIO|INTERSOMATICO)|"
    r"ENXERTO\s+(?:OSSEO|SINTETICO|VASCULAR|DACRON|PTFE)|"
    r"TELA\s+(?:CIRURGICA|POLIPROPILENO|PROLENE|HERNI|ULTRAPRO|MARLEX|DUPLA\s+FACE)|"
    r"CANULA\s+(?:ABLACAO|CIFOPLASTIA|VERTEBROPLASTIA|RADIOFREQUENCIA|ARTROSCOP)|"
    r"ELETRODO\s+(?:ENDOCARD|EPICARD|MARCAPASSO|ESTIMULACAO|RADIOFREQUENCIA|NEURO)|"
    r"PINCA\s+(?:BIPOLAR|ULTRASSONICA|HARMONIC|LIGASURE|ENSEAL|SELADORA)|"
    r"BISTURI\s+(?:HARMONIC|ULTRASSONIC)|CIMENTO\s+OSSEO|"
    r"ESPACADOR\s+(?:INTERESPINHOSO|ARTICULAR|ORTOPED)|"
    r"FIOS?\s+DE\s+KIRSCHNER|FIXADOR\s+EXTERNO|"
    r"HEMOSTATICO\s+(?:ABSORVIVEL|SURGICEL|FLOSEAL|TACHOSIL|GELFOAM)|"
    r"DERIVACAO\s+VENTRICULAR|SHUNT|COIL\s+EMBOLIZ|MICROESFERA|BASKET|"
    r"EXTRATOR\s+DE\s+CALCULO|FIBRA\s+LASER|"
    r"PONTEIRA\s+(?:SHAVER|RADIOFREQUENCIA|COBALT|ARTROSCOP)|LAMINA\s+SHAVER|"
    r"BROCA\s+(?:CRANIO|ORTOPED|CANULADA|NEURO|DRILL)|"
    r"SERRA\s+(?:OSSEA|ESTERNAL|SAGITAL|OSCILATORIA)"
    r")\b"
)


def _normalizar_ascii_upper(texto: str) -> str:
    sem_acento = "".join(
        ch for ch in unicodedata.normalize("NFD", texto.upper())
        if unicodedata.category(ch) != "Mn"
    )
    return sem_acento


def _eh_opme_por_descricao(descricao: str) -> bool:
    """Identifica OPME cirúrgico/implantável a partir da descrição completa SERVIR."""
    if not descricao:
        return False
    norm = _normalizar_ascii_upper(descricao)
    if _RE_OPME_EXCLUSAO.search(norm):
        return False
    return bool(_RE_OPME_POSITIVO.search(norm))

# Tipos suportados pela tabela CatalogoOPME.tipo (models.py)
_CATALOGO_TIPOS_SUPORTADOS = {"opme", "material_comum", "material", "medicamento"}

# Mapeamento CSV tipo -> TipoItem (usado em RegraClassificacao.tipo_resultado)
_TIPO_MAP = {
    "opme": TipoItem.OPME.value,
    "opm": TipoItem.OPME.value,
    "material_comum": TipoItem.MATERIAL_COMUM.value,
    "material": TipoItem.MATERIAL_COMUM.value,
    "medicamento": TipoItem.MEDICAMENTO.value,
    "med": TipoItem.MEDICAMENTO.value,
    "taxa_diaria": TipoItem.TAXA_DIARIA.value,
    "taxa": TipoItem.TAXA_DIARIA.value,
    "agregado_mat_med_opme": TipoItem.AGREGADO_MAT_MED_OPME.value,
}


def _detect_encoding(raw: bytes) -> str:
    """Detecta encoding do CSV via chardet, com fallback utf-8 -> latin-1.

    chardet costuma reportar 'ascii' em arquivos grandes cujo início é
    majoritariamente ASCII, mesmo que contenham bytes UTF-8 adiante. Por isso,
    tratamos 'ascii' como inconclusivo e tentamos utf-8 primeiro.
    """
    try:
        import chardet  # type: ignore

        result = chardet.detect(raw[:16384])
        enc = result and result.get("encoding")
        if enc and enc.lower() not in ("ascii", "utf-8"):
            return enc
    except Exception:  # pragma: no cover - fallback defensivo
        pass
    for enc in ("utf-8", "latin-1"):
        try:
            raw.decode(enc)
            return enc
        except UnicodeDecodeError:
            continue
    return "utf-8"


def _parse_decimal_br(valor: str) -> Decimal:
    """Converte valor monetário pt-BR ('1.234,56') ou ISO ('1234.56') para Decimal."""
    if not valor:
        return Decimal("0.00")
    v = valor.strip().replace("R$", "").strip()
    if "," in v:
        v = v.replace(".", "").replace(",", ".")
    return Decimal(v)


def _tipo_catalogo(tipo_item: str) -> Optional[str]:
    """Converte TipoItem para CatalogoOPME.tipo suportado; None se não suportado."""
    if tipo_item == TipoItem.OPME.value:
        return "opme"
    if tipo_item == TipoItem.MATERIAL_COMUM.value:
        return "material_comum"
    if tipo_item == TipoItem.MEDICAMENTO.value:
        return "medicamento"
    return None


class Command(BaseCommand):
    help = "Importa o catálogo Servir (CSV) para RegraClassificacao e CatalogoOPME."

    def add_arguments(self, parser):
        parser.add_argument("arquivo", help="Caminho do arquivo CSV ou XLSX do catálogo Servir.")
        parser.add_argument("--codigo-col", default="CD_MATERIAL", help="Coluna do código TUSS (default CD_MATERIAL).")
        parser.add_argument("--desc-col", default="MATERIAL", help="Coluna da descrição (default MATERIAL).")
        parser.add_argument("--tipo-col", default="DS_TIPO_DESPESA", help="Coluna do tipo (default DS_TIPO_DESPESA).")
        parser.add_argument("--valor-col", default=None, help="Coluna do valor (opcional).")
        parser.add_argument("--batch-size", type=int, default=1000, help="Tamanho do lote (default 1000).")
        parser.add_argument("--dry-run", action="store_true", help="Apenas reporta contadores, não persiste.")
        parser.add_argument(
            "--refinar-opme",
            action="store_true",
            help="Promove linhas MATERIAL com léxico cirúrgico/implantável para tipo 'opme'.",
        )
        parser.add_argument(
            "--reclassificar",
            action="store_true",
            help="Reclassifica ItemConta (não manuais) após importar o catálogo SERVIR.",
        )

    def _ler_linhas(self, arquivo: str, codigo_col: str, desc_col: str, tipo_col: str):
        """Lê linhas como dicts de arquivos .xlsx (openpyxl read_only) ou .csv."""
        if arquivo.lower().endswith(".xlsx"):
            try:
                import openpyxl
            except ImportError as exc:
                raise CommandError(f"openpyxl não instalado para ler XLSX: {exc}")
            try:
                wb = openpyxl.load_workbook(arquivo, read_only=True, data_only=True)
            except OSError as exc:
                raise CommandError(f"Não foi possível ler o arquivo: {arquivo} ({exc})")
            ws = wb.active
            rows_iter = ws.iter_rows(values_only=True)
            try:
                header_raw = next(rows_iter)
            except StopIteration:
                raise CommandError("Planilha XLSX vazia.")
            headers = [str(h).strip() if h is not None else "" for h in header_raw]
            for col, label in ((codigo_col, "código"), (desc_col, "descrição"), (tipo_col, "tipo")):
                if col not in headers:
                    raise CommandError(f"Coluna de {label} '{col}' não encontrada no XLSX.")
            linhas = []
            for row in rows_iter:
                d = {}
                for idx, h in enumerate(headers):
                    if not h:
                        continue
                    val = row[idx] if idx < len(row) else None
                    d[h] = "" if val is None else str(val)
                linhas.append(d)
            wb.close()
            return "xlsx", linhas

        try:
            with open(arquivo, "rb") as fh:
                raw = fh.read()
        except OSError as exc:
            raise CommandError(f"Não foi possível ler o arquivo: {arquivo} ({exc})")

        encoding = _detect_encoding(raw)
        texto = raw.decode(encoding)
        reader = csv.DictReader(io.StringIO(texto))
        if codigo_col not in (reader.fieldnames or []):
            raise CommandError(f"Coluna de código '{codigo_col}' não encontrada no CSV.")
        if desc_col not in (reader.fieldnames or []):
            raise CommandError(f"Coluna de descrição '{desc_col}' não encontrada no CSV.")
        if tipo_col not in (reader.fieldnames or []):
            raise CommandError(f"Coluna de tipo '{tipo_col}' não encontrada no CSV.")
        return encoding, list(reader)

    def handle(self, *args, **options):
        arquivo = options["arquivo"]
        codigo_col = options["codigo_col"]
        desc_col = options["desc_col"]
        tipo_col = options["tipo_col"]
        valor_col = options["valor_col"]
        batch_size = max(1, options["batch_size"])
        dry_run = options["dry_run"]
        refinar_opme = options["refinar_opme"]
        reclassificar = options["reclassificar"]

        encoding, linhas = self._ler_linhas(arquivo, codigo_col, desc_col, tipo_col)

        inicio = time.monotonic()
        agora = datetime.now(timezone.utc)
        contadores = {
            "linhas_lidas": 0, "linhas_ok": 0, "linhas_erro": 0,
            "regras_criadas": 0, "regras_atualizadas": 0,
            "catalogo_criados": 0, "catalogo_atualizados": 0,
            "opme_promovidos": 0,
            "skipped_sem_codigo": 0, "skipped_tipo_nao_suportado_catalogo": 0,
        }

        total = len(linhas)

        # Pré-carrega chaves existentes em memória (chave -> pk) para upsert O(1)
        # por linha, evitando N consultas ao banco (132k linhas → 265k queries se
        # fosse .first()).
        regras_existentes = dict(
            RegraClassificacao.objects.filter(
                tipo_regra="codigo_exato",
                origem_regra="dicionario_usuario",
                dicionario_dinamico=True,
            ).values_list("padrao", "id")
        )
        catalogo_existentes = dict(
            CatalogoOPME.objects.values_list("codigo_tuss", "id")
        )

        for inicio_lote in range(0, total, batch_size):
            lote = linhas[inicio_lote:inicio_lote + batch_size]
            regras_para_criar = []
            regras_para_atualizar = []
            catalogo_para_criar = []
            catalogo_para_atualizar = []
            lote_ok = 0

            for linha in lote:
                contadores["linhas_lidas"] += 1
                codigo = (linha.get(codigo_col) or "").strip()
                descricao = (linha.get(desc_col) or "").strip()
                tipo_csv = (linha.get(tipo_col) or "").strip().lower()

                valor_ref: Optional[Decimal] = None
                if valor_col:
                    try:
                        raw_v = (linha.get(valor_col) or "").strip()
                        if raw_v:
                            valor_ref = _parse_decimal_br(raw_v)
                    except (InvalidOperation, ValueError):
                        contadores["linhas_erro"] += 1
                        self.stderr.write(f"  valor inválido na linha com código '{codigo}': {linha.get(valor_col)}")

                if not codigo:
                    contadores["skipped_sem_codigo"] += 1
                    continue

                lote_ok += 1
                tipo_item = _TIPO_MAP.get(tipo_csv, TipoItem.OUTRO.value)
                if (
                    refinar_opme
                    and tipo_item == TipoItem.MATERIAL_COMUM.value
                    and _eh_opme_por_descricao(descricao)
                ):
                    tipo_item = TipoItem.OPME.value
                    contadores["opme_promovidos"] += 1
                regra = RegraClassificacao(
                    padrao=codigo,
                    tipo_regra="codigo_exato",
                    tipo_resultado=tipo_item,
                    prioridade=100,
                    ativo=True,
                    dicionario_dinamico=True,
                    origem_regra="dicionario_usuario",
                    descricao=descricao,
                    criado_em=agora,
                    atualizado_em=agora,
                )
                # Upsert por (padrao, tipo_regra, origem_regra, dicionario_dinamico)
                if codigo in regras_existentes:
                    regra.id = regras_existentes[codigo]
                    regras_para_atualizar.append(regra)
                else:
                    regras_para_criar.append(regra)

                # CatalogoOPME: apenas tipos suportados
                tipo_cat = _tipo_catalogo(tipo_item)
                if tipo_cat is None:
                    contadores["skipped_tipo_nao_suportado_catalogo"] += 1
                    continue

                entry = CatalogoOPME(
                    codigo_tuss=codigo,
                    descricao=descricao,
                    tipo=tipo_cat,
                    valor_referencia=valor_ref,
                    ativo=True,
                    vigencia_inicio=date.today(),
                    palavras_chave=[],
                    criado_em=agora,
                    atualizado_em=agora,
                )
                if codigo in catalogo_existentes:
                    entry.id = catalogo_existentes[codigo]
                    catalogo_para_atualizar.append(entry)
                else:
                    catalogo_para_criar.append(entry)

            if not dry_run:
                with transaction.atomic():
                    if regras_para_criar:
                        RegraClassificacao.objects.bulk_create(regras_para_criar, batch_size=batch_size)
                    if regras_para_atualizar:
                        RegraClassificacao.objects.bulk_update(
                            regras_para_atualizar,
                            ["tipo_resultado", "prioridade", "ativo", "dicionario_dinamico",
                             "origem_regra", "descricao", "atualizado_em"],
                            batch_size=batch_size,
                        )
                    if catalogo_para_criar:
                        CatalogoOPME.objects.bulk_create(catalogo_para_criar, batch_size=batch_size)
                    if catalogo_para_atualizar:
                        CatalogoOPME.objects.bulk_update(
                            catalogo_para_atualizar,
                            ["descricao", "tipo", "valor_referencia", "ativo", "vigencia_inicio", "palavras_chave", "atualizado_em"],
                            batch_size=batch_size,
                        )

            contadores["regras_criadas"] += len(regras_para_criar)
            contadores["regras_atualizadas"] += len(regras_para_atualizar)
            contadores["catalogo_criados"] += len(catalogo_para_criar)
            contadores["catalogo_atualizados"] += len(catalogo_para_atualizar)
            contadores["linhas_ok"] += lote_ok

        contadores["tempo_segundos"] = round(time.monotonic() - inicio, 2)

        if not dry_run:
            try:
                from apps.catalogo.services.similarity_engine import SimilarityEngine

                SimilarityEngine().invalidate_cache()
            except Exception:  # pragma: no cover - não deve interromper
                pass

        if not dry_run and reclassificar:
            from apps.catalogo.services.dicionario_dinamico import aplicar_regras_dicionario
            from apps.contas.models import ItemConta

            atualizados = aplicar_regras_dicionario(
                ItemConta.objects.exclude(classificacao_origem="manual")
            )
            contadores["itens_reclassificados"] = atualizados

        self.stdout.write(f"Encoding detectado: {encoding}")
        for chave, valor in contadores.items():
            self.stdout.write(f"  {chave}: {valor}")
        if dry_run:
            self.stdout.write(self.style.WARNING("dry-run: nenhum dado foi persistido."))
        else:
            self.stdout.write(self.style.SUCCESS("Importação concluída com sucesso."))