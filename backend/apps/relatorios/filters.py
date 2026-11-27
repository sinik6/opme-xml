"""
Filter Engine para Relatórios - SDD Feature 007
==============================================

Engine de filtros dinâmicos e ordenação segura por tipo de relatório.
Suporta: exact, in, range, gte, lte, gt, lt, isnull, icontains.
"""

from dataclasses import dataclass
from typing import Any, ClassVar

from django.db.models import Q, QuerySet


@dataclass
class FilterField:
    field: str
    lookup: str = "exact"
    type: str = "string"
    label: str = ""
    required: bool = False
    default: Any = None
    is_parameter: bool = False


class FilterValidationError(Exception):
    """Erro de validação de filtros."""

    def __init__(self, errors: list[str]):
        self.errors = errors
        super().__init__(f"Filtros inválidos: {'; '.join(errors)}")


class FilterEngine:
    """Engine que valida filtros e constrói QuerySets otimizados."""

    TYPE_VALIDATORS: ClassVar[dict[str, Any]] = {
        "string": lambda v: str(v) if v is not None else None,
        "integer": lambda v: int(v) if v is not None else None,
        "decimal": lambda v: v if v is not None else None,
        "date": lambda v: v if v is not None else None,
        "boolean": lambda v: bool(v) if v is not None else None,
        "uuid": lambda v: str(v) if v is not None else None,
        "list": lambda v: list(v) if isinstance(v, (list, tuple)) else [v] if v is not None else None,
    }

    LOOKUP_HANDLERS: ClassVar[dict[str, Any]] = {
        "exact": lambda qs, field, value: qs.filter(**{field: value}),
        "in": lambda qs, field, value: qs.filter(**{f"{field}__in": value}) if value else qs,
        "range": lambda qs, field, value: FilterEngine._apply_range(qs, field, value),
        "gte": lambda qs, field, value: qs.filter(**{f"{field}__gte": value}),
        "lte": lambda qs, field, value: qs.filter(**{f"{field}__lte": value}),
        "gt": lambda qs, field, value: qs.filter(**{f"{field}__gt": value}),
        "lt": lambda qs, field, value: qs.filter(**{f"{field}__lt": value}),
        "isnull": lambda qs, field, value: qs.filter(**{f"{field}__isnull": value}),
        "icontains": lambda qs, field, value: qs.filter(**{f"{field}__icontains": value}),
    }

    def __init__(self, schema: list[FilterField]):
        self.schema_list = schema
        self._param_to_fields: dict[str, list[FilterField]] = {}
        for f in schema:
            param_name = f.field
            same_field_count = sum(1 for sf in schema if sf.field == f.field)
            if same_field_count > 1:
                param_name = f"{f.field}__{f.lookup}"
            self._param_to_fields.setdefault(param_name, []).append(f)

        self._field_to_defs: dict[str, list[FilterField]] = {}
        for f in schema:
            self._field_to_defs.setdefault(f.field, []).append(f)

    def validate(self, filtros: dict) -> tuple[bool, list[str]]:
        erros: list[str] = []

        if not isinstance(filtros, dict):
            return False, ["Filtros deve ser um objeto JSON"]

        for field_name, field_defs in self._field_to_defs.items():
            for field_def in field_defs:
                if field_def.required:
                    param_names = self._get_param_names_for_field(field_name)
                    if not any(p in filtros for p in param_names):
                        erros.append(f"Campo obrigatório ausente: {field_name} ({field_def.label})")

        for param_name, value in filtros.items():
            if param_name not in self._param_to_fields:
                continue
            for field_def in self._param_to_fields[param_name]:
                erro = self._validate_field(field_def, value)
                if erro:
                    erros.append(f"{param_name} ({field_def.label}): {erro}")

        return len(erros) == 0, erros

    def _get_param_names_for_field(self, field_name: str) -> list[str]:
        return [
            p
            for p, fields in self._param_to_fields.items()
            if any(f.field == field_name for f in fields)
        ]

    def _validate_field(self, field_def: FilterField, value: Any) -> str | None:
        if value is None or value == "":
            if field_def.required:
                return "Valor obrigatório"
            return None

        validator = self.TYPE_VALIDATORS.get(field_def.type)
        if validator and field_def.lookup != "range":
            try:
                validator(value)
            except (ValueError, TypeError) as e:
                return f"Tipo inválido para {field_def.type}: {e}"

        if field_def.lookup == "range":
            if not isinstance(value, dict):
                return "Range deve ser objeto {min, max}"
            has_min = "min" in value and value["min"] not in (None, "")
            has_max = "max" in value and value["max"] not in (None, "")
            if not has_min and not has_max:
                return "Range deve ter min ou max válidos"
            for key in ("min", "max"):
                if key in value and value[key] not in (None, "") and validator:
                    try:
                        validator(value[key])
                    except (ValueError, TypeError) as e:
                        return f"Valor inválido para {key}: {e}"
        elif field_def.lookup in ("gte", "lte"):
            if isinstance(value, dict):
                return (
                    f"Lookup '{field_def.lookup}' não aceita objeto, "
                    "use valor simples ou range (min/max)"
                )
        elif field_def.lookup == "in":
            if not isinstance(value, (list, tuple)):
                return "Lookup 'in' requer lista"
            if len(value) == 0:
                return "Lista não pode ser vazia para lookup 'in'"

        return None

    @staticmethod
    def _apply_range(qs: QuerySet, field: str, value: dict) -> QuerySet:
        if "min" in value and value["min"] not in (None, ""):
            qs = qs.filter(**{f"{field}__gte": value["min"]})
        if "max" in value and value["max"] not in (None, ""):
            qs = qs.filter(**{f"{field}__lte": value["max"]})
        return qs

    def build_queryset(self, base_qs: QuerySet, filtros: dict) -> QuerySet:
        valido, erros = self.validate(filtros)
        if not valido:
            raise FilterValidationError(erros)

        qs = base_qs

        for param_name, value in filtros.items():
            if param_name not in self._param_to_fields:
                continue
            if value is None or value == "" or value is False:
                continue

            for field_def in self._param_to_fields[param_name]:
                if field_def.is_parameter:
                    continue
                handler = self.LOOKUP_HANDLERS.get(field_def.lookup)
                if handler:
                    try:
                        if field_def.type == "boolean" and field_def.lookup == "gt" and value is True:
                            qs = handler(qs, field_def.field, 0)
                        else:
                            qs = handler(qs, field_def.field, value)
                    except (ValueError, TypeError, ArithmeticError) as e:
                        raise FilterValidationError(
                            [f"Erro aplicando filtro {param_name}={value}: {e}"]
                        ) from e

        return qs

    def get_schema_dict(self) -> dict:
        result = {}
        for f in self.schema_list:
            same_field_count = sum(1 for sf in self.schema_list if sf.field == f.field)
            param_name = f"{f.field}__{f.lookup}" if same_field_count > 1 else f.field
            result[param_name] = {
                "field": f.field,
                "lookup": f.lookup,
                "type": f.type,
                "label": f.label or param_name,
                "required": f.required,
                "default": f.default,
            }
        return result


