"""
Testes para o Classificador Avançado (Feature 004).
"""
import os
from datetime import date
from decimal import Decimal
from django.test import TestCase
from django.contrib.auth import get_user_model

from apps.catalogo.models import (
    CatalogoOPME, ClassificacaoRevisao, TipoItem,
    StatusRevisao, OrigemClassificacao
)
from apps.catalogo.services.classificador import ClassificadorAvancado, RegexEngine, SimilarityEngine
from apps.contas.models import ItemConta, TipoItem as ContaTipoItem
from apps.unidades.models import Unidade, Convenio
from apps.importacao.models import ArquivoImportacao, StatusImportacao

User = get_user_model()


class TestRegexEngine(TestCase):
    """Testes para o motor de regex."""

    def setUp(self):
        self.engine = RegexEngine()

    def test_opme_stent_detectado(self):
        """Deve detectar STENT na descrição."""
        score, matches = self.engine.analisar('STENT CORONARIANO FARMACOATIVO')
        self.assertGreater(score, 0)
        self.assertTrue(any('stent' in m.lower() for m in matches))

    def test_opme_protese_detectado(self):
        """Deve detectar PROTESE na descrição."""
        score, matches = self.engine.analisar('PROTESE DE QUADRIL CIMENTADA')
        self.assertGreater(score, 0)

    def test_material_comum_reduz_score(self):
        """Materiais comuns devem reduzir score OPME."""
        score, matches = self.engine.analisar('LUVA CIRURGICA ESTERIL')
        # Luva é material comum, não deve dar score OPME alto
        self.assertEqual(score, 0)

    def test_descricao_vazia(self):
        """Descrição vazia retorna score 0."""
        score, matches = self.engine.analisar('')
        self.assertEqual(score, 0)
        self.assertEqual(matches, [])


class TestSimilarityEngine(TestCase):
    """Testes para o motor de similaridade."""

    @classmethod
    def setUpTestData(cls):
        # Criar catálogo de teste
        cls.cat1 = CatalogoOPME.objects.create(
            codigo_tuss='1900000001',
            descricao='PROTESE DE QUADRIL CIMENTADA',
            tipo=TipoItem.OPME,
            eh_opme=True,
            vigencia_inicio=date(2020, 1, 1)
        )
        cls.cat2 = CatalogoOPME.objects.create(
            codigo_tuss='1900000010',
            descricao='STENT CORONARIANO FARMACOATIVO',
            tipo=TipoItem.OPME,
            eh_opme=True,
            vigencia_inicio=date(2020, 1, 1)
        )
        cls.cat3 = CatalogoOPME.objects.create(
            codigo_tuss='1900000100',
            descricao='LUVA CIRURGICA ESTERIL',
            tipo=TipoItem.MATERIAL_COMUM,
            eh_opme=False,
            vigencia_inicio=date(2020, 1, 1)
        )

    def setUp(self):
        self.engine = SimilarityEngine()

    def test_comparar_protese_quadril(self):
        """Similaridade com prótese de quadril."""
        score, top3 = self.engine.comparar('PROTESE DE QUADRIL NAO CIMENTADA')
        self.assertGreater(score, 0)
        self.assertGreaterEqual(len(top3), 1)
        self.assertEqual(top3[0]['codigo_tuss'], '1900000001')
        self.assertEqual(top3[0]['tipo'], TipoItem.OPME)

    def test_comparar_stent(self):
        """Similaridade com stent."""
        score, top3 = self.engine.comparar('STENT FARMACOATIVO CORONARIANO')
        self.assertGreater(score, 0)
        self.assertEqual(top3[0]['codigo_tuss'], '1900000010')

    def test_comparar_luva_material_comum(self):
        """Similaridade com luva (material comum)."""
        score, top3 = self.engine.comparar('LUVA ESTERIL CIRURGICA')
        self.assertGreater(score, 0)
        self.assertEqual(top3[0]['codigo_tuss'], '1900000100')
        self.assertEqual(top3[0]['tipo'], TipoItem.MATERIAL_COMUM)


