"""
PDF Renderer para Relatórios - Feature 007
==========================================

Gera PDFs via Jinja2 + WeasyPrint a partir de templates HTML com proteção
estrita anti-XSS (autoescape sem |safe) e anti-SSRF/LFI (url_fetcher restritivo).
"""

import os
import re
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from itertools import groupby
from pathlib import Path
from typing import Any
from urllib.parse import urlparse
from urllib.request import url2pathname

from jinja2 import Environment, FileSystemLoader, select_autoescape
from weasyprint import CSS, HTML, default_url_fetcher

TEMPLATE_DIR = os.path.join(os.path.dirname(__file__), "templates")

_SAFE_DATA_PREFIXES = (
    "data:image/png;",
    "data:image/jpeg;",
    "data:image/jpg;",
    "data:image/gif;",
    "data:image/webp;",
    "data:font/",
)

_DJANGO_DATE_TOKENS = {
    "d": "%d",
    "m": "%m",
    "Y": "%Y",
    "y": "%y",
    "H": "%H",
    "i": "%M",
    "s": "%S",
}


def _to_decimal(value: Any) -> Decimal:
    """Converte valor arbitrário para Decimal de forma 100% null-safe."""
    if value is None or value == "":
        return Decimal(0)
    if isinstance(value, Decimal):
        return value
    try:
        return Decimal(str(value))
    except (InvalidOperation, ValueError, TypeError):
        return Decimal(0)


def _sortable_str(value: Any) -> str:
    """Normaliza chaves de ordenação evitando TypeError com None ou date vs str."""
    if value is None:
        return ""
    if isinstance(value, datetime):
        return value.isoformat()
    if isinstance(value, date):
        return value.isoformat()
    return str(value)


def _floatformat(value: Any, precision: int = 2) -> str:
    """Jinja2 filter para formatar Decimal/float em padrão pt-BR com precisão fixa."""
    if value is None or value == "":
        return ""
    try:
        d = Decimal(str(value))
        fmt = f"{{:,.{precision}f}}"
        return fmt.format(d).replace(",", "X").replace(".", ",").replace("X", ".")
    except (InvalidOperation, ValueError, TypeError):
        return str(value)


def _floatformat_raw(value: Any, precision: int = 2) -> str:
    """Versão sem formatação de milhar (apenas ponto decimal)."""
    if value is None or value == "":
        return ""
    try:
        d = Decimal(str(value))
        return f"{d:.{precision}f}"
    except (InvalidOperation, ValueError, TypeError):
        return str(value)


def _date_filter(value: Any, fmt: str = "d/m/Y") -> str:
    """Filtro Jinja2 `date` compatível com `date`, `datetime` e strings ISO."""
    if value is None or value == "":
        return ""

    dt_obj: date | datetime | None = None
    if isinstance(value, (datetime, date)):
        dt_obj = value
    elif isinstance(value, str):
        raw = value.strip()
        if not raw:
            return ""
        try:
            dt_obj = datetime.fromisoformat(raw)
        except ValueError:
            try:
                dt_obj = date.fromisoformat(raw[:10])
            except ValueError:
                for parse_fmt in ("%d/%m/%Y", "%d/%m/%Y %H:%M", "%Y-%m-%d"):
                    try:
                        dt_obj = datetime.strptime(raw, parse_fmt)
                        break
                    except ValueError:
                        continue
        if dt_obj is None:
            return raw
    else:
        return str(value)

    strftime_fmt = (
        fmt
        if "%" in fmt
        else re.sub(r"[dmYyHis]", lambda m: _DJANGO_DATE_TOKENS[m.group(0)], fmt)
    )
    return dt_obj.strftime(strftime_fmt)


def _escape_css_string(value: Any, default: str = "") -> str:
    """Escapa aspas, barras e quebras de linha em strings CSS `@page content`."""
    text = str(value) if value not in (None, "") else default
    return (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", " ")
        .replace("\r", " ")
    )