# =============================================================================
# ORDENAÇÃO SEGURA E ESCOPO MULTI-UNIDADE POR TIPO DE RELATÓRIO
# =============================================================================

DEFAULT_ORDER_BY: dict[str, str] = {
    "itens_glosados": "-valor_glosado",
    "opme_procedimento": "-valor_glosado",
    "glosa_motivo": "-valor_glosado",
    "contas_medicas": "-data_atendimento",
    "recebimentos": "-data_recebimento",
    "itens_classificar": "-classificacao_score",
    "erros_importacao": "linha_numero",
    "glosa_convenio_unidade": "-valor_glosado",
    "recuperacao_glosa": "-valor_glosado",
}

ALLOWED_ORDER_FIELDS: dict[str, list[str]] = {
    "itens_glosados": [
        "valor_total",
        "valor_glosado",
        "valor_liberado",
        "valor_recuperado",
        "codigo_item",
        "conta__numero_conta",
        "linha_origem",
    ],
    "opme_procedimento": [
        "valor_total",
        "valor_glosado",
        "procedimento__codigo_tuss",
        "codigo_item",
    ],
    "glosa_motivo": ["valor_glosado", "valor_recuperado", "motivo__codigo", "criado_em"],
    "contas_medicas": [
        "valor_apresentado",
        "valor_glosado",
        "valor_recuperado",
        "valor_pago",
        "data_atendimento",
        "numero_conta",
        "criado_em",
    ],
    "recebimentos": ["valor_recebido", "data_recebimento", "referencia_lote", "criado_em"],
    "itens_classificar": [
        "classificacao_score",
        "conta__numero_conta",
        "codigo_item",
        "valor_total",
        "criado_em",
    ],
    "erros_importacao": [
        "linha_numero",
        "arquivo__nome_original",
        "arquivo__criado_em",
        "campo_sistema",
    ],
    "glosa_convenio_unidade": [
        "valor_glosado",
        "valor_recuperado",
        "item__conta__unidade__nome",
        "item__conta__convenio__nome",
    ],
    "recuperacao_glosa": ["valor_glosado", "valor_recuperado", "status"],
}


