"""
Tasks Celery para Relatórios - Feature 007
==========================================

Task assíncrona para geração de PDFs com progresso em tempo real.
"""

import logging

from celery import shared_task
from django.utils import timezone

logger = logging.getLogger(__name__)

# Limites de segurança
MAX_LINHAS = 50_000
CHUNK_SIZE = 1000
PROGRESS_UPDATE_INTERVAL = 500  # Atualiza progresso a cada N linhas


# Mapeamento de tipo -> QuerySet base
def _get_base_queryset(tipo_relatorio: str):
    """Retorna QuerySet base otimizado para cada tipo de relatório."""
    if tipo_relatorio == 'itens_glosados':
        from apps.contas.models import ItemConta
        return ItemConta.objects.filter(valor_glosado__gt=0).select_related(
            'conta__unidade', 'conta__convenio', 'conta__arquivo_importacao'
        ).only(
            'id', 'conta__numero_conta', 'conta__paciente_ref', 'conta__data_atendimento',
            'conta__unidade__nome', 'conta__convenio__nome',
            'codigo_item', 'descricao', 'tipo_item', 'valor_total',
            'valor_liberado', 'valor_glosado', 'valor_recuperado',
            'motivo_glosa', 'justificativa', 'quantidade', 'valor_unitario',
            'linha_origem', 'conta__arquivo_importacao_id', 'procedimento'
        )
    
    elif tipo_relatorio == 'opme_procedimento':
        from apps.contas.models import ItemConta
        return ItemConta.objects.filter(tipo_item__in=['opme', 'agregado_mat_med_opme']).select_related(
            'procedimento', 'conta__unidade', 'conta__convenio'
        ).only(
            'id', 'procedimento__codigo_tuss', 'procedimento__descricao',
            'codigo_item', 'descricao', 'valor_total', 'valor_glosado',
            'conta__data_atendimento', 'conta__unidade_id', 'conta__convenio_id'
        )
    
    elif tipo_relatorio == 'glosa_motivo':
        from apps.glosas.models import Glosa
        return Glosa.objects.select_related(
            'motivo', 'item__conta__unidade', 'item__conta__convenio'
        ).only(
            'id', 'motivo__codigo', 'motivo__descricao', 'status',
            'valor_glosado', 'valor_recuperado', 'criado_em',
            'item__conta__unidade__nome', 'item__conta__convenio__nome'
        )
    
    elif tipo_relatorio == 'contas_medicas':
        from apps.contas.models import ContaMedica
        return ContaMedica.objects.select_related(
            'unidade', 'convenio'
        ).only(
            'id', 'numero_conta', 'numero_guia', 'paciente_ref',
            'data_atendimento', 'status_conta',
            'valor_apresentado', 'valor_glosado', 'valor_recuperado', 'valor_pago',
            'unidade__nome', 'convenio__nome'
        )
    
    elif tipo_relatorio == 'pagamentos':
        from apps.pagamentos.models import Pagamento
        return Pagamento.objects.select_related(
            'conta__unidade', 'conta__convenio'
        ).only(
            'id', 'conta__numero_conta', 'conta__unidade__nome', 'conta__convenio__nome',
            'data_pagamento', 'valor_pago', 'referencia_lote'
        )
    
    elif tipo_relatorio == 'itens_classificar':
        from apps.contas.models import ItemConta
        return ItemConta.objects.filter(tipo_item='outro').select_related(
            'conta__unidade', 'conta__convenio'
        ).only(
            'id', 'conta__numero_conta', 'codigo_item', 'descricao',
            'classificacao_origem', 'classificacao_score', 'classificacao_motivo',
            'conta__data_atendimento', 'conta__unidade_id', 'conta__convenio_id'
        )
    
    elif tipo_relatorio == 'erros_importacao':
        from apps.importacao.models import LinhaImportacaoErro
        return LinhaImportacaoErro.objects.select_related(
            'arquivo__unidade', 'arquivo__convenio'
        ).only(
            'id', 'arquivo__nome_original', 'linha_numero', 'coluna',
            'campo_sistema', 'motivo', 'valor_encontrado',
            'arquivo__unidade_id', 'arquivo__convenio_id', 'arquivo__criado_em'
        )
    
    elif tipo_relatorio == 'glosa_convenio_unidade':
        from apps.glosas.models import Glosa
        return Glosa.objects.select_related(
            'item__conta__unidade', 'item__conta__convenio'
        ).only(
            'id', 'item__conta__unidade__nome', 'item__conta__convenio__nome',
            'valor_glosado', 'valor_recuperado'
        )
    
    elif tipo_relatorio == 'recuperacao_glosa':
        from apps.glosas.models import Glosa
        return Glosa.objects.select_related(
            'item__conta__unidade'
        ).only(
            'id', 'status', 'valor_glosado', 'valor_recuperado',
            'item__conta__unidade_id'
        )
    
    raise ValueError(f'Tipo de relatório não suportado: {tipo_relatorio}')