def build_safe_url_fetcher(allowed_template_dir: str):
    """
    Constrói `url_fetcher` Zero-Trust para WeasyPrint bloqueando SSRF (http/https/ftp)
    e LFI (`file://` fora de `allowed_template_dir`).
    """
    base_root = Path(allowed_template_dir).resolve()

    def _safe_url_fetcher(url: str, *args: Any, **kwargs: Any):
        parsed = urlparse(url)
        scheme = (parsed.scheme or "").lower()

        if scheme in ("http", "https", "ftp", "ftps", "ws", "wss", "gopher", "ldap", "dict"):
            raise ValueError(f"Acesso externo bloqueado pelo PDFRenderer ({scheme}): {url}")

        if scheme == "data":
            lowered = url.lower()
            if not lowered.startswith(_SAFE_DATA_PREFIXES):
                raise ValueError(f"URI data: com MIME não permitido no PDFRenderer: {url[:40]}")
            return default_url_fetcher(url, *args, **kwargs)

        if scheme == "file":
            if parsed.netloc not in ("", "localhost"):
                raise ValueError(f"Host remoto em file:// não permitido: {url}")
            local_path = Path(url2pathname(parsed.path)).resolve()
            if not local_path.is_relative_to(base_root):
                raise ValueError(f"Leitura local fora de TEMPLATE_DIR bloqueada: {url}")
            return default_url_fetcher(url, *args, **kwargs)

        raise ValueError(f"Esquema de URL não permitido no PDFRenderer: {url}")

    return _safe_url_fetcher


