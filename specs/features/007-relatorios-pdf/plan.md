# Feature 007: Geração de Relatórios PDF — Plano Técnico

## Visão Geral

Esta feature **estende o app `relatorios` existente** (models, views, serializers, frontend) implementando:
1. **Task Celery** para geração assíncrona de PDF
2. **Engine de filtros dinâmicos** por tipo de relatório
3. **Templates PDF** (Jinja2 + WeasyPrint) por `TipoRelatorio`
4. **Endpoint de download seguro** + WebSocket notificação
5. **Integração frontend** (botão exportar real, progresso, histórico)

---

## Arquitetura

```
┌─────────────────────────────────────────────────────────────────┐
│                        RELATORIO ENGINE                         │
├─────────────────────────────────────────────────────────────────┤
│  1. FILTER ENGINE (backend/apps/relatorios/filters.py)         │
│     - FilterSchema por TipoRelatorio (JSON Schema + validação) │
│     - QueryBuilder: monta QuerySet otimizado (select_related,   │
│       prefetch_related, only, defer)                           │
│     - Suporta: exact, in, range, gt/lt, isnull, boolean        │
│                                                                 │
│  2. PDF RENDERER (backend/apps/relatorios/pdf_renderer.py)     │
│     - TemplateRegistry: mapeia TipoRelatorio → template HTML   │
│     - ContextBuilder: monta dict {header, rows, totals, meta}  │
│     - WeasyPrint: HTML(string) → PDF(bytes)                    │
│     - Streaming: gera em chunks para >10k linhas               │
│                                                                 │
│  3. CELERY TASK (backend/apps/relatorios/tasks.py)             │
│     - gerar_pdf_relatorio(relatorio_id)                        │
│     - Progresso: atualiza RelatorioExportacao a cada N linhas  │
│     - Limites: max_linhas=50k, timeout=600s, max_mem=500MB     │
│                                                                 │
│  4. DOWNLOAD VIEW (backend/apps/relatorios/views.py)           │
│     - GET /relatorios/{id}/download/ → FileResponse streaming  │
│     - Signed URL opcional (expira 1h)                          │
└─────────────────────────────────────────────────────────────────┘
```

---

## Novos Arquivos / Modificações

### 1. Filter Engine (`backend/apps/relatorios/filters.py`)

```python
from django.db.models import Q, QuerySet
from typing import Any
from dataclasses import dataclass

@dataclass
class FilterField:
    field: str           # campo do model (ex: 'conta__paciente_ref')
    lookup: str = 'exact'  # exact, in, range, gte, lte, isnull, icontains
    type: str = 'string'   # string, integer, decimal, date, boolean, uuid
    label: str = ''        # label para UI

# Schema por tipo de relatório
FILTER_SCHEMAS = {
    'itens_glosados': [
        FilterField('conta__paciente_ref', 'exact', 'string', 'Paciente (hash)'),
        FilterField('tipo_item', 'in', 'list<string>', 'Tipo Item'),
        FilterField('valor_glosado', 'range', 'decimal', 'Valor Glosa (min/max)'),
        FilterField('motivo_glosa', 'in', 'list<string>', 'Motivo Glosa'),
        FilterField('conta__data_atendimento', 'range', 'date', 'Período Atendimento'),
        FilterField('conta__convenio_id', 'exact', 'uuid', 'Convênio'),
        FilterField('conta__unidade_id', 'exact', 'uuid', 'Unidade'),
        FilterField('valor_glosado__gt', 'exact', 'boolean', 'Apenas com Glosa'),
    ],
    'opme_procedimento': [
        FilterField('procedimento__codigo_tuss', 'exact', 'string', 'Código TUSS'),
        FilterField('conta__data_atendimento', 'range', 'date', 'Período'),
        FilterField('conta__convenio_id', 'exact', 'uuid', 'Convênio'),
        FilterField('valor_glosado', 'range', 'decimal', 'Valor Glosa'),
    ],
    # ... demais tipos
}

class FilterEngine:
    def __init__(self, schema: list[FilterField]):
        self.schema = {f.field: f for f in schema}
    
    def validate(self, filtros: dict) -> tuple[bool, list[str]]:
        """Valida filtros contra schema. Retorna (valido, erros)."""
        ...
    
    def build_queryset(self, base_qs: QuerySet, filtros: dict) -> QuerySet:
        """Aplica filtros válidos ao QuerySet."""
        for field_name, value in filtros.items():
            if field_name not in self.schema:
                continue
            f = self.schema[field_name]
            base_qs = self._apply_filter(base_qs, f, value)
        return base_qs
    
    def _apply_filter(self, qs: QuerySet, field: FilterField, value: Any) -> QuerySet:
        if field.lookup == 'range' and isinstance(value, dict):
            if 'min' in value: qs = qs.filter(**{f'{field.field}__gte': value['min']})
            if 'max' in value: qs = qs.filter(**{f'{field.field}__lte': value['max']})
        elif field.lookup == 'in' and isinstance(value, list):
            qs = qs.filter(**{f'{field.field}__in': value})
        elif field.lookup == 'exact':
            qs = qs.filter(**{field.field: value})
        # ... demais lookups
        return qs
```

