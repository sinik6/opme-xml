from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import FiltroSalvoViewSet, RelatorioExportacaoViewSet

router = DefaultRouter()
router.register(r'relatorios', RelatorioExportacaoViewSet, basename='relatorio')
router.register(r'filtros', FiltroSalvoViewSet, basename='filtro-salvo')

urlpatterns = [
    path('', include(router.urls)),
]