from django.contrib import admin

from .models import FiltroSalvo, RelatorioExportacao


@admin.register(RelatorioExportacao)
class RelatorioExportacaoAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "tipo_label",
        "formato_label",
        "unidade",
        "status",
        "total_registros",
        "solicitado_por",
        "criado_em",
        "concluido_em",
    )
    list_filter = ("tipo", "formato", "status", "unidade", "criado_em")
    search_fields = ("solicitado_por__username", "unidade__nome")
    ordering = ("-criado_em",)
    list_select_related = ("unidade", "solicitado_por")
    date_hierarchy = "criado_em"
    readonly_fields = (
        "id",
        "tipo",
        "formato",
        "filtros",
        "unidade",
        "arquivo",
        "status",
        "erro_mensagem",
        "total_registros",
        "solicitado_por",
        "criado_em",
        "concluido_em",
    )

    @admin.display(description="Tipo", ordering="tipo")
    def tipo_label(self, obj: RelatorioExportacao) -> str:
        return obj.get_tipo_display()

    @admin.display(description="Formato", ordering="formato")
    def formato_label(self, obj: RelatorioExportacao) -> str:
        return obj.get_formato_display()

    fieldsets = (
        ("Identificação", {"fields": ("id", "tipo", "formato", "unidade", "solicitado_por")}),
        (
            "Filtros Aplicados",
            {
                "fields": ("filtros",),
                "classes": ("collapse",),
            },
        ),
        (
            "Resultado",
            {"fields": ("arquivo", "status", "erro_mensagem", "total_registros")},
        ),
        ("Timestamps", {"fields": ("criado_em", "concluido_em")}),
    )

    def has_add_permission(self, request) -> bool:
        return False

    def has_change_permission(self, request, obj=None) -> bool:
        return False


@admin.register(FiltroSalvo)
class FiltroSalvoAdmin(admin.ModelAdmin):
    list_display = ("id", "nome", "endpoint", "usuario", "compartilhado", "criado_em")
    list_filter = ("endpoint", "compartilhado", "criado_em")
    search_fields = ("nome", "descricao", "usuario__username")
    ordering = ("-criado_em",)
    list_select_related = ("usuario",)
    date_hierarchy = "criado_em"
    readonly_fields = ("id", "criado_em", "atualizado_em")
