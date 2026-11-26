# Feature 012: Contas Médicas — Plano Técnico

## Visão Geral

Implementar contabilidade TISS, deep lookup por nº da conta, parser temporal de competência, filtro de categoria OPME vs demais, e KPIs reativos ao filtro na aba Contas Médicas.

---

## Arquitetura

### Serviços (apps/contas/services/)

```python
# apps/contas/services/parser_competencia.py
from dataclasses import dataclass
from datetime import date
import re

@dataclass(frozen=True)
class Competencia:
    mes: int
    ano: int
    inicio: date
    fim: date
    rotulo: str  # "MM/AAAA"

_PATTERNS = [
    # dd/mm/aaaa | dd/mm/aa | m/aaaa | mm/aa | aaaa
    (re.compile(r'^(\d{1,2})/(\d{4})$'), 'mes_ano'),
    (re.compile(r'^(\d{1,2})/(\d{2})$'), 'mes_ano_curto'),
    (re.compile(r'^(\d{1,2})/(\d{1,2})/(\d{4})$'), 'dia_mes_ano'),
    (re.compile(r'^(\d{1,2})/(\d{1,2})/(\d{2})$'), 'dia_mes_ano_curto'),
    (re.compile(r'^(\d{4})$'), 'ano'),
]

def normalizar_competencia(texto: str, hoje: date | None = None) -> Competencia:
    hoje = hoje or date.today()
    t = (texto or '').strip().replace('.', '/')
    for pat, kind in _PATTERNS:
        m = pat.match(t)
        if not m:
            continue
        if kind == 'mes_ano':
            mes, ano = int(m.group(1)), int(m.group(2))
        elif kind == 'mes_ano_curto':
            mes, ano = int(m.group(1)), _expandir_ano(int(m.group(2)), hoje)
        elif kind == 'dia_mes_ano':
            mes, ano = int(m.group(2)), int(m.group(3))
        else:  # dia_mes_ano_curto
            mes, ano = int(m.group(2)), _expandir_ano(int(m.group(3)), hoje)
        if not 1 <= mes <= 12:
            raise ValueError('competencia_invalida')
        return _montar(mes, ano)
    # só ano
    if re.match(r'^\d{4}$', t):
        return _montar(1, int(t))
    raise ValueError('competencia_invalida')

def _expandir_ano(yy: int, hoje: date) -> int:
    ano = 2000 + yy
    if ano > hoje.year + 1:
        ano -= 100
    return ano

def _montar(mes: int, ano: int) -> Competencia:
    import calendar
    fim = date(ano, mes, calendar.monthrange(ano, mes)[1])
    return Competencia(mes, ano, date(ano, mes, 1), fim, f'{mes:02d}/{ano}')
```

```python
# apps/contas/services/aggregacao_tiss.py
from decimal import Decimal
from django.db.models import Sum, Count, Q

def agregar_kpis(contas_qs):
    """Agregação SQL pura (Decimal, sem float). Pago = (apresentado - glosado) + recuperado."""
    agg = contas_qs.aggregate(
        apresentado=Sum('valor_apresentado'),
        glosado=Sum('valor_glosado'),
        recuperado=Sum('valor_recuperado'),
        qtd_contas=Count('id'),
        qtd_com_glosa=Count('id', filter=Q(valor_glosado__gt=Decimal('0.00'))),
    )
    apresentado = agg['apresentado'] or Decimal('0.00')
    glosado = agg['glosado'] or Decimal('0.00')
    recuperado = agg['recuperado'] or Decimal('0.00')
    return {
        'total_apresentado': apresentado,
        'total_glosado': glosado,
        'total_recuperado': recuperado,
        'total_pago': (apresentado - glosado) + recuperado,   # INV-01
        'qtd_contas': agg['qtd_contas'],
        'qtd_com_glosa': agg['qtd_com_glosa'],
    }
```

```python
# apps/contas/services/deep_lookup.py
def buscar_conta(numero_conta: str, unidade_id) -> ContaMedica | None:
    qs = ContaMedica.objects.filter(unidade_id=unidade_id)
    q = qs.filter(numero_conta=numero_conta.strip())
    return q.select_related('unidade', 'convenio') \
             .prefetch_related('itens', 'glosas', 'pagamentos') \
             .first()
```