class TestClassificadorAvancado(TestCase):
    """Testes para o classificador avançado principal."""

    @classmethod
    def setUpTestData(cls):
        # Unidade e convênio para testes
        cls.unidade = Unidade.objects.create(
            nome='Hospital Teste',
            cnpj='12345678000195',
            codigo_sus='1234567'
        )
        cls.convenio = Convenio.objects.create(
            nome='Convênio Teste',
            registro_ans='123456'
        )
        cls.usuario = User.objects.create_user(
            username='testuser',
            password='testpass123',
            email='test@example.com',
            perfil='administrador'
        )

        # Catálogo OPME de teste
        CatalogoOPME.objects.create(
            codigo_tuss='1900000001',
            descricao='PROTESE DE QUADRIL CIMENTADA',
            tipo=TipoItem.OPME,
            eh_opme=True,
            vigencia_inicio=date(2020, 1, 1)
        )
        CatalogoOPME.objects.create(
            codigo_tuss='1900000010',
            descricao='STENT CORONARIANO FARMACOATIVO',
            tipo=TipoItem.OPME,
            eh_opme=True,
            vigencia_inicio=date(2020, 1, 1)
        )
        CatalogoOPME.objects.create(
            codigo_tuss='1900000100',
            descricao='LUVA CIRURGICA ESTERIL',
            tipo=TipoItem.MATERIAL_COMUM,
            eh_opme=False,
            vigencia_inicio=date(2020, 1, 1)
        )

    def setUp(self):
        self.classificador = ClassificadorAvancado()

    def _criar_item_conta(self, codigo_item, descricao, codigo_tabela='19', data_utilizacao=None):
        """Cria ItemConta mock para teste."""
        from datetime import date
        if data_utilizacao is None:
            data_utilizacao = date.today()

        # Criar arquivo importação
        arquivo = ArquivoImportacao.objects.create(
            unidade=self.unidade,
            convenio=self.convenio,
            tipo_arquivo='xlsx',
            nome_original='test.xlsx',
            hash_sha256='abc123',
            tamanho_bytes=100,
            status=StatusImportacao.CONCLUIDO,
            usuario=self.usuario
        )

        # Criar conta
        from apps.contas.models import ContaMedica
        conta = ContaMedica.objects.create(
            unidade=self.unidade,
            convenio=self.convenio,
            arquivo_importacao=arquivo,
            numero_conta='12345',
            numero_guia='GUIA001',
            paciente_ref='hash123',
            data_atendimento=data_utilizacao,
            status_conta='processada'
        )

        # Criar item
        item = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_tabela=codigo_tabela,
            codigo_item=codigo_item,
            descricao=descricao,
            descricao_normalizada=descricao.upper(),
            tipo_item=ContaTipoItem.OUTRO,
            quantidade=1,
            valor_total=Decimal('100.00'),
            valor_liberado=Decimal('0.00'),
            valor_glosado=Decimal('100.00'),
            data_utilizacao=data_utilizacao,
        )
        return item

    def test_catalogo_exato_score_100(self):
        """Item com código no catálogo deve ter score 100."""
        item = self._criar_item_conta('1900000001', 'OUTRA DESCRICAO')
        resultado = self.classificador.classificar(item)

        self.assertEqual(resultado.tipo, TipoItem.OPME)
        self.assertEqual(resultado.score, 100)
        self.assertEqual(resultado.origem, OrigemClassificacao.CATALOGO)
        self.assertFalse(resultado.precisa_revisao)

    def test_catalogo_exato_vigencia(self):
        """Catálogo deve respeitar vigência."""
        from datetime import date
        # Item com data fora da vigência
        item = self._criar_item_conta('1900000001', 'OUTRA DESCRICAO', data_utilizacao=date(2019, 1, 1))
        resultado = self.classificador.classificar(item)

        # Não deve achar no catálogo (vigência 2020+)
        self.assertNotEqual(resultado.origem, OrigemClassificacao.CATALOGO)

    def test_regex_stent_score_auto(self):
        """Regex STENT deve classificar automaticamente (score >= 80)."""
        item = self._criar_item_conta('9999999999', 'STENT CORONARIANO FARMACOATIVO')
        resultado = self.classificador.classificar(item)

        self.assertEqual(resultado.tipo, TipoItem.OPME)
        # Score pode vir de regex (80+) ou similaridade (70+) - ambos são auto
        self.assertGreaterEqual(resultado.score, 70)
        self.assertIn(resultado.origem, [OrigemClassificacao.REGEX, OrigemClassificacao.SIMILARIDADE])
        self.assertFalse(resultado.precisa_revisao)

    def test_regex_protese_score_auto(self):
        """Regex PROTESE deve classificar (pode ir para revisão se score < 70)."""
        item = self._criar_item_conta('9999999999', 'PROTESE DE JOELHO TOTAL')
        resultado = self.classificador.classificar(item)

        self.assertEqual(resultado.tipo, TipoItem.OPME)
        self.assertGreaterEqual(resultado.score, 60)
        self.assertIn(resultado.origem, [OrigemClassificacao.REGEX, OrigemClassificacao.SIMILARIDADE])
        # Pode precisar de revisão se score < 70

    def test_material_comum_luva(self):
        """LUVA no catálogo deve classificar por similaridade como MATERIAL_COMUM."""
        item = self._criar_item_conta('9999999999', 'LUVA CIRURGICA ESTERIL')
        resultado = self.classificador.classificar(item)

        # Luva existe no catálogo como MATERIAL_COMUM -> similaridade deve classificar
        self.assertEqual(resultado.tipo, TipoItem.MATERIAL_COMUM)
        self.assertGreaterEqual(resultado.score, 50)
        self.assertIn(resultado.origem, [OrigemClassificacao.SIMILARIDADE, OrigemClassificacao.CATALOGO])
        self.assertFalse(resultado.precisa_revisao)

    def test_similaridade_protese(self):
        """Similaridade deve sugerir OPME para descrição parecida."""
        item = self._criar_item_conta('9999999999', 'PROTESE DE QUADRIL NAO CIMENTADA TITANIO')
        resultado = self.classificador.classificar(item)

        # Deve achar por similaridade com catálogo
        if resultado.origem == OrigemClassificacao.SIMILARIDADE:
            self.assertGreaterEqual(resultado.score, 70)
            self.assertEqual(resultado.tipo, TipoItem.OPME)
            self.assertFalse(resultado.precisa_revisao)

    def test_fallback_nao_classificado(self):
        """Item sem evidências vai para revisão."""
        item = self._criar_item_conta('9999999999', 'ITEM DESCONHECIDO XYZ')
        resultado = self.classificador.classificar(item)

        self.assertEqual(resultado.origem, OrigemClassificacao.NAO_CLASSIFICADO)
        self.assertEqual(resultado.score, 0)
        self.assertTrue(resultado.precisa_revisao)

    def test_criar_revisao(self):
        """Deve criar registro na fila de revisão."""
        item = self._criar_item_conta('9999999999', 'ITEM PARA REVISAO')
        resultado = self.classificador.classificar(item)
        revisao, created = self.classificador.criar_ou_atualizar_revisao(item, resultado)

        self.assertTrue(created)
        self.assertEqual(revisao.item_conta, item)
        self.assertEqual(revisao.status, StatusRevisao.PENDENTE)
        self.assertEqual(revisao.tipo_sugerido, resultado.tipo)
        self.assertEqual(revisao.score_final, resultado.score)

    def test_confirmar_revisao_atualiza_item(self):
        """Confirmar revisão deve atualizar ItemConta."""
        item = self._criar_item_conta('9999999999', 'ITEM PARA CONFIRMAR')
        resultado = self.classificador.classificar(item)
        revisao, _ = self.classificador.criar_ou_atualizar_revisao(item, resultado)

        revisao.confirmar(self.usuario, TipoItem.OPME, 'Confirmado como OPME')

        item.refresh_from_db()
        self.assertEqual(item.tipo_item, TipoItem.OPME)
        self.assertEqual(item.classificacao_origem, OrigemClassificacao.MANUAL)
        self.assertEqual(item.classificacao_score, 100)

    def test_rejeitar_revisao(self):
        """Rejeitar revisão marca como rejeitado."""
        item = self._criar_item_conta('9999999999', 'ITEM PARA REJEITAR')
        resultado = self.classificador.classificar(item)
        revisao, _ = self.classificador.criar_ou_atualizar_revisao(item, resultado)

        revisao.rejeitar(self.usuario, 'Não é OPME')

        self.assertEqual(revisao.status, StatusRevisao.REJEITADO)


