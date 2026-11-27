from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import (
    FiltroSalvoViewSet,
    RelatorioAnaliticoViewSet,
    RelatorioExportacaoViewSet,
)

router = DefaultRouter()
router.register(r'relatorios', RelatorioExportacaoViewSet, basename='relatorio')
router.register(r'filtros', FiltroSalvoViewSet, basename='filtro-salvo')

# Endpoints analíticos de BI (Feature 014) — prefixo /analiticos/
router_analiticos = DefaultRouter()
router_analiticos.register(
    r'analiticos', RelatorioAnaliticoViewSet, basename='relatorio-analitico'
)

urlpatterns = [
    path('', include(router.urls)),
    path('', include(router_analiticos.urls)),
]