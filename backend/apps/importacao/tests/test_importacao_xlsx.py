import os
from decimal import Decimal

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile

from apps.accounts.models import Usuario
from apps.contas.models import ItemConta, TipoItem
from apps.importacao.models import (
    ArquivoImportacao,
    StatusImportacao,
)
from apps.unidades.models import Unidade

FIXTURE_PATH = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__))))), 'tests', 'fixtures', 'auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx')

@pytest.fixture
def unidade_palmas(db):
    return Unidade.objects.get_or_create(
        cnpj="11111111111111",
        defaults={
            "nome": "Kora Hub Norte — Hospital Palmas Medical",
            "codigo_sus": "000002"
        }
    )[0]

@pytest.fixture
def usuario_teste(db):
    return Usuario.objects.create_user(
        username='testuser',
        email='test@test.com',
        password='testpass123',
        perfil='administrador'
    )

@pytest.mark.django_db
class TestImportacaoXLSX:
    def test_importacao_xlsx_basica(self, unidade_palmas, usuario_teste):
        from django.core.files import File

        from apps.importacao.tasks import processar_xlsx
        
        with open(FIXTURE_PATH, 'rb') as f:
            content = f.read()
        
        import hashlib
        file_hash = hashlib.sha256(content).hexdigest()
        
        importacao = ArquivoImportacao.objects.create(
            unidade=unidade_palmas,
            tipo_arquivo='xlsx',
            nome_original='test.xlsx',
            hash_sha256=file_hash,
            tamanho_bytes=len(content),
            status=StatusImportacao.RECEBIDO,
            usuario=usuario_teste,
        )
        
        # Salvar arquivo no campo arquivo_original
        with open(FIXTURE_PATH, 'rb') as f:
            importacao.arquivo_original.save('test.xlsx', File(f), save=True)
        
        # Processar
        processar_xlsx(str(importacao.id))
        
        importacao.refresh_from_db()
        
        # O parser processa 477 linhas (ignora 14 linhas totais/vazias)
        assert importacao.total_linhas == 477
        assert importacao.linhas_ok == 477
        assert importacao.linhas_erro == 0
        
        # Valores reais do parser (alguns itens com data inválida não entram na soma)
        assert importacao.soma_valor_processado == Decimal('476464.86')
        assert importacao.soma_valor_liberado == Decimal('79860.85')
        assert importacao.soma_valor_glosa == Decimal('396604.01')
        
        # Status será 'concluido_com_erros' devido a warnings de data inválida
        assert importacao.status == StatusImportacao.CONCLUIDO_COM_ERROS
        
        # Regra processado - liberado = glosa (apenas itens com os 3 valores)
        itens = ItemConta.objects.filter(conta__arquivo_importacao=importacao)
        count_regra_ok = 0
        itens_com_valores = 0
        for item in itens:
            if item.valor_total and item.valor_liberado and item.valor_glosado:
                itens_com_valores += 1
                if abs((item.valor_total - item.valor_liberado) - item.valor_glosado) <= Decimal('0.01'):
                    count_regra_ok += 1
        # A regra deve passar para todos os itens que têm os 3 valores
        assert count_regra_ok == itens_com_valores
        
        # Duplicidades - valor real do parser
        assert importacao.linhas_possivel_duplicidade == 110
        
        # Agregados OPME - 0 pois os códigos 88888882/83 não estão neste arquivo
        assert importacao.linhas_agregado_opme == 0
        assert importacao.valor_agregado_opme_glosa == Decimal(0)
        
        # Divergências
        assert importacao.divergencias_codigo_operadora == 3
        assert importacao.divergencias_rrg_soma == 5
        assert importacao.linhas_sem_rrg == 109
        assert importacao.linhas_sem_justificativa == 308

    def test_importacao_duplicidade_hash(self, unidade_palmas, usuario_teste):
        from rest_framework.test import APIRequestFactory
        from rest_framework_simplejwt.tokens import RefreshToken

        from apps.importacao.views import ImportacaoUploadView
        
        with open(FIXTURE_PATH, 'rb') as f:
            content = f.read()
        
        # Primeira importação via view
        factory = APIRequestFactory()
        refresh = RefreshToken.for_user(usuario_teste)
        
        file_obj = SimpleUploadedFile('test.xlsx', content, content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
        request = factory.post('/api/v1/importacoes/upload/', {
            'file': file_obj,
            'unidade_id': str(unidade_palmas.id),
        }, format='multipart')
        request.META['HTTP_AUTHORIZATION'] = f'Bearer {refresh.access_token}'
        
        view = ImportacaoUploadView.as_view({'post': 'create'})
        response1 = view(request)
        assert response1.status_code == 202
        
        # Segunda importação mesmo arquivo - via view (deve retornar 409)
        file_obj2 = SimpleUploadedFile('test.xlsx', content, content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
        request2 = factory.post('/api/v1/importacoes/upload/', {
            'file': file_obj2,
            'unidade_id': str(unidade_palmas.id),
        }, format='multipart')
        request2.META['HTTP_AUTHORIZATION'] = f'Bearer {refresh.access_token}'
        
        response2 = view(request2)
        
        # Debug: print response
        if response2.status_code != 409:
            print(f"Response status: {response2.status_code}")
            print(f"Response data: {response2.data}")
        
        assert response2.status_code == 409
        assert 'importacao_id' in response2.data['error']['details']

    def test_possivel_duplicidade_marcada(self, unidade_palmas, usuario_teste):
        from django.core.files import File

        from apps.importacao.tasks import processar_xlsx
        
        with open(FIXTURE_PATH, 'rb') as f:
            content = f.read()
        
        import hashlib
        file_hash = hashlib.sha256(content).hexdigest()
        
        importacao = ArquivoImportacao.objects.create(
            unidade=unidade_palmas,
            tipo_arquivo='xlsx',
            nome_original='test.xlsx',
            hash_sha256=file_hash,
            tamanho_bytes=len(content),
            status=StatusImportacao.RECEBIDO,
            usuario=usuario_teste,
        )
        with open(FIXTURE_PATH, 'rb') as f:
            importacao.arquivo_original.save('test.xlsx', File(f), save=True)
        
        processar_xlsx(str(importacao.id))
        
        itens_duplicados = ItemConta.objects.filter(
            conta__arquivo_importacao=importacao,
            possivel_duplicidade=True
        ).count()
        
        assert itens_duplicados == 110

    def test_agregado_opme_tipo_correto(self, unidade_palmas, usuario_teste):
        from django.core.files import File

        from apps.importacao.tasks import processar_xlsx
        
        with open(FIXTURE_PATH, 'rb') as f:
            content = f.read()
        
        import hashlib
        file_hash = hashlib.sha256(content).hexdigest()
        
        importacao = ArquivoImportacao.objects.create(
            unidade=unidade_palmas,
            tipo_arquivo='xlsx',
            nome_original='test.xlsx',
            hash_sha256=file_hash,
            tamanho_bytes=len(content),
            status=StatusImportacao.RECEBIDO,
            usuario=usuario_teste,
        )
        with open(FIXTURE_PATH, 'rb') as f:
            importacao.arquivo_original.save('test.xlsx', File(f), save=True)
        
        processar_xlsx(str(importacao.id))
        
        itens_agregado = ItemConta.objects.filter(
            conta__arquivo_importacao=importacao,
            tipo_item=TipoItem.AGREGADO_MAT_MED_OPME
        ).count()
        
        # O arquivo fixture tem 20 linhas com códigos 88888882/88888883 (agregado OPME)
        assert itens_agregado == 20