"""
PDF Renderer para Relatórios - Feature 007
==========================================

Gera PDFs via Jinja2 + WeasyPrint a partir de templates HTML.
Suporta streaming para datasets grandes.
"""

import os
from decimal import Decimal
from typing import Any, Iterator
from jinja2 import Environment, FileSystemLoader, select_autoescape
from weasyprint import HTML, CSS

TEMPLATE_DIR = os.path.join(os.path.dirname(__file__), 'templates')


def _floatformat(value: Any, precision: int = 2) -> str:
    """Jinja2 filter para formatar Decimal/float com precisão fixa (similar a Django floatformat)."""
    if value is None:
        return ''
    try:
        from decimal import Decimal, InvalidOperation
        d = Decimal(str(value))
        fmt = f'{{:,.{precision}f}}'
        return fmt.format(d).replace(',', 'X').replace('.', ',').replace('X', '.')
    except (InvalidOperation, ValueError, TypeError):
        return str(value)


def _floatformat_raw(value: Any, precision: int = 2) -> str:
    """Versão sem formatação monetária (apenas ponto decimal)."""
    if value is None:
        return ''
    try:
        from decimal import Decimal, InvalidOperation
        d = Decimal(str(value))
        return f'{d:.{precision}f}'
    except (InvalidOperation, ValueError, TypeError):
        return str(value)


