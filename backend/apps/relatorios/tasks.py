"""
Tasks Celery para Relatórios - Feature 007
==========================================

Task unificada assíncrona para geração de relatórios em PDF, XLSX e CSV
com controle de limite de linhas, streaming e isolamento multi-unidade.
"""

import logging

from celery import shared_task
from django.core.files.base import ContentFile
from django.utils import timezone

from apps.accounts.models import Perfil

logger = logging.getLogger(__name__)

# Limites de segurança (lidos dinamicamente em runtime para permitir override/testes)
MAX_LINHAS = 50_000
CHUNK_SIZE = 1000
PROGRESS_UPDATE_INTERVAL = 500


def _get_base_queryset(tipo_relatorio: str):
    """Retorna QuerySet base com `select_related` sem N+1 para cada tipo de relatório."""
    if tipo_relatorio == "itens_glosados":
        from apps.contas.models import ItemConta

        return ItemConta.objects.filter(valor_glosado__gt=0).select_related(
            "conta__unidade", "conta__convenio", "conta__arquivo_importacao", "procedimento"
        )

    if tipo_relatorio == "opme_procedimento":
        from apps.contas.models import ItemConta

        return ItemConta.objects.filter(
            tipo_item__in=["opme", "agregado_mat_med_opme"]
        ).select_related("procedimento", "conta__unidade", "conta__convenio")

    if tipo_relatorio == "glosa_motivo":
        from apps.glosas.models import Glosa

        return Glosa.objects.select_related(
            "motivo",
            "conta__unidade",
            "conta__convenio",
            "item__conta__unidade",
            "item__conta__convenio",
        )

    if tipo_relatorio == "contas_medicas":
        from apps.contas.models import ContaMedica

        return ContaMedica.objects.select_related("unidade", "convenio", "arquivo_importacao")

    if tipo_relatorio == "recebimentos":
        from apps.pagamentos.models import RecebimentoConvenio

        return RecebimentoConvenio.objects.select_related("conta__unidade", "conta__convenio")

    if tipo_relatorio == "itens_classificar":
        from apps.contas.models import ItemConta

        return ItemConta.objects.filter(tipo_item="outro").select_related(
            "conta__unidade", "conta__convenio"
        )

    if tipo_relatorio == "erros_importacao":
        from apps.importacao.models import LinhaImportacaoErro

        return LinhaImportacaoErro.objects.select_related(
            "arquivo__unidade", "arquivo__convenio"
        )

    if tipo_relatorio == "glosa_convenio_unidade":
        from apps.glosas.models import Glosa

        return Glosa.objects.select_related(
            "conta__unidade",
            "conta__convenio",
            "item__conta__unidade",
            "item__conta__convenio",
        )

    if tipo_relatorio == "recuperacao_glosa":
        from apps.glosas.models import Glosa

        return Glosa.objects.select_related("conta__unidade", "item__conta__unidade")

    raise ValueError(f"Tipo de relatório não suportado: {tipo_relatorio}")


def _resolve_glosa_conta(obj):
    if obj.conta_id and obj.conta:
        return obj.conta
    if obj.item_id and obj.item and obj.item.conta_id:
        return obj.item.conta
    return None


