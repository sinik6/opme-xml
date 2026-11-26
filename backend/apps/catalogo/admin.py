from django.contrib import admin

from .models import (
    CatalogoItem,
    CatalogoOPME,
    ClassificacaoAprendida,
    ClassificacaoRevisao,
    RegraClassificacao,
)


@admin.register(CatalogoItem)
class CatalogoItemAdmin(admin.ModelAdmin):
    list_display = [
        "id",
        "codigo",
        "descricao_padrao",
        "tipo_item",
        "eh_opme",
        "registro_anvisa",
        "fabricante",
        "ativo",
        "criado_em",
    ]
    list_filter = ["tipo_item", "eh_opme", "ativo", "fabricante"]
    search_fields = ["codigo", "descricao_padrao", "registro_anvisa", "fabricante"]
    ordering = ["codigo"]
    list_editable = ["ativo"]
    readonly_fields = ["criado_em", "atualizado_em", "descricao_normalizada"]

    fieldsets = (
        ("Identificação", {"fields": ("codigo", "descricao_padrao", "tipo_item", "eh_opme")}),
        ("Detalhes Regulatórios", {"fields": ("registro_anvisa", "fabricante")}),
        ("Sinônimos", {"fields": ("sinonimos",), "classes": ("collapse",)}),
        ("Status", {"fields": ("ativo",)}),
        (
            "Auditoria",
            {
                "fields": ("criado_em", "atualizado_em", "descricao_normalizada"),
                "classes": ("collapse",),
            },
        ),
    )


@admin.register(CatalogoOPME)
class CatalogoOPMEAdmin(admin.ModelAdmin):
    list_display = [
        "id",
        "codigo_tuss",
        "descricao",
        "tipo",
        "ativo",
        "vigencia_inicio",
        "vigencia_fim",
        "criado_em",
    ]
    list_filter = ["tipo", "ativo", "vigencia_inicio", "vigencia_fim"]
    search_fields = ["codigo_tuss", "descricao"]
    ordering = ["codigo_tuss"]
    list_editable = ["ativo"]
    readonly_fields = ["criado_em", "atualizado_em"]

    fieldsets = (
        ("Identificação", {"fields": ("codigo_tuss", "descricao", "tipo")}),
        ("Palavras-chave / Regex", {"fields": ("palavras_chave",), "classes": ("collapse",)}),
        ("Embedding", {"fields": ("embedding",), "classes": ("collapse",)}),
        ("Vigência", {"fields": ("vigencia_inicio", "vigencia_fim", "ativo")}),
        ("Auditoria", {"fields": ("criado_em", "atualizado_em"), "classes": ("collapse",)}),
    )


@admin.register(RegraClassificacao)
class RegraClassificacaoAdmin(admin.ModelAdmin):
    list_display = [
        "id",
        "tipo_regra",
        "padrao",
        "tipo_resultado",
        "prioridade",
        "ativo",
        "criado_em",
    ]
    list_filter = ["tipo_regra", "tipo_resultado", "ativo"]
    search_fields = ["padrao", "tipo_resultado", "descricao"]
    ordering = ["-prioridade", "tipo_regra"]
    list_editable = ["ativo", "prioridade"]
    readonly_fields = ["criado_em", "atualizado_em"]

    fieldsets = (
        ("Regra", {"fields": ("tipo_regra", "padrao", "tipo_resultado", "prioridade")}),
        ("Status", {"fields": ("ativo",)}),
        ("Descrição", {"fields": ("descricao",)}),
        ("Auditoria", {"fields": ("criado_em", "atualizado_em"), "classes": ("collapse",)}),
    )


@admin.register(ClassificacaoAprendida)
class ClassificacaoAprendidaAdmin(admin.ModelAdmin):
    list_display = [
        "id",
        "codigo_item",
        "descricao_normalizada",
        "tipo_item",
        "origem",
        "contador_usos",
        "criado_em",
    ]
    list_filter = ["origem", "tipo_item", "criado_em"]
    search_fields = ["codigo_item", "descricao_normalizada"]
    ordering = ["-contador_usos", "-criado_em"]
    readonly_fields = ["criado_em", "atualizado_em"]


@admin.register(ClassificacaoRevisao)
class ClassificacaoRevisaoAdmin(admin.ModelAdmin):
    list_display = [
        "id",
        "codigo_item",
        "tipo_sugerido",
        "tipo_confirmado",
        "score_final",
        "classificacao_origem",
        "status",
        "usuario_revisor",
        "criado_em",
    ]
    list_filter = ["status", "tipo_sugerido", "classificacao_origem", "criado_em"]
    search_fields = ["codigo_item", "descricao"]
    ordering = ["-criado_em"]
    readonly_fields = [
        "item_conta",
        "codigo_item",
        "descricao",
        "codigo_tabela",
        "catalogo_match",
        "regex_matches",
        "similaridade_score",
        "similaridade_top3",
        "score_final",
        "tipo_sugerido",
        "criado_em",
        "atualizado_em",
    ]
    list_select_related = ["item_conta", "catalogo_match", "usuario_revisor"]
    date_hierarchy = "criado_em"

    fieldsets = (
        ("Item", {"fields": ("item_conta", "codigo_item", "descricao", "codigo_tabela")}),
        (
            "Evidências",
            {
                "fields": (
                    "catalogo_match",
                    "regex_matches",
                    "similaridade_score",
                    "similaridade_top3",
                    "score_final",
                    "tipo_sugerido",
                ),
                "classes": ("collapse",),
            },
        ),
        (
            "Decisão",
            {
                "fields": (
                    "tipo_confirmado",
                    "status",
                    "usuario_revisor",
                    "revisado_em",
                    "observacao_revisor",
                )
            },
        ),
        (
            "Auditoria",
            {
                "fields": ("classificacao_origem", "score_breakdown", "criado_em", "atualizado_em"),
                "classes": ("collapse",),
            },
        ),
    )

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        # Só permite mudança via actions aprovar/rejeitar
        return False
