import hashlib
import hmac
import re
import unicodedata
from decimal import Decimal, InvalidOperation
from typing import Any

from django.conf import settings

_UNSET = object()

# Substrings proibidas em chaves de `dados_brutos` (LGPD Art. 11 / CONST-006)
PII_DENYLIST_SUBSTRINGS: tuple[str, ...] = (
    "nome",
    "beneficiario",
    "paciente",
    "cpf",
    "carteira",
    "carteirinha",
    "nascimento",
    "telefone",
    "celular",
    "email",
    "e-mail",
    "endereco",
    "logradouro",
    "prontuario",
    "filiacao",
    "genitora",
    "cartao sus",
    "cartaosus",
)

# Tokens curtos avaliados como palavras inteiras para não colidir com 'rrg', 'cirurgico', etc.
PII_DENYLIST_TOKENS: frozenset[str] = frozenset(
    {
        "rg",
        "cns",
        "mae",
        "pai",
        "dn",
    }
)

PII_DENYLIST: tuple[str, ...] = PII_DENYLIST_SUBSTRINGS + tuple(sorted(PII_DENYLIST_TOKENS))


def normalizar_descricao(descricao: str | None) -> str:
    """
    Normaliza descrição de item/procedimento para busca e catálogo:
    UPPERCASE, sem acentos, sem pontuação e com espaços colapsados.
    """
    if not descricao:
        return ""
    texto = str(descricao).upper()
    texto = unicodedata.normalize("NFD", texto)
    texto = "".join(ch for ch in texto if unicodedata.category(ch) != "Mn")
    texto = re.sub(r"[^\w\s]", " ", texto)
    texto = re.sub(r"\s+", " ", texto)
    return texto.strip()


def normalizar_chave_coluna(chave: str | None) -> str:
    """Normaliza cabeçalho/chave para lowercase sem acentos."""
    if not chave:
        return ""
    texto = str(chave).strip()
    texto = unicodedata.normalize("NFD", texto)
    texto = "".join(ch for ch in texto if unicodedata.category(ch) != "Mn")
    return texto.lower()


def eh_coluna_pii(chave: str | None) -> bool:
    """Retorna True se o nome da coluna/tag representar dado pessoal/sensível (PII/PHI)."""
    if not chave:
        return False
    # Separa camelCase antes de normalizar (ex.: numeroCarteira -> numero carteira)
    separada = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", str(chave))
    norm = normalizar_chave_coluna(separada)
    compacta = norm.replace("_", " ").replace("-", " ")

    for sub in PII_DENYLIST_SUBSTRINGS:
        if sub in norm or sub in compacta:
            return True

    tokens = {tok for tok in re.split(r"[^a-z0-9]+", compacta) if tok}
    return bool(tokens & PII_DENYLIST_TOKENS)


def sanitizar_dados_brutos_pii(dados: dict[str, Any] | None) -> dict[str, Any]:
    """
    Remove recursivamente chaves contendo PII/PHI antes de persistir `dados_brutos`.
    """
    if not dados or not isinstance(dados, dict):
        return {}

    limpo: dict[str, Any] = {}
    for chave, valor in dados.items():
        chave_str = str(chave)
        if eh_coluna_pii(chave_str):
            continue
        if isinstance(valor, dict):
            limpo[chave_str] = sanitizar_dados_brutos_pii(valor)
        elif isinstance(valor, list):
            limpo[chave_str] = [
                sanitizar_dados_brutos_pii(v) if isinstance(v, dict) else v
                for v in valor
            ]
        else:
            limpo[chave_str] = valor
    return limpo


