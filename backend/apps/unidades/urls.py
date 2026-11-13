from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import ConvenioViewSet, UnidadeViewSet

router = DefaultRouter()
router.register(r'unidades', UnidadeViewSet, basename='unidade')
router.register(r'convenios', ConvenioViewSet, basename='convenio')

urlpatterns = [
    path('', include(router.urls)),
]