"""
Filter Engine para Relatórios - SDD Feature 007
==============================================

Engine de filtros dinâmicos por tipo de relatório.
Suporta: exact, in, range, gte, lte, isnull, icontains
"""

from dataclasses import dataclass
from typing import Any, ClassVar

from django.db.models import QuerySet


@dataclass
class FilterField:
    """
    Definição de um campo filtrável.
    
    Args:
        field: Nome do campo no modelo (ex: 'conta__paciente_ref')
        lookup: Tipo de lookup Django (exact, in, range, gte, lte, isnull, icontains)
        type: Tipo do valor para validação/serialização (string, integer, decimal, date, boolean, uuid, list)
        label: Label amigável para UI
        required: Se o campo é obrigatório
        default: Valor padrão se não fornecido
        is_parameter: Se True, este campo é apenas um parâmetro (ex: order_by, page_size) 
                      e não deve ser aplicado como filtro no QuerySet
    """
    field: str
    lookup: str = 'exact'
    type: str = 'string'
    label: str = ''
    required: bool = False
    default: Any = None
    is_parameter: bool = False


class FilterValidationError(Exception):
    """Erro de validação de filtros."""
    def __init__(self, errors: list[str]):
        self.errors = errors
        super().__init__(f"Filtros inválidos: {'; '.join(errors)}")


