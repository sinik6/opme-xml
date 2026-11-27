from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import RecebimentoConvenioViewSet

router = DefaultRouter()
router.register(r"", RecebimentoConvenioViewSet, basename="recebimento-convenio")

urlpatterns = [
    path("", include(router.urls)),
]