def _serialize_row(obj, tipo_relatorio: str) -> dict:
    """Serializa instância ORM para dicionário compatível com PDFRenderer e Exporters."""
    if tipo_relatorio == "itens_glosados":
        return {
            "conta__numero_conta": obj.conta.numero_conta if obj.conta else "",
            "conta__paciente_ref": obj.conta.paciente_ref if obj.conta else "",
            "conta__data_atendimento": obj.conta.data_atendimento if obj.conta else None,
            "conta__unidade__nome": obj.conta.unidade.nome if obj.conta and obj.conta.unidade else "",
            "conta__convenio__nome": obj.conta.convenio.nome if obj.conta and obj.conta.convenio else "",
            "arquivo_importacao_id": obj.conta.arquivo_importacao_id if obj.conta else None,
            "codigo_item": obj.codigo_item,
            "descricao": obj.descricao,
            "tipo_item": obj.tipo_item,
            "quantidade": str(obj.quantidade),
            "valor_unitario": str(obj.valor_unitario),
            "valor_total": str(obj.valor_total),
            "valor_liberado": str(obj.valor_liberado),
            "valor_glosado": str(obj.valor_glosado),
            "valor_recuperado": str(obj.valor_recuperado),
            "motivo_glosa": obj.motivo_glosa or "",
            "justificativa": obj.justificativa or "",
        }

    if tipo_relatorio == "opme_procedimento":
        return {
            "procedimento__codigo_tuss": obj.procedimento.codigo_tuss if obj.procedimento else "",
            "procedimento__descricao": obj.procedimento.descricao if obj.procedimento else "",
            "codigo_item": obj.codigo_item,
            "descricao": obj.descricao,
            "valor_total": str(obj.valor_total),
            "valor_glosado": str(obj.valor_glosado),
            "conta__data_atendimento": obj.conta.data_atendimento if obj.conta else None,
            "conta__unidade_id": obj.conta.unidade_id if obj.conta else None,
            "conta__convenio_id": obj.conta.convenio_id if obj.conta else None,
        }

    if tipo_relatorio == "glosa_motivo":
        conta_ref = _resolve_glosa_conta(obj)
        return {
            "motivo__codigo": (obj.motivo.codigo if obj.motivo else obj.codigo_motivo) or "",
            "motivo__descricao": (obj.motivo.descricao if obj.motivo else obj.descricao_motivo) or "",
            "status": obj.status,
            "valor_glosado": str(obj.valor_glosado),
            "valor_recuperado": str(obj.valor_recuperado),
            "criado_em": obj.criado_em,
            "item__conta__unidade__nome": conta_ref.unidade.nome if conta_ref and conta_ref.unidade else "",
            "item__conta__convenio__nome": conta_ref.convenio.nome if conta_ref and conta_ref.convenio else "",
        }

    if tipo_relatorio == "contas_medicas":
        return {
            "numero_conta": obj.numero_conta,
            "numero_guia": obj.numero_guia,
            "paciente_ref": obj.paciente_ref,
            "data_atendimento": obj.data_atendimento,
            "status_conta": obj.status_conta,
            "valor_apresentado": str(obj.valor_apresentado),
            "valor_glosado": str(obj.valor_glosado),
            "valor_recuperado": str(obj.valor_recuperado),
            "valor_pago": str(obj.valor_pago),
            "saldo": str(obj.saldo),
            "unidade__nome": obj.unidade.nome if obj.unidade else "",
            "convenio__nome": obj.convenio.nome if obj.convenio else "",
            "arquivo_importacao_id": obj.arquivo_importacao_id,
        }

    if tipo_relatorio == "recebimentos":
        return {
            "conta__numero_conta": obj.conta.numero_conta if obj.conta else "",
            "conta__numero_guia": obj.conta.numero_guia if obj.conta else "",
            "conta__unidade__nome": obj.conta.unidade.nome if obj.conta and obj.conta.unidade else "",
            "conta__convenio__nome": obj.conta.convenio.nome if obj.conta and obj.conta.convenio else "",
            "data_recebimento": obj.data_recebimento,
            "valor_recebido": str(obj.valor_recebido),
            "referencia_lote": obj.referencia_lote or "",
        }

    if tipo_relatorio == "itens_classificar":
        return {
            "conta__numero_conta": obj.conta.numero_conta if obj.conta else "",
            "codigo_item": obj.codigo_item,
            "descricao": obj.descricao,
            "classificacao_origem": obj.classificacao_origem,
            # "classificacao_score" REMOVIDO - apenas info interna backend/logs (INV-09)
            "classificacao_motivo": obj.classificacao_motivo or "",
            "conta__data_atendimento": obj.conta.data_atendimento if obj.conta else None,
            "conta__unidade_id": obj.conta.unidade_id if obj.conta else None,
            "conta__convenio_id": obj.conta.convenio_id if obj.conta else None,
        }

    if tipo_relatorio == "erros_importacao":
        return {
            "linha_numero": obj.linha_numero,
            "coluna": obj.coluna or "",
            "campo_sistema": obj.campo_sistema or "",
            "motivo": obj.motivo,
            "valor_encontrado": obj.valor_encontrado or "",
            "arquivo__nome_original": obj.arquivo.nome_original if obj.arquivo else "",
            "arquivo__unidade_id": obj.arquivo.unidade_id if obj.arquivo else None,
            "arquivo__convenio_id": obj.arquivo.convenio_id if obj.arquivo else None,
            "arquivo__criado_em": obj.arquivo.criado_em if obj.arquivo else None,
        }

    if tipo_relatorio == "glosa_convenio_unidade":
        conta_ref = _resolve_glosa_conta(obj)
        return {
            "item__conta__unidade__nome": conta_ref.unidade.nome if conta_ref and conta_ref.unidade else "",
            "item__conta__convenio__nome": conta_ref.convenio.nome if conta_ref and conta_ref.convenio else "",
            "valor_glosado": str(obj.valor_glosado),
            "valor_recuperado": str(obj.valor_recuperado),
        }

    if tipo_relatorio == "recuperacao_glosa":
        conta_ref = _resolve_glosa_conta(obj)
        return {
            "status": obj.status,
            "valor_glosado": str(obj.valor_glosado),
            "valor_recuperado": str(obj.valor_recuperado),
            "item__conta__unidade_id": conta_ref.unidade_id if conta_ref else None,
        }

    return {}