def apply_safe_ordering(qs: QuerySet, tipo_relatorio: str, filtros: dict | None) -> QuerySet:
    """Aplica `order_by` validado com fallback seguro específico para cada modelo."""
    default_order = DEFAULT_ORDER_BY.get(tipo_relatorio, "pk")
    requested = (filtros or {}).get("order_by") or default_order
    if not isinstance(requested, str):
        requested = default_order

    allowed = ALLOWED_ORDER_FIELDS.get(tipo_relatorio, [])
    clean_field = requested.lstrip("-")
    if clean_field in allowed:
        return qs.order_by(requested)
    return qs.order_by(default_order)


def apply_unidade_scope(
    qs: QuerySet,
    tipo_relatorio: str,
    unidade_id: int | None = None,
    unidades_permitidas: QuerySet | None = None,
) -> QuerySet:
    """Filtra o QuerySet pela unidade explícita ou pelas unidades permitidas do usuário."""
    if unidade_id is not None:
        if tipo_relatorio in ("glosa_motivo", "glosa_convenio_unidade", "recuperacao_glosa"):
            return qs.filter(
                Q(conta__unidade_id=unidade_id)
                | Q(conta__isnull=True, item__conta__unidade_id=unidade_id)
            )
        if tipo_relatorio == "erros_importacao":
            return qs.filter(arquivo__unidade_id=unidade_id)
        if tipo_relatorio == "contas_medicas":
            return qs.filter(unidade_id=unidade_id)
        return qs.filter(conta__unidade_id=unidade_id)

    if unidades_permitidas is not None:
        if tipo_relatorio in ("glosa_motivo", "glosa_convenio_unidade", "recuperacao_glosa"):
            return qs.filter(
                Q(conta__unidade__in=unidades_permitidas)
                | Q(conta__isnull=True, item__conta__unidade__in=unidades_permitidas)
            )
        if tipo_relatorio == "erros_importacao":
            return qs.filter(arquivo__unidade__in=unidades_permitidas)
        if tipo_relatorio == "contas_medicas":
            return qs.filter(unidade__in=unidades_permitidas)
        return qs.filter(conta__unidade__in=unidades_permitidas)

    return qs


# =============================================================================
# SCHEMAS POR TIPO DE RELATÓRIO
# =============================================================================

BASE_UNIDADE_CONVENIO = [
    FilterField("conta__unidade_id", "exact", "integer", "Unidade"),
    FilterField("conta__convenio_id", "exact", "integer", "Convênio"),
]

FILTER_SCHEMA_ITENS_GLOSADOS = [
    FilterField("conta__paciente_ref", "exact", "string", "Paciente (hash)"),
    FilterField("conta_id", "exact", "uuid", "Conta Médica"),
    FilterField("conta__numero_conta", "icontains", "string", "Número da Conta"),
    FilterField("conta__numero_guia", "icontains", "string", "Número da Guia"),
    FilterField("tipo_item", "in", "list", "Tipo de Item"),
    FilterField("classificacao_origem", "in", "list", "Origem Classificação"),
    FilterField("valor_total", "gte", "decimal", "Valor Total Mínimo"),
    FilterField("valor_total", "lte", "decimal", "Valor Total Máximo"),
    FilterField("valor_glosado", "gte", "decimal", "Valor Glosa Mínimo"),
    FilterField("valor_glosado", "lte", "decimal", "Valor Glosa Máximo"),
    FilterField("valor_liberado", "gte", "decimal", "Valor Liberado Mínimo"),
    FilterField("valor_liberado", "lte", "decimal", "Valor Liberado Máximo"),
    FilterField("motivo_glosa", "in", "list", "Motivo Glosa (código)"),
    FilterField("valor_glosado", "gt", "boolean", "Apenas com Glosa > 0"),
    FilterField("conta__data_atendimento", "gte", "date", "Data Atendimento Início"),
    FilterField("conta__data_atendimento", "lte", "date", "Data Atendimento Fim"),
    FilterField("data_utilizacao", "gte", "date", "Data Utilização Início"),
    FilterField("data_utilizacao", "lte", "date", "Data Utilização Fim"),
    *BASE_UNIDADE_CONVENIO,
    FilterField("order_by", "exact", "string", "Ordenação", default="-valor_glosado", is_parameter=True),
    FilterField("page_size", "exact", "integer", "Linhas por página", default=50, is_parameter=True),
    FilterField("max_pages", "exact", "integer", "Máx. páginas", default=100, is_parameter=True),
]

