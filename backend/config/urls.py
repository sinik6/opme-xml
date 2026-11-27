import importlib
import importlib.util

from django.conf import settings
from django.conf.urls.static import static
from django.contrib import admin
from django.http import Http404
from django.urls import URLResolver, include, path
from django.urls.resolvers import RegexPattern
from drf_spectacular.views import (
    SpectacularAPIView,
    SpectacularRedocView,
    SpectacularSwaggerView,
)

from apps.accounts.forms import AdminAuthenticationForm
from config.media_views import BlockPublicMediaView, HealthCheckView, ProtectedMediaView

# Configure admin to use custom login form for email-based authentication
admin.site.login_form = AdminAuthenticationForm


def _lazy_dashboard_dispatch(request, subpath: str = ""):
    """Fallback tardio caso `apps.busca.dashboard_urls` seja criado após o import inicial."""
    if importlib.util.find_spec("apps.busca.dashboard_urls") is None:
        raise Http404("Módulo de dashboard indisponível.")
    mod = importlib.import_module("apps.busca.dashboard_urls")
    resolver = URLResolver(RegexPattern(r"^"), mod.urlpatterns)
    match = resolver.resolve(subpath)
    return match.func(request, *match.args, **match.kwargs)


urlpatterns = [
    path("admin/", admin.site.urls),
    path("health/", HealthCheckView.as_view(), name="health-root"),
    path("api/v1/health/", HealthCheckView.as_view(), name="health-api"),
    path(
        "api/v1/media/<path:file_path>",
        ProtectedMediaView.as_view(),
        name="protected-media",
    ),
    path("media/<path:file_path>", BlockPublicMediaView.as_view(), name="block-public-media"),
    path("api/v1/auth/", include("apps.accounts.urls")),
    path("api/v1/unidades/", include("apps.unidades.urls")),
    path("api/v1/importacoes/", include("apps.importacao.urls")),
    path("api/v1/contas/", include("apps.contas.urls")),
    path("api/v1/glosas/", include("apps.glosas.urls")),
    path("api/v1/recebimentos/", include("apps.pagamentos.urls")),
    path("api/v1/catalogo/", include("apps.catalogo.urls")),
    path("api/v1/busca/", include("apps.busca.urls")),
    path("api/v1/relatorios/", include("apps.relatorios.urls")),
    # OpenAPI Schema
    path("api/schema/", SpectacularAPIView.as_view(), name="schema"),
    path("api/docs/", SpectacularSwaggerView.as_view(url_name="schema"), name="swagger-ui"),
    path("api/redoc/", SpectacularRedocView.as_view(url_name="schema"), name="redoc"),
]

if importlib.util.find_spec("apps.busca.dashboard_urls") is not None:
    urlpatterns.append(path("api/v1/dashboard/", include("apps.busca.dashboard_urls")))
else:
    urlpatterns.extend(
        [
            path("api/v1/dashboard/", _lazy_dashboard_dispatch),
            path("api/v1/dashboard/<path:subpath>", _lazy_dashboard_dispatch),
        ]
    )

if settings.DEBUG:
    urlpatterns += static(settings.STATIC_URL, document_root=settings.STATIC_ROOT)
    if "debug_toolbar" in settings.INSTALLED_APPS:
        import debug_toolbar

        urlpatterns += [path("__debug__/", include(debug_toolbar.urls))]