@shared_task(bind=True, max_retries=2, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=300)
def gerar_pdf_relatorio(self, relatorio_id: str):
    """
    Task assíncrona para gerar relatório em PDF.
    
    Fluxo:
    1. Carrega relatório e valida filtros
    2. Monta QuerySet base por tipo
    3. Aplica FilterEngine + ordenação
    3. Conta total → valida limite 50k
    4. Streaming com iterator(chunk_size=1000) → monta rows
    5. Atualiza progresso a cada chunk
    6. Chama PDFRenderer.build_context() + render()
    7. Salva PDF no storage
    8. Atualiza status=concluido + notifica WebSocket
    """
    from apps.relatorios.filters import (
        FILTER_SCHEMAS,
        FilterEngine,
        FilterValidationError,
    )
    from apps.relatorios.models import RelatorioExportacao
    from apps.relatorios.pdf_renderer import PDFRenderer
    
    try:
        relatorio = RelatorioExportacao.objects.select_related('unidade').get(id=relatorio_id)
    except RelatorioExportacao.DoesNotExist:
        logger.error(f'Relatório {relatorio_id} não encontrado')
        return
    
    logger.info(f'Iniciando geração PDF relatório {relatorio_id} (tipo={relatorio.tipo})')
    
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
            raise FilterValidationError(erros)
        
        # 2. Monta QuerySet base
        qs = _get_base_queryset(relatorio.tipo)
        
        # Filtro por unidade (se especificado no relatório)
        if relatorio.unidade_id:
            if relatorio.tipo in ['glosa_motivo', 'glosa_convenio_unidade', 'recuperacao_glosa']:
                # Glosa usa item__conta__unidade
                qs = qs.filter(item__conta__unidade_id=relatorio.unidade_id)
            elif relatorio.tipo == 'erros_importacao':
                qs = qs.filter(arquivo__unidade_id=relatorio.unidade_id)
            else:
                # Demais usam conta__unidade
                qs = qs.filter(conta__unidade_id=relatorio.unidade_id)
        
        # 3. Aplica filtros + ordenação
        qs = engine.build_queryset(qs, relatorio.filtros)
        
        order_by = relatorio.filtros.get('order_by', '-valor_glosado')
        # Valida order_by para evitar SQL injection
        allowed_order_fields = {
            'itens_glosados': ['valor_total', 'valor_glosado', 'valor_liberado', 'codigo_item', 'conta__numero_conta'],
            'opme_procedimento': ['valor_total', 'valor_glosado', 'procedimento__codigo_tuss'],
            'glosa_motivo': ['valor_glosado', 'motivo__codigo'],
            'contas_medicas': ['valor_apresentado', 'valor_glosado', 'data_atendimento'],
            'pagamentos': ['valor_pago', 'data_pagamento'],
            'itens_classificar': ['classificacao_score', 'conta__numero_conta'],
            'erros_importacao': ['linha_numero', 'arquivo__nome_original'],
            'glosa_convenio_unidade': ['valor_glosado'],
            'recuperacao_glosa': ['valor_glosado', 'status'],
        }
        
        allowed = allowed_order_fields.get(relatorio.tipo, [])
        order_field = order_by.lstrip('-')
        if order_field in allowed:
            qs = qs.order_by(order_by)
        else:
            qs = qs.order_by('-valor_glosado')
        
        # 4. Conta total → valida limite 50k
        total_estimado = qs.count()
        if total_estimado > MAX_LINHAS:
            raise ValueError(f'Limite de {MAX_LINHAS} linhas excedido ({total_estimado}). Aplique mais filtros.')
        
        relatorio.total_registros = total_estimado
        relatorio.save(update_fields=['total_registros'])
        
        logger.info(f'Relatório {relatorio_id}: {total_estimado} linhas para processar')
        
        # 5. Streaming com iterator(chunk_size=1000) → monta rows
        rows = []
        
        for processados, obj in enumerate(qs.iterator(chunk_size=CHUNK_SIZE), 1):
            rows.append(_serialize_row(obj, relatorio.tipo))
            
            # Progresso a cada PROGRESS_UPDATE_INTERVAL linhas
            if processados % PROGRESS_UPDATE_INTERVAL == 0:
                relatorio.total_registros = processados
                relatorio.save(update_fields=['total_registros'])
                logger.debug(f'Relatório {relatorio_id}: {processados}/{total_estimado} processados')
        
        # 6. Constrói contexto e renderiza PDF
        meta = {
            'unidade_nome': relatorio.unidade.nome if relatorio.unidade else 'Todas',
            'periodo': _format_periodo(relatorio.filtros),
            'gerado_em': timezone.now().strftime('%d/%m/%Y %H:%M'),
            'relatorio_id': str(relatorio.id),
            'importacao_hash': _get_importacao_hash(rows),
        }
        
        renderer = PDFRenderer()
        context = renderer.build_context(relatorio.tipo, rows, relatorio.filtros, meta)
        pdf_bytes = renderer.render(relatorio.tipo, context)
        
        # 7. Salva PDF no storage
        from django.core.files.base import ContentFile
        filename = f'relatorio_{relatorio.tipo}_{relatorio.id}.pdf'
        relatorio.arquivo.save(filename, ContentFile(pdf_bytes), save=False)
        
        # 8. Finaliza
        relatorio.status = 'concluido'
        relatorio.concluido_em = timezone.now()
        relatorio.total_registros = len(rows)
        relatorio.save(update_fields=['status', 'concluido_em', 'total_registros', 'arquivo'])
        
        # 9. Notifica WebSocket
        _notify_completion(relatorio)
        
        logger.info(f'Relatório {relatorio_id} gerado com sucesso: {len(rows)} linhas, {len(pdf_bytes)} bytes')
        
    except FilterValidationError as e:
        logger.error(f'Filtros inválidos relatório {relatorio_id}: {e.errors}')
        relatorio.status = 'erro'
        relatorio.erro_mensagem = f'Filtros inválidos: {"; ".join(e.errors)}'
        relatorio.concluido_em = timezone.now()
        relatorio.save(update_fields=['status', 'erro_mensagem', 'concluido_em'])
        
    except ValueError as e:
        logger.error(f'Erro de validação relatório {relatorio_id}: {e}')
        relatorio.status = 'erro'
        relatorio.erro_mensagem = str(e)
        relatorio.concluido_em = timezone.now()
        relatorio.save(update_fields=['status', 'erro_mensagem', 'concluido_em'])
        
    except Exception as e:
        logger.exception(f'Erro inesperado gerando relatório {relatorio_id}')
        relatorio.status = 'erro'
        relatorio.erro_mensagem = f'Erro interno: {e!s}'
        relatorio.concluido_em = timezone.now()
        relatorio.save(update_fields=['status', 'erro_mensagem', 'concluido_em'])
        raise


