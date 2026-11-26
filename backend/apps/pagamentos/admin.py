from django.contrib import admin

from .models import Pagamento, PrevisaoPagamento


@admin.register(Pagamento)
class PagamentoAdmin(admin.ModelAdmin):
    list_display = [
        "id",
        "conta",
        "conta_link",
        "data_pagamento",
        "valor_pago",
        "referencia_lote",
        "observacao",
        "criado_em",
    ]
    list_filter = ["conta__unidade", "conta__convenio", "data_pagamento", "criado_em"]
    search_fields = ["conta__numero_conta", "conta__numero_guia", "referencia_lote", "observacao"]
    ordering = ["-data_pagamento", "-criado_em"]
    list_select_related = ["conta", "conta__unidade", "conta__convenio"]
    date_hierarchy = "data_pagamento"
    readonly_fields = ["criado_em"]

    def conta_link(self, obj):
        from django.urls import reverse

        url = reverse("admin:contas_contamedica_change", args=[obj.conta.id])
        from django.utils.html import format_html

        return format_html('<a href="{}">{}</a>', url, obj.conta.numero_conta)

    conta_link.short_description = "Conta"
    conta_link.admin_order_field = "conta__numero_conta"


@admin.register(PrevisaoPagamento)
class PrevisaoPagamentoAdmin(admin.ModelAdmin):
    list_display = [
        "id",
        "conta",
        "conta_link",
        "data_prevista",
        "valor_previsto",
        "realizada",
        "descricao",
        "criado_em",
    ]
    list_filter = ["realizada", "conta__unidade", "conta__convenio", "data_prevista"]
    search_fields = ["conta__numero_conta", "descricao"]
    ordering = ["-data_prevista", "-criado_em"]
    list_select_related = ["conta", "conta__unidade", "conta__convenio"]
    date_hierarchy = "data_prevista"
    readonly_fields = ["criado_em"]

    def conta_link(self, obj):
        from django.urls import reverse

        url = reverse("admin:contas_contamedica_change", args=[obj.conta.id])
        from django.utils.html import format_html

        return format_html('<a href="{}">{}</a>', url, obj.conta.numero_conta)

    conta_link.short_description = "Conta"
    conta_link.admin_order_field = "conta__numero_conta"
