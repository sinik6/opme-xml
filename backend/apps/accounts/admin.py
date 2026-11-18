from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin

from .models import Usuario


@admin.register(Usuario)
class UsuarioAdmin(BaseUserAdmin):
    list_display = (
        "id",
        "username",
        "email",
        "first_name",
        "last_name",
        "perfil",
        "ativo",
        "is_active",
        "is_staff",
        "criado_em",
    )
    list_filter = (
        "perfil",
        "ativo",
        "is_active",
        "is_staff",
        "is_superuser",
        "unidades",
        "criado_em",
    )
    search_fields = ("username", "email", "first_name", "last_name", "telefone")
    ordering = ("-criado_em",)
    filter_horizontal = ("unidades", "groups", "user_permissions")
    readonly_fields = ("id", "criado_em", "atualizado_em", "last_login", "date_joined")

    fieldsets = (
        (None, {"fields": ("id", "username", "password")}),
        (
            "Informações Pessoais",
            {"fields": ("first_name", "last_name", "email", "telefone")},
        ),
        (
            "Permissões",
            {
                "fields": (
                    "perfil",
                    "ativo",
                    "is_active",
                    "is_staff",
                    "is_superuser",
                    "groups",
                    "user_permissions",
                )
            },
        ),
        ("Unidades", {"fields": ("unidades",)}),
        (
            "Datas Importantes",
            {
                "fields": ("last_login", "date_joined", "criado_em", "atualizado_em"),
                "classes": ("collapse",),
            },
        ),
    )

    add_fieldsets = (
        (
            None,
            {
                "classes": ("wide",),
                "fields": (
                    "username",
                    "email",
                    "password1",
                    "password2",
                    "perfil",
                    "unidades",
                ),
            },
        ),
    )