class FilterEngine:
    """
    Engine que valida filtros e constrói QuerySets otimizados.
    
    Usage:
        engine = FilterEngine(FILTER_SCHEMAS['itens_glosados'])
        valido, erros = engine.validate(filtros)
        if valido:
            qs = engine.build_queryset(base_qs, filtros)
    
    Suporta múltiplos FilterField com o mesmo field ORM mas lookups diferentes
    (ex: valor_total com gte e lte). O parâmetro no JSON usa o nome do campo
    do FilterField (que pode ser repetido com sufixo _min/_max ou via lookup).
    """
    
    # Mapeamento de tipo -> callable de validação/conversão
    TYPE_VALIDATORS: ClassVar[dict[str, Any]] = {
        'string': lambda v: str(v) if v is not None else None,
        'integer': lambda v: int(v) if v is not None else None,
        'decimal': lambda v: v if v is not None else None,
        'date': lambda v: v if v is not None else None,
        'boolean': lambda v: bool(v) if v is not None else None,
        'uuid': lambda v: str(v) if v is not None else None,
        'list': lambda v: list(v) if isinstance(v, (list, tuple)) else [v] if v is not None else None,
    }
    
    # Lookups suportados
    LOOKUP_HANDLERS: ClassVar[dict[str, Any]] = {
        'exact': lambda qs, field, value: qs.filter(**{field: value}),
        'in': lambda qs, field, value: qs.filter(**{f'{field}__in': value}) if value else qs,
        'gte': lambda qs, field, value: qs.filter(**{f'{field}__gte': value}),
        'lte': lambda qs, field, value: qs.filter(**{f'{field}__lte': value}),
        'gt': lambda qs, field, value: qs.filter(**{f'{field}__gt': value}),
        'lt': lambda qs, field, value: qs.filter(**{f'{field}__lt': value}),
        'isnull': lambda qs, field, value: qs.filter(**{f'{field}__isnull': value}),
        'icontains': lambda qs, field, value: qs.filter(**{f'{field}__icontains': value}),
    }
    
    def __init__(self, schema: list[FilterField]):
        """
        Args:
            schema: Lista de FilterField definindo os campos filtráveis
        """
        # Armazena como lista para suportar múltiplos entries com mesmo field
        self.schema_list = schema
        # Para validação rápida, mapeia nome_do_parametro -> lista de FilterField
        self._param_to_fields = {}
        for f in schema:
            # O nome do parâmetro no JSON é derivado do field + lookup se houver duplicatas
            # Para fields únicos, usa o field name. Para duplicados, usa field__lookup
            param_name = f.field
            # Se há múltiplos com mesmo field, diferenciar por lookup
            same_field_count = sum(1 for sf in schema if sf.field == f.field)
            if same_field_count > 1:
                param_name = f"{f.field}__{f.lookup}"
            
            if param_name not in self._param_to_fields:
                self._param_to_fields[param_name] = []
            self._param_to_fields[param_name].append(f)
        
        # Mapeia field ORM -> lista de FilterField (para validação de required)
        self._field_to_defs = {}
        for f in schema:
            if f.field not in self._field_to_defs:
                self._field_to_defs[f.field] = []
            self._field_to_defs[f.field].append(f)
    
    def validate(self, filtros: dict) -> tuple[bool, list[str]]:
        """
        Valida filtros contra o schema.
        
        Returns:
            tuple: (valido, lista_erros)
        """
        erros = []
        
        if not isinstance(filtros, dict):
            return False, ['Filtros deve ser um objeto JSON']
        
        # Verifica campos obrigatórios (baseado no field ORM)
        for field_name, field_defs in self._field_to_defs.items():
            for field_def in field_defs:
                if field_def.required:
                    # Verifica se algum dos parâmetros mapeados para este field foi fornecido
                    param_names = self._get_param_names_for_field(field_name)
                    if not any(p in filtros for p in param_names):
                        erros.append(f"Campo obrigatório ausente: {field_name} ({field_def.label})")
        
        # Valida cada filtro fornecido
        for param_name, value in filtros.items():
            if param_name not in self._param_to_fields:
                # Permite campos extras (ex: order_by, page_size) - apenas ignora
                continue
            
            field_defs = self._param_to_fields[param_name]
            for field_def in field_defs:
                erro = self._validate_field(field_def, value)
                if erro:
                    erros.append(f"{param_name} ({field_def.label}): {erro}")
        
        return len(erros) == 0, erros
    
    def _get_param_names_for_field(self, field_name: str) -> list[str]:
        """Retorna nomes de parâmetros JSON que mapeiam para este field ORM."""
        return [
            p for p, fields in self._param_to_fields.items()
            if any(f.field == field_name for f in fields)
        ]
    
    def _validate_field(self, field_def: FilterField, value: Any) -> str | None:
        """Valida um único campo. Retorna mensagem de erro ou None se ok."""
        if value is None or value == '':
            if field_def.required:
                return "Valor obrigatório"
            return None
        
        # Validação de tipo
        validator = self.TYPE_VALIDATORS.get(field_def.type)
        if validator:
            try:
                validator(value)
            except (ValueError, TypeError) as e:
                return f"Tipo inválido para {field_def.type}: {e}"
        
        # Validação específica por lookup
        if field_def.lookup == 'range':
            if not isinstance(value, dict):
                return "Range deve ser objeto {min, max}"
            # Verificar se tem min ou max válidos (não None, não string vazia)
            has_min = 'min' in value and value['min'] is not None and value['min'] != ''
            has_max = 'max' in value and value['max'] is not None and value['max'] != ''
            if not has_min and not has_max:
                return "Range deve ter min ou max válidos"
            # Validar min/max se fornecidos
            for key in ('min', 'max'):
                if key in value and value[key] is not None and value[key] != '':
                    validator = self.TYPE_VALIDATORS.get(field_def.type)
                    if validator:
                        try:
                            validator(value[key])
                        except (ValueError, TypeError) as e:
                            return f"Valor inválido para {key}: {e}"
        elif field_def.lookup in ('gte', 'lte'):
            # gte/lte não aceitam dict - devem ser valores simples
            if isinstance(value, dict):
                return f"Lookup '{field_def.lookup}' não aceita objeto, use valor simples ou range (min/max)"
        elif field_def.lookup == 'in':
            if not isinstance(value, (list, tuple)):
                return "Lookup 'in' requer lista"
            if len(value) == 0:
                return "Lista não pode ser vazia para lookup 'in'"
        
        return None
    
    @staticmethod
    def _apply_range(qs: QuerySet, field: str, value: dict) -> QuerySet:
        """Aplica filtro de range (min/max)."""
        if 'min' in value and value['min'] is not None:
            qs = qs.filter(**{f'{field}__gte': value['min']})
        if 'max' in value and value['max'] is not None:
            qs = qs.filter(**{f'{field}__lte': value['max']})
        return qs
    
    def build_queryset(self, base_qs: QuerySet, filtros: dict) -> QuerySet:
        """
        Constrói QuerySet aplicando todos os filtros válidos.
        
        Args:
            base_qs: QuerySet base já com select_related/prefetch_related
            filtros: Dicionário de filtros validados
            
        Returns:
            QuerySet filtrado
        """
        valido, erros = self.validate(filtros)
        if not valido:
            raise FilterValidationError(erros)
        
        qs = base_qs
        
        for param_name, value in filtros.items():
            if param_name not in self._param_to_fields:
                # Ignora campos não definidos no schema (ex: order_by, page_size)
                continue
            
            if value is None or value == '':
                continue
            
            # Special case: boolean False means "don't apply this filter"
            if value is False:
                continue
            
            field_defs = self._param_to_fields[param_name]
            
            for field_def in field_defs:
                # Skip parameter-only fields (order_by, page_size, etc.)
                if field_def.is_parameter:
                    continue
                    
                handler = self.LOOKUP_HANDLERS.get(field_def.lookup)
                
                if handler:
                    try:
                        # Special case: boolean true para 'gt' -> field__gt=0
                        if field_def.type == 'boolean' and field_def.lookup == 'gt' and value is True:
                            qs = handler(qs, field_def.field, 0)
                        else:
                            qs = handler(qs, field_def.field, value)
                    except (ValueError, TypeError, ArithmeticError) as e:
                        # Erro no handler = valor inválido que passou na validação
                        raise FilterValidationError([
                            f"Erro aplicando filtro {param_name}={value}: {e}"
                        ])
        
        return qs
    
    def get_schema_dict(self) -> dict:
        """Retorna schema serializável para frontend."""
        result = {}
        for f in self.schema_list:
            # Para frontend, usa o param_name como chave
            same_field_count = sum(1 for sf in self.schema_list if sf.field == f.field)
            param_name = f.field
            if same_field_count > 1:
                param_name = f"{f.field}__{f.lookup}"
            
            result[param_name] = {
                'field': f.field,
                'lookup': f.lookup,
                'type': f.type,
                'label': f.label or param_name,
                'required': f.required,
                'default': f.default,
            }
        return result