@shared_task(bind=True, max_retries=2)
def gerar_relatorio_exportacao(self, relatorio_id: str):
    """
    Task assíncrona unificada para exportar relatórios nos formatos PDF, XLSX ou CSV.
    """
    from apps.relatorios.exporters import (
        FILE_EXTENSIONS,
        export_to_csv_bytes,
        export_to_xlsx_bytes,
    )
    from apps.relatorios.filters import (
        FILTER_SCHEMAS,
        FilterEngine,
        FilterValidationError,
        apply_safe_ordering,
        apply_unidade_scope,
    )
    from apps.relatorios.models import FormatoExportacao, RelatorioExportacao
    from apps.relatorios.pdf_renderer import PDFRenderer

    try:
        relatorio = RelatorioExportacao.objects.select_related(
            "unidade", "solicitado_por"
        ).get(id=relatorio_id)
    except RelatorioExportacao.DoesNotExist:
        logger.error("Relatório %s não encontrado", relatorio_id)
        return

    logger.info(
        "Iniciando geração relatório %s (tipo=%s, formato=%s)",
        relatorio_id,
        relatorio.tipo,
        relatorio.formato,
    )

    relatorio.status = "processando"
    relatorio.save(update_fields=["status"])

    try:
        filtros = relatorio.filtros or {}
        schema = FILTER_SCHEMAS.get(relatorio.tipo)
        if not schema:
            raise ValueError(f"Tipo de relatório não suportado: {relatorio.tipo}")

        engine = FilterEngine(schema)
        valido, erros = engine.validate(filtros)
        if not valido:
            raise FilterValidationError(erros)

        qs = _get_base_queryset(relatorio.tipo)

        unidades_solicitante = None
        if (
            relatorio.unidade_id is None
            and relatorio.solicitado_por
            and relatorio.solicitado_por.perfil != Perfil.ADMINISTRADOR
        ):
            unidades_solicitante = relatorio.solicitado_por.unidades.all()

        qs = apply_unidade_scope(
            qs,
            relatorio.tipo,
            unidade_id=relatorio.unidade_id,
            unidades_permitidas=unidades_solicitante,
        )
        qs = engine.build_queryset(qs, filtros)
        qs = apply_safe_ordering(qs, relatorio.tipo, filtros)

        total_estimado = qs.count()
        if total_estimado > MAX_LINHAS:
            raise ValueError(
                f"Limite de {MAX_LINHAS} linhas excedido ({total_estimado}). Aplique mais filtros."
            )

        relatorio.total_registros = total_estimado
        relatorio.save(update_fields=["total_registros"])

        def _row_generator():
            for processados, obj in enumerate(qs.iterator(chunk_size=CHUNK_SIZE), 1):
                yield _serialize_row(obj, relatorio.tipo)
                if processados % PROGRESS_UPDATE_INTERVAL == 0:
                    relatorio.total_registros = processados
                    relatorio.save(update_fields=["total_registros"])

        formato = (relatorio.formato or FormatoExportacao.PDF).lower()
        ext = FILE_EXTENSIONS.get(formato, ".pdf")

        if formato == FormatoExportacao.XLSX:
            output_bytes, total_rows = export_to_xlsx_bytes(relatorio.tipo, _row_generator())
        elif formato == FormatoExportacao.CSV:
            output_bytes, total_rows = export_to_csv_bytes(relatorio.tipo, _row_generator())
        elif formato == FormatoExportacao.PDF:
            rows = list(_row_generator())
            total_rows = len(rows)
            # Extrair competência dos filtros para incluir explicitamente no PDF
            competencia = (
                filtros.get("competencia")
                or filtros.get("data_inicio", "")[:7] if filtros.get("data_inicio") else None
            )
            meta = {
                "unidade_nome": relatorio.unidade.nome if relatorio.unidade else "Todas",
                "periodo": _format_periodo(filtros),
                "competencia": competencia or "",
                "gerado_em": timezone.now().strftime("%d/%m/%Y %H:%M"),
                "relatorio_id": str(relatorio.id),
                "importacao_hash": _get_importacao_hash(rows),
            }
            renderer = PDFRenderer()
            context = renderer.build_context(relatorio.tipo, rows, filtros, meta)
            output_bytes = renderer.render(relatorio.tipo, context)
        else:
            raise ValueError(f"Formato de exportação não suportado: {relatorio.formato}")

        filename = f"relatorio_{relatorio.tipo}_{relatorio.id}{ext}"
        relatorio.arquivo.save(filename, ContentFile(output_bytes), save=False)

        relatorio.status = "concluido"
        relatorio.erro_mensagem = ""
        relatorio.concluido_em = timezone.now()
        relatorio.total_registros = total_rows
        relatorio.save(
            update_fields=["status", "erro_mensagem", "concluido_em", "total_registros", "arquivo"]
        )

        _notify_completion(relatorio)
        logger.info(
            "Relatório %s gerado com sucesso (%s): %d linhas, %d bytes",
            relatorio_id,
            formato,
            total_rows,
            len(output_bytes),
        )

    except FilterValidationError as e:
        logger.warning("Filtros inválidos no relatório %s: %s", relatorio_id, e.errors)
        relatorio.status = "erro"
        relatorio.erro_mensagem = f"Filtros inválidos: {'; '.join(e.errors)}"
        relatorio.concluido_em = timezone.now()
        relatorio.save(update_fields=["status", "erro_mensagem", "concluido_em"])

    except ValueError as e:
        logger.warning("Erro de validação no relatório %s: %s", relatorio_id, e)
        relatorio.status = "erro"
        relatorio.erro_mensagem = str(e)
        relatorio.concluido_em = timezone.now()
        relatorio.save(update_fields=["status", "erro_mensagem", "concluido_em"])

    except Exception as e:
        logger.exception("Erro inesperado gerando relatório %s", relatorio_id)
        relatorio.status = "erro"
        relatorio.erro_mensagem = "Erro interno ao gerar o relatório. Consulte os logs do servidor."
        relatorio.concluido_em = timezone.now()
        relatorio.save(update_fields=["status", "erro_mensagem", "concluido_em"])
        if self.request.retries < self.max_retries and not getattr(self.request, "is_eager", False):
            raise self.retry(exc=e, countdown=30 * (self.request.retries + 1)) from e
        raise


