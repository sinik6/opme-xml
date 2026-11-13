import re

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'r') as f:
    content = f.read()

# Replace the test_importacao_duplicidade_hash function
old = '''def test_importacao_duplicidade_hash(self, unidade_palmas, usuario_teste):
        from apps.importacao.views import ImportacaoUploadView
        from rest_framework.test import APIRequestFactory
        from rest_framework_simplejwt.tokens import RefreshToken
        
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
        assert 'importacao_id' in response2.data['error']['details']'''

new = '''def test_importacao_duplicidade_hash(self, unidade_palmas, usuario_teste):
        from rest_framework.test import APIClient
        from rest_framework_simplejwt.tokens import RefreshToken
        
        with open(FIXTURE_PATH, 'rb') as f:
            content = f.read()
        
        # Primeira importação via APIClient
        client = APIClient()
        refresh = RefreshToken.for_user(usuario_teste)
        client.credentials(HTTP_AUTHORIZATION=f'Bearer {refresh.access_token}')
        
        file_obj = SimpleUploadedFile('test.xlsx', content, content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
        response1 = client.post('/api/v1/importacoes/upload/', {
            'file': file_obj,
            'unidade_id': str(unidade_palmas.id),
        }, format='multipart')
        
        assert response1.status_code == 202
        
        # Segunda importação mesmo arquivo - deve retornar 409
        file_obj2 = SimpleUploadedFile('test.xlsx', content, content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
        response2 = client.post('/api/v1/importacoes/upload/', {
            'file': file_obj2,
            'unidade_id': str(unidade_palmas.id),
        }, format='multipart')
        
        # Debug: print response
        if response2.status_code != 409:
            print(f"Response status: {response2.status_code}")
            print(f"Response data: {response2.data}")
        
        assert response2.status_code == 409
        assert 'importacao_id' in response2.data['error']['details']'''

content = content.replace(old, new)

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'w') as f:
    f.write(content)
print('Done')