"""
Parser de PDF do "DEMONSTRATIVO DE ANÁLISE DA CONTA MÉDICA" (padrão TISS impresso,
gerado pelo portal da operadora — JasperReports/Asert).

Produz exatamente o mesmo contrato de linha do `XMLParser` (conta, senha, código,
descrição, quantidade, valores processado/liberado/glosa, código de glosa, protocolo,
lote, data do protocolo, demonstrativo, CNPJs, CNES...), acrescido da competência
("Referência: M/AAAA") e da data de envio do lote, para que o pipeline de importação
(`tasks._executar_importacao`) trate PDF e XML de forma idêntica.

Estrutura textual por página (após extração):

    Emitido em: 12/08/2025 10:41:09 Página 1 de 1565
    Prestador: 1024639 HOSPITAL ... Fatura: 494842 Referência: 2/2025
    DEMONSTRATIVO DE ANÁLISE DA CONTA MÉDICA
    1. Registro ANS:            <valor na linha seguinte>
    ...
    12. Número da Guia/Senha:   <valor>
    15. Data Realização 16. Descrição ... 24. Cód Glosa      (cabeçalho da tabela)
    02/11/2024 EXTENSOR 1 0000133980 0 0,00 35,55 0,00 35,55 2012
    Total da Guia 25. ... (R$): 5.986,93 26. ... (R$): 5.943,78 27. ... (R$) 43,15
    Total do Lote: 28. ... 29. ... 30. ...
    Total da Fatura: 31. ... 32. ... 33. ...

LGPD: nome e código (carteira) do beneficiário são lidos apenas para avançar o
estado do parser e NUNCA são propagados para `dados_brutos` ou para o retorno.
"""

from __future__ import annotations

import logging
import re
from collections.abc import Generator, Iterable
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal
from typing import Any

from apps.importacao.parsers.pdf_ocr import (
    MAX_PAGINAS_OCR,
    ocr_disponivel,
    ocr_pagina_pdf,
    precisa_ocr,
)
from apps.importacao.parsers.xlsx_parser import ParseError, ValidationError
from apps.importacao.parsers.xml_parser import XMLParser

try:
    from config.utils import sanitizar_dados_brutos_pii
except ImportError:  # pragma: no cover
    from apps.importacao.parsers.xlsx_parser import sanitizar_dados_brutos_pii

logger = logging.getLogger(__name__)

# Limites defensivos contra PDFs maliciosos/gigantes (DoS)
MAX_PAGINAS_PDF = 10_000
PDF_MAGIC = b"%PDF-"

_NUM = r"\d[\d.]*,\d{2}"  # número pt-BR: 1.525,45 | 3798,00 | 0,00
_RE_ITEM = re.compile(
    rf"^(?P<data>\d{{2}}/\d{{2}}/\d{{4}})\s+(?P<descricao>.+)\s+(?P<tabela>\d+)\s+"
    rf"(?P<codigo>\S+)\s+(?P<grau>[0-9Oo©]+)\s+(?P<qtd>{_NUM})\s+(?P<proc>{_NUM})\s+"
    rf"(?P<lib>{_NUM})\s+(?P<glosa>{_NUM})(?:\s+(?P<cod_glosa>\S+))?$"
)
_RE_CABECALHO_PAGINA = re.compile(
    r"^Prestador:\s*(?P<prestador>.*?)\s+Fatura:\s*(?P<fatura>\S+)\s+"
    r"Refer[eê]ncia:\s*(?P<mes>\d{1,2})\s*/\s*(?P<ano>\d{4})"
)
_RE_TOTAL_GUIA = re.compile(
    rf"^Total da Guia.*?\(R\$\):?\s*(?P<proc>{_NUM}).*?\(R\$\):?\s*(?P<lib>{_NUM})"
    rf".*?\(R\$\):?\s*(?P<glosa>{_NUM})"
)
_RE_TOTAL_LOTE = re.compile(
    rf"^Total do Lote:.*?\(R\$\):?\s*(?P<proc>{_NUM}).*?\(R\$\):?\s*(?P<lib>{_NUM})"
    rf".*?\(R\$\):?\s*(?P<glosa>{_NUM})"
)
_RE_TOTAL_FATURA = re.compile(
    rf"^Total da Fatura:.*?\(R\$\):?\s*(?P<proc>{_NUM}).*?\(R\$\):?\s*(?P<lib>{_NUM})"
    rf".*?\(R\$\):?\s*(?P<glosa>{_NUM})"
)
_RE_IGNORAR = re.compile(
    r"^(Emitido em:|DEMONSTRATIVO DE AN[AÁ]LISE|Dados d[aoe]|15\. Data Realiza|"
    r"Total Geral:|.*Desenvolvido por)",
    re.IGNORECASE,
)

