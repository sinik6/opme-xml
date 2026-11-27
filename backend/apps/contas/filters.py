"""Filtros personalizados para ContaMedicaViewSet."""

from django_filters import rest_framework as filters

from .models import ContaMedica


class ContaFiltro(filters.FilterSet):
    """Filtros: numero_conta, q, competencia, categoria, status."""

    competencia = filters.CharFilter(method="filter_competencia", label="Competencia MM/AAAA")
    categoria = filters.CharFilter(method="filter_categoria", label="Categoria: opme ou demais")
    status = filters.CharFilter(method="filter_status", label="Status da conta")
    numero_conta = filters.CharFilter(method="filter_numero_conta", label="Numero da conta")
    q = filters.CharFilter(method="filter_q", label="Busca textual")

    class Meta:
        model = ContaMedica
        fields = ["competencia", "categoria", "status", "numero_conta", "q"]

    # ------------------------------------------------------------------
    # Filtro de competencia (normaliza MM/AAAA e filtra data_atendimento)
    # ------------------------------------------------------------------
    def filter_competencia(self, queryset, name, value):
        if not value:
            return queryset
        try:
            from .services.parser_competencia import competencia_range
            inicio, fim = competencia_range(value)
        except ValueError:
            # Competencia invalida: nao retorna nada (o endpoint parser-competencia trata o 422)
            return queryset.none()
        return queryset.filter(data_atendimento__range=(inicio, fim))

    # ------------------------------------------------------------------
    # Filtro de categoria (opme / demais)
    # ------------------------------------------------------------------
    def filter_categoria(self, queryset, name, value):
        if not value:
            return queryset
        valor = value.strip().lower()
        if valor == "opme":
            return queryset.filter(itens__tipo_item__iexact="opme").distinct()
        if valor == "demais":
            from django.db.models import Exists, OuterRef
            from .models import ItemConta
            # Contas que tenham pelo menos um item NAO-OPME
            nao_opme = ItemConta.objects.filter(conta=OuterRef("pk")).exclude(
                tipo_item__iexact="opme"
            )
            return queryset.filter(Exists(nao_opme)).distinct()
        return queryset

    # ------------------------------------------------------------------
    # Filtro de status (rejeita "nao_recebida")
    # ------------------------------------------------------------------
    def filter_status(self, queryset, name, value):
        if not value:
            return queryset
        valor = value.strip().lower()
        validos = {"recebida", "processada", "com_glosa", "em_recurso", "quitada", "cancelada"}
        if valor not in validos:
            # Status invalido/depreciado: filtra nada e sinaliza invalidez
            return queryset.none()
        return queryset.filter(status_conta=valor)

    # ------------------------------------------------------------------
    # Filtro por numero da conta (exato)
    # ------------------------------------------------------------------
    def filter_numero_conta(self, queryset, name, value):
        if not value:
            return queryset
        return queryset.filter(numero_conta=value)

    # ------------------------------------------------------------------
    # Busca textual
    # ------------------------------------------------------------------
    def filter_q(self, queryset, name, value):
        if not value:
            return queryset
        from django.db.models import Q
        return queryset.filter(
            Q(numero_conta__icontains=value)
            | Q(numero_guia__icontains=value)
            | Q(paciente_ref__icontains=value)
        )