### 2. PDF Renderer (`backend/apps/relatorios/pdf_renderer.py`)

```python
from weasyprint import HTML, CSS
from jinja2 import Environment, FileSystemLoader, select_autoescape
from decimal import Decimal
from typing import Iterator
import tempfile
import os

TEMPLATE_DIR = os.path.join(os.path.dirname(__file__), 'templates')

class PDFRenderer:
    def __init__(self):
        self.jinja_env = Environment(
            loader=FileSystemLoader(TEMPLATE_DIR),
            autoescape=select_autoescape(['html', 'xml']),
        )
        # CSS base para todos os relatórios
        self.base_css = CSS(string='''
            @page { size: A4 landscape; margin: 1.5cm; 
                    @bottom-center { content: "Página " counter(page) " de " counter(pages); 
                                     font-size: 8pt; color: #666; } }
            body { font-family: "DejaVu Sans", sans-serif; font-size: 9pt; }
            table { width: 100%; border-collapse: collapse; }
            th, td { border: 1px solid #ddd; padding: 3px 5px; text-align: left; }
            th { background: #f5f5f5; font-weight: bold; position: sticky; top: 0; }
            .header { text-align: center; margin-bottom: 10px; }
            .header h1 { font-size: 14pt; margin: 0; }
            .header .meta { font-size: 8pt; color: #666; }
            .totals { font-weight: bold; background: #fafafa; }
            .subtotal { background: #f0f0f0; font-weight: bold; }
            .footer { font-size: 7pt; color: #999; text-align: center; margin-top: 10px; }
            .currency { text-align: right; }
            .number { text-align: right; }
        ''')
    
    def render(self, tipo_relatorio: str, context: dict) -> bytes:
        """Renderiza PDF completo em memória (para <10k linhas)."""
        template = self.jinja_env.get_template(f'{tipo_relatorio}.html')
        html = template.render(**context)
        return HTML(string=html).write_pdf(stylesheets=[self.base_css])
    
    def render_streaming(self, tipo_relatorio: str, context: dict, 
                         chunk_size: int = 1000) -> Iterator[bytes]:
        """Gera PDF em streaming para datasets grandes.
        Usa WeasyPrint com chunking manual de HTML."""
        # Implementação: divide rows em chunks, renderiza páginas individuais,
        # concatena PDFs com PyPDF2 ou similar
        ...

# Context Builders por tipo
def build_context_itens_glosados(rows: list[dict], filtros: dict, 
                                  meta: dict) -> dict:
    # Agrupa por conta para subtotais
    from itertools import groupby
    from operator import itemgetter
    
    rows_sorted = sorted(rows, key=itemgetter('conta__numero_conta'))
    grouped = []
    for conta, items in groupby(rows_sorted, key=itemgetter('conta__numero_conta')):
        items_list = list(items)
        subtotal = {
            'conta': conta,
            'qtd': len(items_list),
            'valor_total': sum(Decimal(i['valor_total']) for i in items_list),
            'valor_glosado': sum(Decimal(i['valor_glosado']) for i in items_list),
        }
        grouped.append({'conta': conta, 'items': items_list, 'subtotal': subtotal})
    
    totals = {
        'total_itens': len(rows),
        'total_contas': len(grouped),
        'valor_total': sum(Decimal(r['valor_total']) for r in rows),
        'valor_glosado': sum(Decimal(r['valor_glosado']) for r in rows),
    }
    
    return {
        'tipo': 'itens_glosados',
        'title': 'Relatório de Itens Glosados',
        'filtros_aplicados': filtros,
        'meta': meta,  # {unidade, periodo, gerado_em, relatorio_id, importacao_hash}
        'groups': grouped,
        'totals': totals,
        'columns': [  # definição de colunas para template
            {'field': 'codigo_item', 'label': 'Código', 'width': '80px'},
            {'field': 'descricao', 'label': 'Descrição', 'width': 'auto'},
            {'field': 'tipo_item', 'label': 'Tipo', 'width': '100px'},
            {'field': 'valor_total', 'label': 'Total', 'class': 'currency', 'format': 'currency'},
            {'field': 'valor_liberado', 'label': 'Liberado', 'class': 'currency', 'format': 'currency'},
            {'field': 'valor_glosado', 'label': 'Glosa', 'class': 'currency', 'format': 'currency'},
            {'field': 'motivo_glosa', 'label': 'Motivo', 'width': '80px'},
            {'field': 'justificativa', 'label': 'Justificativa', 'width': '150px'},
        ]
    }
```