class PDFRenderer:
    """
    Renderiza relatórios HTML → PDF usando WeasyPrint.
    
    Usage:
        renderer = PDFRenderer()
        pdf_bytes = renderer.render('itens_glosados', context)
    """
    
    def __init__(self, template_dir: str = TEMPLATE_DIR):
        self.template_dir = template_dir
        self.jinja_env = Environment(
            loader=FileSystemLoader(template_dir),
            autoescape=select_autoescape(['html', 'xml']),
            trim_blocks=True,
            lstrip_blocks=True,
        )
        # Registra filtros customizados
        self.jinja_env.filters['floatformat'] = _floatformat
        self.jinja_env.filters['floatformat_raw'] = _floatformat_raw
        # CSS base para todos os relatórios
        self.base_css = CSS(string=self._get_base_css())
    
    def _get_base_css(self) -> str:
        """CSS base compartilhado por todos os templates."""
        return '''
            @page {
                size: A4 landscape;
                margin: 1.5cm 1cm 2cm 1cm;
                @bottom-center {
                    content: "Página " counter(page) " de " counter(pages);
                    font-size: 7pt;
                    color: #666;
                    font-family: "DejaVu Sans", sans-serif;
                }
                @bottom-left {
                    content: "{{ meta.relatorio_id | default('N/A') }} | {{ meta.importacao_hash | default('N/A') }} | Gerado em {{ meta.gerado_em | default('N/A') }}";
                    font-size: 6pt;
                    color: #999;
                    font-family: "DejaVu Sans", sans-serif;
                }
                @bottom-right {
                    content: "{{ meta.unidade_nome | default('Todas') }} | {{ meta.periodo | default('') }}";
                    font-size: 6pt;
                    color: #999;
                    font-family: "DejaVu Sans", sans-serif;
                }
            }
            
            * {
                box-sizing: border-box;
            }
            
            body {
                font-family: "DejaVu Sans", sans-serif;
                font-size: 8pt;
                line-height: 1.3;
                color: #333;
                margin: 0;
                padding: 0;
            }
            
            .header {
                text-align: center;
                margin-bottom: 8px;
                padding-bottom: 6px;
                border-bottom: 2px solid #2c3e50;
            }
            
            .header h1 {
                font-size: 13pt;
                margin: 0 0 4px 0;
                color: #2c3e50;
                font-weight: bold;
            }
            
            .header .meta {
                font-size: 7pt;
                color: #666;
                line-height: 1.4;
            }
            
            .header .meta-row {
                display: flex;
                justify-content: center;
                gap: 16px;
                flex-wrap: wrap;
            }
            
            .header .meta-label {
                font-weight: bold;
                color: #444;
            }
            
            table {
                width: 100%;
                border-collapse: collapse;
                margin-bottom: 8px;
                font-size: 7.5pt;
            }
            
            thead {
                display: table-header-group;
            }
            
            th, td {
                border: 1px solid #ddd;
                padding: 3px 5px;
                text-align: left;
                vertical-align: top;
            }
            
            th {
                background: #f5f5f5;
                font-weight: bold;
                color: #333;
                position: sticky;
                top: 0;
                z-index: 10;
            }
            
            tr:nth-child(even) td {
                background: #fafafa;
            }
            
            tr.subtotal td {
                background: #e8f0fe !important;
                font-weight: bold;
                border-top: 2px solid #2c3e50;
            }
            
            tr.totals td {
                background: #2c3e50 !important;
                color: white !important;
                font-weight: bold;
                border-top: 2px solid #1a252f;
            }
            
            .currency {
                text-align: right;
                font-variant-numeric: tabular-nums;
                white-space: nowrap;
            }
            
            .number {
                text-align: right;
                white-space: nowrap;
            }
            
            .center {
                text-align: center;
            }
            
            .text-left {
                text-align: left;
            }
            
            .small {
                font-size: 6.5pt;
            }
            
            .text-muted {
                color: #888;
            }
            
            .badge {
                display: inline-block;
                padding: 1px 4px;
                border-radius: 3px;
                font-size: 6pt;
                font-weight: bold;
                text-transform: uppercase;
            }
            
            .badge-opme { background: #e8f0fe; color: #1a73e8; }
            .badge-medicamento { background: #e8f5e9; color: #2e7d32; }
            .badge-material_comum { background: #fff3e0; color: #ef6c00; }
            .badge-taxa_diaria { background: #fce4ec; color: #c2185b; }
            .badge-agregado_mat_med_opme { background: #f3e5f5; color: #7b1fa2; }
            .badge-outro { background: #eeeeee; color: #666; }
            
            .page-break {
                page-break-before: always;
            }
            
            .no-data {
                text-align: center;
                padding: 40px;
                color: #888;
                font-style: italic;
            }
            
            .filters-info {
                background: #f8f9fa;
                border: 1px solid #dee2e6;
                border-radius: 4px;
                padding: 8px;
                margin-bottom: 12px;
                font-size: 6.5pt;
            }
            
            .filters-info summary {
                cursor: pointer;
                font-weight: bold;
                color: #444;
            }
            
            .filters-grid {
                display: grid;
                grid-template-columns: repeat(auto-fill, minmax(200px, 1fr));
                gap: 4px;
                margin-top: 6px;
            }
            
            .filter-item {
                display: flex;
                gap: 4px;
            }
            
            .filter-key {
                font-weight: bold;
                color: #555;
            }
        '''
    
    def render(self, template_name: str, context: dict) -> bytes:
        """
        Renderiza template HTML → PDF bytes.
        
        Args:
            template_name: Nome do template (sem .html), ex: 'itens_glosados'
            context: Dicionário com dados para o template
            
        Returns:
            bytes do PDF gerado
        """
        template = self.jinja_env.get_template(f'{template_name}.html')
        html = template.render(**context)
        return HTML(string=html, base_url=self.template_dir).write_pdf(stylesheets=[self.base_css])
    
    def render_to_file(self, template_name: str, context: dict, output_path: str) -> None:
        """Renderiza e salva diretamente em arquivo."""
        pdf_bytes = self.render(template_name, context)
        with open(output_path, 'wb') as f:
            f.write(pdf_bytes)
    
    # =========================================================================
    # CONTEXT BUILDERS - Um por tipo de relatório
    # =========================================================================
    
    def build_context_itens_glosados(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """
        Constrói contexto para relatório de itens glosados.
        Agrupa por conta com subtotais.
        """
        from itertools import groupby
        from operator import itemgetter
        
        # Ordena por conta para agrupar
        rows_sorted = sorted(rows, key=itemgetter('conta__numero_conta', 'codigo_item'))
        
        groups = []
        for conta_num, items_iter in groupby(rows_sorted, key=itemgetter('conta__numero_conta')):
            items_list = list(items_iter)
            
            # Subtotais da conta
            subtotal = {
                'conta': conta_num,
                'qtd': len(items_list),
                'valor_total': sum(Decimal(str(i.get('valor_total', 0))) for i in items_list),
                'valor_liberado': sum(Decimal(str(i.get('valor_liberado', 0))) for i in items_list),
                'valor_glosado': sum(Decimal(str(i.get('valor_glosado', 0))) for i in items_list),
                'valor_recuperado': sum(Decimal(str(i.get('valor_recuperado', 0))) for i in items_list),
            }
            
            groups.append({
                'conta': conta_num,
                'items': items_list,
                'subtotal': subtotal,
            })
        
        # Totais gerais
        totals = {
            'total_itens': len(rows),
            'total_contas': len(groups),
            'valor_total': sum(Decimal(str(r.get('valor_total', 0))) for r in rows),
            'valor_liberado': sum(Decimal(str(r.get('valor_liberado', 0))) for r in rows),
            'valor_glosado': sum(Decimal(str(r.get('valor_glosado', 0))) for r in rows),
            'valor_recuperado': sum(Decimal(str(r.get('valor_recuperado', 0))) for r in rows),
        }
        
        return {
            'tipo': 'itens_glosados',
            'title': 'Relatório de Itens Glosados',
            'filtros_aplicados': filtros,
            'meta': meta,
            'groups': groups,
            'totals': totals,
            'columns': [
                {'field': 'codigo_item', 'label': 'Código', 'class': 'text-left', 'width': '80px'},
                {'field': 'descricao', 'label': 'Descrição', 'class': 'text-left', 'width': 'auto'},
                {'field': 'tipo_item', 'label': 'Tipo', 'class': 'center', 'width': '90px', 'format': 'badge'},
                {'field': 'quantidade', 'label': 'Qtd', 'class': 'number', 'width': '50px', 'format': 'decimal'},
                {'field': 'valor_unitario', 'label': 'Vl. Unit.', 'class': 'currency', 'width': '80px', 'format': 'currency'},
                {'field': 'valor_total', 'label': 'Total', 'class': 'currency', 'width': '90px', 'format': 'currency'},
                {'field': 'valor_liberado', 'label': 'Liberado', 'class': 'currency', 'width': '90px', 'format': 'currency'},
                {'field': 'valor_glosado', 'label': 'Glosa', 'class': 'currency', 'width': '90px', 'format': 'currency'},
                {'field': 'valor_recuperado', 'label': 'Recuperado', 'class': 'currency', 'width': '90px', 'format': 'currency'},
                {'field': 'motivo_glosa', 'label': 'Motivo', 'class': 'center', 'width': '70px'},
                {'field': 'justificativa', 'label': 'Justificativa', 'class': 'text-left', 'width': '120px'},
            ]
        }
    
    def build_context_opme_procedimento(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para OPME por procedimento."""
        from itertools import groupby
        from operator import itemgetter
        
        rows_sorted = sorted(rows, key=itemgetter('procedimento__codigo_tuss', 'procedimento__descricao'))
        
        groups = []
        for proc_key, items_iter in groupby(rows_sorted, key=lambda x: (x.get('procedimento__codigo_tuss', ''), x.get('procedimento__descricao', ''))):
            items_list = list(items_iter)
            proc_codigo, proc_desc = proc_key
            
            subtotal = {
                'procedimento_codigo': proc_codigo,
                'procedimento_descricao': proc_desc,
                'qtd_itens': len(items_list),
                'valor_total': sum(Decimal(str(i.get('valor_total', 0))) for i in items_list),
                'valor_glosado': sum(Decimal(str(i.get('valor_glosado', 0))) for i in items_list),
            }
            subtotal['perc_glosa'] = (
                (subtotal['valor_glosado'] / subtotal['valor_total'] * 100) 
                if subtotal['valor_total'] > 0 else Decimal('0')
            )
            
            groups.append({
                'procedimento_codigo': proc_codigo,
                'procedimento_descricao': proc_desc,
                'items': items_list,
                'subtotal': subtotal,
            })
        
        totals = {
            'total_itens': len(rows),
            'total_procedimentos': len(groups),
            'valor_total': sum(Decimal(str(r.get('valor_total', 0))) for r in rows),
            'valor_glosado': sum(Decimal(str(r.get('valor_glosado', 0))) for r in rows),
        }
        
        return {
            'tipo': 'opme_procedimento',
            'title': 'OPME por Procedimento',
            'filtros_aplicados': filtros,
            'meta': meta,
            'groups': groups,
            'totals': totals,
            'columns': [
                {'field': 'procedimento__codigo_tuss', 'label': 'Código TUSS', 'class': 'text-left', 'width': '100px'},
                {'field': 'procedimento__descricao', 'label': 'Descrição do Procedimento', 'class': 'text-left', 'width': 'auto'},
                {'field': 'codigo_item', 'label': 'Código Item', 'class': 'text-left', 'width': '100px'},
                {'field': 'descricao', 'label': 'Descrição Item', 'class': 'text-left', 'width': 'auto'},
                {'field': 'valor_total', 'label': 'Valor Total', 'class': 'currency', 'width': '100px', 'format': 'currency'},
                {'field': 'valor_glosado', 'label': 'Valor Glosa', 'class': 'currency', 'width': '100px', 'format': 'currency'},
            ]
        }
    
    def build_context_glosa_motivo(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para Glosa por Motivo (já agregado)."""
        from itertools import groupby
        from operator import itemgetter
        
        rows_sorted = sorted(rows, key=itemgetter('motivo__codigo', 'motivo__descricao'))
        
        groups = []
        for motivo_key, items_iter in groupby(rows_sorted, key=lambda x: (x.get('motivo__codigo', ''), x.get('motivo__descricao', ''))):
            items_list = list(items_iter)
            motivo_codigo, motivo_desc = motivo_key
            
            subtotal = {
                'motivo_codigo': motivo_codigo,
                'motivo_descricao': motivo_desc,
                'qtd': len(items_list),
                'valor_glosado': sum(Decimal(str(i.get('valor_glosado', 0))) for i in items_list),
                'valor_recuperado': sum(Decimal(str(i.get('valor_recuperado', 0))) for i in items_list),
            }
            subtotal['perc_recuperacao'] = (
                (subtotal['valor_recuperado'] / subtotal['valor_glosado'] * 100) 
                if subtotal['valor_glosado'] > 0 else Decimal('0')
            )
            subtotal['perc_perda'] = 100 - subtotal['perc_recuperacao']
            
            groups.append({
                'motivo_codigo': motivo_codigo,
                'motivo_descricao': motivo_desc,
                'items': items_list,
                'subtotal': subtotal,
            })
        
        totals = {
            'total_motivos': len(groups),
            'total_ocorrencias': len(rows),
            'valor_glosado': sum(Decimal(str(r.get('valor_glosado', 0))) for r in rows),
            'valor_recuperado': sum(Decimal(str(r.get('valor_recuperado', 0))) for r in rows),
        }
        
        return {
            'tipo': 'glosa_motivo',
            'title': 'Ranking de Glosas por Motivo',
            'filtros_aplicados': filtros,
            'meta': meta,
            'groups': groups,
            'totals': totals,
            'columns': [
                {'field': 'motivo__codigo', 'label': 'Código', 'class': 'center', 'width': '80px'},
                {'field': 'motivo__descricao', 'label': 'Motivo da Glosa', 'class': 'text-left', 'width': 'auto'},
                {'field': 'qtd', 'label': 'Qtd', 'class': 'number', 'width': '60px', 'format': 'integer'},
                {'field': 'valor_glosado', 'label': 'Valor Glosado', 'class': 'currency', 'width': '110px', 'format': 'currency'},
                {'field': 'valor_recuperado', 'label': 'Recuperado', 'class': 'currency', 'width': '110px', 'format': 'currency'},
                {'field': 'perc_recuperacao', 'label': '% Recuperado', 'class': 'number', 'width': '90px', 'format': 'percent'},
                {'field': 'perc_perda', 'label': '% Perda', 'class': 'number', 'width': '90px', 'format': 'percent'},
            ]
        }
    
    def build_context_contas_medicas(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para Contas Médicas."""
        totals = {
            'total_contas': len(rows),
            'valor_apresentado': sum(Decimal(str(r.get('valor_apresentado', 0))) for r in rows),
            'valor_glosado': sum(Decimal(str(r.get('valor_glosado', 0))) for r in rows),
            'valor_recuperado': sum(Decimal(str(r.get('valor_recuperado', 0))) for r in rows),
            'valor_pago': sum(Decimal(str(r.get('valor_pago', 0))) for r in rows),
        }
        
        return {
            'tipo': 'contas_medicas',
            'title': 'Relatório de Contas Médicas',
            'filtros_aplicados': filtros,
            'meta': meta,
            'rows': rows,
            'totals': totals,
            'columns': [
                {'field': 'numero_conta', 'label': 'Conta', 'class': 'text-left', 'width': '100px'},
                {'field': 'numero_guia', 'label': 'Guia', 'class': 'text-left', 'width': '100px'},
                {'field': 'paciente_ref', 'label': 'Paciente', 'class': 'text-left', 'width': '100px'},
                {'field': 'data_atendimento', 'label': 'Atendimento', 'class': 'center', 'width': '90px', 'format': 'date'},
                {'field': 'status_conta', 'label': 'Status', 'class': 'center', 'width': '100px'},
                {'field': 'valor_apresentado', 'label': 'Apresentado', 'class': 'currency', 'width': '110px', 'format': 'currency'},
                {'field': 'valor_glosado', 'label': 'Glosado', 'class': 'currency', 'width': '110px', 'format': 'currency'},
                {'field': 'valor_recuperado', 'label': 'Recuperado', 'class': 'currency', 'width': '110px', 'format': 'currency'},
                {'field': 'valor_pago', 'label': 'Pago', 'class': 'currency', 'width': '110px', 'format': 'currency'},
                {'field': 'saldo', 'label': 'Saldo', 'class': 'currency', 'width': '110px', 'format': 'currency'},
            ]
        }
    
    def build_context_pagamentos(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para Pagamentos."""
        from itertools import groupby
        from operator import itemgetter
        
        rows_sorted = sorted(rows, key=itemgetter('referencia_lote', 'data_pagamento'))
        
        groups = []
        for lote, items_iter in groupby(rows_sorted, key=itemgetter('referencia_lote')):
            items_list = list(items_iter)
            subtotal = {
                'lote': lote or 'Sem lote',
                'qtd': len(items_list),
                'valor_total': sum(Decimal(str(i.get('valor_pago', 0))) for i in items_list),
            }
            groups.append({
                'lote': lote or 'Sem lote',
                'items': items_list,
                'subtotal': subtotal,
            })
        
        totals = {
            'total_pagamentos': len(rows),
            'total_lotes': len(groups),
            'valor_total': sum(Decimal(str(r.get('valor_pago', 0))) for r in rows),
        }
        
        return {
            'tipo': 'pagamentos',
            'title': 'Relatório de Pagamentos',
            'filtros_aplicados': filtros,
            'meta': meta,
            'groups': groups,
            'totals': totals,
            'columns': [
                {'field': 'conta__numero_conta', 'label': 'Conta', 'class': 'text-left', 'width': '100px'},
                {'field': 'conta__unidade__nome', 'label': 'Unidade', 'class': 'text-left', 'width': '120px'},
                {'field': 'conta__convenio__nome', 'label': 'Convênio', 'class': 'text-left', 'width': '120px'},
                {'field': 'data_pagamento', 'label': 'Data Pagto', 'class': 'center', 'width': '90px', 'format': 'date'},
                {'field': 'valor_pago', 'label': 'Valor Pago', 'class': 'currency', 'width': '110px', 'format': 'currency'},
                {'field': 'referencia_lote', 'label': 'Lote', 'class': 'text-left', 'width': '100px'},
            ]
        }
    
    def build_context_itens_classificar(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para Itens a Classificar."""
        totals = {
            'total_itens': len(rows),
            'score_medio': sum(int(r.get('classificacao_score', 0)) for r in rows) / len(rows) if rows else 0,
        }
        
        return {
            'tipo': 'itens_classificar',
            'title': 'Fila de Itens a Classificar',
            'filtros_aplicados': filtros,
            'meta': meta,
            'rows': rows,
            'totals': totals,
            'columns': [
                {'field': 'conta__numero_conta', 'label': 'Conta', 'class': 'text-left', 'width': '100px'},
                {'field': 'codigo_item', 'label': 'Código', 'class': 'text-left', 'width': '100px'},
                {'field': 'descricao', 'label': 'Descrição', 'class': 'text-left', 'width': 'auto'},
                {'field': 'classificacao_origem', 'label': 'Origem', 'class': 'center', 'width': '120px'},
                {'field': 'classificacao_score', 'label': 'Score', 'class': 'number', 'width': '60px', 'format': 'integer'},
                {'field': 'classificacao_motivo', 'label': 'Motivo', 'class': 'text-left', 'width': 'auto'},
            ]
        }
    
    def build_context_erros_importacao(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para Erros de Importação."""
        from itertools import groupby
        from operator import itemgetter
        
        rows_sorted = sorted(rows, key=itemgetter('arquivo__nome_original', 'linha_numero'))
        
        groups = []
        for arquivo, items_iter in groupby(rows_sorted, key=itemgetter('arquivo__nome_original')):
            items_list = list(items_iter)
            subtotal = {
                'arquivo': arquivo,
                'qtd_erros': len(items_list),
            }
            groups.append({
                'arquivo': arquivo,
                'items': items_list,
                'subtotal': subtotal,
            })
        
        totals = {
            'total_erros': len(rows),
            'total_arquivos': len(groups),
        }
        
        return {
            'tipo': 'erros_importacao',
            'title': 'Erros de Importação',
            'filtros_aplicados': filtros,
            'meta': meta,
            'groups': groups,
            'totals': totals,
            'columns': [
                {'field': 'linha_numero', 'label': 'Linha', 'class': 'number', 'width': '60px', 'format': 'integer'},
                {'field': 'coluna', 'label': 'Coluna', 'class': 'text-left', 'width': '120px'},
                {'field': 'campo_sistema', 'label': 'Campo', 'class': 'text-left', 'width': '150px'},
                {'field': 'motivo', 'label': 'Motivo', 'class': 'text-left', 'width': 'auto'},
                {'field': 'valor_encontrado', 'label': 'Valor Encontrado', 'class': 'text-left', 'width': '150px'},
            ]
        }
    
    def build_context_glosa_convenio_unidade(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para Glosa por Convênio/Unidade."""
        totals = {
            'total_linhas': len(rows),
        }
        return {
            'tipo': 'glosa_convenio_unidade',
            'title': 'Glosa por Convênio / Unidade',
            'filtros_aplicados': filtros,
            'meta': meta,
            'rows': rows,
            'totals': totals,
            'columns': [
                {'field': 'item__conta__unidade__nome', 'label': 'Unidade', 'class': 'text-left', 'width': '150px'},
                {'field': 'item__conta__convenio__nome', 'label': 'Convênio', 'class': 'text-left', 'width': '150px'},
                {'field': 'qtd', 'label': 'Qtd', 'class': 'number', 'width': '70px', 'format': 'integer'},
                {'field': 'valor_glosado', 'label': 'Valor Glosado', 'class': 'currency', 'width': '120px', 'format': 'currency'},
                {'field': 'valor_recuperado', 'label': 'Recuperado', 'class': 'currency', 'width': '120px', 'format': 'currency'},
            ]
        }
    
    def build_context_recuperacao_glosa(self, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Constrói contexto para Recuperação de Glosa."""
        totals = {
            'total_linhas': len(rows),
        }
        return {
            'tipo': 'recuperacao_glosa',
            'title': 'Recuperação de Glosa',
            'filtros_aplicados': filtros,
            'meta': meta,
            'rows': rows,
            'totals': totals,
            'columns': [
                {'field': 'status', 'label': 'Status', 'class': 'center', 'width': '120px'},
                {'field': 'qtd', 'label': 'Qtd', 'class': 'number', 'width': '70px', 'format': 'integer'},
                {'field': 'valor_glosado', 'label': 'Valor Glosado', 'class': 'currency', 'width': '120px', 'format': 'currency'},
                {'field': 'valor_recuperado', 'label': 'Recuperado', 'class': 'currency', 'width': '120px', 'format': 'currency'},
                {'field': 'perda_liquida', 'label': 'Perda Líquida', 'class': 'currency', 'width': '120px', 'format': 'currency'},
            ]
        }
    
    def build_context(self, tipo_relatorio: str, rows: list[dict], filtros: dict, meta: dict) -> dict:
        """Factory que chama o builder correto baseado no tipo."""
        builders = {
            'itens_glosados': self.build_context_itens_glosados,
            'opme_procedimento': self.build_context_opme_procedimento,
            'glosa_motivo': self.build_context_glosa_motivo,
            'contas_medicas': self.build_context_contas_medicas,
            'pagamentos': self.build_context_pagamentos,
            'itens_classificar': self.build_context_itens_classificar,
            'erros_importacao': self.build_context_erros_importacao,
            'glosa_convenio_unidade': self.build_context_glosa_convenio_unidade,
            'recuperacao_glosa': self.build_context_recuperacao_glosa,
        }
        
        builder = builders.get(tipo_relatorio)
        if not builder:
            raise ValueError(f'Tipo de relatório não suportado: {tipo_relatorio}')
        
        return builder(rows, filtros, meta)