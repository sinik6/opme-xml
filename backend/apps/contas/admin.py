from django.contrib import admin

from .models import ContaMedica, ItemConta, Procedimento


class ItemContaInline(admin.TabularInline):
    model = ItemConta
    extra = 0
    readonly_fields = (
        "id",
        "linha_origem",
        "dados_brutos",
        "codigo_tabela",
        "codigo_item",
        "descricao",
        "descricao_normalizada",
        "tipo_item",
        "classificacao_origem",
        "classificacao_score",
        "classificacao_motivo",
        "registro_anvisa",
        "lote",
        "fabricante",
        "quantidade",
        "valor_unitario",
        "valor_total",
        "valor_liberado",
        "valor_glosado",
        "valor_recuperado",
        "data_utilizacao",
        "possivel_duplicidade",
        "ordem_repeticao",
        "valor_rrg",
        "valor_mantido",
        "codigo_operadora",
        "motivo_glosa",
        "justificativa",
        "criado_em",
        "atualizado_em",
    )
    fields = (
        "codigo_item",
        "descricao",
        "tipo_item",
        "valor_total",
        "valor_liberado",
        "valor_glosado",
        "valor_recuperado",
        "motivo_glosa",
        "justificativa",
        "classificacao_origem",
        "classificacao_score",
    )
    ordering = ("linha_origem",)
    show_change_link = True


class ProcedimentoInline(admin.TabularInline):
    model = Procedimento
    extra = 0
    readonly_fields = ("id", "criado_em")
    fields = ("codigo_tuss", "descricao", "data_realizacao", "medico_ref", "valor")
    ordering = ("data_realizacao",)


@admin.register(ContaMedica)
class ContaMedicaAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "numero_conta",
        "numero_guia",
        "unidade",
        "convenio",
        "paciente_ref",
        "data_atendimento",
        "status_conta",
        "valor_apresentado",
        "valor_glosado",
        "valor_recuperado",
        "valor_pago",
        "saldo",
        "arquivo_importacao",
        "criado_em",
    )
    list_filter = (
        "status_conta",
        "unidade",
        "convenio",
        "data_atendimento",
        "arquivo_importacao__status",
    )
    search_fields = (
        "numero_conta",
        "numero_guia",
        "paciente_ref",
        "arquivo_importacao__nome_original",
    )
    ordering = ("-data_atendimento", "-criado_em")
    list_select_related = ("unidade", "convenio", "arquivo_importacao")
    date_hierarchy = "data_atendimento"
    inlines = (ProcedimentoInline, ItemContaInline)
    readonly_fields = ("id", "criado_em", "atualizado_em", "saldo")

    fieldsets = (
        ("Identificação", {"fields": ("id", "numero_conta", "numero_guia", "paciente_ref")}),
        ("Contexto", {"fields": ("unidade", "convenio", "arquivo_importacao")}),
        (
            "Datas",
            {"fields": ("data_atendimento", "data_internacao", "data_alta", "data_envio")},
        ),
        (
            "Status e Valores",
            {
                "fields": (
                    "status_conta",
                    "valor_apresentado",
                    "valor_glosado",
                    "valor_recuperado",
                    "valor_pago",
                    "saldo",
                )
            },
        ),
        ("Observações", {"fields": ("observacoes",)}),
        (
            "Auditoria",
            {
                "fields": ("criado_em", "atualizado_em"),
                "classes": ("collapse",),
            },
        ),
    )


@admin.register(Procedimento)
class ProcedimentoAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "conta",
        "codigo_tuss",
        "descricao",
        "data_realizacao",
        "valor",
        "criado_em",
    )
    list_filter = ("conta__unidade", "conta__convenio", "data_realizacao")
    search_fields = ("codigo_tuss", "descricao", "conta__numero_conta")
    ordering = ("-data_realizacao", "-criado_em")
    list_select_related = ("conta", "conta__unidade", "conta__convenio")
    date_hierarchy = "data_realizacao"
    readonly_fields = ("id", "criado_em")


@admin.register(ItemConta)
class ItemContaAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "conta",
        "procedimento",
        "codigo_item",
        "descricao",
        "tipo_item",
        "classificacao_origem",
        "classificacao_score",
        "quantidade",
        "valor_total",
        "valor_liberado",
        "valor_glosado",
        "valor_recuperado",
        "possivel_duplicidade",
        "motivo_glosa",
        "criado_em",
    )
    list_filter = (
        "tipo_item",
        "classificacao_origem",
        "conta__unidade",
        "conta__convenio",
        "possivel_duplicidade",
        "data_utilizacao",
    )
    search_fields = (
        "codigo_item",
        "descricao",
        "descricao_normalizada",
        "registro_anvisa",
        "lote",
        "fabricante",
        "conta__numero_conta",
        "conta__numero_guia",
    )
    ordering = ("-conta__data_atendimento", "linha_origem")
    list_select_related = ("conta", "conta__unidade", "conta__convenio", "procedimento")
    date_hierarchy = "data_utilizacao"
    readonly_fields = (
        "id",
        "linha_origem",
        "dados_brutos",
        "descricao_normalizada",
        "criado_em",
        "atualizado_em",
        "glosa_liquida",
    )

    fieldsets = (
        ("Identificação", {"fields": ("id", "conta", "procedimento", "linha_origem")}),
        (
            "Código e Descrição",
            {
                "fields": (
                    "codigo_tabela",
                    "codigo_item",
                    "descricao",
                    "descricao_normalizada",
                )
            },
        ),
        (
            "Classificação",
            {
                "fields": (
                    "tipo_item",
                    "classificacao_origem",
                    "classificacao_score",
                    "classificacao_motivo",
                )
            },
        ),
        (
            "Detalhes do Item",
            {
                "fields": (
                    "registro_anvisa",
                    "lote",
                    "fabricante",
                    "quantidade",
                    "valor_unitario",
                    "valor_total",
                )
            },
        ),
        (
            "Valores de Glosa",
            {
                "fields": (
                    "valor_liberado",
                    "valor_glosado",
                    "valor_recuperado",
                    "valor_rrg",
                    "valor_mantido",
                    "codigo_operadora",
                    "motivo_glosa",
                    "justificativa",
                )
            },
        ),
        (
            "Datas e Controle",
            {"fields": ("data_utilizacao", "possivel_duplicidade", "ordem_repeticao")},
        ),
        (
            "Auditoria",
            {
                "fields": ("criado_em", "atualizado_em", "glosa_liquida", "dados_brutos"),
                "classes": ("collapse",),
            },
        ),
    )
