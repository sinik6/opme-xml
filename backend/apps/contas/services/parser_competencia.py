"""Serviço de parser temporal para competências TISS (MM/AAAA).

Aceita variados formatos de entrada e normaliza para MM/AAAA.
"""

import calendar
from datetime import date


def normalizar_competencia(texto: str) -> str:
    """Normaliza uma string de competencia para o formato MM/AAAA.

    Formatos aceitos:
        - "01/2026"  (MM/AAAA)
        - "01/26"    (MM/AA)
        - "1/2026"   (M/AAAA)
        - "15/01/2026" (DD/MM/AAAA)
        - "31/01/26"   (DD/MM/AA)

    Levanta ValueError para mes invalido (ex: 13/2026).
    """
    texto = (texto or "").strip()
    if not texto:
        raise ValueError("Competencia nao pode ser vazia.")

    partes = texto.split("/")
    if len(partes) == 2:
        mes_str, ano_str = partes
        dia = None
    elif len(partes) == 3:
        dia_str, mes_str, ano_str = partes
        dia = int(dia_str)
    else:
        raise ValueError(f"Formato de competencia invalido: {texto!r}")

    mes = int(mes_str)
    ano = int(ano_str)

    if mes < 1 or mes > 12:
        raise ValueError(f"Mes invalido: {mes}")

    if ano < 100:
        ano += 2000

    # Validar dia se fornecido
    if dia is not None:
        ultimo_dia = calendar.monthrange(ano, mes)[1]
        if dia < 1 or dia > ultimo_dia:
            raise ValueError(f"Dia invalido para {mes:02d}/{ano}: {dia}")

    return f"{mes:02d}/{ano}"


def competencia_range(texto: str) -> tuple[date, date]:
    """Retorna (inicio, fim) da competencia no formato MM/AAAA.

    Levanta ValueError se a competencia for invalida.
    """
    competencia = normalizar_competencia(texto)
    mes_str, ano_str = competencia.split("/")
    mes = int(mes_str)
    ano = int(ano_str)
    inicio = date(ano, mes, 1)
    ultimo_dia = calendar.monthrange(ano, mes)[1]
    fim = date(ano, mes, ultimo_dia)
    return inicio, fim
