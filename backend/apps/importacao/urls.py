from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import ImportacaoUploadView, ImportacaoViewSet, MapeamentoColunaViewSet

urlpatterns = [
    path('upload/', ImportacaoUploadView.as_view({'post': 'create'}), name='importacao-upload'),
    # Importacao manual routes to avoid conflict with mapeamentos
    path('', ImportacaoViewSet.as_view({'get': 'list', 'post': 'create'}), name='importacao-list'),
    path('<uuid:pk>/', ImportacaoViewSet.as_view({'get': 'retrieve', 'put': 'update', 'patch': 'partial_update', 'delete': 'destroy'}), name='importacao-detail'),
    path('<uuid:pk>/conferencia/', ImportacaoViewSet.as_view({'get': 'conferencia'}), name='importacao-conferencia'),
    path('<uuid:pk>/erros/', ImportacaoViewSet.as_view({'get': 'erros'}), name='importacao-erros'),
    # Mapeamentos manual routes (avoid router root view conflict)
    path('mapeamentos/', MapeamentoColunaViewSet.as_view({'get': 'list', 'post': 'create'}), name='mapeamento-list'),
    path('mapeamentos/detectar/', MapeamentoColunaViewSet.as_view({'post': 'detectar'}), name='mapeamento-detectar'),
    path('mapeamentos/<uuid:pk>/', MapeamentoColunaViewSet.as_view({'get': 'retrieve', 'put': 'update', 'patch': 'partial_update', 'delete': 'destroy'}), name='mapeamento-detail'),
]