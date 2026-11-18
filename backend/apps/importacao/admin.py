from django.contrib import admin

from .models import ArquivoImportacao, LinhaImportacaoErro, MapeamentoColuna


@admin.register(ArquivoImportacao)
class ArquivoImportacaoAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "nome_original",
        "unidade",
        "convenio",
        "tipo_arquivo",
        "status",
        "total_linhas",
        "linhas_ok",
        "linhas_erro",
        "progresso_percentual",
        "usuario",
        "criado_em",
    )
    list_filter = ("status", "tipo_arquivo", "unidade", "convenio", "criado_em")
    search_fields = ("nome_original", "hash_sha256", "usuario__username")
    readonly_fields = (
        "id",
        "hash_sha256",
        "tamanho_bytes",
        "total_linhas",
        "linhas_ok",
        "linhas_erro",
        "soma_valor_processado",
        "soma_valor_liberado",
        "soma_valor_glosa",
        "linhas_possivel_duplicidade",
        "linhas_agregado_opme",
        "valor_agregado_opme_glosa",
        "divergencias_codigo_operadora",
        "divergencias_rrg_soma",
        "linhas_sem_rrg",
        "linhas_sem_justificativa",
        "progresso_percentual",
        "bate_conferencia",
        "criado_em",
        "iniciado_em",
        "concluido_em",
    )
    ordering = ("-criado_em",)
    date_hierarchy = "criado_em"
    list_select_related = ("unidade", "convenio", "usuario")

    fieldsets = (
        (
            "Arquivo",
            {
                "fields": (
                    "id",
                    "arquivo_original",
                    "nome_original",
                    "hash_sha256",
                    "tamanho_bytes",
                    "tipo_arquivo",
                )
            },
        ),
        ("Contexto", {"fields": ("unidade", "convenio", "usuario")}),
        ("Status", {"fields": ("status", "progresso_percentual", "bate_conferencia")}),
        (
            "Contadores",
            {
                "fields": (
                    "total_linhas",
                    "linhas_ok",
                    "linhas_erro",
                    "linhas_possivel_duplicidade",
                    "linhas_agregado_opme",
                    "valor_agregado_opme_glosa",
                    "divergencias_codigo_operadora",
                    "divergencias_rrg_soma",
                    "linhas_sem_rrg",
                    "linhas_sem_justificativa",
                )
            },
        ),
        (
            "Totais para Conferência",
            {"fields": ("soma_valor_processado", "soma_valor_liberado", "soma_valor_glosa")},
        ),
        ("Timestamps", {"fields": ("criado_em", "iniciado_em", "concluido_em")}),
    )


@admin.register(LinhaImportacaoErro)
class LinhaImportacaoErroAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "arquivo",
        "linha_numero",
        "coluna",
        "campo_sistema",
        "motivo",
        "criado_em",
    )
    list_filter = ("arquivo__unidade", "arquivo__convenio", "campo_sistema", "criado_em")
    search_fields = ("motivo", "valor_encontrado", "arquivo__nome_original")
    ordering = ("-criado_em",)
    list_select_related = ("arquivo", "arquivo__unidade", "arquivo__convenio")
    date_hierarchy = "criado_em"
    readonly_fields = ("id", "criado_em")


@admin.register(MapeamentoColuna)
class MapeamentoColunaAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "nome",
        "unidade",
        "convenio",
        "tipo_arquivo",
        "ativo",
        "criado_em",
    )
    list_filter = ("ativo", "tipo_arquivo", "unidade", "convenio")
    search_fields = ("nome",)
    ordering = ("-criado_em",)
    list_select_related = ("unidade", "convenio")
    date_hierarchy = "criado_em"
    readonly_fields = ("id", "criado_em", "atualizado_em")
