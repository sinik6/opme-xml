from rest_framework.pagination import CursorPagination


class OpmeCursorPagination(CursorPagination):
    """
    Paginação por cursor padronizada para coleções da API OPME-XML.
    Garante ordenação determinística com tie-breaker `-id` (ou `-<pk>`).
    """

    page_size = 50
    page_size_query_param = "page_size"
    max_page_size = 200
    ordering = ("-criado_em", "-id")

    def get_ordering(self, request, queryset, view):
        pk_name = queryset.model._meta.pk.name
        model_fields = {f.name for f in queryset.model._meta.fields}

        raw_ordering = super().get_ordering(request, queryset, view)
        if isinstance(raw_ordering, str):
            ordering_list = [raw_ordering]
        else:
            ordering_list = list(raw_ordering)

        valid_ordering = [
            field
            for field in ordering_list
            if "__" not in field and field.lstrip("-") in model_fields
        ]

        if not valid_ordering:
            if "criado_em" in model_fields:
                valid_ordering = ["-criado_em"]
            else:
                valid_ordering = [f"-{pk_name}"]

        # Evita campo primário anulável como pivô principal do cursor quando não solicitado explicitamente
        if not request.query_params.get("ordering"):
            primary_field_name = valid_ordering[0].lstrip("-")
            field_obj = queryset.model._meta.get_field(primary_field_name)
            if getattr(field_obj, "null", False) and "criado_em" in model_fields:
                valid_ordering = [
                    f for f in valid_ordering if f.lstrip("-") != primary_field_name
                ]
                if not valid_ordering or valid_ordering[0].lstrip("-") != "criado_em":
                    valid_ordering.insert(0, "-criado_em")

        if not any(f.lstrip("-") in (pk_name, "pk") for f in valid_ordering):
            valid_ordering.append(f"-{pk_name}")

        return tuple(valid_ordering)
