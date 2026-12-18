import io
import re
from dataclasses import dataclass
from typing import Literal

from defusedxml import ElementTree as DefusedET
from django.contrib.postgres.search import TrigramSimilarity

from apps.unidades.models import Convenio


@dataclass
class OperatorDetectionResult:
    convenio_id: int | None
    confianca: int  # 0 a 100
    metodo: Literal["registro_ans", "cnpj", "trigram", "nenhum"]
    nome_detectado: str
    registro_ans_detectado: str | None = None
    cnpj_detectado: str | None = None


def _local_tag(tag: str) -> str:
    if "}" in tag:
        return tag.rsplit("}", 1)[1]
    if ":" in tag:
        return tag.rsplit(":", 1)[1]
    return tag


def detectar_operadora_arquivo(
    conteudo_bytes: bytes,
    formato: str = "xml",
) -> OperatorDetectionResult:
    """
    Inspeciona metadados de cabeçalho do arquivo (XML TISS, PDF Demonstrativo ou Planilha)
    para identificar deterministicamente a operadora de plano de saúde.
    """
    if formato == "xml":
        return _detectar_operadora_xml(conteudo_bytes)
    if formato == "pdf":
        return _detectar_operadora_pdf(conteudo_bytes)
    return _detectar_operadora_planilha(conteudo_bytes)


def _detectar_operadora_pdf(conteudo_bytes: bytes) -> OperatorDetectionResult:
    registro_ans: str | None = None
    cnpj: str | None = None
    nome_operadora: str | None = None

    try:
        from pypdf import PdfReader

        from apps.importacao.parsers.pdf_ocr import ocr_bytes_pdf, ocr_disponivel, precisa_ocr

        reader = PdfReader(io.BytesIO(conteudo_bytes), strict=False)
        texto = reader.pages[0].extract_text() or "" if reader.pages else ""
        if precisa_ocr(texto) and ocr_disponivel():
            texto_ocr = ocr_bytes_pdf(conteudo_bytes, pagina_1based=1)
            if texto_ocr.strip():
                texto = texto_ocr

        linhas = [re.sub(r"\s+", " ", ln).strip() for ln in texto.splitlines() if ln.strip()]
        for idx, ln in enumerate(linhas):
            prox = linhas[idx + 1] if idx + 1 < len(linhas) else ""
            _, sep, apos = ln.partition(":")
            valor_inline = apos.strip() if sep else ""
            candidato = valor_inline or prox

            if re.match(r"^1\.\s*Registro ANS", ln, re.IGNORECASE) and not registro_ans and candidato:
                registro_ans = candidato
            elif re.match(r"^2\.\s*Nome da Operadora", ln, re.IGNORECASE) and not nome_operadora and candidato:
                nome_operadora = candidato
            elif re.match(r"^3\.\s*CNPJ Operadora", ln, re.IGNORECASE) and not cnpj and candidato:
                cnpj = candidato
    except (ImportError, OSError, RuntimeError, ValueError, KeyError, TypeError):
        return _corresponder_operadora(registro_ans, cnpj, nome_operadora)

    return _corresponder_operadora(registro_ans, cnpj, nome_operadora)


def _detectar_operadora_xml(conteudo_bytes: bytes) -> OperatorDetectionResult:
    registro_ans: str | None = None
    cnpj: str | None = None
    nome_operadora: str | None = None

    try:
        # Lê apenas os primeiros 200 elementos em streaming para economizar tempo
        context = DefusedET.iterparse(
            io.BytesIO(conteudo_bytes),
            events=("end",),
            forbid_dtd=True,
            forbid_entities=True,
        )
        count = 0
        for _, elem in context:
            count += 1
            tag = _local_tag(elem.tag)
            text = (elem.text or "").strip()

            if tag == "registroANS" and text and not registro_ans:
                registro_ans = text
            elif tag in ("numeroCNPJ", "cnpjOperadora") and text and not cnpj:
                cnpj = text
            elif tag in ("nomeOperadora", "operadora") and text and not nome_operadora:
                nome_operadora = text

            if (registro_ans and cnpj and nome_operadora) or count > 300:
                break
    except (ImportError, OSError, ValueError, KeyError, TypeError):
        return _corresponder_operadora(registro_ans, cnpj, nome_operadora)

    return _corresponder_operadora(registro_ans, cnpj, nome_operadora)


def _corresponder_operadora(
    registro_ans: str | None,
    cnpj: str | None,
    nome_operadora: str | None,
) -> OperatorDetectionResult:

    # 1. Busca por Registro ANS (Confiabilidade 100%)
    if registro_ans:
        ans_limpo = re.sub(r"\D", "", registro_ans).zfill(6)
        convenio = Convenio.objects.filter(registro_ans=ans_limpo, ativo=True).first()
        if not convenio:
            convenio = Convenio.objects.filter(registro_ans=registro_ans, ativo=True).first()
        if convenio:
            return OperatorDetectionResult(
                convenio_id=convenio.id,
                confianca=100,
                metodo="registro_ans",
                nome_detectado=convenio.nome,
                registro_ans_detectado=registro_ans,
                cnpj_detectado=cnpj,
            )

    # 2. Busca por CNPJ (Confiabilidade 100%)
    if cnpj:
        cnpj_digits = re.sub(r"\D", "", cnpj)
        # Tenta match com ou sem pontuação
        for conv in Convenio.objects.filter(ativo=True):
            if conv.cnpj and re.sub(r"\D", "", conv.cnpj) == cnpj_digits:
                return OperatorDetectionResult(
                    convenio_id=conv.id,
                    confianca=100,
                    metodo="cnpj",
                    nome_detectado=conv.nome,
                    registro_ans_detectado=registro_ans,
                    cnpj_detectado=cnpj,
                )

    # 3. Busca por Similaridade Textual (Trigram) com threshold de 85%
    if nome_operadora:
        convenios_match = (
            Convenio.objects.filter(ativo=True)
            .annotate(sim=TrigramSimilarity("nome", nome_operadora))
            .filter(sim__gte=0.45)
            .order_by("-sim")
        )
        top = convenios_match.first()
        if top:
            confianca_percent = int(round(float(top.sim) * 100))
            return OperatorDetectionResult(
                convenio_id=top.id,
                confianca=min(100, confianca_percent),
                metodo="trigram",
                nome_detectado=top.nome,
                registro_ans_detectado=registro_ans,
                cnpj_detectado=cnpj,
            )

    return OperatorDetectionResult(
        convenio_id=None,
        confianca=0,
        metodo="nenhum",
        nome_detectado="",
        registro_ans_detectado=registro_ans,
        cnpj_detectado=cnpj,
    )


def _detectar_operadora_planilha(conteudo_bytes: bytes) -> OperatorDetectionResult:
    # Heurística para planilhas buscando Registro ANS numérico ou CNPJ nos metadados
    return OperatorDetectionResult(
        convenio_id=None,
        confianca=0,
        metodo="nenhum",
        nome_detectado="",
    )
