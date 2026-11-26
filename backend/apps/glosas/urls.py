from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import GlosaViewSet, MotivoGlosaViewSet

router = DefaultRouter()
router.register(r"", GlosaViewSet, basename="glosa")
router.register(r"motivos", MotivoGlosaViewSet, basename="motivo-glosa")

urlpatterns = [
    path("", include(router.urls)),
]