# =============================================================================
# SCHEMAS POR TIPO DE RELATÓRIO
# =============================================================================
# NOTA: O campo 'field' deve ser o caminho real do Django ORM (ex: 'conta__paciente_ref')
# O nome do parâmetro no JSON de filtros é a chave do dict (ex: 'paciente_ref')
# Para lookups range (min/max), usa-se o mesmo field base com lookup 'gte'/'lte'

BASE_UNIDADE_CONVENIO = [
    FilterField('conta__unidade_id', 'exact', 'uuid', 'Unidade'),
    FilterField('conta__convenio_id', 'exact', 'uuid', 'Convênio'),
]

# Schema para ITENS_GLOSADOS (base: ItemConta)
FILTER_SCHEMA_ITENS_GLOSADOS = [
    # Identificação do paciente/conta
    FilterField('conta__paciente_ref', 'exact', 'string', 'Paciente (hash)'),
    FilterField('conta_id', 'exact', 'uuid', 'Conta Médica'),
    FilterField('conta__numero_conta', 'icontains', 'string', 'Número da Conta'),
    FilterField('conta__numero_guia', 'icontains', 'string', 'Número da Guia'),
    
    # Tipo e classificação
    FilterField('tipo_item', 'in', 'list', 'Tipo de Item'),
    FilterField('classificacao_origem', 'in', 'list', 'Origem Classificação'),
    
    # Valores monetários (usam mesmo field base com lookups gte/lte)
    FilterField('valor_total', 'gte', 'decimal', 'Valor Total Mínimo'),
    FilterField('valor_total', 'lte', 'decimal', 'Valor Total Máximo'),
    FilterField('valor_glosado', 'gte', 'decimal', 'Valor Glosa Mínimo'),
    FilterField('valor_glosado', 'lte', 'decimal', 'Valor Glosa Máximo'),
    FilterField('valor_liberado', 'gte', 'decimal', 'Valor Liberado Mínimo'),
    FilterField('valor_liberado', 'lte', 'decimal', 'Valor Liberado Máximo'),
    
    # Glosa
    FilterField('motivo_glosa', 'in', 'list', 'Motivo Glosa (código)'),
    FilterField('valor_glosado', 'gt', 'boolean', 'Apenas com Glosa > 0'),  # special: boolean true -> valor_glosado__gt=0
    
    # Datas (via conta)
    FilterField('conta__data_atendimento', 'gte', 'date', 'Data Atendimento Início'),
    FilterField('conta__data_atendimento', 'lte', 'date', 'Data Atendimento Fim'),
    FilterField('data_utilizacao', 'gte', 'date', 'Data Utilização Início'),
    FilterField('data_utilizacao', 'lte', 'date', 'Data Utilização Fim'),
    
    # Unidade/Convênio
    *BASE_UNIDADE_CONVENIO,
    
    # Ordenação e paginação (parâmetros, não filtros de query)
    FilterField('order_by', 'exact', 'string', 'Ordenação', default='-valor_glosado', is_parameter=True),
    FilterField('page_size', 'exact', 'integer', 'Linhas por página', default=50, is_parameter=True),
    FilterField('max_pages', 'exact', 'integer', 'Máx. páginas', default=100, is_parameter=True),
]

