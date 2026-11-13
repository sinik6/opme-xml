from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import (
    CatalogoItemViewSet,
    ClassificacaoAprendidaViewSet,
    RegraClassificacaoViewSet,
)

router = DefaultRouter()
router.register(r'itens', CatalogoItemViewSet, basename='catalogo-item')
router.register(r'regras', RegraClassificacaoViewSet, basename='regra-classificacao')
router.register('aprendidas', ClassificacaoAprendidaViewSet, basename='classificacao-aprendida')

urlpatterns = [
    path('', include(router.urls)),
]