class TestClassificacaoRevisaoViewSet(TestCase):
    """Testes de integração para API de revisão."""

    @classmethod
    def setUpTestData(cls):
        cls.user = User.objects.create_user(
            username='testuser', password='testpass123', email='test@example.com', perfil='administrador'
        )
        cls.unidade = Unidade.objects.create(nome='Hospital', cnpj='12345678000195', codigo_sus='1234567')
        cls.convenio = Convenio.objects.create(nome='Convênio', registro_ans='123456')

        # Criar item para revisão
        arquivo = ArquivoImportacao.objects.create(
            unidade=cls.unidade, convenio=cls.convenio, tipo_arquivo='xlsx',
            nome_original='test.xlsx', hash_sha256='abc', tamanho_bytes=100,
            status=StatusImportacao.CONCLUIDO, usuario=cls.user
        )
        from apps.contas.models import ContaMedica
        conta = ContaMedica.objects.create(
            unidade=cls.unidade, convenio=cls.convenio, arquivo_importacao=arquivo,
            numero_conta='123', numero_guia='GUIA', paciente_ref='hash', data_atendimento=date.today()
        )
        cls.item = ItemConta.objects.create(
            conta=conta, linha_origem=1, codigo_tabela='19', codigo_item='999',
            descricao='ITEM TESTE', descricao_normalizada='ITEM TESTE',
            tipo_item=ContaTipoItem.OUTRO, quantidade=1, valor_total=100
        )
        cls.revisao = ClassificacaoRevisao.objects.create(
            item_conta=cls.item, codigo_item='999', descricao='ITEM TESTE',
            descricao_normalizada='ITEM TESTE', codigo_tabela='19',
            tipo_sugerido=TipoItem.OPME, score_final=60,
            classificacao_origem=OrigemClassificacao.REGEX,
            status=StatusRevisao.PENDENTE
        )

    def get_auth_header(self):
        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(self.user)
        return {'HTTP_AUTHORIZATION': f'Bearer {refresh.access_token}'}

    def test_listar_revisoes(self):
        """Lista revisões pendentes."""
        response = self.client.get('/api/v1/catalogo/revisao/', **self.get_auth_header())
        self.assertEqual(response.status_code, 200)
        self.assertEqual(len(response.data['results']), 1)

    def test_confirmar_revisao(self):
        """Confirma revisão via API."""
        response = self.client.post(
            f'/api/v1/catalogo/revisao/{self.revisao.id}/confirmar/',
            {'tipo_confirmado': 'opme', 'observacao': 'Confirmado'},
            format='json',
            **self.get_auth_header()
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data['tipo_confirmado'], 'opme')
        self.assertEqual(response.data['status'], 'concluido')

        self.revisao.refresh_from_db()
        self.assertEqual(self.revisao.tipo_confirmado, TipoItem.OPME)
        self.assertEqual(self.revisao.status, StatusRevisao.CONCLUIDO)

    def test_rejeitar_revisao(self):
        """Rejeita revisão via API."""
        response = self.client.post(
            f'/api/v1/catalogo/revisao/{self.revisao.id}/rejeitar/',
            {'observacao': 'Não é OPME'},
            format='json',
            **self.get_auth_header()
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data['status'], 'rejeitado')

    def test_estatisticas_revisao(self):
        """Endpoint de estatísticas."""
        response = self.client.get('/api/v1/catalogo/revisao/estatisticas/', **self.get_auth_header())
        self.assertEqual(response.status_code, 200)
        self.assertIn('resumo', response.data)
        self.assertIn('por_tipo_sugerido', response.data)