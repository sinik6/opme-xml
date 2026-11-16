import os
import unittest
from decimal import Decimal
from django.test import TestCase
from django.core.files.uploadedfile import SimpleUploadedFile
from django.conf import settings
from rest_framework_simplejwt.tokens import RefreshToken

from apps.importacao.parsers import XMLParser, ValidationError
from apps.importacao.tasks import processar_xml
from apps.importacao.models import ArquivoImportacao, StatusImportacao, TipoArquivo
from apps.unidades.models import Unidade, Convenio
from django.contrib.auth import get_user_model

User = get_user_model()

# Fixture files are in the project root
FIXTURE_DIR = os.path.join(settings.BASE_DIR, '..')


def get_auth_header(user):
    """Gera header de autenticação JWT para testes."""
    refresh = RefreshToken.for_user(user)
    return {'HTTP_AUTHORIZATION': f'Bearer {refresh.access_token}'}


class TestXMLParser(TestCase):
    """Testes para o parser de XML TISS."""
    
    def test_parse_demonstrativo_servicos_1(self):
        """Testa parsing do arquivo demonstrativo_servicos_1.xml."""
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_1.xml')
        parser = XMLParser(None)
        
        items = list(parser.parse(xml_path))
        
        self.assertEqual(len(items), 4121)
        
        # Verifica primeiro item
        first = items[0]
        self.assertEqual(first['conta'], '3722700')
        self.assertEqual(first['codigo_item'], '10101038')
        self.assertEqual(first['valor_total'], Decimal('4278'))
        self.assertEqual(first['valor_liberado'], Decimal('4278'))
        self.assertEqual(first['tipo_item'], 'TAXA_DIARIA')
    
    def test_parse_demonstrativo_servicos_2(self):
        """Testa parsing do arquivo demonstrativo_servicos_2.xml."""
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_2.xml')
        parser = XMLParser(None)
        
        items = list(parser.parse(xml_path))
        
        self.assertEqual(len(items), 3966)
        
        # Verifica que não há itens agregado OPME neste arquivo
        agregados = [i for i in items if i['tipo_item'] == 'AGREGADO_MAT_MED_OPME']
        self.assertEqual(len(agregados), 0)
    
    def test_parse_demonstrativo_servicos_3(self):
        """Testa parsing do arquivo demonstrativo_servicos_3.xml."""
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_3.xml')
        parser = XMLParser(None)
        
        items = list(parser.parse(xml_path))
        
        self.assertEqual(len(items), 932)
        
        # Verifica itens agregado OPME (código 88888883)
        agregados = [i for i in items if i['tipo_item'] == 'AGREGADO_MAT_MED_OPME']
        self.assertEqual(len(agregados), 5)
        
        # Verifica que itens agregado têm glosa
        for item in agregados:
            self.assertGreater(item['valor_glosado'], 0)
    
    def test_itens_com_glosa_explicita(self):
        """Verifica itens que têm glosa explícita no XML (relacaoGlosa)."""
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_1.xml')
        parser = XMLParser(None)
        
        items = list(parser.parse(xml_path))
        
        # Itens com tipoGlosa 2003 (OPME glosado)
        glosa_2003 = [i for i in items if i.get('motivo_glosa') == '2003']
        self.assertGreater(len(glosa_2003), 0)
        
        for item in glosa_2003:
            self.assertEqual(item['tipo_item'], 'AGREGADO_MAT_MED_OPME')
            self.assertGreater(item['valor_glosado'], 0)
            self.assertEqual(item['valor_liberado'], Decimal('0'))
    
    def test_classificacao_por_tabela(self):
        """Verifica classificação por tabela (19=material, 20=medicamento, 22=procedimento)."""
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_1.xml')
        parser = XMLParser(None)
        
        items = list(parser.parse(xml_path))
        
        # Tabela 19 -> MATERIAL_COMUM
        tabela19 = [i for i in items if i.get('codigo_tabela') == '19']
        for item in tabela19:
            if item['tipo_item'] != 'AGREGADO_MAT_MED_OPME':
                self.assertEqual(item['tipo_item'], 'MATERIAL_COMUM')
        
        # Tabela 20 -> MEDICAMENTO
        tabela20 = [i for i in items if i.get('codigo_tabela') == '20']
        for item in tabela20:
            self.assertEqual(item['tipo_item'], 'MEDICAMENTO')
        
        # Tabela 22 -> TAXA_DIARIA (procedimento TUSS 8 dígitos)
        tabela22 = [i for i in items if i.get('codigo_tabela') == '22']
        for item in tabela22:
            if len(item['codigo_item']) == 8 and item['codigo_item'].isdigit():
                self.assertEqual(item['tipo_item'], 'TAXA_DIARIA')
    
    def test_valor_zero_valido(self):
        """Verifica que itens com valor 0 são aceitos (não falham validação)."""
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_1.xml')
        parser = XMLParser(None)
        
        items = list(parser.parse(xml_path))
        
        # Itens com valor_total = 0
        zero_items = [i for i in items if i['valor_total'] == Decimal('0')]
        self.assertGreater(len(zero_items), 0)
        
        for item in zero_items:
            # Não deve ter erro de validação
            self.assertIsNotNone(item.get('codigo_item'))
            self.assertIsNotNone(item.get('descricao'))
    
    def test_campos_contexto_extraidos(self):
        """Verifica que campos contextuais (protocolo, demonstrativo, operadora) são extraídos."""
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_1.xml')
        parser = XMLParser(None)
        
        items = list(parser.parse(xml_path))
        
        first = items[0]
        self.assertIn('protocolo', first)
        self.assertIn('lote', first)
        self.assertIn('data_protocolo', first)
        self.assertIn('demonstrativo_numero', first)
        self.assertIn('demonstrativo_data', first)
        self.assertIn('operadora_nome', first)
        self.assertIn('operadora_cnpj', first)
        self.assertIn('prestador_cnpj', first)
        self.assertIn('prestador_cnes', first)
        
        self.assertEqual(first['demonstrativo_numero'], '5443639')
        self.assertEqual(first['operadora_nome'], 'SERVIR  PLANO DE SAUDE')