FILTER_SCHEMA_OPME_PROCEDIMENTO = [
    FilterField("procedimento__codigo_tuss", "exact", "string", "Código TUSS do Procedimento"),
    FilterField("procedimento__descricao", "icontains", "string", "Descrição do Procedimento"),
    FilterField("codigo_item", "exact", "string", "Código do Item"),
    FilterField("valor_total", "gte", "decimal", "Valor Total Mínimo"),
    FilterField("valor_total", "lte", "decimal", "Valor Total Máximo"),
    FilterField("valor_glosado", "gte", "decimal", "Valor Glosa Mínimo"),
    FilterField("valor_glosado", "lte", "decimal", "Valor Glosa Máximo"),
    FilterField("conta__data_atendimento", "gte", "date", "Data Início"),
    FilterField("conta__data_atendimento", "lte", "date", "Data Fim"),
    *BASE_UNIDADE_CONVENIO,
    FilterField("order_by", "exact", "string", "Ordenação", default="-valor_glosado", is_parameter=True),
]

FILTER_SCHEMA_GLOSA_MOTIVO = [
    FilterField("motivo__codigo", "in", "list", "Código do Motivo"),
    FilterField("status", "in", "list", "Status da Glosa"),
    FilterField("valor_glosado", "gte", "decimal", "Valor Glosa Mínimo"),
    FilterField("valor_glosado", "lte", "decimal", "Valor Glosa Máximo"),
    FilterField("criado_em", "gte", "date", "Data Glosa Início"),
    FilterField("criado_em", "lte", "date", "Data Glosa Fim"),
    *BASE_UNIDADE_CONVENIO,
    FilterField("top_n", "exact", "integer", "Top N motivos", default=50, is_parameter=True),
]

FILTER_SCHEMA_CONTAS_MEDICAS = [
    FilterField("paciente_ref", "exact", "string", "Paciente (hash)"),
    FilterField("numero_conta", "icontains", "string", "Número da Conta"),
    FilterField("numero_guia", "icontains", "string", "Número da Guia"),
    FilterField("status_conta", "in", "list", "Status da Conta"),
    FilterField("valor_apresentado", "gte", "decimal", "Valor Apresentado Mín"),
    FilterField("valor_apresentado", "lte", "decimal", "Valor Apresentado Máx"),
    FilterField("valor_glosado", "gte", "decimal", "Valor Glosado Mín"),
    FilterField("valor_glosado", "lte", "decimal", "Valor Glosado Máx"),
    FilterField("data_atendimento", "gte", "date", "Data Atendimento Início"),
    FilterField("data_atendimento", "lte", "date", "Data Atendimento Fim"),
    FilterField("data_internacao", "gte", "date", "Data Internação Início"),
    FilterField("data_internacao", "lte", "date", "Data Internação Fim"),
    FilterField("unidade_id", "exact", "integer", "Unidade"),
    FilterField("convenio_id", "exact", "integer", "Convênio"),
    FilterField("order_by", "exact", "string", "Ordenação", default="-data_atendimento", is_parameter=True),
]