### 3. Templates HTML (`backend/apps/relatorios/templates/`)

```
backend/apps/relatorios/templates/
├── base.html              # Layout base (cabeçalho, rodapé, CSS)
├── itens_glosados.html    # Tabela com agrupamento por conta + subtotais
├── opme_procedimento.html # Agrupado por procedimento TUSS
├── glosa_motivo.html      # Ranking com barras visuais
├── contas_medicas.html    # Lista simples com totais
├── pagamentos.html        # Lista com totais por lote
└── erros_importacao.html  # Tabela erros
```

**Exemplo `itens_glosados.html`:**
```html
{% extends "base.html" %}

{% block content %}
<div class="header">
    <h1>{{ title }}</h1>
    <div class="meta">
        Unidade: {{ meta.unidade_nome }} | 
        Período: {{ filtros_aplicados.data_inicio }} a {{ filtros_aplicados.data_fim }} | 
        Gerado: {{ meta.gerado_em|date:"d/m/Y H:i" }}
    </div>
</div>

{% for group in groups %}
<table>
    <thead>
        <tr>
            {% for col in columns %}<th style="width: {{ col.width }}">{{ col.label }}</th>{% endfor %}
        </tr>
    </thead>
    <tbody>
        {% for item in group.items %}
        <tr>
            {% for col in columns %}
            <td class="{{ col.class|default:'' }}">
                {% if col.format == 'currency' %}
                    {{ item[col.field]|floatformat:2|floatformat:"g"|default:"0,00" }}
                {% else %}
                    {{ item[col.field]|default:"—" }}
                {% endif %}
            </td>
            {% endfor %}
        </tr>
        {% endfor %}
        <!-- Subtotal da conta -->
        <tr class="subtotal">
            <td colspan="2">Subtotal Conta {{ group.conta }}</td>
            <td></td>
            <td class="currency">{{ group.subtotal.valor_total|floatformat:2 }}</td>
            <td class="currency">{{ group.subtotal.valor_liberado|floatformat:2 }}</td>
            <td class="currency">{{ group.subtotal.valor_glosado|floatformat:2 }}</td>
            <td colspan="2"></td>
        </tr>
    </tbody>
</table>
{% endfor %}

<!-- Total Geral -->
<table>
    <tfoot>
        <tr class="totals">
            <td colspan="2">TOTAL GERAL ({{ totals.total_contas }} contas, {{ totals.total_itens }} itens)</td>
            <td></td>
            <td class="currency">{{ totals.valor_total|floatformat:2 }}</td>
            <td class="currency">{{ totals.valor_liberado|floatformat:2 }}</td>
            <td class="currency">{{ totals.valor_glosado|floatformat:2 }}</td>
            <td colspan="2"></td>
        </tr>
    </tfoot>
</table>
{% endblock %}
```

### 4. Celery Task (`backend/apps/relatorios/tasks.py`)

