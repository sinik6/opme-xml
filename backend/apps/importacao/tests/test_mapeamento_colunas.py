import pytest
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken
from apps.importacao.models import MapeamentoColuna, TipoArquivo
from apps.unidades.models import Unidade, Convenio
from apps.accounts.models import Usuario

@pytest.fixture
def unidade_palmas(db):
    return Unidade.objects.create(
        nome="Kora Hub Norte — Hospital Palmas Medical",
        cnpj="11111111111111",
        codigo_sus="000002"
    )

@pytest.fixture
def convenio_teste(db):
    return Convenio.objects.create(
        nome="Convênio Teste",
        registro_ans="123456",
        tipo="operadora"
    )

@pytest.fixture
def usuario_teste(db):
    return Usuario.objects.create_user(
        username='testuser',
        email='test@test.com',
        password='testpass123',
        perfil='administrador'
    )

@pytest.fixture
def api_client(usuario_teste):
    client = APIClient()
    refresh = RefreshToken.for_user(usuario_teste)
    client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')
    return client

@pytest.mark.django_db
class TestMapeamentoColuna:
    
    def test_criar_mapeamento_valido(self, api_client, unidade_palmas):
        """AC-001: Criar mapeamento válido"""
        data = {
            'unidade': str(unidade_palmas.id),
            'tipo_arquivo': 'xlsx',
            'nome': 'Teste Mapeamento',
            'ativo': True,
            'mapeamento': {
                'Conta': 'conta',
                'Senha': 'senha',
                'Código Item': 'codigo_item',
                'Descrição': 'descricao',
                'Valor Processado Item': 'valor_total'
            }
        }
        response = api_client.post('/api/v1/importacoes/mapeamentos/', data, format='json')
        assert response.status_code == status.HTTP_201_CREATED
        assert response.data['ativo'] is True
        assert response.data['mapeamento']['Conta'] == 'conta'
    
    def test_mapeamento_campos_obrigatorios_faltando(self, api_client, unidade_palmas):
        """AC-006: Mapeamento deve ter campos obrigatórios"""
        data = {
            'unidade': str(unidade_palmas.id),
            'tipo_arquivo': 'xlsx',
            'nome': 'Teste Incompleto',
            'ativo': True,
            'mapeamento': {
                'Conta': 'conta',
                # faltando: senha, codigo_item, descricao, valor_total
            }
        }
        response = api_client.post('/api/v1/importacoes/mapeamentos/', data, format='json')
        assert response.status_code == status.HTTP_400_BAD_REQUEST
        assert 'mapeamento' in str(response.data).lower() or 'obrigatórios' in str(response.data).lower()
    
    def test_apenas_um_ativo_por_combinacao(self, api_client, unidade_palmas):
        """AC-002: Apenas um mapeamento ativo por combinação"""
        mapeamento_base = {
            'tipo_arquivo': 'xlsx',
            'mapeamento': {
                'Conta': 'conta',
                'Senha': 'senha',
                'Código Item': 'codigo_item',
                'Descrição': 'descricao',
                'Valor Processado Item': 'valor_total'
            }
        }
        
        # Primeiro mapeamento
        data1 = {**mapeamento_base, 'nome': 'Primeiro', 'ativo': True, 'unidade': str(unidade_palmas.id)}
        response1 = api_client.post('/api/v1/importacoes/mapeamentos/', data1, format='json')
        assert response1.status_code == status.HTTP_201_CREATED
        id1 = response1.data['id']
        
        # Segundo mapeamento mesma combinação
        data2 = {**mapeamento_base, 'nome': 'Segundo', 'ativo': True, 'unidade': str(unidade_palmas.id)}
        response2 = api_client.post('/api/v1/importacoes/mapeamentos/', data2, format='json')
        assert response2.status_code == status.HTTP_201_CREATED
        id2 = response2.data['id']
        
        # Primeiro deve ter sido desativado
        from apps.importacao.models import MapeamentoColuna
        m1 = MapeamentoColuna.objects.get(id=id1)
        m2 = MapeamentoColuna.objects.get(id=id2)
        assert m1.ativo is False
        assert m2.ativo is True
    
    def test_ativar_desativa_anterior(self, api_client, unidade_palmas):
        """AC-002: Ativar um desativa o anterior"""
        from apps.importacao.models import MapeamentoColuna
        
        # Cria dois inativos
        m1 = MapeamentoColuna.objects.create(
            unidade_id=unidade_palmas.id,
            tipo_arquivo='xlsx',
            nome='Inativo 1',
            ativo=False,
            mapeamento={'Conta': 'conta', 'Senha': 'senha', 'Código Item': 'codigo_item', 'Descrição': 'descricao', 'Valor Processado Item': 'valor_total'}
        )
        m2 = MapeamentoColuna.objects.create(
            unidade_id=unidade_palmas.id,
            tipo_arquivo='xlsx',
            nome='Inativo 2',
            ativo=False,
            mapeamento={'Conta': 'conta', 'Senha': 'senha', 'Código Item': 'codigo_item', 'Descrição': 'descricao', 'Valor Processado Item': 'valor_total'}
        )
        
        # Ativa o m1 via PATCH
        response = api_client.patch(f'/api/v1/importacoes/mapeamentos/{m1.id}/', {'ativo': True}, format='json')
        assert response.status_code == status.HTTP_200_OK
        assert response.data['ativo'] is True
        
        # m2 deve continuar inativo
        m1.refresh_from_db()
        m2.refresh_from_db()
        assert m1.ativo is True
        assert m2.ativo is False
    
    def test_detectar_mapeamento_existente(self, api_client, unidade_palmas):
        """AC-003: Detectar retorna existente se já existe ativo"""
        from apps.importacao.models import MapeamentoColuna
        
        MapeamentoColuna.objects.create(
            unidade_id=unidade_palmas.id,
            tipo_arquivo='xlsx',
            nome='Existente',
            ativo=True,
            mapeamento={'Conta': 'conta', 'Senha': 'senha', 'Código Item': 'codigo_item', 'Descrição': 'descricao', 'Valor Processado Item': 'valor_total'}
        )
        
        response = api_client.post('/api/v1/importacoes/mapeamentos/detectar/', {
            'headers': ['Conta', 'Senha', 'Código Item', 'Descrição', 'Valor Processado Item'],
            'tipo_arquivo': 'xlsx',
            'unidade_id': str(unidade_palmas.id)
        }, format='json')
        
        assert response.status_code == 200
        assert response.data['existe'] is True
        assert response.data['nome'] == 'Existente'
        assert 'mapeamento' in response.data
    
    def test_detectar_automatico_novo(self, api_client, unidade_palmas):
        """AC-003: Detectar automático para headers novos"""
        response = api_client.post('/api/v1/importacoes/mapeamentos/detectar/', {
            'headers': ['Conta', 'Senha', 'Código Item', 'Descrição', 'Valor Processado Item', 'Quantidade', 'Valor Liberado Item'],
            'tipo_arquivo': 'xlsx',
            'unidade_id': str(unidade_palmas.id)
        }, format='json')
        
        assert response.status_code == 200
        assert response.data['existe'] is False
        assert 'mapeamento_sugerido' in response.data
        assert 'score' in response.data
        assert 'headers_nao_mapeados' in response.data
        assert 'campos_obrigatorios_faltando' in response.data
        
        # Verifica se mapeou os campos principais
        sug = response.data['mapeamento_sugerido']
        assert 'Conta' in sug
        assert 'Senha' in sug
        assert sug['Conta'] == 'conta'
        assert sug['Senha'] == 'senha'
    
    def test_fallback_convenio_null(self, api_client, unidade_palmas, convenio_teste):
        """AC-005: Mapeamento sem convênio serve como fallback"""
        from apps.importacao.models import MapeamentoColuna
        
        # Cria mapeamento sem convênio (fallback)
        MapeamentoColuna.objects.create(
            unidade_id=unidade_palmas.id,
            convenio=None,
            tipo_arquivo='xlsx',
            nome='Fallback Sem Convênio',
            ativo=True,
            mapeamento={'Conta': 'conta', 'Senha': 'senha', 'Código Item': 'codigo_item', 'Descrição': 'descricao', 'Valor Processado Item': 'valor_total'}
        )
        
        # Busca com convênio específico - deve cair no fallback
        response = api_client.post('/api/v1/importacoes/mapeamentos/detectar/', {
            'headers': ['Conta', 'Senha', 'Código Item', 'Descrição', 'Valor Processado Item'],
            'tipo_arquivo': 'xlsx',
            'unidade_id': str(unidade_palmas.id),
            'convenio_id': '99999999-9999-9999-9999-999999999999'  # convênio inexistente
        }, format='json')
        
        # Deve encontrar o fallback (sem convênio)
        assert response.status_code == 200
        assert response.data['existe'] is True
        assert response.data['nome'] == 'Fallback Sem Convênio'
    
    def test_mapeamento_com_convenio_especifico(self, api_client, unidade_palmas, convenio_teste):
        """Mapeamento com convênio específico tem prioridade sobre fallback"""
        from apps.importacao.models import MapeamentoColuna
        
        # Fallback sem convênio
        MapeamentoColuna.objects.create(
            unidade_id=unidade_palmas.id,
            convenio=None,
            tipo_arquivo='xlsx',
            nome='Fallback',
            ativo=True,
            mapeamento={'Conta': 'conta', 'Senha': 'senha', 'Código Item': 'codigo_item', 'Descrição': 'descricao', 'Valor Processado Item': 'valor_total'}
        )
        
        # Específico para convênio
        MapeamentoColuna.objects.create(
            unidade_id=unidade_palmas.id,
            convenio=convenio_teste,
            tipo_arquivo='xlsx',
            nome='Específico Convênio',
            ativo=True,
            mapeamento={'Conta': 'conta', 'Senha': 'senha', 'Código Item': 'codigo_item', 'Descrição': 'descricao', 'Valor Processado Item': 'valor_total'}
        )
        
        # Busca com convênio específico - deve achar o específico
        response = api_client.post('/api/v1/importacoes/mapeamentos/detectar/', {
            'headers': ['Conta', 'Senha', 'Código Item', 'Descrição', 'Valor Processado Item'],
            'tipo_arquivo': 'xlsx',
            'unidade_id': str(unidade_palmas.id),
            'convenio_id': str(convenio_teste.id)
        }, format='json')
        
        assert response.status_code == 200
        assert response.data['existe'] is True
        assert response.data['nome'] == 'Específico Convênio'