from django.contrib import admin
from django.urls import reverse
from django.utils.html import format_html

from .models import Glosa, MotivoGlosa


@admin.register(MotivoGlosa)
class MotivoGlosaAdmin(admin.ModelAdmin):
    list_display = ("codigo", "descricao", "categoria", "ativo")
    list_filter = ("categoria", "ativo")
    search_fields = ("codigo", "descricao")
    ordering = ("codigo",)
    list_editable = ("ativo",)
    readonly_fields = ("id", "criado_em", "atualizado_em")


@admin.register(Glosa)
class GlosaAdmin(admin.ModelAdmin):
    """
    Glosa read-only - sem campos de ação (justificativa, recurso, anexos).
    Apenas para consulta e relatórios (INV-01).
    """
    list_display = (
        "id",
        "item",
        "conta_link",
        "motivo",
        "status",
        "valor_glosado",
        "valor_recuperado",
        "glosa_liquida",
        "data_glosa",
        "criado_em",
    )
    list_filter = (
        "status",
        "motivo__categoria",
        "motivo",
        "item__conta__unidade",
        "item__conta__convenio",
        "data_glosa",
        "criado_em",
    )
    search_fields = (
        "motivo__codigo",
        "motivo__descricao",
        "item__codigo_item",
        "item__descricao",
        "item__conta__numero_conta",
    )
    ordering = ("-data_glosa", "-criado_em")
    list_select_related = (
        "motivo",
        "conta",
        "item",
        "item__conta",
        "item__conta__unidade",
        "item__conta__convenio",
    )
    date_hierarchy = "data_glosa"
    readonly_fields = ("id", "glosa_liquida", "criado_em", "atualizado_em")

    fieldsets = (
        ("Identificação", {"fields": ("id", "conta", "item", "motivo", "data_glosa")}),
        ("Valores", {"fields": ("valor_glosado", "valor_recuperado", "glosa_liquida")}),
        ("Status", {"fields": ("status",)}),
        (
            "Auditoria",
            {
                "fields": ("criado_em", "atualizado_em"),
                "classes": ("collapse",),
            },
        ),
    )

    @admin.display(description="Conta", ordering="item__conta__numero_conta")
    def conta_link(self, obj: Glosa):
        conta = obj.conta or (obj.item.conta if obj.item_id else None)
        if conta is None:
            return "-"
        url = reverse("admin:contas_contamedica_change", args=[conta.id])
        return format_html('<a href="{}">{}</a>', url, conta.numero_conta)

    def has_add_permission(self, request):
        """Glosa é read-only - não permite criação manual (INV-01)."""
        return False

    def has_change_permission(self, request, obj=None):
        """Glosa é read-only - não permite edição manual (INV-01)."""
        return False

    def has_delete_permission(self, request, obj=None):
        """Não permite exclusão de glosas."""
        return False