def _serialize_row(obj, tipo_relatorio: str) -> dict:
    """Serializa objeto Django para dict compatível com context builders."""
    if tipo_relatorio == 'itens_glosados':
        return {
            'conta__numero_conta': obj.conta.numero_conta,
            'conta__paciente_ref': obj.conta.paciente_ref,
            'conta__data_atendimento': obj.conta.data_atendimento,
            'conta__unidade__nome': obj.conta.unidade.nome if obj.conta.unidade else '',
            'conta__convenio__nome': obj.conta.convenio.nome if obj.conta.convenio else '',
            'codigo_item': obj.codigo_item,
            'descricao': obj.descricao,
            'tipo_item': obj.tipo_item,
            'quantidade': str(obj.quantidade),
            'valor_unitario': str(obj.valor_unitario),
            'valor_total': str(obj.valor_total),
            'valor_liberado': str(obj.valor_liberado),
            'valor_glosado': str(obj.valor_glosado),
            'valor_recuperado': str(obj.valor_recuperado),
            'motivo_glosa': obj.motivo_glosa or '',
            'justificativa': obj.justificativa or '',
        }
    
    elif tipo_relatorio == 'opme_procedimento':
        return {
            'procedimento__codigo_tuss': obj.procedimento.codigo_tuss if obj.procedimento else '',
            'procedimento__descricao': obj.procedimento.descricao if obj.procedimento else '',
            'codigo_item': obj.codigo_item,
            'descricao': obj.descricao,
            'valor_total': str(obj.valor_total),
            'valor_glosado': str(obj.valor_glosado),
            'conta__data_atendimento': obj.conta.data_atendimento if obj.conta else None,
            'conta__unidade_id': obj.conta.unidade_id if obj.conta else None,
            'conta__convenio_id': obj.conta.convenio_id if obj.conta else None,
        }
    
    elif tipo_relatorio == 'glosa_motivo':
        return {
            'motivo__codigo': obj.motivo.codigo if obj.motivo else '',
            'motivo__descricao': obj.motivo.descricao if obj.motivo else '',
            'status': obj.status,
            'valor_glosado': str(obj.valor_glosado),
            'valor_recuperado': str(obj.valor_recuperado),
            'criado_em': obj.criado_em,
            'item__conta__unidade__nome': obj.item.conta.unidade.nome if obj.item and obj.item.conta and obj.item.conta.unidade else '',
            'item__conta__convenio__nome': obj.item.conta.convenio.nome if obj.item and obj.item.conta and obj.item.conta.convenio else '',
        }
    
    elif tipo_relatorio == 'contas_medicas':
        return {
            'numero_conta': obj.numero_conta,
            'numero_guia': obj.numero_guia,
            'paciente_ref': obj.paciente_ref,
            'data_atendimento': obj.data_atendimento,
            'status_conta': obj.status_conta,
            'valor_apresentado': str(obj.valor_apresentado),
            'valor_glosado': str(obj.valor_glosado),
            'valor_recuperado': str(obj.valor_recuperado),
            'valor_pago': str(obj.valor_pago),
            'unidade__nome': obj.unidade.nome if obj.unidade else '',
            'convenio__nome': obj.convenio.nome if obj.convenio else '',
        }
    
    elif tipo_relatorio == 'pagamentos':
        return {
            'conta__numero_conta': obj.conta.numero_conta if obj.conta else '',
            'conta__unidade__nome': obj.conta.unidade.nome if obj.conta and obj.conta.unidade else '',
            'conta__convenio__nome': obj.conta.convenio.nome if obj.conta and obj.conta.convenio else '',
            'data_pagamento': obj.data_pagamento,
            'valor_pago': str(obj.valor_pago),
            'referencia_lote': obj.referencia_lote or '',
        }
    
    elif tipo_relatorio == 'itens_classificar':
        return {
            'conta__numero_conta': obj.conta.numero_conta if obj.conta else '',
            'codigo_item': obj.codigo_item,
            'descricao': obj.descricao,
            'classificacao_origem': obj.classificacao_origem,
            'classificacao_score': obj.classificacao_score,
            'classificacao_motivo': obj.classificacao_motivo or '',
            'conta__data_atendimento': obj.conta.data_atendimento if obj.conta else None,
            'conta__unidade_id': obj.conta.unidade_id if obj.conta else None,
            'conta__convenio_id': obj.conta.convenio_id if obj.conta else None,
        }
    
    elif tipo_relatorio == 'erros_importacao':
        return {
            'linha_numero': obj.linha_numero,
            'coluna': obj.coluna or '',
            'campo_sistema': obj.campo_sistema or '',
            'motivo': obj.motivo,
            'valor_encontrado': obj.valor_encontrado or '',
            'arquivo__nome_original': obj.arquivo.nome_original if obj.arquivo else '',
            'arquivo__unidade_id': obj.arquivo.unidade_id if obj.arquivo else None,
            'arquivo__convenio_id': obj.arquivo.convenio_id if obj.arquivo else None,
            'arquivo__criado_em': obj.arquivo.criado_em if obj.arquivo else None,
        }
    
    elif tipo_relatorio == 'glosa_convenio_unidade':
        return {
            'item__conta__unidade__nome': obj.item.conta.unidade.nome if obj.item and obj.item.conta and obj.item.conta.unidade else '',
            'item__conta__convenio__nome': obj.item.conta.convenio.nome if obj.item and obj.item.conta and obj.item.conta.convenio else '',
            'valor_glosado': str(obj.valor_glosado),
            'valor_recuperado': str(obj.valor_recuperado),
        }
    
    elif tipo_relatorio == 'recuperacao_glosa':
        return {
            'status': obj.status,
            'valor_glosado': str(obj.valor_glosado),
            'valor_recuperado': str(obj.valor_recuperado),
            'item__conta__unidade_id': obj.item.conta.unidade_id if obj.item and obj.item.conta else None,
        }
    
    return {}