### Filtros (apps/contas/filters.py)

```python
class ContaFiltro(django_filters.FilterSet):
    numero_conta = filters.CharFilter(lookup_expr='iexact')
    q = filters.CharFilter(method='filtrar_q')            # paciente_ref ou numero_guia
    competencia = filters.CharFilter(method='filtrar_competencia')
    categoria = filters.CharFilter(method='filtrar_categoria')
    status = filters.CharFilter(field_name='status_conta')

    def filtrar_competencia(self, qs, name, value):
        comp = normalizar_competencia(value)
        return qs.filter(data_atendimento__range=(comp.inicio, comp.fim))

    def filtrar_categoria(self, qs, name, value):
        # "opme" → contas que possuem >=1 item OPME; "demais" → restantes
        ids_opme = ItemConta.objects.filter(tipo_item='opme').values('conta_id')
        return qs.filter(id__in=ids_opme) if value == 'opme' else qs.exclude(id__in=ids_opme)
```

### Views (apps/contas/views.py)

```python
class ContaMedicaViewSet(ReadOnlyModelViewSet):
    serializer_class = ContaSerializer
    filterset_class = ContaFiltro
    pagination_class = OpmeCursorPagination

    def get_queryset(self):
        unidade_id = self.request.query_params.get('unidade_id') \
            or getattr(self.request, 'unidade_id_ativa', None)
        return ContaMedica.objects.filter(unidade_id=unidade_id)

    def list(self, request, *a, **kw):
        qs = self.filter_queryset(self.get_queryset())
        page = self.paginate_queryset(qs)
        data = self.get_serializer(page, many=True).data
        kpis = agregar_kpis(qs)  # reagrega sobre o recorte filtrado (RN-012-02)
        return self.get_paginated_response({'results': data, 'totais': kpis})

    @action(detail=False, methods=['get'], url_path='parser-competencia')
    def parser_competencia(self, request):
        try:
            comp = normalizar_competencia(request.query_params.get('texto', ''))
            return Response({'competencia': comp.rotulo, 'inicio': comp.inicio, 'fim': comp.fim})
        except ValueError:
            return Response({'code': 'INVALID_COMPETENCIA'}, status=422)

    @action(detail=True, methods=['post'], url_path='itens/(?P<item_id>[^/.]+)/categoria')
    def set_categoria(self, request, pk=None, item_id=None):
        item = self.get_queryset().get(pk=pk).itens.get(pk=item_id)
        tipo = request.data.get('tipo_item')
        item.tipo_item = 'opme' if tipo == 'opme' else 'outro'
        # Efeito colateral → dicionário dinâmico (Feature 016)
        registrar_regra_dicionario(item, tipo, request.user)
        item.save(update_fields=['tipo_item', 'atualizado_em'])
        return Response(ItemContaSerializer(item).data)
```

### Migração

- Nenhuma nova migração estrutural obrigatória para Contas (campos já existem). Se necessário, adicionar índice em `numero_conta` (já existe).

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `test_parser_competencia.py` | `01/2026`, `01/26`, `1/2026`, `15/01/2026`, `31/01/26` → `01/2026`; `13/2026` → erro; ano curto/limiar |
| `test_kpis_tiss.py` | Fórmula V_pago; reatividade ao filtro de competência |
| `test_deep_lookup.py` | Busca por nº da conta retorna conta completa + itens |
| `test_filtro_categoria.py` | `opme` vs `demais` |
| `test_filtro_status.py` | Sem "Não Recebida"; `em_recurso` espelha itens glosados |
| `test_isolamento_hospital.py` | Alternar unidade não vaza dados |

---

## Estimativa de Esforço

| Fase | Esforço |
|------|---------|
| Serviços | 1 dia |
| Filtros + Views | 1 dia |
| KPIs reativos | 0.5 dia |
| Testes | 1 dia |
| **Total** | **~3.5 dias** |

---

## Status: 📋 **Planejado — Aguardando Priorização**