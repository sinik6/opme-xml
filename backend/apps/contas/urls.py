from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import ContaMedicaViewSet, ItemContaViewSet, ProcedimentoViewSet

router = DefaultRouter()
router.register(r'', ContaMedicaViewSet, basename='conta')
router.register(r'procedimentos', ProcedimentoViewSet, basename='procedimento')
router.register(r'itens', ItemContaViewSet, basename='item-conta')

urlpatterns = [
    path('', include(router.urls)),
]