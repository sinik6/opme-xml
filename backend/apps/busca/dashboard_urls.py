from django.urls import path

from .dashboard import DashboardResumoView

urlpatterns = [
    path("resumo/", DashboardResumoView.as_view(), name="dashboard-resumo"),
    path("", DashboardResumoView.as_view(), name="dashboard-root"),
]