# Schema para OPME_PROCEDIMENTO (base: ItemConta)
FILTER_SCHEMA_OPME_PROCEDIMENTO = [
    FilterField('procedimento__codigo_tuss', 'exact', 'string', 'Código TUSS do Procedimento'),
    FilterField('procedimento__descricao', 'icontains', 'string', 'Descrição do Procedimento'),
    FilterField('codigo_item', 'exact', 'string', 'Código do Item'),
    FilterField('valor_total', 'gte', 'decimal', 'Valor Total Mínimo'),
    FilterField('valor_total', 'lte', 'decimal', 'Valor Total Máximo'),
    FilterField('valor_glosado', 'gte', 'decimal', 'Valor Glosa Mínimo'),
    FilterField('valor_glosado', 'lte', 'decimal', 'Valor Glosa Máximo'),
    FilterField('conta__data_atendimento', 'gte', 'date', 'Data Início'),
    FilterField('conta__data_atendimento', 'lte', 'date', 'Data Fim'),
    *BASE_UNIDADE_CONVENIO,
    FilterField('order_by', 'exact', 'string', 'Ordenação', default='-valor_glosado', is_parameter=True),
]

# Schema para GLOSA_MOTIVO (base: Glosa)
FILTER_SCHEMA_GLOSA_MOTIVO = [
    FilterField('motivo__codigo', 'in', 'list', 'Código do Motivo'),
    FilterField('status', 'in', 'list', 'Status da Glosa'),
    FilterField('valor_glosado', 'gte', 'decimal', 'Valor Glosa Mínimo'),
    FilterField('valor_glosado', 'lte', 'decimal', 'Valor Glosa Máximo'),
    FilterField('criado_em', 'gte', 'date', 'Data Glosa Início'),
    FilterField('criado_em', 'lte', 'date', 'Data Glosa Fim'),
    *BASE_UNIDADE_CONVENIO,
    FilterField('top_n', 'exact', 'integer', 'Top N motivos', default=50, is_parameter=True),
]

# Schema para CONTAS_MEDICAS (base: ContaMedica)
FILTER_SCHEMA_CONTAS_MEDICAS = [
    FilterField('paciente_ref', 'exact', 'string', 'Paciente (hash)'),
    FilterField('numero_conta', 'icontains', 'string', 'Número da Conta'),
    FilterField('numero_guia', 'icontains', 'string', 'Número da Guia'),
    FilterField('status_conta', 'in', 'list', 'Status da Conta'),
    FilterField('valor_apresentado', 'gte', 'decimal', 'Valor Apresentado Mín'),
    FilterField('valor_apresentado', 'lte', 'decimal', 'Valor Apresentado Máx'),
    FilterField('valor_glosado', 'gte', 'decimal', 'Valor Glosado Mín'),
    FilterField('valor_glosado', 'lte', 'decimal', 'Valor Glosado Máx'),
    FilterField('data_atendimento', 'gte', 'date', 'Data Atendimento Início'),
    FilterField('data_atendimento', 'lte', 'date', 'Data Atendimento Fim'),
    FilterField('data_internacao', 'gte', 'date', 'Data Internação Início'),
    FilterField('data_internacao', 'lte', 'date', 'Data Internação Fim'),
    FilterField('unidade_id', 'exact', 'uuid', 'Unidade'),
    FilterField('convenio_id', 'exact', 'uuid', 'Convênio'),
    FilterField('order_by', 'exact', 'string', 'Ordenação', default='-data_atendimento', is_parameter=True),
]

# Schema para PAGAMENTOS (base: Pagamento)
FILTER_SCHEMA_PAGAMENTOS = [
    FilterField('conta__numero_conta', 'icontains', 'string', 'Número da Conta'),
    FilterField('referencia_lote', 'icontains', 'string', 'Referência do Lote'),
    FilterField('valor_pago', 'gte', 'decimal', 'Valor Pago Mínimo'),
    FilterField('valor_pago', 'lte', 'decimal', 'Valor Pago Máximo'),
    FilterField('data_pagamento', 'gte', 'date', 'Data Pagamento Início'),
    FilterField('data_pagamento', 'lte', 'date', 'Data Pagamento Fim'),
    FilterField('conta__unidade_id', 'exact', 'uuid', 'Unidade'),
    FilterField('conta__convenio_id', 'exact', 'uuid', 'Convênio'),
    FilterField('order_by', 'exact', 'string', 'Ordenação', default='-data_pagamento', is_parameter=True),
]

