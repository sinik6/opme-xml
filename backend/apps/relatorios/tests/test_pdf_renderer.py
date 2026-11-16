"""
Testes para PDF Renderer - Feature 007
"""

import sys
from decimal import Decimal
from django.test import TestCase
from unittest.mock import patch, MagicMock, Mock

# Mock WeasyPrint antes de importar pdf_renderer
# WeasyPrint precisa de libs nativas (GTK/Pango/Cairo) que não estão disponíveis no Windows CI
sys.modules['weasyprint'] = Mock()
sys.modules['weasyprint.HTML'] = Mock()
sys.modules['weasyprint.CSS'] = Mock()
sys.modules['weasyprint.text'] = Mock()
sys.modules['weasyprint.text.fonts'] = Mock()
sys.modules['weasyprint.text.ffi'] = Mock()
sys.modules['weasyprint.css'] = Mock()
sys.modules['weasyprint.css.__init__'] = Mock()

from apps.relatorios.pdf_renderer import PDFRenderer


class TestPDFRenderer(TestCase):
    """Testes para PDFRenderer."""
    
    def setUp(self):
        self.renderer = PDFRenderer()
    
    def test_renderer_initialization(self):
        """Testa se o renderer inicializa corretamente."""
        self.assertIsInstance(self.renderer.jinja_env, object)
        self.assertIsNotNone(self.renderer.base_css)
    
    def test_build_context_itens_glosados(self):
        """Testa builder de contexto para itens glosados."""
        rows = [
            {
                'conta__numero_conta': '123',
                'codigo_item': '0000171520',
                'descricao': 'FIO VICRYL PLUS',
                'tipo_item': 'MATERIAL_COMUM',
                'quantidade': '2',
                'valor_unitario': '40.74',
                'valor_total': '81.48',
                'valor_liberado': '81.48',
                'valor_glosado': '0',
                'valor_recuperado': '0',
                'motivo_glosa': '',
                'justificativa': '',
            },
            {
                'conta__numero_conta': '123',
                'codigo_item': '88888883',
                'descricao': 'OPME',
                'tipo_item': 'AGREGADO_MAT_MED_OPME',
                'quantidade': '2',
                'valor_unitario': '68000',
                'valor_total': '136000',
                'valor_liberado': '0',
                'valor_glosado': '136000',
                'valor_recuperado': '0',
                'motivo_glosa': '2003',
                'justificativa': 'Glosa OPME',
            },
            {
                'conta__numero_conta': '456',
                'codigo_item': '10101038',
                'descricao': 'PCT-COMP ATENDIMENTO',
                'tipo_item': 'TAXA_DIARIA',
                'quantidade': '1',
                'valor_unitario': '427.8',
                'valor_total': '427.8',
                'valor_liberado': '427.8',
                'valor_glosado': '0',
                'valor_recuperado': '0',
                'motivo_glosa': '',
                'justificativa': '',
            },
        ]
        
        filtros = {'apenas_com_glosa': True}
        meta = {
            'unidade_nome': 'Hospital Teste',
            'periodo': '01/01/2026 a 31/12/2026',
            'gerado_em': '16/11/2026 10:30',
            'relatorio_id': 'uuid-test',
            'importacao_hash': 'abc123',
        }
        
        context = self.renderer.build_context_itens_glosados(rows, filtros, meta)
        
        # Verifica estrutura
        self.assertEqual(context['tipo'], 'itens_glosados')
        self.assertEqual(context['title'], 'Relatório de Itens Glosados')
        self.assertEqual(len(context['groups']), 2)  # 2 contas (123 e 456)
        
        # Conta 123 tem 2 itens
        grupo_123 = next(g for g in context['groups'] if g['conta'] == '123')
        self.assertEqual(len(grupo_123['items']), 2)
        self.assertEqual(grupo_123['subtotal']['qtd'], 2)
        self.assertEqual(grupo_123['subtotal']['valor_total'], Decimal('136081.48'))
        self.assertEqual(grupo_123['subtotal']['valor_glosado'], Decimal('136000'))
        
        # Conta 456 tem 1 item
        grupo_456 = next(g for g in context['groups'] if g['conta'] == '456')
        self.assertEqual(len(grupo_456['items']), 1)
        
        # Totais gerais
        self.assertEqual(context['totals']['total_itens'], 3)
        self.assertEqual(context['totals']['total_contas'], 2)
        self.assertEqual(context['totals']['valor_total'], Decimal('136509.28'))
        self.assertEqual(context['totals']['valor_glosado'], Decimal('136000'))
        
        # Colunas definidas
        self.assertEqual(len(context['columns']), 11)
        self.assertEqual(context['columns'][0]['field'], 'codigo_item')
    
    def test_build_context_opme_procedimento(self):
        """Testa builder para OPME por procedimento."""
        rows = [
            {
                'procedimento__codigo_tuss': '30715016',
                'procedimento__descricao': 'ARTRODESE COLUNA',
                'codigo_item': '88888883',
                'descricao': 'OPME',
                'valor_total': '136000',
                'valor_glosado': '136000',
            },
            {
                'procedimento__codigo_tuss': '30715016',
                'procedimento__descricao': 'ARTRODESE COLUNA',
                'codigo_item': '0000171520',
                'descricao': 'FIO VICRYL',
                'valor_total': '81.48',
                'valor_glosado': '0',
            },
        ]
        
        context = self.renderer.build_context_opme_procedimento(rows, {}, {})
        
        self.assertEqual(context['tipo'], 'opme_procedimento')
        self.assertEqual(len(context['groups']), 1)  # 1 procedimento agrupado
        
        grupo = context['groups'][0]
        self.assertEqual(grupo['subtotal']['procedimento_codigo'], '30715016')
        self.assertEqual(grupo['subtotal']['qtd_itens'], 2)
        self.assertEqual(grupo['subtotal']['valor_total'], Decimal('136081.48'))
        self.assertEqual(grupo['subtotal']['valor_glosado'], Decimal('136000'))
        # Verifica com precisão aproximada (2 casas decimais)
        self.assertAlmostEqual(float(grupo['subtotal']['perc_glosa']), 99.94, places=2)
    
    def test_build_context_glosa_motivo(self):
        """Testa builder para Glosa por Motivo."""
        rows = [
            {
                'motivo__codigo': '2003',
                'motivo__descricao': 'Material não coberto',
                'valor_glosado': '136000',
                'valor_recuperado': '0',
            },
            {
                'motivo__codigo': '2003',
                'motivo__descricao': 'Material não coberto',
                'valor_glosado': '20280',
                'valor_recuperado': '0',
            },
            {
                'motivo__codigo': '1705',
                'motivo__descricao': 'Valor acima do teto',
                'valor_glosado': '5000',
                'valor_recuperado': '3000',
            },
        ]
        
        context = self.renderer.build_context_glosa_motivo(rows, {}, {})
        
        self.assertEqual(context['tipo'], 'glosa_motivo')
        self.assertEqual(len(context['groups']), 2)  # 2 motivos únicos
        
        grupo_2003 = next(g for g in context['groups'] if g['motivo_codigo'] == '2003')
        self.assertEqual(grupo_2003['subtotal']['qtd'], 2)
        self.assertEqual(grupo_2003['subtotal']['valor_glosado'], Decimal('156280'))
        self.assertEqual(grupo_2003['subtotal']['perc_recuperacao'], Decimal('0'))
        
        grupo_1705 = next(g for g in context['groups'] if g['motivo_codigo'] == '1705')
        self.assertEqual(grupo_1705['subtotal']['perc_recuperacao'], Decimal('60'))
        self.assertEqual(grupo_1705['subtotal']['perc_perda'], Decimal('40'))
    
    def test_build_context_contas_medicas(self):
        """Testa builder para Contas Médicas."""
        rows = [
            {
                'numero_conta': '123',
                'numero_guia': '00123',
                'paciente_ref': 'abc123',
                'data_atendimento': '2026-05-15',
                'status_conta': 'processada',
                'valor_apresentado': '10000',
                'valor_glosado': '2000',
                'valor_recuperado': '500',
                'valor_pago': '7500',
            },
            {
                'numero_conta': '456',
                'numero_guia': '00456',
                'paciente_ref': 'def456',
                'data_atendimento': '2026-05-20',
                'status_conta': 'com_glosa',
                'valor_apresentado': '5000',
                'valor_glosado': '1000',
                'valor_recuperado': '0',
                'valor_pago': '4000',
            },
        ]
        
        context = self.renderer.build_context_contas_medicas(rows, {}, {})
        
        self.assertEqual(context['tipo'], 'contas_medicas')
        self.assertEqual(len(context['rows']), 2)
        self.assertEqual(context['totals']['total_contas'], 2)
        self.assertEqual(context['totals']['valor_apresentado'], Decimal('15000'))
        self.assertEqual(context['totals']['valor_glosado'], Decimal('3000'))
        self.assertEqual(context['totals']['valor_recuperado'], Decimal('500'))
        self.assertEqual(context['totals']['valor_pago'], Decimal('11500'))
    
    def test_build_context_pagamentos(self):
        """Testa builder para Pagamentos."""
        rows = [
            {
                'conta__numero_conta': '123',
                'conta__unidade__nome': 'Hospital A',
                'conta__convenio__nome': 'Convênio X',
                'data_pagamento': '2026-06-15',
                'valor_pago': '7500',
                'referencia_lote': 'LOTE001',
            },
            {
                'conta__numero_conta': '456',
                'conta__unidade__nome': 'Hospital B',
                'conta__convenio__nome': 'Convênio Y',
                'data_pagamento': '2026-06-20',
                'valor_pago': '4000',
                'referencia_lote': 'LOTE001',
            },
            {
                'conta__numero_conta': '789',
                'conta__unidade__nome': 'Hospital A',
                'conta__convenio__nome': 'Convênio X',
                'data_pagamento': '2026-06-25',
                'valor_pago': '3000',
                'referencia_lote': 'LOTE002',
            },
        ]
        
        context = self.renderer.build_context_pagamentos(rows, {}, {})
        
        self.assertEqual(context['tipo'], 'pagamentos')
        self.assertEqual(len(context['groups']), 2)  # 2 lotes
        
        grupo_lote001 = next(g for g in context['groups'] if g['lote'] == 'LOTE001')
        self.assertEqual(grupo_lote001['subtotal']['qtd'], 2)
        self.assertEqual(grupo_lote001['subtotal']['valor_total'], Decimal('11500'))
        
        grupo_lote002 = next(g for g in context['groups'] if g['lote'] == 'LOTE002')
        self.assertEqual(grupo_lote002['subtotal']['qtd'], 1)
    
    def test_build_context_factory(self):
        """Testa factory build_context chama builder correto."""
        # Dados mínimos para cada tipo
        test_data = {
            'itens_glosados': [
                {'valor_total': '100', 'conta__numero_conta': '123', 'codigo_item': '001'}
            ],
            'opme_procedimento': [
                {'valor_total': '100', 'procedimento__codigo_tuss': '30715016', 'procedimento__descricao': 'TESTE', 'codigo_item': '001'}
            ],
            'glosa_motivo': [
                {'valor_glosado': '100', 'motivo__codigo': '2003', 'motivo__descricao': 'TESTE', 'valor_recuperado': '0'}
            ],
            'contas_medicas': [
                {'valor_total': '100', 'numero_conta': '123', 'numero_guia': '001', 'paciente_ref': 'abc', 'data_atendimento': '2026-01-01', 'status_conta': 'processada', 'valor_apresentado': '100', 'valor_glosado': '0', 'valor_recuperado': '0', 'valor_pago': '100'}
            ],
            'pagamentos': [
                {'valor_pago': '100', 'conta__numero_conta': '123', 'conta__unidade__nome': 'Hospital', 'conta__convenio__nome': 'Convênio', 'data_pagamento': '2026-01-01', 'referencia_lote': 'LOTE001'}
            ],
            'itens_classificar': [
                {'valor_total': '100', 'conta__numero_conta': '123', 'codigo_item': '001', 'descricao': 'TESTE', 'classificacao_origem': 'manual', 'classificacao_score': '50', 'classificacao_motivo': 'teste', 'conta__data_atendimento': '2026-01-01'}
            ],
            'erros_importacao': [
                {'linha_numero': 1, 'coluna': 'valor', 'campo_sistema': 'valor_total', 'motivo': 'Inválido', 'valor_encontrado': 'abc', 'arquivo__nome_original': 'test.xlsx', 'arquivo__unidade_id': '1', 'arquivo__convenio_id': '1', 'arquivo__criado_em': '2026-01-01'}
            ],
            'glosa_convenio_unidade': [
                {'item__conta__unidade__nome': 'Hospital', 'item__conta__convenio__nome': 'Convênio', 'qtd': 1, 'valor_glosado': '100', 'valor_recuperado': '0'}
            ],
            'recuperacao_glosa': [
                {'status': 'recuperado', 'qtd': 1, 'valor_glosado': '100', 'valor_recuperado': '50', 'perda_liquida': '50'}
            ],
        }
        
        # Testa cada tipo
        for tipo, test_rows in test_data.items():
            context = self.renderer.build_context(tipo, test_rows, {}, {})
            self.assertEqual(context['tipo'], tipo)
        
        # Tipo inválido
        with self.assertRaises(ValueError):
            self.renderer.build_context('tipo_inexistente', [], {}, {})
    
    @patch('apps.relatorios.pdf_renderer.HTML')
    def test_render_mock(self, mock_html_class):
        """Testa render com mock do WeasyPrint."""
        mock_html = MagicMock()
        mock_html_class.return_value = mock_html
        mock_html.write_pdf.return_value = b'%PDF-1.4 mock pdf content'
        
        renderer = PDFRenderer()
        pdf_bytes = renderer.render('itens_glosados', {
            'title': 'Teste',
            'groups': [],
            'totals': {},
            'columns': [],
            'filtros_aplicados': {},
            'meta': {}
        })
        
        self.assertEqual(pdf_bytes, b'%PDF-1.4 mock pdf content')
        mock_html_class.assert_called_once()
        mock_html.write_pdf.assert_called_once()
    
    def test_template_loading(self):
        """Verifica se templates carregam corretamente."""
        # Tenta carregar template base
        template = self.renderer.jinja_env.get_template('base.html')
        self.assertIsNotNone(template)
        
        # Tenta carregar template itens_glosados
        template = self.renderer.jinja_env.get_template('itens_glosados.html')
        self.assertIsNotNone(template)
    
    def test_formatters(self):
        """Testa formatação de valores nos contextos."""
        # currency
        val = Decimal('136000')
        formatted = f"R$ {val:,.2f}".replace(',', 'X').replace('.', ',').replace('X', '.')
        self.assertEqual(formatted, 'R$ 136.000,00')
        
        # decimal
        val = Decimal('2.5')
        formatted = f"{val:.3f}".rstrip('0').rstrip('.')
        self.assertEqual(formatted, '2.5')
        
        # percent
        val = Decimal('99.94')
        formatted = f"{val:.2f}%"
        self.assertEqual(formatted, '99.94%')