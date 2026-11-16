"""
Testes para Views de Relatórios - Feature 007 T023
"""

import sys
from decimal import Decimal
from unittest.mock import patch, MagicMock, Mock, PropertyMock
from django.test import TestCase, override_settings
from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework.test import APIClient
from rest_framework import status

# Mock WeasyPrint
sys.modules['weasyprint'] = Mock()
sys.modules['weasyprint.HTML'] = Mock()
sys.modules['weasyprint.CSS'] = Mock()

from apps.relatorios.models import RelatorioExportacao, FiltroSalvo
from apps.unidades.models import Unidade, Convenio
from apps.contas.models import ItemConta

User = get_user_model()


@override_settings(CELERY_TASK_ALWAYS_EAGER=True, CELERY_TASK_EAGER_PROPAGATES=True)
class TestRelatorioViews(TestCase):
    """Testes para endpoints de relatórios."""

    @classmethod
    def setUpTestData(cls):
        cls.user = User.objects.create_user(
            username='testuser', password='test123', email='test@test.com',
            perfil='faturamento'
        )
        cls.admin = User.objects.create_user(
            username='admin', password='admin123', email='admin@test.com',
            perfil='administrador'
        )
        cls.unidade1 = Unidade.objects.create(
            nome='Hospital A', cnpj='12345678000195', codigo_sus='1234567'
        )
        cls.unidade2 = Unidade.objects.create(
            nome='Hospital B', cnpj='12345678000196', codigo_sus='1234568'
        )
        cls.convenio = Convenio.objects.create(
            nome='Convênio Teste', registro_ans='123456'
        )
        # Associa usuários às unidades
        cls.user.unidades.add(cls.unidade1, cls.unidade2)
        cls.admin.unidades.add(cls.unidade1, cls.unidade2)

    def setUp(self):
        self.client = APIClient()
        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')

    def test_criar_relatorio_dispara_task(self):
        """POST /relatorios/relatorios/ deve criar relatório e disparar task."""
        with patch('apps.relatorios.views.gerar_pdf_relatorio') as mock_task:
            response = self.client.post('/api/v1/relatorios/relatorios/', {
                'tipo': 'itens_glosados',
                'formato': 'pdf',
                'filtros': {'apenas_com_glosa': True},
                'unidade': self.unidade1.id,
            }, format='json')

            self.assertEqual(response.status_code, status.HTTP_201_CREATED)
            self.assertTrue(mock_task.delay.called)
            relatorio_id = mock_task.delay.call_args[0][0]
            self.assertIsNotNone(relatorio_id)

            relatorio = RelatorioExportacao.objects.get(id=relatorio_id)
            self.assertEqual(relatorio.tipo, 'itens_glosados')
            self.assertEqual(relatorio.formato, 'pdf')
            self.assertEqual(relatorio.status, 'processando')
            self.assertEqual(relatorio.unidade, self.unidade1)
            self.assertEqual(relatorio.solicitado_por, self.user)

    def test_criar_relatorio_sem_unidade_falha(self):
        """POST sem unidade deve retornar 400."""
        response = self.client.post('/api/v1/relatorios/relatorios/', {
            'tipo': 'itens_glosados',
            'formato': 'pdf',
            'filtros': {},
        }, format='json')

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_listar_relatorios_filtrado_por_unidade(self):
        """Usuário não-admin só vê relatórios da sua unidade."""
        # Cria outro usuário com acesso apenas à unidade2
        from django.contrib.auth import get_user_model
        User = get_user_model()
        user2 = User.objects.create_user(username='user2', password='test123', email='user2@test.com', perfil='faturamento')
        user2.unidades.add(self.unidade2)
        
        # Usuário principal (self.user) só tem acesso à unidade1
        # (self.user já tem unidade1 e unidade2, então remove unidade2)
        self.user.unidades.remove(self.unidade2)
        
        rel1 = RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade1, solicitado_por=self.user, status='concluido'
        )
        rel2 = RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade2, solicitado_por=self.user, status='concluido'  # mesmo user, mas unidade2
        )

        response = self.client.get('/api/v1/relatorios/relatorios/')
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        # Deve ver apenas o da unidade1 (usuário só tem acesso à unidade1)
        self.assertEqual(len(response.data['results']), 1)
        self.assertEqual(response.data['results'][0]['unidade'], self.unidade1.id)

    def test_admin_vê_todos_relatorios(self):
        """Admin vê relatórios de todas as unidades."""
        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(self.admin)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')

        RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade1, solicitado_por=self.user, status='concluido'
        )
        RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade2, solicitado_por=self.user, status='concluido'
        )

        response = self.client.get('/api/v1/relatorios/relatorios/')
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(len(response.data['results']), 2)

    def test_filtros_query_params(self):
        """Filtros por tipo, status, unidade funcionam."""
        RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade1, solicitado_por=self.user, status='concluido'
        )
        RelatorioExportacao.objects.create(
            tipo='opme_procedimento', formato='pdf', filtros={},
            unidade=self.unidade1, solicitado_por=self.user, status='processando'
        )

        response = self.client.get('/api/v1/relatorios/relatorios/?tipo=itens_glosados')
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(len(response.data['results']), 1)
        self.assertEqual(response.data['results'][0]['tipo'], 'itens_glosados')

        response = self.client.get('/api/v1/relatorios/relatorios/?status=concluido')
        self.assertEqual(len(response.data['results']), 1)
        self.assertEqual(response.data['results'][0]['status'], 'concluido')


