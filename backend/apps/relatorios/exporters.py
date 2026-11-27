"""
Exportadores em Streaming para Relatórios (XLSX e CSV)
======================================================

Implementa exportação eficiente em memória (`openpyxl` `write_only=True` para XLSX
e `csv.writer` UTF-8 BOM `;` para CSV) compartilhando o mapeamento de colunas dos 9 tipos.

Regras (SPEC):
- Sem nome do sistema/empresa nos documentos
- Competência explícita no cabeçalho (via pdf_renderer / meta)
- Paciente = Conta | Guia | Item | Carteira (sem hash, sem truncamento)
- classificacao_score removido (info interna backend/logs - INV-09)
"""

import csv
import io
from collections.abc import Iterable
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from typing import Any

import openpyxl

CONTENT_TYPES: dict[str, str] = {
    "pdf": "application/pdf",
    "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "csv": "text/csv; charset=utf-8",
}

FILE_EXTENSIONS: dict[str, str] = {
    "pdf": ".pdf",
    "xlsx": ".xlsx",
    "csv": ".csv",
}

# Colunas para exportação - sem paciente_ref (hash), sem nome do sistema
# Paciente identificado por: Conta | Guia | Código Item | Código Carteira
EXPORT_COLUMNS: dict[str, list[tuple[str, str]]] = {
    "contas_medicas": [
        ("numero_conta", "Conta"),
        ("numero_guia", "Guia"),
        ("unidade__nome", "Unidade"),
        ("convenio__nome", "Convênio"),
        ("data_atendimento", "Data Atendimento"),
        ("status_conta", "Status"),
        ("valor_apresentado", "Valor Apresentado"),
        ("valor_glosado", "Valor Glosado"),
        ("valor_recuperado", "Valor Recuperado"),
        ("valor_pago", "Valor Pago"),
        ("saldo", "Saldo"),
    ],
    "itens_glosados": [
        ("conta__numero_conta", "Conta"),
        ("conta__numero_guia", "Guia"),
        ("conta__unidade__nome", "Unidade"),
        ("conta__convenio__nome", "Convênio"),
        ("codigo_item", "Código Item"),
        ("descricao", "Descrição"),
        ("tipo_item", "Tipo Item"),
        ("quantidade", "Quantidade"),
        ("valor_unitario", "Valor Unitário"),
        ("valor_total", "Valor Total"),
        ("valor_liberado", "Valor Liberado"),
        ("valor_glosado", "Valor Glosado"),
        ("valor_recuperado", "Valor Recuperado"),
        ("motivo_glosa", "Motivo Glosa"),
        ("justificativa", "Justificativa"),
    ],
    "opme_procedimento": [
        ("procedimento__codigo_tuss", "Código TUSS"),
        ("procedimento__descricao", "Descrição Procedimento"),
        ("codigo_item", "Código Item"),
        ("descricao", "Descrição Item"),
        ("valor_total", "Valor Total"),
        ("valor_glosado", "Valor Glosado"),
        ("conta__data_atendimento", "Data Atendimento"),
    ],
    "glosa_motivo": [
        ("motivo__codigo", "Código Motivo"),
        ("motivo__descricao", "Descrição Motivo"),
        ("status", "Status"),
        ("valor_glosado", "Valor Glosado"),
        ("valor_recuperado", "Valor Recuperado"),
        ("item__conta__unidade__nome", "Unidade"),
        ("item__conta__convenio__nome", "Convênio"),
    ],
    "glosa_convenio_unidade": [
        ("item__conta__unidade__nome", "Unidade"),
        ("item__conta__convenio__nome", "Convênio"),
        ("valor_glosado", "Valor Glosado"),
        ("valor_recuperado", "Valor Recuperado"),
    ],
    "recuperacao_glosa": [
        ("status", "Status"),
        ("valor_glosado", "Valor Glosado"),
        ("valor_recuperado", "Valor Recuperado"),
    ],
    "recebimentos": [  # era "pagamentos"
        ("conta__numero_conta", "Conta"),
        ("conta__numero_guia", "Guia"),
        ("conta__unidade__nome", "Unidade"),
        ("conta__convenio__nome", "Convênio"),
        ("data_recebimento", "Data Recebimento"),
        ("valor_recebido", "Valor Recebido"),
        ("referencia_lote", "Referência Lote SERVIR"),
    ],
    "itens_classificar": [
        ("conta__numero_conta", "Conta"),
        ("codigo_item", "Código Item"),
        ("descricao", "Descrição"),
        ("classificacao_origem", "Origem Classificação"),
        # "classificacao_score" REMOVIDO - apenas info interna backend/logs (INV-09)
        ("classificacao_motivo", "Motivo"),
        ("conta__data_atendimento", "Data Atendimento"),
    ],
    "erros_importacao": [
        ("arquivo__nome_original", "Arquivo"),
        ("linha_numero", "Linha"),
        ("coluna", "Coluna"),
        ("campo_sistema", "Campo Sistema"),
        ("motivo", "Motivo"),
        ("valor_encontrado", "Valor Encontrado"),
    ],
}