class PDFRenderer:
    """Renderiza relatórios HTML → PDF usando Jinja2 + WeasyPrint."""

    def __init__(self, template_dir: str = TEMPLATE_DIR):
        self.template_dir = str(Path(template_dir).resolve())
        self.jinja_env = Environment(
            loader=FileSystemLoader(self.template_dir),
            autoescape=select_autoescape(["html", "xml"], default=True, default_for_string=True),
            trim_blocks=True,
            lstrip_blocks=True,
        )
        self.jinja_env.filters["floatformat"] = _floatformat
        self.jinja_env.filters["floatformat_raw"] = _floatformat_raw
        self.jinja_env.filters["date"] = _date_filter
        self._url_fetcher = build_safe_url_fetcher(self.template_dir)

    def _get_base_css(self, meta: dict | None = None) -> str:
        """CSS base com metadados de rodapé `@page` interpolados de forma segura.
        
        Sem nome do sistema/empresa. Inclui competência explícita (MM/AAAA).
        """
        meta_dict = meta or {}
        relatorio_id = _escape_css_string(meta_dict.get("relatorio_id"), "N/A")
        importacao_hash = _escape_css_string(meta_dict.get("importacao_hash"), "N/A")
        gerado_em = _escape_css_string(meta_dict.get("gerado_em"), "N/A")
        unidade_nome = _escape_css_string(meta_dict.get("unidade_nome"), "Todas")
        periodo = _escape_css_string(meta_dict.get("periodo"), "")
        # Competência explícita (MM/AAAA) - obrigatória nos documentos
        competencia = _escape_css_string(meta_dict.get("competencia"), "")

        competencia_display = f"Competência: {competencia}" if competencia else ""

        return f"""
            @page {{
                size: A4 landscape;
                margin: 1.8cm 1cm 1.8cm 1cm;
                @top-left {{
                    content: "Emitido em: {gerado_em} | Unidade: {unidade_nome}";
                    font-size: 6.5pt;
                    color: #475569;
                    font-family: "DejaVu Sans", sans-serif;
                }}
                @top-right {{
                    content: "Referência: {competencia if competencia else periodo} | Página " counter(page) " de " counter(pages);
                    font-size: 6.5pt;
                    color: #475569;
                    font-family: "DejaVu Sans", sans-serif;
                }}
                @bottom-center {{
                    content: "Página " counter(page) " de " counter(pages);
                    font-size: 7pt;
                    color: #475569;
                    font-family: "DejaVu Sans", sans-serif;
                }}
                @bottom-left {{
                    content: "{relatorio_id} | {importacao_hash}";
                    font-size: 6pt;
                    color: #64748b;
                    font-family: "DejaVu Sans", sans-serif;
                }}
                @bottom-right {{
                    content: "{unidade_nome} | {periodo} | {competencia_display}";
                    font-size: 6pt;
                    color: #64748b;
                    font-family: "DejaVu Sans", sans-serif;
                }}
            }}

            * {{
                box-sizing: border-box;
            }}

            body {{
                font-family: "DejaVu Sans", sans-serif;
                font-size: 8pt;
                line-height: 1.3;
                color: #0f172a;
                margin: 0;
                padding: 0;
            }}

            .tiss-doc-header {{
                margin-bottom: 10px;
            }}

            .tiss-title-bar {{
                border: 1.5px solid #1e293b;
                background: #f1f5f9;
                padding: 6px 10px;
                text-align: center;
                margin-bottom: 6px;
            }}

            .tiss-doc-kicker {{
                display: block;
                font-size: 6.5pt;
                font-weight: bold;
                letter-spacing: 0.6px;
                color: #475569;
                margin-bottom: 2px;
            }}

            .tiss-title-bar h1 {{
                font-size: 12pt;
                margin: 0;
                color: #0f172a;
                font-weight: bold;
                text-transform: uppercase;
            }}

            .tiss-section {{
                border: 1px solid #94a3b8;
                margin-bottom: 8px;
            }}

            .tiss-section-title {{
                background: #e2e8f0;
                border-bottom: 1px solid #94a3b8;
                padding: 2px 6px;
                font-size: 7pt;
                font-weight: bold;
                color: #1e293b;
                text-transform: uppercase;
            }}

            .tiss-grid {{
                display: flex;
                flex-wrap: wrap;
                width: 100%;
            }}

            .tiss-cell {{
                flex: 1 1 16%;
                min-width: 110px;
                padding: 4px 6px;
                border-right: 1px solid #cbd5e1;
                border-bottom: 1px solid #e2e8f0;
            }}

            .tiss-cell:last-child {{
                border-right: none;
            }}

            .tiss-label {{
                display: block;
                font-size: 6pt;
                color: #475569;
                margin-bottom: 1px;
            }}

            .tiss-value {{
                display: block;
                font-size: 7.5pt;
                font-weight: bold;
                color: #0f172a;
            }}

            .tiss-mono {{
                font-family: "DejaVu Sans Mono", monospace;
                font-size: 6.5pt;
            }}

            .filters-info .filters-grid {{
                display: flex;
                flex-wrap: wrap;
                gap: 8px;
                padding: 4px 6px;
                font-size: 7pt;
            }}

            .filters-info .filter-key {{
                font-weight: bold;
                color: #334155;
            }}

            table {{
                width: 100%;
                border-collapse: collapse;
                margin-bottom: 8px;
                font-size: 7.5pt;
            }}

            thead {{
                display: table-header-group;
            }}

            th, td {{
                border: 1px solid #cbd5e1;
                padding: 3px 5px;
                text-align: left;
                vertical-align: top;
            }}

            th {{
                background: #e2e8f0;
                font-weight: bold;
                color: #0f172a;
                border-bottom: 1.5px solid #475569;
            }}

            tr:nth-child(even) td {{
                background: #f8fafc;
            }}

            tr.subtotal td {{
                background: #e2e8f0 !important;
                font-weight: bold;
                border-top: 1.5px solid #334155;
            }}

            tr.totals td {{
                background: #1e293b !important;
                color: white !important;
                font-weight: bold;
                border-top: 2px solid #0f172a;
            }}

            .currency {{
                text-align: right;
                font-variant-numeric: tabular-nums;
                white-space: nowrap;
            }}

            .number {{
                text-align: right;
                white-space: nowrap;
            }}

            .center {{
                text-align: center;
            }}

            .text-left {{
                text-align: left;
            }}

            .small {{
                font-size: 6.5pt;
            }}

            .text-muted {{
                color: #888;
            }}

            .badge {{
                display: inline-block;
                padding: 1px 4px;
                border-radius: 3px;
                font-size: 6pt;
                font-weight: bold;
                text-transform: uppercase;
            }}

            .badge-opme {{ background: #e8f0fe; color: #1a73e8; }}
            .badge-medicamento {{ background: #e8f5e9; color: #2e7d32; }}
            .badge-material_comum {{ background: #fff3e0; color: #ef6c00; }}
            .badge-taxa_diaria {{ background: #fce4ec; color: #c2185b; }}
            .badge-agregado_mat_med_opme {{ background: #f3e5f5; color: #7b1fa2; }}
            .badge-outro {{ background: #eeeeee; color: #666; }}

            .page-break {{
                page-break-before: always;
            }}

            .no-data {{
                text-align: center;
                padding: 40px;
                color: #888;
                font-style: italic;
            }}

            .filters-info {{
                background: #f8f9fa;
                border: 1px solid #dee2e6;
                border-radius: 4px;
                padding: 8px;
                margin-bottom: 12px;
                font-size: 6.5pt;
            }}

            .filters-info summary {{
                font-weight: bold;
                color: #444;
            }}

            .filters-grid {{
                display: flex;
                flex-wrap: wrap;
                gap: 8px;
                margin-top: 6px;
            }}

            .filter-item {{
                display: inline-block;
                margin-right: 8px;
            }}

            .filter-key {{
                font-weight: bold;
                color: #555;
            }}
        """

    def render(self, template_name: str, context: dict) -> bytes:
        """Renderiza template HTML → PDF bytes com stylesheet dinâmica e url_fetcher seguro."""
        template = self.jinja_env.get_template(f"{template_name}.html")
        html = template.render(**context)
        stylesheet = CSS(string=self._get_base_css(context.get("meta") or {}))
        return HTML(
            string=html,
            base_url=self.template_dir,
            url_fetcher=self._url_fetcher,
        ).write_pdf(stylesheets=[stylesheet])

    def render_to_file(self, template_name: str, context: dict, output_path: str) -> None:
        """Renderiza e salva diretamente em arquivo."""
        pdf_bytes = self.render(template_name, context)
        with open(output_path, "wb") as f:
            f.write(pdf_bytes)

    # =========================================================================
    # CONTEXT BUILDERS - Um por tipo de relatório
    # =========================================================================

    def build_context_itens_glosados(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        rows_sorted = sorted(
            rows,
            key=lambda r: (
                _sortable_str(r.get("conta__numero_conta")),
                _sortable_str(r.get("codigo_item")),
            ),
        )

        groups = []
        for conta_num, items_iter in groupby(
            rows_sorted, key=lambda r: r.get("conta__numero_conta") or "Sem conta"
        ):
            items_list = list(items_iter)
            subtotal = {
                "conta": conta_num,
                "qtd": len(items_list),
                "valor_total": sum(_to_decimal(i.get("valor_total")) for i in items_list),
                "valor_liberado": sum(_to_decimal(i.get("valor_liberado")) for i in items_list),
                "valor_glosado": sum(_to_decimal(i.get("valor_glosado")) for i in items_list),
                "valor_recuperado": sum(_to_decimal(i.get("valor_recuperado")) for i in items_list),
            }
            groups.append(
                {
                    "conta": conta_num,
                    "items": items_list,
                    "subtotal": subtotal,
                }
            )

        totals = {
            "total_itens": len(rows),
            "total_contas": len(groups),
            "valor_total": sum(_to_decimal(r.get("valor_total")) for r in rows),
            "valor_liberado": sum(_to_decimal(r.get("valor_liberado")) for r in rows),
            "valor_glosado": sum(_to_decimal(r.get("valor_glosado")) for r in rows),
            "valor_recuperado": sum(_to_decimal(r.get("valor_recuperado")) for r in rows),
        }

        return {
            "tipo": "itens_glosados",
            "title": "Relatório de Itens Glosados",
            "filtros_aplicados": filtros,
            "meta": meta,
            "groups": groups,
            "totals": totals,
            "columns": [
                {"field": "codigo_item", "label": "Código", "class": "text-left", "width": "80px"},
                {"field": "descricao", "label": "Descrição", "class": "text-left", "width": "auto"},
                {"field": "tipo_item", "label": "Tipo", "class": "center", "width": "90px", "format": "badge"},
                {"field": "quantidade", "label": "Qtd", "class": "number", "width": "50px", "format": "decimal"},
                {"field": "valor_unitario", "label": "Vl. Unit.", "class": "currency", "width": "80px", "format": "currency"},
                {"field": "valor_total", "label": "Total", "class": "currency", "width": "90px", "format": "currency"},
                {"field": "valor_liberado", "label": "Liberado", "class": "currency", "width": "90px", "format": "currency"},
                {"field": "valor_glosado", "label": "Glosa", "class": "currency", "width": "90px", "format": "currency"},
                {"field": "valor_recuperado", "label": "Recuperado", "class": "currency", "width": "90px", "format": "currency"},
                {"field": "motivo_glosa", "label": "Motivo", "class": "center", "width": "70px"},
                {"field": "justificativa", "label": "Justificativa", "class": "text-left", "width": "120px"},
            ],
        }

    def build_context_opme_procedimento(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        rows_sorted = sorted(
            rows,
            key=lambda r: (
                _sortable_str(r.get("procedimento__codigo_tuss")),
                _sortable_str(r.get("procedimento__descricao")),
                _sortable_str(r.get("codigo_item")),
            ),
        )

        groups = []
        for proc_key, items_iter in groupby(
            rows_sorted,
            key=lambda x: (
                x.get("procedimento__codigo_tuss") or "",
                x.get("procedimento__descricao") or "",
            ),
        ):
            items_list = list(items_iter)
            proc_codigo, proc_desc = proc_key
            valor_total = sum(_to_decimal(i.get("valor_total")) for i in items_list)
            valor_glosado = sum(_to_decimal(i.get("valor_glosado")) for i in items_list)
            subtotal = {
                "procedimento_codigo": proc_codigo or "Sem código",
                "procedimento_descricao": proc_desc or "Sem procedimento vinculado",
                "qtd_itens": len(items_list),
                "valor_total": valor_total,
                "valor_glosado": valor_glosado,
                "perc_glosa": (valor_glosado / valor_total * Decimal(100))
                if valor_total > Decimal(0)
                else Decimal(0),
            }
            groups.append(
                {
                    "procedimento_codigo": subtotal["procedimento_codigo"],
                    "procedimento_descricao": subtotal["procedimento_descricao"],
                    "items": items_list,
                    "subtotal": subtotal,
                }
            )

        totals = {
            "total_itens": len(rows),
            "total_procedimentos": len(groups),
            "valor_total": sum(_to_decimal(r.get("valor_total")) for r in rows),
            "valor_glosado": sum(_to_decimal(r.get("valor_glosado")) for r in rows),
        }

        return {
            "tipo": "opme_procedimento",
            "title": "OPME por Procedimento",
            "filtros_aplicados": filtros,
            "meta": meta,
            "groups": groups,
            "totals": totals,
            "columns": [
                {"field": "procedimento__codigo_tuss", "label": "Código TUSS", "class": "text-left", "width": "100px"},
                {"field": "procedimento__descricao", "label": "Descrição do Procedimento", "class": "text-left", "width": "auto"},
                {"field": "codigo_item", "label": "Código Item", "class": "text-left", "width": "100px"},
                {"field": "descricao", "label": "Descrição Item", "class": "text-left", "width": "auto"},
                {"field": "valor_total", "label": "Valor Total", "class": "currency", "width": "100px", "format": "currency"},
                {"field": "valor_glosado", "label": "Valor Glosa", "class": "currency", "width": "100px", "format": "currency"},
            ],
        }

    def build_context_glosa_motivo(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        rows_sorted = sorted(
            rows,
            key=lambda r: (
                _sortable_str(r.get("motivo__codigo")),
                _sortable_str(r.get("motivo__descricao")),
            ),
        )

        groups = []
        for motivo_key, items_iter in groupby(
            rows_sorted,
            key=lambda x: (
                x.get("motivo__codigo") or "9999",
                x.get("motivo__descricao") or "Motivo não especificado",
            ),
        ):
            items_list = list(items_iter)
            motivo_codigo, motivo_desc = motivo_key
            qtd = sum(int(i.get("qtd") or 1) for i in items_list)
            valor_glosado = sum(_to_decimal(i.get("valor_glosado")) for i in items_list)
            valor_recuperado = sum(_to_decimal(i.get("valor_recuperado")) for i in items_list)
            perc_rec = (
                (valor_recuperado / valor_glosado * Decimal(100))
                if valor_glosado > Decimal(0)
                else Decimal(0)
            )
            subtotal = {
                "motivo__codigo": motivo_codigo,
                "motivo__descricao": motivo_desc,
                "motivo_codigo": motivo_codigo,
                "motivo_descricao": motivo_desc,
                "qtd": qtd,
                "valor_glosado": valor_glosado,
                "valor_recuperado": valor_recuperado,
                "perc_recuperacao": perc_rec,
                "perc_perda": Decimal(100) - perc_rec if valor_glosado > Decimal(0) else Decimal(0),
            }
            groups.append(
                {
                    "motivo_codigo": motivo_codigo,
                    "motivo_descricao": motivo_desc,
                    "items": items_list,
                    "subtotal": subtotal,
                }
            )

        totals = {
            "total_motivos": len(groups),
            "total_ocorrencias": sum(g["subtotal"]["qtd"] for g in groups),
            "valor_glosado": sum(_to_decimal(r.get("valor_glosado")) for r in rows),
            "valor_recuperado": sum(_to_decimal(r.get("valor_recuperado")) for r in rows),
        }

        return {
            "tipo": "glosa_motivo",
            "title": "Ranking de Glosas por Motivo",
            "filtros_aplicados": filtros,
            "meta": meta,
            "groups": groups,
            "totals": totals,
            "columns": [
                {"field": "motivo__codigo", "label": "Código", "class": "center", "width": "80px"},
                {"field": "motivo__descricao", "label": "Motivo da Glosa", "class": "text-left", "width": "auto"},
                {"field": "qtd", "label": "Qtd", "class": "number", "width": "60px", "format": "integer"},
                {"field": "valor_glosado", "label": "Valor Glosado", "class": "currency", "width": "110px", "format": "currency"},
                {"field": "valor_recuperado", "label": "Recuperado", "class": "currency", "width": "110px", "format": "currency"},
                {"field": "perc_recuperacao", "label": "% Recuperado", "class": "number", "width": "90px", "format": "percent"},
                {"field": "perc_perda", "label": "% Perda", "class": "number", "width": "90px", "format": "percent"},
            ],
        }

    def build_context_contas_medicas(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        enriched_rows = []
        for r in rows:
            apresentado = _to_decimal(r.get("valor_apresentado"))
            glosado = _to_decimal(r.get("valor_glosado"))
            recuperado = _to_decimal(r.get("valor_recuperado"))
            pago = _to_decimal(r.get("valor_pago"))
            saldo_row = (
                _to_decimal(r["saldo"])
                if r.get("saldo") is not None
                else (apresentado - glosado + recuperado - pago)
            )
            enriched_rows.append({**r, "saldo": saldo_row})

        total_apresentado = sum(_to_decimal(r.get("valor_apresentado")) for r in enriched_rows)
        total_glosado = sum(_to_decimal(r.get("valor_glosado")) for r in enriched_rows)
        total_recuperado = sum(_to_decimal(r.get("valor_recuperado")) for r in enriched_rows)
        total_pago = sum(_to_decimal(r.get("valor_pago")) for r in enriched_rows)
        total_saldo = total_apresentado - total_glosado + total_recuperado - total_pago

        totals = {
            "total_contas": len(enriched_rows),
            "valor_apresentado": total_apresentado,
            "valor_glosado": total_glosado,
            "valor_recuperado": total_recuperado,
            "valor_pago": total_pago,
            "saldo": total_saldo,
        }

        has_paciente_nome = any(
            str(r.get("paciente_nome") or "").strip() for r in enriched_rows
        )
        columns = [
            {"field": "numero_conta", "label": "Conta", "class": "text-left", "width": "100px"},
            {"field": "numero_guia", "label": "Guia", "class": "text-left", "width": "100px"},
        ]
        if has_paciente_nome:
            columns.append(
                {"field": "paciente_nome", "label": "Paciente", "class": "text-left", "width": "140px"}
            )
        columns.extend([
            {"field": "data_atendimento", "label": "Atendimento", "class": "center", "width": "90px", "format": "date"},
            {"field": "status_conta", "label": "Status", "class": "center", "width": "100px"},
            {"field": "valor_apresentado", "label": "Apresentado", "class": "currency", "width": "110px", "format": "currency"},
            {"field": "valor_glosado", "label": "Glosado", "class": "currency", "width": "110px", "format": "currency"},
            {"field": "valor_recuperado", "label": "Recuperado", "class": "currency", "width": "110px", "format": "currency"},
            {"field": "valor_pago", "label": "Pago", "class": "currency", "width": "110px", "format": "currency"},
            {"field": "saldo", "label": "Saldo", "class": "currency", "width": "110px", "format": "currency"},
        ])

        return {
            "tipo": "contas_medicas",
            "title": "Relatório de Contas Médicas",
            "filtros_aplicados": filtros,
            "meta": meta,
            "rows": enriched_rows,
            "totals": totals,
            "totals_colspan": 5 if has_paciente_nome else 4,
            "columns": columns,
        }

    def build_context_recebimentos(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        rows_sorted = sorted(
            rows,
            key=lambda r: (
                _sortable_str(r.get("referencia_lote")),
                _sortable_str(r.get("data_recebimento")),
            ),
        )

        groups = []
        for lote_key, items_iter in groupby(
            rows_sorted, key=lambda r: r.get("referencia_lote") or "Sem lote"
        ):
            items_list = list(items_iter)
            subtotal = {
                "lote": lote_key,
                "qtd": len(items_list),
                "valor_total": sum(_to_decimal(i.get("valor_recebido")) for i in items_list),
            }
            groups.append(
                {
                    "lote": lote_key,
                    "items": items_list,
                    "subtotal": subtotal,
                }
            )

        totals = {
            "total_recebimentos": len(rows),
            "total_lotes": len(groups),
            "valor_total": sum(_to_decimal(r.get("valor_recebido")) for r in rows),
        }

        return {
            "tipo": "recebimentos",
            "title": "Relatório de Recebimentos SERVIR",
            "filtros_aplicados": filtros,
            "meta": meta,
            "groups": groups,
            "totals": totals,
            "columns": [
                {"field": "conta__numero_conta", "label": "Conta", "class": "text-left", "width": "100px"},
                {"field": "conta__numero_guia", "label": "Guia", "class": "text-left", "width": "100px"},
                {"field": "conta__unidade__nome", "label": "Unidade", "class": "text-left", "width": "120px"},
                {"field": "conta__convenio__nome", "label": "Convênio", "class": "text-left", "width": "120px"},
                {"field": "data_recebimento", "label": "Data Recebimento", "class": "center", "width": "90px", "format": "date"},
                {"field": "valor_recebido", "label": "Valor Recebido", "class": "currency", "width": "110px", "format": "currency"},
                {"field": "referencia_lote", "label": "Ref. Lote SERVIR", "class": "text-left", "width": "100px"},
            ],
        }

    def build_context_itens_classificar(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        # classificacao_score removido - apenas info interna backend/logs (INV-09)
        totals = {
            "total_itens": len(rows),
        }

        return {
            "tipo": "itens_classificar",
            "title": "Fila de Itens a Classificar",
            "filtros_aplicados": filtros,
            "meta": meta,
            "rows": rows,
            "totals": totals,
            "columns": [
                {"field": "conta__numero_conta", "label": "Conta", "class": "text-left", "width": "100px"},
                {"field": "codigo_item", "label": "Código", "class": "text-left", "width": "100px"},
                {"field": "descricao", "label": "Descrição", "class": "text-left", "width": "auto"},
                {"field": "classificacao_origem", "label": "Origem", "class": "center", "width": "120px"},
                # "classificacao_score" REMOVIDO - apenas info interna backend/logs (INV-09)
                {"field": "classificacao_motivo", "label": "Motivo", "class": "text-left", "width": "auto"},
            ],
        }

    def build_context_erros_importacao(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        rows_sorted = sorted(
            rows,
            key=lambda r: (
                _sortable_str(r.get("arquivo__nome_original")),
                int(r.get("linha_numero") or 0),
            ),
        )

        groups = []
        for arquivo, items_iter in groupby(
            rows_sorted, key=lambda r: r.get("arquivo__nome_original") or "Sem arquivo"
        ):
            items_list = list(items_iter)
            subtotal = {
                "arquivo": arquivo,
                "qtd_erros": len(items_list),
            }
            groups.append(
                {
                    "arquivo": arquivo,
                    "items": items_list,
                    "subtotal": subtotal,
                }
            )

        totals = {
            "total_erros": len(rows),
            "total_arquivos": len(groups),
        }

        return {
            "tipo": "erros_importacao",
            "title": "Erros de Importação",
            "filtros_aplicados": filtros,
            "meta": meta,
            "groups": groups,
            "totals": totals,
            "columns": [
                {"field": "linha_numero", "label": "Linha", "class": "number", "width": "60px", "format": "integer"},
                {"field": "coluna", "label": "Coluna", "class": "text-left", "width": "120px"},
                {"field": "campo_sistema", "label": "Campo", "class": "text-left", "width": "150px"},
                {"field": "motivo", "label": "Motivo", "class": "text-left", "width": "auto"},
                {"field": "valor_encontrado", "label": "Valor Encontrado", "class": "text-left", "width": "150px"},
            ],
        }

    def build_context_glosa_convenio_unidade(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        rows_sorted = sorted(
            rows,
            key=lambda r: (
                _sortable_str(r.get("item__conta__unidade__nome")),
                _sortable_str(r.get("item__conta__convenio__nome")),
            ),
        )

        grouped_rows = []
        for (unid_nome, conv_nome), items_iter in groupby(
            rows_sorted,
            key=lambda r: (
                r.get("item__conta__unidade__nome") or "Sem Unidade",
                r.get("item__conta__convenio__nome") or "Sem Convênio",
            ),
        ):
            items_list = list(items_iter)
            grouped_rows.append(
                {
                    "item__conta__unidade__nome": unid_nome,
                    "item__conta__convenio__nome": conv_nome,
                    "qtd": sum(int(i.get("qtd") or 1) for i in items_list),
                    "valor_glosado": sum(_to_decimal(i.get("valor_glosado")) for i in items_list),
                    "valor_recuperado": sum(_to_decimal(i.get("valor_recuperado")) for i in items_list),
                }
            )

        totals = {
            "total_linhas": len(grouped_rows),
            "total_ocorrencias": sum(r["qtd"] for r in grouped_rows),
            "valor_glosado": sum(_to_decimal(r["valor_glosado"]) for r in grouped_rows),
            "valor_recuperado": sum(_to_decimal(r["valor_recuperado"]) for r in grouped_rows),
        }
        return {
            "tipo": "glosa_convenio_unidade",
            "title": "Glosa por Convênio / Unidade",
            "filtros_aplicados": filtros,
            "meta": meta,
            "rows": grouped_rows,
            "totals": totals,
            "columns": [
                {"field": "item__conta__unidade__nome", "label": "Unidade", "class": "text-left", "width": "150px"},
                {"field": "item__conta__convenio__nome", "label": "Convênio", "class": "text-left", "width": "150px"},
                {"field": "qtd", "label": "Qtd", "class": "number", "width": "70px", "format": "integer"},
                {"field": "valor_glosado", "label": "Valor Glosado", "class": "currency", "width": "120px", "format": "currency"},
                {"field": "valor_recuperado", "label": "Recuperado", "class": "currency", "width": "120px", "format": "currency"},
            ],
        }

    def build_context_recuperacao_glosa(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        rows_sorted = sorted(rows, key=lambda r: _sortable_str(r.get("status")))

        grouped_rows = []
        for status_val, items_iter in groupby(
            rows_sorted, key=lambda r: r.get("status") or "indefinido"
        ):
            items_list = list(items_iter)
            vg = sum(_to_decimal(i.get("valor_glosado")) for i in items_list)
            vr = sum(_to_decimal(i.get("valor_recuperado")) for i in items_list)
            has_explicit_perda = all(i.get("perda_liquida") is not None for i in items_list)
            perda = (
                sum(_to_decimal(i.get("perda_liquida")) for i in items_list)
                if has_explicit_perda
                else (vg - vr)
            )
            grouped_rows.append(
                {
                    "status": status_val,
                    "qtd": sum(int(i.get("qtd") or 1) for i in items_list),
                    "valor_glosado": vg,
                    "valor_recuperado": vr,
                    "perda_liquida": perda,
                }
            )

        totals = {
            "total_linhas": len(grouped_rows),
            "total_ocorrencias": sum(r["qtd"] for r in grouped_rows),
            "valor_glosado": sum(_to_decimal(r["valor_glosado"]) for r in grouped_rows),
            "valor_recuperado": sum(_to_decimal(r["valor_recuperado"]) for r in grouped_rows),
            "perda_liquida": sum(_to_decimal(r["perda_liquida"]) for r in grouped_rows),
        }
        return {
            "tipo": "recuperacao_glosa",
            "title": "Recuperação de Glosa",
            "filtros_aplicados": filtros,
            "meta": meta,
            "rows": grouped_rows,
            "totals": totals,
            "columns": [
                {"field": "status", "label": "Status", "class": "center", "width": "120px"},
                {"field": "qtd", "label": "Qtd", "class": "number", "width": "70px", "format": "integer"},
                {"field": "valor_glosado", "label": "Valor Glosado", "class": "currency", "width": "120px", "format": "currency"},
                {"field": "valor_recuperado", "label": "Recuperado", "class": "currency", "width": "120px", "format": "currency"},
                {"field": "perda_liquida", "label": "Perda Líquida", "class": "currency", "width": "120px", "format": "currency"},
            ],
        }

    def build_context(self, tipo_relatorio: str, rows: list[dict], filtros: dict, meta: dict) -> dict:
        builders = {
            "itens_glosados": self.build_context_itens_glosados,
            "opme_procedimento": self.build_context_opme_procedimento,
            "glosa_motivo": self.build_context_glosa_motivo,
            "contas_medicas": self.build_context_contas_medicas,
            "recebimentos": self.build_context_recebimentos,
            "itens_classificar": self.build_context_itens_classificar,
            "erros_importacao": self.build_context_erros_importacao,
            "glosa_convenio_unidade": self.build_context_glosa_convenio_unidade,
            "recuperacao_glosa": self.build_context_recuperacao_glosa,
        }

        builder = builders.get(tipo_relatorio)
        if not builder:
            raise ValueError(f"Tipo de relatório não suportado: {tipo_relatorio}")

        return builder(rows, filtros, meta)
