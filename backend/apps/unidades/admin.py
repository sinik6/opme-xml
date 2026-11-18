from django.contrib import admin

from .models import Convenio, Unidade


@admin.register(Unidade)
class UnidadeAdmin(admin.ModelAdmin):
    list_display = ['id', 'nome', 'cnpj', 'codigo_sus', 'ativo', 'criado_em']
    list_filter = ['ativo', 'criado_em']
    search_fields = ['nome', 'cnpj', 'codigo_sus']
    ordering = ['nome']
    list_editable = ['ativo']
    readonly_fields = ['criado_em', 'atualizado_em']
    
    fieldsets = (
        ('Identificação', {
            'fields': ('nome', 'cnpj', 'codigo_sus')
        }),
        ('Contato', {
            'fields': ('endereco', 'telefone', 'email')
        }),
        ('Status', {
            'fields': ('ativo',)
        }),
        ('Auditoria', {
            'fields': ('criado_em', 'atualizado_em'),
            'classes': ('collapse',)
        }),
    )


@admin.register(Convenio)
class ConvenioAdmin(admin.ModelAdmin):
    list_display = ['id', 'nome', 'registro_ans', 'ativo', 'criado_em']
    list_filter = ['ativo', 'criado_em']
    search_fields = ['nome', 'registro_ans']
    ordering = ['nome']
    list_editable = ['ativo']
    readonly_fields = ['criado_em', 'atualizado_em']