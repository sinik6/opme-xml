from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import (
    CatalogoItemViewSet,
    CatalogoOPMEViewSet,
    ClassificacaoAprendidaViewSet,
    ClassificacaoRevisaoViewSet,
    RegraClassificacaoViewSet,
)

router = DefaultRouter()
router.register(r"itens", CatalogoItemViewSet, basename="catalogo-item")
router.register(r"opme", CatalogoOPMEViewSet, basename="catalogo-opme")
router.register(r"regras", RegraClassificacaoViewSet, basename="regra-classificacao")
router.register(r"aprendidas", ClassificacaoAprendidaViewSet, basename="classificacao-aprendida")
router.register(r"revisao", ClassificacaoRevisaoViewSet, basename="classificacao-revisao")

urlpatterns = [
    path("", include(router.urls)),
]