# Aliases retrocompatíveis
gerar_pdf_relatorio = gerar_relatorio_exportacao
gerar_relatorio = gerar_relatorio_exportacao


def _format_periodo(filtros: dict) -> str:
    inicio = (
        filtros.get("data_atendimento__gte")
        or filtros.get("data_atendimento_inicio")
        or filtros.get("data_inicio")
        or filtros.get("data_pagamento__gte")
        or filtros.get("data_pagamento_inicio")
        or ""
    )
    fim = (
        filtros.get("data_atendimento__lte")
        or filtros.get("data_atendimento_fim")
        or filtros.get("data_fim")
        or filtros.get("data_pagamento__lte")
        or filtros.get("data_pagamento_fim")
        or ""
    )
    if inicio and fim:
        return f"{inicio} a {fim}"
    if inicio:
        return f"Desde {inicio}"
    if fim:
        return f"Até {fim}"
    return "Não informado"


def _get_importacao_hash(rows: list[dict]) -> str:
    if rows and rows[0].get("arquivo_importacao_id"):
        from apps.importacao.models import ArquivoImportacao

        try:
            imp = ArquivoImportacao.objects.only("hash_sha256").get(
                id=rows[0]["arquivo_importacao_id"]
            )
            return imp.hash_sha256[:16]
        except ArquivoImportacao.DoesNotExist:
            pass
        except Exception:
            logger.warning("Erro ao buscar hash da importação", exc_info=True)
    return "N/A"


def _notify_completion(relatorio) -> None:
    try:
        from asgiref.sync import async_to_sync
        from channels.layers import get_channel_layer

        channel_layer = get_channel_layer()
        if channel_layer:
            async_to_sync(channel_layer.group_send)(
                f"relatorios_{relatorio.solicitado_por_id}",
                {
                    "type": "relatorio_pronto",
                    "relatorio_id": str(relatorio.id),
                    "status": relatorio.status,
                    "arquivo_url": relatorio.arquivo.url if relatorio.arquivo else None,
                },
            )
    except ImportError:
        pass
    except Exception:
        logger.warning("Falha ao notificar WebSocket", exc_info=True)