# Rótulo do PDF -> chave interna. O valor vem na linha seguinte ao rótulo.
_ROTULOS: tuple[tuple[re.Pattern[str], str], ...] = tuple(
    (re.compile(padrao, re.IGNORECASE), chave)
    for padrao, chave in (
        (r"^1\.\s*Registro ANS", "registroANS"),
        (r"^2\.\s*Nome da Operadora", "nomeOperadora"),
        (r"^3\.\s*CNPJ Operadora", "numeroCNPJ"),
        (r"^4\.\s*N[uú]mero do Demonstrativo", "numeroDemonstrativo"),
        (r"^5\.\s*Data Emiss[aã]o", "dataEmissao"),
        (r"^5\.\s*C[oó]digo Prestador", "codigoPrestador"),
        (r"^6\.\s*Nome", "nomePrestador"),
        (r"^8\.\s*C[oó]digo CNES", "CNES"),
        (r"^9\.\s*N[uú]mero da Fatura", "numeroFatura"),
        (r"^10\.\s*N[uú]mero do Lote", "numeroLote"),
        (r"^11\.\s*Data de Envio do Lote", "dataEnvioLote"),
        (r"^12\.\s*N[uú]mero da Guia", "numeroGuia"),
        (r"^13\.\s*Nome do Benefici[aá]rio", "_pii_nome"),
        (r"^14\.\s*C[oó]digo do Benefici[aá]rio", "_pii_codigo"),
        (r"^34\.\s*Observa[cç][oõ]es", "observacoes"),
    )
)
_CHAVES_DEMONSTRATIVO = frozenset(
    {
        "registroANS",
        "nomeOperadora",
        "numeroCNPJ",
        "numeroDemonstrativo",
        "dataEmissao",
        "codigoPrestador",
        "nomePrestador",
        "CNES",
    }
)


def decimal_pt_br(texto: str) -> Decimal:
    """Converte '1.525,45' / '3798,00' em Decimal('1525.45') sem perda de precisão."""
    return Decimal(texto.replace(".", "").replace(",", ".")).quantize(Decimal("0.01"))


@dataclass
class _Totais:
    processado: Decimal = Decimal("0.00")
    liberado: Decimal = Decimal("0.00")
    glosa: Decimal = Decimal("0.00")

    def somar(self, proc: Decimal, lib: Decimal, glosa: Decimal) -> None:
        self.processado += proc
        self.liberado += lib
        self.glosa += glosa

    def como_dict(self) -> dict[str, str]:
        return {
            "valor_processado": str(self.processado),
            "valor_liberado": str(self.liberado),
            "valor_glosa": str(self.glosa),
        }

    def diverge(self, proc: Decimal, lib: Decimal, glosa: Decimal) -> bool:
        tol = Decimal("0.01")
        return (
            abs(self.processado - proc) > tol
            or abs(self.liberado - lib) > tol
            or abs(self.glosa - glosa) > tol
        )


@dataclass
class ConferenciaPDF:
    """Conferência dos totais impressos no PDF contra a soma dos itens extraídos."""

    paginas: int = 0
    paginas_ocr: int = 0
    guias: int = 0
    lotes: int = 0
    itens: int = 0
    linhas_nao_reconhecidas: int = 0
    divergencias: list[dict[str, Any]] = field(default_factory=list)
    total_fatura_impresso: dict[str, str] | None = None
    total_fatura_extraido: dict[str, str] | None = None

    def como_dict(self) -> dict[str, Any]:
        return {
            "paginas": self.paginas,
            "paginas_ocr": self.paginas_ocr,
            "guias": self.guias,
            "lotes": self.lotes,
            "itens": self.itens,
            "linhas_nao_reconhecidas": self.linhas_nao_reconhecidas,
            "total_fatura_impresso": self.total_fatura_impresso,
            "total_fatura_extraido": self.total_fatura_extraido,
            "divergencias": self.divergencias[:200],
            "qtd_divergencias": len(self.divergencias),
            "bate": not self.divergencias,
        }