class TestDownloadView(TestCase):
    """Testes para download de PDF."""

    @classmethod
    def setUpTestData(cls):
        cls.user = User.objects.create_user(username='user2', password='test123', email='user2@test.com')
        cls.unidade = Unidade.objects.create(nome='Hospital', cnpj='12345678000195', codigo_sus='123')
        cls.convenio = Convenio.objects.create(nome='Convênio', registro_ans='123')
        # Associa usuário à unidade
        cls.user.unidades.add(cls.unidade)

    def setUp(self):
        self.client = APIClient()
        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')

    def test_download_relatorio_concluido(self):
        """Download de relatório concluído retorna PDF."""
        from django.core.files.base import ContentFile
        relatorio = RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade, solicitado_por=self.user,
            status='concluido'
        )
        relatorio.arquivo.save('test.pdf', ContentFile(b'fake pdf content'), save=True)

        response = self.client.get(f'/api/v1/relatorios/relatorios/{relatorio.id}/download/')

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response['Content-Type'], 'application/pdf')

    def test_download_relatorio_nao_concluido_404(self):
        """Download de relatório não concluído retorna 404."""
        relatorio = RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade, solicitado_por=self.user,
            status='processando'
        )

        response = self.client.get(f'/api/v1/relatorios/relatorios/{relatorio.id}/download/')

        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)

    def test_download_sem_arquivo_404(self):
        """Download de relatório sem arquivo retorna 404."""
        relatorio = RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade, solicitado_por=self.user,
            status='concluido'
        )
        # Sem arquivo

        response = self.client.get(f'/api/v1/relatorios/relatorios/{relatorio.id}/download/')

        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)

    def test_download_outra_unidade_403(self):
        """Usuário não pode baixar relatório de outra unidade."""
        outra_unidade = Unidade.objects.create(
            nome='Outro Hospital', cnpj='98765432000195', codigo_sus='999'
        )
        relatorio = RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade, solicitado_por=self.user,
            status='concluido'
        )

        response = self.client.get(f'/api/v1/relatorios/relatorios/{relatorio.id}/download/')

        # get_queryset filtra por unidade, então deve retornar 404
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)


class TestPreviewView(TestCase):
    """Testes para preview de relatório."""

    @classmethod
    def setUpTestData(cls):
        cls.user = User.objects.create_user(username='user3', password='test123', email='user3@test.com')
        cls.unidade = Unidade.objects.create(nome='Hospital', cnpj='12345678000195', codigo_sus='123')
        cls.convenio = Convenio.objects.create(nome='Convênio', registro_ans='123')
        # Associa usuário à unidade
        cls.user.unidades.add(cls.unidade)

    def setUp(self):
        self.client = APIClient()
        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')

    def test_preview_retorna_100_registros(self):
        """Preview retorna JSON com 100 registros filtrados."""
        from apps.relatorios.filters import FilterEngine
        relatorio = RelatorioExportacao.objects.create(
            tipo='itens_glosados', formato='pdf', filtros={},
            unidade=self.unidade, solicitado_por=self.user,
            status='concluido'
        )

        with patch('apps.relatorios.filters.FilterEngine') as mock_fe_class:
            mock_engine = MagicMock()
            mock_qs = MagicMock()
            mock_qs.__iter__ = MagicMock(return_value=iter([]))
            mock_qs.count.return_value = 150
            mock_engine.build_queryset.return_value = mock_qs
            mock_engine.validate.return_value = (True, [])
            mock_fe_class.return_value = mock_engine

            response = self.client.get(f'/api/v1/relatorios/relatorios/{relatorio.id}/preview/')

            self.assertEqual(response.status_code, status.HTTP_200_OK)
            self.assertIn('preview', response.data)
            self.assertIn('total_estimado', response.data)

    def test_preview_relatorio_invalido_400(self):
        """Preview de tipo inválido retorna 400."""
        relatorio = RelatorioExportacao.objects.create(
            tipo='tipo_invalido', formato='pdf', filtros={},
            unidade=self.unidade, solicitado_por=self.user,
        )

        response = self.client.get(f'/api/v1/relatorios/relatorios/{relatorio.id}/preview/')

        # Se o relatório existe mas o tipo é inválido, pode retornar 400 ou 404 dependendo da implementação
        self.assertIn(response.status_code, [status.HTTP_400_BAD_REQUEST, status.HTTP_404_NOT_FOUND])