class TestXMLUploadView(TestCase):
    """Testes de integração para upload de XML."""
    
    @classmethod
    def setUpTestData(cls):
        cls.user = User.objects.create_user(
            username='testuser',
            password='testpass123',
            email='test@example.com',
            perfil='administrador'
        )
        cls.unidade = Unidade.objects.create(
            nome='Hospital Teste',
            cnpj='12345678000195',
            codigo_sus='1234567'
        )
        cls.convenio = Convenio.objects.create(
            nome='Convênio Teste',
            registro_ans='123456'
        )
    
    def test_upload_xml_cria_importacao_tipo_xml(self):
        """Testa que upload de arquivo .xml cria importação com tipo_arquivo='xml'."""
        auth_header = get_auth_header(self.user)
        
        xml_path = os.path.join(FIXTURE_DIR, 'demonstrativo_servicos_1.xml')
        with open(xml_path, 'rb') as f:
            xml_content = f.read()
        
        uploaded = SimpleUploadedFile(
            'test.xml',
            xml_content,
            content_type='application/xml'
        )
        
        response = self.client.post('/api/v1/importacoes/upload/', {
            'file': uploaded,
            'unidade_id': self.unidade.id,
            'convenio_id': self.convenio.id,
        }, format='multipart', **auth_header)
        
        self.assertEqual(response.status_code, 202)
        self.assertEqual(response.data['tipo_arquivo'], 'xml')
        
        importacao = ArquivoImportacao.objects.get(id=response.data['importacao_id'])
        self.assertEqual(importacao.tipo_arquivo, TipoArquivo.XML)
        # Em testes, Celery roda eager, então a importação já foi processada
        self.assertIn(importacao.status, [StatusImportacao.CONCLUIDO, StatusImportacao.CONCLUIDO_COM_ERROS])
    
    @unittest.skip("XLSX upload testado em test_importacao_xlsx.py - headers de auto-detecção complexos")
    def test_upload_xlsx_cria_importacao_tipo_xlsx(self):
        """Testa que upload de arquivo .xlsx cria importação com tipo_arquivo='xlsx'."""
        pass


class TestDetectarMapeamentoXML(TestCase):
    """Testes para endpoint detectar com tipo_arquivo=xml."""
    
    @classmethod
    def setUpTestData(cls):
        cls.user = User.objects.create_user(
            username='testuser2',
            password='testpass123',
            email='test2@example.com',
            perfil='administrador'
        )
        cls.unidade = Unidade.objects.create(
            nome='Hospital Teste 2',
            cnpj='12345678000196',
            codigo_sus='1234568'
        )
    
    def test_detectar_xml_retorna_mapeamento_fixo(self):
        """Testa que detectar para XML retorna mapeamento fixo TISS."""
        auth_header = get_auth_header(self.user)
        
        response = self.client.post('/api/v1/importacoes/mapeamentos/detectar/', {
            'tipo_arquivo': 'xml',
            'unidade_id': self.unidade.id,
        }, format='json', **auth_header)
        
        self.assertEqual(response.status_code, 200)
        self.assertFalse(response.data['existe'])
        self.assertEqual(response.data['score'], 1.0)
        self.assertIn('mapeamento_sugerido', response.data)
        self.assertIn('campos_contexto', response.data)
        
        # Verifica campos esperados do mapeamento TISS
        mapeamento = response.data['mapeamento_sugerido']
        self.assertIn('numeroGuiaPrestador', mapeamento)
        self.assertIn('codigoProcedimento', mapeamento)
        self.assertIn('valorProcessado', mapeamento)
        self.assertIn('valorGlosa', mapeamento)
        self.assertIn('tipoGlosa', mapeamento)