# Schema para ITENS_CLASSIFICAR (base: ItemConta)
FILTER_SCHEMA_ITENS_CLASSIFICAR = [
    FilterField('conta_id', 'exact', 'uuid', 'Conta Médica'),
    FilterField('conta__paciente_ref', 'exact', 'string', 'Paciente (hash)'),
    FilterField('classificacao_origem', 'in', 'list', 'Origem Classificação'),
    FilterField('classificacao_score', 'gte', 'integer', 'Score Mínimo'),
    FilterField('classificacao_score', 'lte', 'integer', 'Score Máximo'),
    FilterField('conta__data_atendimento', 'gte', 'date', 'Data Atendimento Início'),
    FilterField('conta__data_atendimento', 'lte', 'date', 'Data Atendimento Fim'),
    *BASE_UNIDADE_CONVENIO,
    FilterField('order_by', 'exact', 'string', 'Ordenação', default='-classificacao_score', is_parameter=True),
]

# Schema para ERROS_IMPORTACAO (base: LinhaImportacaoErro)
FILTER_SCHEMA_ERROS_IMPORTACAO = [
    FilterField('arquivo_id', 'exact', 'uuid', 'Arquivo de Importação'),
    FilterField('arquivo__nome_original', 'icontains', 'string', 'Nome do Arquivo'),
    FilterField('campo_sistema', 'in', 'list', 'Campo do Sistema'),
    FilterField('linha_numero', 'gte', 'integer', 'Linha Mínima'),
    FilterField('linha_numero', 'lte', 'integer', 'Linha Máxima'),
    FilterField('arquivo__unidade_id', 'exact', 'uuid', 'Unidade'),
    FilterField('arquivo__convenio_id', 'exact', 'uuid', 'Convênio'),
    FilterField('arquivo__criado_em', 'gte', 'date', 'Data Importação Início'),
    FilterField('arquivo__criado_em', 'lte', 'date', 'Data Importação Fim'),
]

# Schema para GLOSA_CONVENIO_UNIDADE (base: Glosa - agrupado)
FILTER_SCHEMA_GLOSA_CONVENIO_UNIDADE = [
    FilterField('criado_em', 'gte', 'date', 'Data Início'),
    FilterField('criado_em', 'lte', 'date', 'Data Fim'),
    FilterField('item__conta__unidade_id', 'exact', 'uuid', 'Unidade'),
    FilterField('item__conta__convenio_id', 'exact', 'uuid', 'Convênio'),
]

# Schema para RECUPERACAO_GLOSA (base: Glosa - agrupado)
FILTER_SCHEMA_RECUPERACAO_GLOSA = [
    FilterField('status', 'in', 'list', 'Status'),
    FilterField('criado_em', 'gte', 'date', 'Data Início'),
    FilterField('criado_em', 'lte', 'date', 'Data Fim'),
    FilterField('item__conta__unidade_id', 'exact', 'uuid', 'Unidade'),
    FilterField('item__conta__convenio_id', 'exact', 'uuid', 'Convênio'),
]

# Registro central de todos os schemas
FILTER_SCHEMAS = {
    'itens_glosados': FILTER_SCHEMA_ITENS_GLOSADOS,
    'opme_procedimento': FILTER_SCHEMA_OPME_PROCEDIMENTO,
    'glosa_motivo': FILTER_SCHEMA_GLOSA_MOTIVO,
    'contas_medicas': FILTER_SCHEMA_CONTAS_MEDICAS,
    'pagamentos': FILTER_SCHEMA_PAGAMENTOS,
    'itens_classificar': FILTER_SCHEMA_ITENS_CLASSIFICAR,
    'erros_importacao': FILTER_SCHEMA_ERROS_IMPORTACAO,
    'glosa_convenio_unidade': FILTER_SCHEMA_GLOSA_CONVENIO_UNIDADE,
    'recuperacao_glosa': FILTER_SCHEMA_RECUPERACAO_GLOSA,
}


def get_filter_engine(tipo_relatorio: str) -> FilterEngine:
    """Factory para obter engine configurado para o tipo."""
    schema = FILTER_SCHEMAS.get(tipo_relatorio)
    if not schema:
        raise ValueError(f'Tipo de relatório não suportado: {tipo_relatorio}')
    return FilterEngine(schema)


def get_schema_dict(tipo_relatorio: str) -> dict:
    """Retorna schema serializável para frontend."""
    engine = get_filter_engine(tipo_relatorio)
    return engine.get_schema_dict()