```python
from celery import shared_task
from django.utils import timezone
from django.db import connection
from apps.relatorios.models import RelatorioExportacao
from apps.relatorios.filters import FilterEngine, FILTER_SCHEMAS
from apps.relatorios.pdf_renderer import PDFRenderer, build_context_itens_glosados
from apps.contas.models import ItemConta
import logging

logger = logging.getLogger(__name__)

MAX_LINHAS = 50_000
CHUNK_SIZE = 1000

@shared_task(bind=True, max_retries=2, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=300)
def gerar_pdf_relatorio(self, relatorio_id: str):
    relatorio = RelatorioExportacao.objects.select_related('unidade').get(id=relatorio_id)
    
    relatorio.status = 'processando'
    relatorio.save(update_fields=['status'])
    
    try:
        # 1. Valida filtros
        schema = FILTER_SCHEMAS.get(relatorio.tipo)
        if not schema:
            raise ValueError(f'Tipo de relatório não suportado: {relatorio.tipo}')
        
        engine = FilterEngine(schema)
        valido, erros = engine.validate(relatorio.filtros)
        if not valido:
            raise ValueError(f'Filtros inválidos: {"; ".join(erros)}')
        
        # 2. Monta QuerySet base
        if relatorio.tipo == 'itens_glosados':
            qs = ItemConta.objects.filter(valor_glosado__gt=0).select_related(
                'conta__unidade', 'conta__convenio', 'procedimento'
            ).only(
                'id', 'conta__numero_conta', 'conta__paciente_ref', 'conta__data_atendimento',
                'conta__unidade__nome', 'conta__convenio__nome',
                'codigo_item', 'descricao', 'tipo_item', 'valor_total', 
                'valor_liberado', 'valor_glosado', 'motivo_glosa', 'justificativa',
                'linha_origem', 'arquivo_importacao_id'
            )
        # ... demais tipos
        
        if relatorio.unidade_id:
            qs = qs.filter(conta__unidade_id=relatorio.unidade_id)
        
        # 3. Aplica filtros
        qs = engine.build_queryset(qs, relatorio.filtros)
        
        # 4. Ordenação
        order_by = relatorio.filtros.get('order_by', '-valor_glosado')
        qs = qs.order_by(order_by)
        
        # 5. Conta total (para validar limite)
        total = qs.count()
        if total > MAX_LINHAS:
            raise ValueError(f'Limite de {MAX_LINHAS} linhas excedido ({total}). Aplique mais filtros.')
        
        relatorio.total_registros = total
        relatorio.save(update_fields=['total_registros'])
        
        # 6. Busca dados (streaming com iterator para memória constante)
        rows = []
        for obj in qs.iterator(chunk_size=CHUNK_SIZE):
            rows.append({
                'conta__numero_conta': obj.conta.numero_conta,
                'conta__paciente_ref': obj.conta.paciente_ref,
                'conta__data_atendimento': obj.conta.data_atendimento,
                'conta__unidade__nome': obj.conta.unidade.nome if obj.conta.unidade else '',
                'conta__convenio__nome': obj.conta.convenio.nome if obj.conta.convenio else '',
                'codigo_item': obj.codigo_item,
                'descricao': obj.descricao,
                'tipo_item': obj.tipo_item,
                'valor_total': str(obj.valor_total),
                'valor_liberado': str(obj.valor_liberado),
                'valor_glosado': str(obj.valor_glosado),
                'motivo_glosa': obj.motivo_glosa or '',
                'justificativa': obj.justificativa or '',
                'linha_origem': obj.linha_origem,
                'arquivo_importacao_id': str(obj.arquivo_importacao_id) if obj.arquivo_importacao_id else '',
            })
            
            # Progresso a cada chunk
            if len(rows) % CHUNK_SIZE == 0:
                relatorio.total_registros = len(rows)
                relatorio.save(update_fields=['total_registros'])
        
        # 7. Constrói contexto e renderiza PDF
        meta = {
            'unidade_nome': relatorio.unidade.nome if relatorio.unidade else 'Todas',
            'periodo': f"{relatorio.filtros.get('data_inicio', '')} a {relatorio.filtros.get('data_fim', '')}",
            'gerado_em': timezone.now(),
            'relatorio_id': str(relatorio.id),
            'importacao_hash': _get_importacao_hash(rows),  # pega hash da primeira importação
        }
        
        if relatorio.tipo == 'itens_glosados':
            context = build_context_itens_glosados(rows, relatorio.filtros, meta)
        # ... demais tipos
        
        renderer = PDFRenderer()
        pdf_bytes = renderer.render(relatorio.tipo, context)
        
        # 8. Salva PDF no storage
        from django.core.files.base import ContentFile
        filename = f'relatorio_{relatorio.tipo}_{relatorio.id}.pdf'
        relatorio.arquivo.save(filename, ContentFile(pdf_bytes), save=False)
        
        # 9. Finaliza
        relatorio.status = 'concluido'
        relatorio.concluido_em = timezone.now()
        relatorio.total_registros = len(rows)
        relatorio.save(update_fields=['status', 'concluido_em', 'total_registros', 'arquivo'])
        
        # 10. Notifica via WebSocket (se configurado)
        _notify_completion(relatorio)
        
        logger.info(f'Relatório {relatorio_id} gerado: {len(rows)} linhas, {len(pdf_bytes)} bytes')
        
    except Exception as e:
        logger.exception(f'Erro gerando relatório {relatorio_id}')
        relatorio.status = 'erro'
        relatorio.erro_mensagem = str(e)
        relatorio.concluido_em = timezone.now()
        relatorio.save(update_fields=['status', 'erro_mensagem', 'concluido_em'])
        raise

def _get_importacao_hash(rows: list) -> str:
    """Pega hash da primeira importação dos itens."""
    if rows and rows[0].get('arquivo_importacao_id'):
        from apps.importacao.models import ArquivoImportacao
        try:
            imp = ArquivoImportacao.objects.only('hash_sha256').get(id=rows[0]['arquivo_importacao_id'])
            return imp.hash_sha256[:16]
        except:
            pass
    return 'N/A'

def _notify_completion(relatorio: RelatorioExportacao):
    """Envia notificação WebSocket (placeholder)."""
    try:
        from channels.layers import get_channel_layer
        from asgiref.sync import async_to_sync
        channel_layer = get_channel_layer()
        if channel_layer:
            async_to_sync(channel_layer.group_send)(
                f'relatorios_{relatorio.solicitado_por_id}',
                {'type': 'relatorio_pronto', 'relatorio_id': str(relatorio.id), 'status': relatorio.status}
            )
    except:
        pass  # WebSocket não configurado
```