def _format_periodo(filtros: dict) -> str:
    """Formata período para exibição no cabeçalho."""
    inicio = filtros.get('data_atendimento_inicio') or filtros.get('data_inicio') or filtros.get('data_pagamento_inicio') or ''
    fim = filtros.get('data_atendimento_fim') or filtros.get('data_fim') or filtros.get('data_pagamento_fim') or ''
    if inicio and fim:
        return f'{inicio} a {fim}'
    elif inicio:
        return f'Desde {inicio}'
    elif fim:
        return f'Até {fim}'
    return 'Não informado'


def _get_importacao_hash(rows: list) -> str:
    """Extrai hash da primeira importação dos itens."""
    if rows and rows[0].get('arquivo_importacao_id'):
        from apps.importacao.models import ArquivoImportacao
        try:
            imp = ArquivoImportacao.objects.only('hash_sha256').get(id=rows[0]['arquivo_importacao_id'])
            return imp.hash_sha256[:16]
        except ArquivoImportacao.DoesNotExist:
            pass
        except Exception:
            logger.warning('Erro ao buscar hash da importação', exc_info=True)
    return 'N/A'


def _notify_completion(relatorio):
    """Envia notificação WebSocket (placeholder)."""
    try:
        from asgiref.sync import async_to_sync
        from channels.layers import get_channel_layer
        channel_layer = get_channel_layer()
        if channel_layer:
            async_to_sync(channel_layer.group_send)(
                f'relatorios_{relatorio.solicitado_por_id}',
                {
                    'type': 'relatorio_pronto',
                    'relatorio_id': str(relatorio.id),
                    'status': relatorio.status,
                    'arquivo_url': relatorio.arquivo.url if relatorio.arquivo else None,
                }
            )
    except ImportError:
        # channels não instalado - ignora silenciosamente
        pass
    except Exception:
        logger.warning('Falha ao notificar WebSocket', exc_info=True)