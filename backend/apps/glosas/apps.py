from django.apps import AppConfig


class GlosasConfig(AppConfig):
    default_auto_field = "django.db.models.BigAutoField"
    name = "apps.glosas"
    verbose_name = "Gestão de Glosas"

    def ready(self):
        pass