### 5. Views - Download Endpoint (`backend/apps/relatorios/views.py` - adição)

```python
from django.http import FileResponse, Http404
from rest_framework.decorators import action
from rest_framework.response import Response

class RelatorioExportacaoViewSet(viewsets.ModelViewSet):
    # ... existente ...
    
    @action(detail=True, methods=['get'])
    def download(self, request, pk=None):
        """Download seguro do PDF gerado."""
        relatorio = self.get_object()
        
        if relatorio.status != 'concluido' or not relatorio.arquivo:
            return Response({
                'error': {'code': 404, 'message': 'Relatório não disponível para download'}
            }, status=404)
        
        # Streaming response para arquivos grandes
        response = FileResponse(
            relatorio.arquivo.open('rb'),
            content_type='application/pdf',
            as_attachment=True,
            filename=f'relatorio_{relatorio.tipo}_{relatorio.id}.pdf'
        )
        response['Content-Length'] = relatorio.arquivo.size
        response['X-Content-Type-Options'] = 'nosniff'
        return response
    
    @action(detail=True, methods=['get'])
    def preview(self, request, pk=None):
        """Preview JSON dos primeiros 100 registros (para UI)."""
        relatorio = self.get_object()
        schema = FILTER_SCHEMAS.get(relatorio.tipo)
        if not schema:
            return Response({'error': 'Tipo não suportado'}, status=400)
        
        engine = FilterEngine(schema)
        qs = self._get_base_queryset(relatorio.tipo)
        if relatorio.unidade_id:
            qs = qs.filter(conta__unidade_id=relatorio.unidade_id)
        qs = engine.build_queryset(qs, relatorio.filtros)
        order_by = relatorio.filtros.get('order_by', '-valor_glosado')
        qs = qs.order_by(order_by)[:100]
        
        data = list(qs.values(...))  # campos relevantes
        return Response({'preview': data, 'total_estimado': qs.count()})
```

### 6. Frontend - Integração Real (`frontend/lib/features/relatorios/`)