def extrair_linhas_pdf(
    arquivo_path: str,
    *,
    forcar_ocr: bool = False,
    stats: dict[str, int] | None = None,
) -> Generator[str, None, None]:
    """
    Extrai o texto do PDF página a página (streaming), com validação de assinatura
    e fallback automático para OCR (Tesseract) quando a página é digitalizada ou ilegível.
    """
    try:
        from pypdf import PdfReader
        from pypdf.errors import PyPdfError
    except ImportError as exc:  # pragma: no cover
        raise ParseError("Dependência 'pypdf' não instalada no servidor.") from exc

    try:
        with open(arquivo_path, "rb") as fh:
            if not fh.read(1024).lstrip().startswith(PDF_MAGIC):
                raise ParseError("Arquivo não é um PDF válido (assinatura %PDF ausente).")
        reader = PdfReader(arquivo_path, strict=False)
        if reader.is_encrypted:
            raise ParseError("PDF protegido por senha não é suportado.")
        total = len(reader.pages)
        if total > MAX_PAGINAS_PDF:
            raise ParseError(f"PDF excede o limite de {MAX_PAGINAS_PDF} páginas ({total}).")

        ocr_habilitado = ocr_disponivel()
        aviso_ocr_emitido = False
        paginas_ocr = 0

        for idx, page in enumerate(reader.pages, start=1):
            yield "\f"  # marcador de nova página
            texto = page.extract_text() or ""
            if forcar_ocr or precisa_ocr(texto):
                if ocr_habilitado:
                    if paginas_ocr >= MAX_PAGINAS_OCR:
                        raise ParseError(
                            f"PDF excede o limite de {MAX_PAGINAS_OCR} páginas para OCR."
                        )
                    try:
                        texto_ocr = ocr_pagina_pdf(arquivo_path, idx)
                        paginas_ocr += 1
                        if stats is not None:
                            stats["paginas_ocr"] = paginas_ocr
                        if texto_ocr.strip():
                            texto = texto_ocr
                    except (OSError, RuntimeError, ValueError) as exc:
                        logger.warning("Falha no OCR da página %d do PDF: %s", idx, exc)
                elif not aviso_ocr_emitido:
                    logger.warning(
                        "Página %d do PDF requer OCR, mas Tesseract/pdf2image não estão disponíveis.",
                        idx,
                    )
                    aviso_ocr_emitido = True
            yield from texto.splitlines()
    except ParseError:
        raise
    except (PyPdfError, OSError, ValueError, KeyError, TypeError) as exc:
        raise ParseError(f"Erro ao ler PDF: {exc}") from exc