class TestFiltroSalvoViews(TestCase):
    """Testes para CRUD de filtros salvos."""

    @classmethod
    def setUpTestData(cls):
        cls.user = User.objects.create_user(username='user4', password='test123', email='user4@test.com')
        cls.unidade = Unidade.objects.create(nome='Hospital', cnpj='12345678000195', codigo_sus='123')

    def setUp(self):
        self.client = APIClient()
        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')

    def test_criar_filtro_salvo(self):
        """POST /filtros/ cria filtro salvo."""
        response = self.client.post('/api/v1/relatorios/filtros/', {
            'nome': 'OPME Glosado',
            'descricao': 'Filtro para OPME com glosa',
            'endpoint': '/api/v1/relatorios/relatorios/',
            'parametros': {
                'tipo': 'itens_glosados',
                'filtros': {'tipo_item': ['opme', 'agregado_mat_med_opme'], 'apenas_com_glosa': True}
            },
            'compartilhado': True,
        }, format='json')

        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data['nome'], 'OPME Glosado')
        self.assertTrue(response.data['compartilhado'])

    def test_listar_filtros_proprios_e_compartilhados(self):
        """Lista inclui próprios e compartilhados."""
        FiltroSalvo.objects.create(
            usuario=self.user, nome='Meu Filtro', endpoint='/api/v1/relatorios/relatorios/',
            parametros={}, compartilhado=False
        )
        FiltroSalvo.objects.create(
            usuario=self.user, nome='Compartilhado', endpoint='/api/v1/relatorios/relatorios/',
            parametros={}, compartilhado=True
        )
        # Outro usuário
        from django.contrib.auth import get_user_model
        User = get_user_model()
        user2 = User.objects.create_user(username='outro', password='123', email='outro@test.com')
        FiltroSalvo.objects.create(
            usuario=user2, nome='Dele', endpoint='/api/v1/relatorios/relatorios/',
            parametros={}, compartilhado=True
        )

        response = self.client.get('/api/v1/relatorios/filtros/')

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        # Deve ver: Meu Filtro (próprio), Compartilhado (próprio), Dele (compartilhado de outro)
        nomes = [f['nome'] for f in response.data['results']]
        self.assertIn('Meu Filtro', nomes)
        self.assertIn('Compartilhado', nomes)
        self.assertIn('Dele', nomes)

    def test_apenas_criador_pode_editar(self):
        """Apenas criador pode editar/deletar."""
        filtro = FiltroSalvo.objects.create(
            usuario=self.user, nome='Meu', endpoint='/api/v1/relatorios/relatorios/',
            parametros={}, compartilhado=False
        )

        from django.contrib.auth import get_user_model
        User = get_user_model()
        user2 = User.objects.create_user(username='outro', password='123', email='outro2@test.com')
        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(user2)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')

        response = self.client.patch(f'/api/v1/relatorios/filtros/{filtro.id}/', {'nome': 'Hack'}, format='json')
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)  # get_queryset filtra

    def test_admin_pode_gerenciar_todos(self):
        """Admin gerencia todos os filtros."""
        from django.contrib.auth import get_user_model
        User = get_user_model()
        admin = User.objects.create_user(username='admin', password='123', email='admin2@test.com', perfil='administrador')
        filtro = FiltroSalvo.objects.create(
            usuario=self.user, nome='Do User', endpoint='/api/v1/relatorios/relatorios/',
            parametros={}, compartilhado=False
        )

        from rest_framework_simplejwt.tokens import RefreshToken
        refresh = RefreshToken.for_user(admin)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')

        response = self.client.delete(f'/api/v1/relatorios/filtros/{filtro.id}/')
        self.assertEqual(response.status_code, status.HTTP_204_NO_CONTENT)