from django.contrib import admin

from .models import IndiceBusca, SinonimoBusca


@admin.register(SinonimoBusca)
class SinonimoBuscaAdmin(admin.ModelAdmin):
    list_display = ['id', 'termo', 'expansao', 'ativo', 'criado_em']
    list_filter = ['ativo', 'criado_em']
    search_fields = ['termo', 'expansao']
    ordering = ['termo']
    list_editable = ['ativo']
    readonly_fields = ['criado_em']


@admin.register(IndiceBusca)
class IndiceBuscaAdmin(admin.ModelAdmin):
    list_display = ['id', 'entidade_tipo', 'entidade_id', 'texto_indexado', 'criado_em']
    list_filter = ['entidade_tipo', 'criado_em']
    search_fields = ['texto_indexado', 'entidade_id']
    ordering = ['-criado_em']
    readonly_fields = ['criado_em', 'atualizado_em']
    list_select_related = []