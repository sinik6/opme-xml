from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import PagamentoViewSet, PrevisaoPagamentoViewSet

router = DefaultRouter()
router.register(r"", PagamentoViewSet, basename="pagamento")
router.register(r"previsoes", PrevisaoPagamentoViewSet, basename="previsao-pagamento")

urlpatterns = [
    path("", include(router.urls)),
]