**Alterações no `relatorios_screen.dart`:**
- `_generateReport()` chama `POST /relatorios/` → recebe `relatorio_id` → polling `GET /relatorios/{id}/` até `status=concluido` → habilita download
- Mostra progress bar real (baseado em `total_registros` atualizado pela task)
- Botão "Download PDF" chama `GET /relatorios/{id}/download/`
- Lista históricos com status, data, download

---

## Migrações

```bash
# Verificar se models atuais já suportam tudo
python manage.py makemigrations relatorios --dry-run
# Provavelmente nenhuma migração necessária (models já completos)
```

---

## Dependências

```bash
# requirements.txt / pyproject.toml
weasyprint>=60.0          # HTML/CSS → PDF (usa Cairo, Pango)
jinja2>=3.1               # Templates HTML
cairosvg                  # Dependência do WeasyPrint para SVG
# No Dockerfile: instalar libs de sistema
# apt-get install -y libcairo2 libpango-1.0-0 libgdk-pixbuf2.0-0 libffi-dev
```

**Dockerfile (adição):**
```dockerfile
RUN apt-get update && apt-get install -y --no-install-recommends \
    libcairo2 libpango-1.0-0 libgdk-pixbuf2.0-0 libffi-dev \
    && rm -rf /var/lib/apt/lists/*
```

---

## Testes

| Teste | Descrição |
|-------|-----------|
| `test_filtros_itens_glosados` | Valida FilterEngine: exact, in, range, boolean |
| `test_pdf_render_itens_glosados` | Renderiza HTML → PDF, verifica bytes, cabeçalho, totais |
| `test_task_gerar_pdf_sucesso` | Task completa: pendente → processando → concluido, arquivo salvo |
| `test_task_limite_linhas` | 51k linhas → status=erro com mensagem |
| `test_download_endpoint` | GET /relatorios/{id}/download/ retorna FileResponse PDF |
| `test_preview_endpoint` | GET /relatorios/{id}/preview/ retorna 100 registros |
| `test_filtro_salvo_integracao` | Cria FiltroSalvo → usa no relatório → PDF idêntico |
| `test_rastreabilidade_rodapé` | PDF contém relatorio_id, importacao_hash, data |

---

## Estimativa de Esforço

| Fase | Tasks | Estimativa |
|------|-------|------------|
| Filter Engine + Schemas | 6 | 1 dia |
| PDF Renderer + Templates | 8 | 1.5 dias |
| Celery Task + Progresso | 5 | 1 dia |
| Views (download, preview) | 3 | 0.5 dia |
| Frontend (polling, download, progresso) | 6 | 1 dia |
| Testes + Validação | 8 | 1 dia |
| **Total** | **36** | **~6 dias** |

---

## Rastreabilidade (Regra → Componente → Teste)

| Regra | Componente | Teste |
|-------|------------|-------|
| RN-001 (async) | `gerar_pdf_relatorio` task | `test_task_gerar_pdf_sucesso` |
| RN-002 (filtros dinâmicos) | `FilterEngine` + `FILTER_SCHEMAS` | `test_filtros_itens_glosados` |
| RN-003 (filtros compostos) | `FilterEngine._apply_filter` | `test_filtros_compostos` |
| RN-004 (paginação) | Template `itens_glosados.html` + `page_size` | `test_pdf_paginacao` |
| RN-005 (template por tipo) | `PDFRenderer` + `templates/*.html` | `test_pdf_template_por_tipo` |
| RN-006 (totais/subtotais) | `build_context_itens_glosados` | `test_pdf_totais_subtotais` |
| RN-007 (rastreabilidade) | `meta.importacao_hash` no rodapé | `test_rastreabilidade_rodapé` |
| RN-008 (filtros salvos) | `FiltroSalvoViewSet` + frontend | `test_filtro_salvo_integracao` |
| RN-009 (limites) | `MAX_LINHAS` check na task | `test_task_limite_linhas` |
| RN-010 (histórico) | `RelatorioExportacaoViewSet.list` | `test_historico_listagem` |
| RN-011 (download seguro) | `download` action + FileResponse | `test_download_endpoint` |
| RN-012 (notificação) | `_notify_completion` (WebSocket) | `test_notificacao_conclusao` |