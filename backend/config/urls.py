from django.conf import settings
from django.conf.urls.static import static
from django.contrib import admin
from django.urls import include, path
from drf_spectacular.views import (
    SpectacularAPIView,
    SpectacularRedocView,
    SpectacularSwaggerView,
)

urlpatterns = [
    path('admin/', admin.site.urls),
    path('api/v1/auth/', include('apps.accounts.urls')),
    path('api/v1/unidades/', include('apps.unidades.urls')),
    path('api/v1/importacoes/', include('apps.importacao.urls')),
    path('api/v1/contas/', include('apps.contas.urls')),
    path('api/v1/glosas/', include('apps.glosas.urls')),
    path('api/v1/pagamentos/', include('apps.pagamentos.urls')),
    path('api/v1/catalogo/', include('apps.catalogo.urls')),
    path('api/v1/busca/', include('apps.busca.urls')),
    path('api/v1/relatorios/', include('apps.relatorios.urls')),
    # OpenAPI Schema
    path('api/schema/', SpectacularAPIView.as_view(), name='schema'),
    path('api/docs/', SpectacularSwaggerView.as_view(url_name='schema'), name='swagger-ui'),
    path('api/redoc/', SpectacularRedocView.as_view(url_name='schema'), name='redoc'),
]

if settings.DEBUG:
    urlpatterns += static(settings.MEDIA_URL, document_root=settings.MEDIA_ROOT)
    urlpatterns += static(settings.STATIC_URL, document_root=settings.STATIC_ROOT)
    import debug_toolbar
    urlpatterns += [path('__debug__/', include(debug_toolbar.urls))]