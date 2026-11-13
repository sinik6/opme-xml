from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import BuscaViewSet, SinonimoBuscaViewSet

router = DefaultRouter()
router.register(r'sinonimos', SinonimoBuscaViewSet, basename='sinonimo-busca')

urlpatterns = [
    path('', BuscaViewSet.as_view({'get': 'itens'}), name='busca-itens'),
    path('', include(router.urls)),
]