def hash_paciente_hmac(identificador: str | None) -> str:
    """
    Pseudonimiza identificador do paciente/guia com HMAC-SHA256 completo (64 chars hex)
    utilizando `settings.PATIENT_HASH_SALT`.
    """
    valor = str(identificador or "").strip()
    salt = getattr(settings, "PATIENT_HASH_SALT", "") or settings.SECRET_KEY
    return hmac.new(
        salt.encode("utf-8"),
        valor.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()


def parse_decimal_monetario(
    valor: Any,
    *,
    quantize_places: str | Decimal | None = None,
    allow_none: bool = True,
) -> Decimal | None:
    """
    Converte valor monetário/numérico em `Decimal` sem perda de precisão e sem inflação 100x.
    Suporta:
    - `Decimal` já instanciado (retornado intacto)
    - `int` / `float`
    - Strings ISO/TISS com ponto decimal (`"81.48"`, `"427.8"`, `"10063.0"`)
    - Strings pt-BR com vírgula decimal e ponto de milhar (`"1.500,75"`, `"81,48"`)
    """
    if valor is None:
        return None if allow_none else Decimal("0.00")

    if isinstance(valor, bool):
        raise InvalidOperation("Valor booleano inválido para Decimal")

    if isinstance(valor, Decimal):
        if valor.is_nan() or valor.is_infinite():
            raise InvalidOperation("Decimal não finito")
        resultado = valor
    elif isinstance(valor, (int, float)):
        resultado = Decimal(str(valor))
    elif isinstance(valor, str):
        texto = valor.strip()
        if not texto or texto.lower() in {"none", "null", "nan", "-"}:
            return None if allow_none else Decimal("0.00")

        # Remove símbolo monetário e espaços
        texto = re.sub(r"[R$\s\u00a0]", "", texto)
        if not texto:
            return None if allow_none else Decimal("0.00")

        has_comma = "," in texto
        has_dot = "." in texto

        if has_comma and has_dot:
            # O último separador define o separador decimal
            if texto.rfind(",") > texto.rfind("."):
                # Formato pt-BR: "1.234,56" -> "1234.56"
                texto = texto.replace(".", "").replace(",", ".")
            else:
                # Formato EN/US: "1,234.56" -> "1234.56"
                texto = texto.replace(",", "")
        elif has_comma:
            # Formato pt-BR sem milhar: "81,48" -> "81.48"
            if texto.count(",") > 1:
                partes = texto.split(",")
                texto = "".join(partes[:-1]) + "." + partes[-1]
            else:
                texto = texto.replace(",", ".")
        elif (
            has_dot
            and texto.count(".") > 1
            and re.fullmatch(r"[+-]?\d{1,3}(?:\.\d{3})+", texto)
        ):
            # Múltiplos pontos sem vírgula (ex.: "1.234.567" milhar inteiro)
            texto = texto.replace(".", "")

        resultado = Decimal(texto)
    else:
        raise InvalidOperation(f"Tipo não suportado para Decimal: {type(valor)!r}")

    if resultado.is_nan() or resultado.is_infinite():
        raise InvalidOperation("Resultado Decimal não finito")

    if quantize_places is not None:
        q = quantize_places if isinstance(quantize_places, Decimal) else Decimal(str(quantize_places))
        return resultado.quantize(q)

    return resultado


def parse_decimal_seguro(
    valor: Any,
    default: Any = _UNSET,
    quantize_places: str | Decimal | None = None,
) -> Decimal | None:
    """
    Wrapper seguro sobre `parse_decimal_monetario`.
    - Se `default` não for informado: retorna `None` para vazio/`None` e levanta `InvalidOperation`
      para strings inválidas (ex.: `"VALOR_INVALIDO"`), permitindo captura de `ValidationError`.
    - Se `default` for informado: retorna `default` em caso de vazio ou erro de conversão.
    """
    if valor is None or (isinstance(valor, str) and not valor.strip()):
        return None if default is _UNSET else default
    try:
        return parse_decimal_monetario(valor, quantize_places=quantize_places)
    except (InvalidOperation, ValueError, TypeError):
        if default is not _UNSET:
            return default
        raise


# Aliases para compatibilidade entre módulos irmãos (BUILD-BE-PIPELINE / BUILD-BE-REPORTS)
filtrar_pii_dados_brutos = sanitizar_dados_brutos_pii
remover_pii_dados_brutos = sanitizar_dados_brutos_pii
sanitizar_dados_brutos = sanitizar_dados_brutos_pii
gerar_hash_paciente = hash_paciente_hmac
normalizar_decimal = parse_decimal_monetario