FILTER_SCHEMA_RECEBIMENTOS = [
    FilterField("conta__numero_conta", "icontains", "string", "Número da Conta"),
    FilterField("conta__numero_guia", "icontains", "string", "Número da Guia"),
    FilterField("referencia_lote", "icontains", "string", "Referência do Lote SERVIR"),
    FilterField("valor_recebido", "gte", "decimal", "Valor Recebido Mínimo"),
    FilterField("valor_recebido", "lte", "decimal", "Valor Recebido Máximo"),
    FilterField("data_recebimento", "gte", "date", "Data Recebimento Início"),
    FilterField("data_recebimento", "lte", "date", "Data Recebimento Fim"),
    FilterField("conta__competencia", "exact", "string", "Competência (MM/AAAA)"),
    FilterField("conta__unidade_id", "exact", "integer", "Unidade"),
    FilterField("conta__convenio_id", "exact", "integer", "Convênio"),
    FilterField("order_by", "exact", "string", "Ordenação", default="-data_recebimento", is_parameter=True),
]

FILTER_SCHEMA_ITENS_CLASSIFICAR = [
    FilterField("conta_id", "exact", "uuid", "Conta Médica"),
    FilterField("conta__paciente_ref", "exact", "string", "Paciente (hash)"),
    FilterField("classificacao_origem", "in", "list", "Origem Classificação"),
    FilterField("classificacao_score", "gte", "integer", "Score Mínimo"),
    FilterField("classificacao_score", "lte", "integer", "Score Máximo"),
    FilterField("conta__data_atendimento", "gte", "date", "Data Atendimento Início"),
    FilterField("conta__data_atendimento", "lte", "date", "Data Atendimento Fim"),
    *BASE_UNIDADE_CONVENIO,
    FilterField("order_by", "exact", "string", "Ordenação", default="-classificacao_score", is_parameter=True),
]

FILTER_SCHEMA_ERROS_IMPORTACAO = [
    FilterField("arquivo_id", "exact", "uuid", "Arquivo de Importação"),
    FilterField("arquivo__nome_original", "icontains", "string", "Nome do Arquivo"),
    FilterField("campo_sistema", "in", "list", "Campo do Sistema"),
    FilterField("linha_numero", "gte", "integer", "Linha Mínima"),
    FilterField("linha_numero", "lte", "integer", "Linha Máxima"),
    FilterField("arquivo__unidade_id", "exact", "integer", "Unidade"),
    FilterField("arquivo__convenio_id", "exact", "integer", "Convênio"),
    FilterField("arquivo__criado_em", "gte", "date", "Data Importação Início"),
    FilterField("arquivo__criado_em", "lte", "date", "Data Importação Fim"),
]

FILTER_SCHEMA_GLOSA_CONVENIO_UNIDADE = [
    FilterField("criado_em", "gte", "date", "Data Início"),
    FilterField("criado_em", "lte", "date", "Data Fim"),
    FilterField("item__conta__unidade_id", "exact", "integer", "Unidade"),
    FilterField("item__conta__convenio_id", "exact", "integer", "Convênio"),
]

FILTER_SCHEMA_RECUPERACAO_GLOSA = [
    FilterField("status", "in", "list", "Status"),
    FilterField("criado_em", "gte", "date", "Data Início"),
    FilterField("criado_em", "lte", "date", "Data Fim"),
    FilterField("item__conta__unidade_id", "exact", "integer", "Unidade"),
    FilterField("item__conta__convenio_id", "exact", "integer", "Convênio"),
]

FILTER_SCHEMAS = {
    "itens_glosados": FILTER_SCHEMA_ITENS_GLOSADOS,
    "opme_procedimento": FILTER_SCHEMA_OPME_PROCEDIMENTO,
    "glosa_motivo": FILTER_SCHEMA_GLOSA_MOTIVO,
    "contas_medicas": FILTER_SCHEMA_CONTAS_MEDICAS,
    "recebimentos": FILTER_SCHEMA_RECEBIMENTOS,
    "itens_classificar": FILTER_SCHEMA_ITENS_CLASSIFICAR,
    "erros_importacao": FILTER_SCHEMA_ERROS_IMPORTACAO,
    "glosa_convenio_unidade": FILTER_SCHEMA_GLOSA_CONVENIO_UNIDADE,
    "recuperacao_glosa": FILTER_SCHEMA_RECUPERACAO_GLOSA,
}


def get_filter_engine(tipo_relatorio: str) -> FilterEngine:
    schema = FILTER_SCHEMAS.get(tipo_relatorio)
    if not schema:
        raise ValueError(f"Tipo de relatório não suportado: {tipo_relatorio}")
    return FilterEngine(schema)


def get_schema_dict(tipo_relatorio: str) -> dict:
    engine = get_filter_engine(tipo_relatorio)
    return engine.get_schema_dict()