class PDFParser(XMLParser):
    """
    Parser do Demonstrativo de Análise da Conta Médica em PDF.

    Reaproveita do `XMLParser` a normalização de valores, validação, detecção de
    duplicidade e a classificação inicial de tipo de item, garantindo paridade de
    regras entre os dois formatos.
    """

    def __init__(self, arquivo_importacao, mapeamento: dict[str, str] | None = None):
        super().__init__(arquivo_importacao, mapeamento)
        self.conferencia = ConferenciaPDF()
        self._lote_atual: dict[str, str | None] = {}
        self._guia_atual: str | None = None
        self._competencia: str | None = None  # MM/AAAA
        self._fatura: str | None = None
        self._observacoes: list[str] = []
        self._contexto_salvo = False
        self._ocr_stats: dict[str, int] = {"paginas_ocr": 0}

    # ------------------------------------------------------------------ API
    def parse(self, arquivo_path: str) -> Generator[dict[str, Any] | ValidationError, None, None]:
        self._ocr_stats = {"paginas_ocr": 0}
        emitiu_algo = False
        try:
            for item in self.parse_linhas(
                extrair_linhas_pdf(arquivo_path, stats=self._ocr_stats)
            ):
                emitiu_algo = True
                yield item
        except ParseError:
            if emitiu_algo or self._ocr_stats["paginas_ocr"] > 0 or not ocr_disponivel():
                raise
            logger.info(
                "Extração nativa do PDF não reconheceu o demonstrativo; tentando novamente com OCR."
            )
            self._ocr_stats = {"paginas_ocr": 0}
            yield from self.parse_linhas(
                extrair_linhas_pdf(arquivo_path, forcar_ocr=True, stats=self._ocr_stats)
            )

    def parse_linhas(
        self, linhas: Iterable[str]
    ) -> Generator[dict[str, Any] | ValidationError, None, None]:
        self._contadores_linha.clear()
        self._demonstrativo_info = {}
        self._lote_atual = {}
        self._guia_atual = None
        self._linha_seq = 0
        self.conferencia = ConferenciaPDF(paginas_ocr=self._ocr_stats.get("paginas_ocr", 0))

        tot_guia = _Totais()
        tot_lote = _Totais()
        tot_fatura = _Totais()
        rotulo_pendente: str | None = None
        saw_cabecalho = False

        for bruta in linhas:
            if bruta == "\f":
                self.conferencia.paginas += 1
                continue
            linha = re.sub(r"\s+", " ", bruta).strip()
            if not linha:
                continue

            # Valor de um rótulo lido na linha anterior (rodapé/cabeçalho de página
            # entre rótulo e valor não consomem o rótulo pendente)
            if (
                rotulo_pendente is not None
                and not _RE_IGNORAR.match(linha)
                and not _RE_CABECALHO_PAGINA.match(linha)
            ):
                chave, rotulo_pendente = rotulo_pendente, None
                if not any(p.match(linha) for p, _ in _ROTULOS) and not _RE_ITEM.match(linha):
                    self._atribuir_rotulo(chave, linha)
                    if chave == "numeroGuia":
                        tot_guia = _Totais()
                    continue

            m_pag = _RE_CABECALHO_PAGINA.match(linha)
            if m_pag:
                saw_cabecalho = True
                self._fatura = self._fatura or m_pag.group("fatura")
                if not self._competencia:
                    mes = int(m_pag.group("mes"))
                    if 1 <= mes <= 12:
                        self._competencia = f"{mes:02d}/{m_pag.group('ano')}"
                continue

            m_item = _RE_ITEM.match(linha)
            if m_item:
                self._salvar_contexto_arquivo()
                self._linha_seq += 1
                self.conferencia.itens += 1
                try:
                    dados = self._processar_item_pdf(m_item, self._linha_seq)
                except ValidationError as exc:
                    yield exc
                    continue
                for tot in (tot_guia, tot_lote, tot_fatura):
                    tot.somar(
                        dados["valor_total"], dados["valor_liberado"], dados["valor_glosado"]
                    )
                yield dados
                continue

            m_tg = _RE_TOTAL_GUIA.match(linha)
            if m_tg:
                self.conferencia.guias += 1
                impresso = tuple(decimal_pt_br(m_tg.group(k)) for k in ("proc", "lib", "glosa"))
                if tot_guia.diverge(*impresso):
                    self.conferencia.divergencias.append(
                        {
                            "nivel": "guia",
                            "referencia": self._guia_atual,
                            "impresso": _Totais(*impresso).como_dict(),
                            "extraido": tot_guia.como_dict(),
                        }
                    )
                tot_guia = _Totais()
                continue

            m_tl = _RE_TOTAL_LOTE.match(linha)
            if m_tl:
                self.conferencia.lotes += 1
                impresso = tuple(decimal_pt_br(m_tl.group(k)) for k in ("proc", "lib", "glosa"))
                if tot_lote.diverge(*impresso):
                    self.conferencia.divergencias.append(
                        {
                            "nivel": "lote",
                            "referencia": self._lote_atual.get("numeroLote"),
                            "impresso": _Totais(*impresso).como_dict(),
                            "extraido": tot_lote.como_dict(),
                        }
                    )
                tot_lote = _Totais()
                continue

            m_tf = _RE_TOTAL_FATURA.match(linha)
            if m_tf:
                impresso = tuple(decimal_pt_br(m_tf.group(k)) for k in ("proc", "lib", "glosa"))
                self.conferencia.total_fatura_impresso = _Totais(*impresso).como_dict()
                self.conferencia.total_fatura_extraido = tot_fatura.como_dict()
                if tot_fatura.diverge(*impresso):
                    self.conferencia.divergencias.append(
                        {
                            "nivel": "fatura",
                            "referencia": self._fatura,
                            "impresso": _Totais(*impresso).como_dict(),
                            "extraido": tot_fatura.como_dict(),
                        }
                    )
                continue

            rotulo = next((chave for padrao, chave in _ROTULOS if padrao.match(linha)), None)
            if rotulo is not None:
                _, sep, apos_dois_pontos = linha.partition(":")
                valor_mesma_linha = apos_dois_pontos.strip() if sep else ""
                if valor_mesma_linha and not any(p.match(valor_mesma_linha) for p, _ in _ROTULOS):
                    self._atribuir_rotulo(rotulo, valor_mesma_linha)
                    if rotulo == "numeroGuia":
                        tot_guia = _Totais()
                    rotulo_pendente = None
                else:
                    rotulo_pendente = rotulo
                continue

            if _RE_IGNORAR.match(linha):
                continue

            self.conferencia.linhas_nao_reconhecidas += 1
            logger.debug("Linha PDF não reconhecida ignorada (len=%d)", len(linha))

        if not saw_cabecalho and not self._demonstrativo_info:
            raise ParseError(
                "PDF não reconhecido como 'Demonstrativo de Análise da Conta Médica' "
                "(cabeçalho Prestador/Fatura/Referência ausente)."
            )
        if self.conferencia.itens == 0:
            raise ParseError("Nenhum item de conta encontrado no PDF.")

        self.conferencia.paginas_ocr = self._ocr_stats.get("paginas_ocr", self.conferencia.paginas_ocr)
        self._salvar_contexto_arquivo(final=True)

    # ------------------------------------------------------------ internos
    def _atribuir_rotulo(self, chave: str, valor: str) -> None:
        if chave.startswith("_pii_"):
            return  # LGPD: descartado de imediato
        if chave == "observacoes":
            self._observacoes.append(valor[:500])
            return
        if chave in _CHAVES_DEMONSTRATIVO:
            self._demonstrativo_info.setdefault(chave, valor)
        elif chave in ("numeroFatura", "numeroLote", "dataEnvioLote"):
            if chave == "numeroFatura":
                self._fatura = self._fatura or valor
            self._lote_atual[chave] = valor
        elif chave == "numeroGuia":
            self._guia_atual = valor

    def _processar_item_pdf(self, m: re.Match[str], linha_origem: int) -> dict[str, Any]:
        guia = (self._guia_atual or "").strip()
        if not guia:
            raise ValidationError(
                linha_origem, "12. Número da Guia/Senha", "conta", "Item sem guia associada", ""
            )

        qtd = decimal_pt_br(m.group("qtd")).quantize(Decimal("0.001"))
        proc = decimal_pt_br(m.group("proc"))
        lib = decimal_pt_br(m.group("lib"))
        glosa = decimal_pt_br(m.group("glosa"))
        cod_glosa = (m.group("cod_glosa") or "").strip()
        descricao = m.group("descricao").strip()
        codigo = m.group("codigo").strip()
        tabela = m.group("tabela").strip()

        data_atendimento = self._normalizar_data(m.group("data"))
        data_protocolo = self._normalizar_data(self._lote_atual.get("dataEnvioLote"))
        data_emissao = self._normalizar_data(self._demonstrativo_info.get("dataEmissao"))
        protocolo = self._lote_atual.get("numeroFatura") or self._fatura
        lote = self._lote_atual.get("numeroLote") or ""
        # Paridade com o XML: numeroGuiaPrestador (sem zeros à esquerda) x numeroGuiaOperadora
        conta = guia.lstrip("0") or guia

        grau = m.group("grau").replace("O", "0").replace("o", "0").replace("©", "0")
        dados_brutos = sanitizar_dados_brutos_pii(
            {
                "origem": "pdf_demonstrativo",
                "sequencialItem": linha_origem,
                "codigoTabela": tabela,
                "grauParticipacao": grau,
                "codigoGlosa": cod_glosa or None,
                "protocolo": protocolo,
                "fatura": self._fatura,
                "lote": lote or None,
                "dataProtocolo": data_protocolo.isoformat() if data_protocolo else None,
                "competencia": self._competencia,
                "demonstrativoNumero": self._demonstrativo_info.get("numeroDemonstrativo"),
                "demonstrativoData": data_emissao.isoformat() if data_emissao else None,
                "registroANS": self._demonstrativo_info.get("registroANS"),
                "operadoraCNPJ": self._demonstrativo_info.get("numeroCNPJ"),
                "prestadorCodigo": self._demonstrativo_info.get("codigoPrestador"),
                "prestadorCNES": self._demonstrativo_info.get("CNES"),
            }
        )

        dados: dict[str, Any] = {
            "codigo_item": codigo,
            "codigo_procedimento": codigo,
            "descricao": descricao,
            "descricao_procedimento": descricao,
            "codigo_tabela": tabela,
            "motivo_glosa": cod_glosa,
            "codigo_operadora": cod_glosa,
            "quantidade": qtd,
            "valor_total": proc,
            "valor_liberado": lib,
            "valor_glosado": glosa,
            "conta": conta,
            "senha": guia,
            "data_atendimento": data_atendimento,
            "protocolo": protocolo,
            "lote": lote,
            "data_protocolo": data_protocolo,
            "data_envio": data_protocolo,
            "competencia": self._competencia or "",
            "demonstrativo_numero": self._demonstrativo_info.get("numeroDemonstrativo"),
            "demonstrativo_data": data_emissao.isoformat() if data_emissao else None,
            "operadora_cnpj": self._demonstrativo_info.get("numeroCNPJ"),
            "prestador_cnpj": self._demonstrativo_info.get("codigoPrestador"),
            "prestador_cnes": self._demonstrativo_info.get("CNES"),
            "linha_origem": linha_origem,
            "dados_brutos": dados_brutos,
        }
        if self.arquivo is not None:
            dados["arquivo_importacao_id"] = str(self.arquivo.id)

        self._validar_linha(dados, linha_origem)
        self._detectar_duplicidade(dados)
        self._classificar_tipo_item(dados)
        return dados

    def _salvar_contexto_arquivo(self, final: bool = False) -> None:
        """Persiste competência/data de liquidação e a conferência no ArquivoImportacao."""
        if self.arquivo is None or (self._contexto_salvo and not final):
            return
        self._contexto_salvo = True

        campos: list[str] = []
        data_emissao: date | None = self._normalizar_data(
            self._demonstrativo_info.get("dataEmissao")
        )
        if not final:
            if data_emissao and not getattr(self.arquivo, "data_referencia_liquidacao", None):
                self.arquivo.data_referencia_liquidacao = data_emissao
                campos.append("data_referencia_liquidacao")
            if self._competencia:
                mes, ano = self._competencia.split("/")
                self.arquivo.competencia_referencia = f"{ano}-{mes}"  # AAAA-MM
                campos.append("competencia_referencia")
        else:
            payload = dict(getattr(self.arquivo, "payload_anomalias_mapeamento", None) or {})
            payload["pdf_demonstrativo"] = {
                "fatura": self._fatura,
                "competencia": self._competencia,
                "demonstrativo_numero": self._demonstrativo_info.get("numeroDemonstrativo"),
                "demonstrativo_data": data_emissao.isoformat() if data_emissao else None,
                "registro_ans": self._demonstrativo_info.get("registroANS"),
                "operadora_nome": self._demonstrativo_info.get("nomeOperadora"),
                "operadora_cnpj": self._demonstrativo_info.get("numeroCNPJ"),
                "prestador_codigo": self._demonstrativo_info.get("codigoPrestador"),
                "prestador_nome": self._demonstrativo_info.get("nomePrestador"),
                "prestador_cnes": self._demonstrativo_info.get("CNES"),
                "observacoes": " ".join(self._observacoes)[:1000],
                "conferencia": self.conferencia.como_dict(),
            }
            self.arquivo.payload_anomalias_mapeamento = payload
            campos.append("payload_anomalias_mapeamento")

        if campos and getattr(self.arquivo, "pk", None):
            try:
                self.arquivo.save(update_fields=campos)
            except Exception:  # pragma: no cover - persistência de contexto é best-effort
                logger.warning("Falha ao salvar contexto do PDF na importação", exc_info=True)