def _safe_decimal(val: Any) -> Decimal:
    if val is None or val == "":
        return Decimal("0.00")
    if isinstance(val, Decimal):
        return val
    try:
        return Decimal(str(val))
    except (InvalidOperation, ValueError, TypeError):
        return Decimal("0.00")


def _sanitize_spreadsheet_cell(val: Any) -> Any:
    """Previne CSV/Formula Injection em células textuais externas."""
    if val is None:
        return ""
    if isinstance(val, datetime):
        return val.strftime("%d/%m/%Y %H:%M")
    if isinstance(val, date):
        return val.strftime("%d/%m/%Y")
    if isinstance(val, (Decimal, int, float)):
        return val
    text = str(val)
    if text.startswith(("=", "+", "@", "\t", "\r")):
        return f"'{text}"
    if text.startswith("-"):
        try:
            Decimal(text)
        except InvalidOperation:
            return f"'{text}"
    return text


def _prepare_row_values(tipo_relatorio: str, row: dict, columns: list[tuple[str, str]]) -> list[Any]:
    if tipo_relatorio == "contas_medicas" and row.get("saldo") is None:
        saldo = (
            _safe_decimal(row.get("valor_apresentado"))
            - _safe_decimal(row.get("valor_glosado"))
            + _safe_decimal(row.get("valor_recuperado"))
            - _safe_decimal(row.get("valor_pago"))
        )
        row = {**row, "saldo": str(saldo)}

    return [_sanitize_spreadsheet_cell(row.get(field)) for field, _ in columns]


def export_to_xlsx_bytes(tipo_relatorio: str, rows_iterable: Iterable[dict]) -> tuple[bytes, int]:
    """Exporta linhas em streaming usando `openpyxl.Workbook(write_only=True)`."""
    columns = EXPORT_COLUMNS.get(tipo_relatorio)
    if not columns:
        raise ValueError(f"Tipo de relatório não suportado para XLSX: {tipo_relatorio}")

    wb = openpyxl.Workbook(write_only=True)
    ws = wb.create_sheet(title=tipo_relatorio[:31])
    ws.append([label for _, label in columns])

    count = 0
    for row in rows_iterable:
        ws.append(_prepare_row_values(tipo_relatorio, row, columns))
        count += 1

    buffer = io.BytesIO()
    wb.save(buffer)
    return buffer.getvalue(), count


def export_to_csv_bytes(
    tipo_relatorio: str,
    rows_iterable: Iterable[dict],
    *,
    include_bom: bool = True,
) -> tuple[bytes, int]:
    """Exporta linhas em streaming CSV delimitado por `;` com UTF-8 BOM."""
    columns = EXPORT_COLUMNS.get(tipo_relatorio)
    if not columns:
        raise ValueError(f"Tipo de relatório não suportado para CSV: {tipo_relatorio}")

    text_stream = io.StringIO()
    writer = csv.writer(text_stream, delimiter=";", lineterminator="\r\n")
    writer.writerow([label for _, label in columns])

    count = 0
    for row in rows_iterable:
        writer.writerow(_prepare_row_values(tipo_relatorio, row, columns))
        count += 1

    encoding = "utf-8-sig" if include_bom else "utf-8"
    return text_stream.getvalue().encode(encoding), count