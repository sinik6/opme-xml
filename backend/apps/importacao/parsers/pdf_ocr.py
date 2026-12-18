"""
Camada de OCR (Tesseract) para extração de texto em PDFs digitalizados ou com
camada de texto corrompida/ilegível.

Usado como fallback por página pelo `PDFParser` e pelo `operator_detector`,
evitando custo de OCR em PDFs nativos (JasperReports) e processando apenas uma
página por vez para manter o consumo de memória controlado.
"""

from __future__ import annotations

import logging
import re
import shutil
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from PIL import Image

logger = logging.getLogger(__name__)

MIN_TEXTO_NATIVO_PAGINA = 30
MAX_PAGINAS_OCR = 500
OCR_DPI = 300
OCR_TIMEOUT_SEGUNDOS = 30
OCR_LANG = "por+eng"
OCR_CONFIG = "--psm 6"
MIN_LARGURA_IMAGEM_OCR = 1600

_RE_ALNUM = re.compile(r"[A-Za-zÀ-ÿ0-9]")
_RE_CID = re.compile(r"\(cid:\d+\)")


def ocr_disponivel() -> bool:
    """Retorna True se binário tesseract, pytesseract, pdf2image e Pillow estiverem disponíveis."""
    if shutil.which("tesseract") is None:
        return False
    try:
        import pdf2image  # noqa: F401
        import pytesseract  # noqa: F401
        from PIL import Image  # noqa: F401
    except ImportError:
        return False
    return True


def precisa_ocr(texto: str) -> bool:
    """
    Indica se o texto extraído nativamente pelo pypdf é insuficiente ou corrompido
    a ponto de exigir OCR via Tesseract.
    """
    if not texto or not texto.strip():
        return True

    texto_sem_cid = _RE_CID.sub("", texto)
    alnum_count = len(_RE_ALNUM.findall(texto_sem_cid))
    if alnum_count < MIN_TEXTO_NATIVO_PAGINA:
        return True

    # Encoding quebrado (\ufffd ou alta proporção de marcadores (cid:N))
    corrompidos = texto.count("\ufffd") + len(_RE_CID.findall(texto))
    return corrompidos > 0 and corrompidos * 5 >= alnum_count


def _preprocessar_imagem(img: Image.Image) -> Image.Image:
    """Normaliza imagem para melhorar a precisão do Tesseract em tabelas/números."""
    from PIL import Image as PILImage
    from PIL import ImageOps

    gray = ImageOps.grayscale(img)
    gray = ImageOps.autocontrast(gray, cutoff=1)
    if gray.width < MIN_LARGURA_IMAGEM_OCR:
        escala = max(2, (MIN_LARGURA_IMAGEM_OCR + gray.width - 1) // gray.width)
        gray = gray.resize(
            (gray.width * escala, gray.height * escala),
            PILImage.Resampling.LANCZOS,
        )
    return gray


def _extrair_texto_imagens(imagens: list[Image.Image]) -> str:
    """Executa Tesseract nas imagens pré-processadas e fecha cada imagem em seguida."""
    import pytesseract

    partes: list[str] = []
    for img in imagens:
        try:
            preparada = _preprocessar_imagem(img)
            texto = pytesseract.image_to_string(
                preparada,
                lang=OCR_LANG,
                config=OCR_CONFIG,
                timeout=OCR_TIMEOUT_SEGUNDOS,
            )
            if texto:
                partes.append(texto)
        finally:
            img.close()
    return "\n".join(partes)


def ocr_pagina_pdf(arquivo_path: str, pagina_1based: int, dpi: int = OCR_DPI) -> str:
    """Renderiza e executa OCR em uma única página de um PDF em disco."""
    from pdf2image import convert_from_path

    imagens = convert_from_path(
        arquivo_path,
        dpi=dpi,
        first_page=pagina_1based,
        last_page=pagina_1based,
        fmt="png",
    )
    return _extrair_texto_imagens(imagens)


def ocr_bytes_pdf(conteudo_bytes: bytes, pagina_1based: int = 1, dpi: int = OCR_DPI) -> str:
    """Renderiza e executa OCR em uma única página de um PDF em memória."""
    from pdf2image import convert_from_bytes

    imagens = convert_from_bytes(
        conteudo_bytes,
        dpi=dpi,
        first_page=pagina_1based,
        last_page=pagina_1based,
        fmt="png",
    )
    return _extrair_texto_imagens(imagens)
