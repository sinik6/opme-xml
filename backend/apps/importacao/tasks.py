import hashlib
import hmac
import logging
import re
import unicodedata
from decimal import Decimal
from typing import Any

from celery import shared_task
from django.conf import settings
from django.contrib.postgres.search import SearchVector
from django.db import connection, transaction
from django.db.models import DecimalField, OuterRef, Subquery, Sum, Value
from django.db.models.functions import Coalesce
from django.utils import timezone

try:
    from config.utils import (
        hash_paciente_hmac,
        sanitizar_dados_brutos_pii,
    )
    from config.utils import (
        normalizar_descricao as _normalizar_desc_util,
    )
except ImportError:  # pragma: no cover

    def hash_paciente_hmac(identificador: str | None) -> str:
        salt = getattr(settings, "PATIENT_HASH_SALT", "") or settings.SECRET_KEY
        return hmac.new(
            salt.encode("utf-8"),
            str(identificador or "").strip().encode("utf-8"),
            hashlib.sha256,
        ).hexdigest()

    def _normalizar_desc_util(desc: str | None) -> str:
        if not desc:
            return ""
        texto = unicodedata.normalize("NFD", str(desc).upper())
        texto = "".join(c for c in texto if unicodedata.category(c) != "Mn")
        texto = re.sub(r"[^\w\s]", " ", texto)
        return re.sub(r"\s+", " ", texto).strip()

    def sanitizar_dados_brutos_pii(dados: dict[str, Any] | None) -> dict[str, Any]:
        return dados or {}


logger = logging.getLogger(__name__)

LOTE_TAMANHO = 1000


def _hash_paciente(senha: str | None) -> str:
    return hash_paciente_hmac(senha)


def _normalizar_descricao(desc: str | None) -> str:
    return _normalizar_desc_util(desc)


def _calcular_valor_unitario(dados: dict[str, Any]) -> Decimal:
    qtd = dados.get("quantidade")
    if qtd is None:
        qtd = Decimal("1.000")
    total = dados.get("valor_total") or Decimal("0.00")
    if qtd and qtd > Decimal(0):
        return (total / qtd).quantize(Decimal("0.01"))
    return Decimal("0.00")


def _obter_mapeamento_ativo(importacao) -> dict[str, str] | None:
    from apps.importacao.models import MapeamentoColuna

    qs_base = MapeamentoColuna.objects.filter(
        unidade=importacao.unidade,
        tipo_arquivo=importacao.tipo_arquivo,
        ativo=True,
    )
    if importacao.convenio_id:
        especifico = qs_base.filter(convenio_id=importacao.convenio_id).first()
        if especifico:
            return especifico.mapeamento
    fallback = qs_base.filter(convenio__isnull=True).first()
    return fallback.mapeamento if fallback else None


def _get_or_create_conta(dados: dict[str, Any], importacao, cache: dict, contas_limpas: set):
    from apps.contas.models import ContaMedica, StatusConta
    from apps.unidades.models import Convenio

    numero_conta = str(dados["conta"]).strip()
    numero_guia = str(dados.get("senha") or "").strip()
    chave = (numero_conta, numero_guia)
    if chave in cache:
        return cache[chave]

    convenio = importacao.convenio
    if not convenio and dados.get("convenio_id"):
        convenio = Convenio.objects.filter(id=dados["convenio_id"]).first()

    paciente_hmac = _hash_paciente(numero_guia)
    conta, created = ContaMedica.objects.get_or_create(
        unidade=importacao.unidade,
        convenio=convenio,
        numero_conta=numero_conta,
        numero_guia=numero_guia,
        defaults={
            "arquivo_importacao": importacao,
            "paciente_ref": paciente_hmac,
            "data_atendimento": dados.get("data_atendimento"),
            "data_envio": dados.get("data_envio"),
            "competencia": str(dados.get("competencia") or "")[:7],
            "status_conta": StatusConta.PROCESSADA,
            "valor_apresentado": Decimal("0.00"),
            "valor_glosado": Decimal("0.00"),
            "valor_recuperado": Decimal("0.00"),
            "valor_pago": Decimal("0.00"),
        },
    )

    if not created and conta.id not in contas_limpas:
        # Idempotência em retries / force=True: limpa itens, procedimentos e
        # recebimentos automáticos anteriores desta conta para nunca dobrar valores.
        from apps.pagamentos.models import RecebimentoConvenio

        conta.itens.all().delete()
        conta.procedimentos.all().delete()
        RecebimentoConvenio.objects.filter(
            conta=conta, arquivo_importacao__isnull=False
        ).delete()
        conta.arquivo_importacao = importacao
        conta.paciente_ref = paciente_hmac
        update_fields = ["arquivo_importacao", "paciente_ref", "data_atendimento", "atualizado_em"]
        if dados.get("data_atendimento"):
            conta.data_atendimento = dados["data_atendimento"]
        if dados.get("data_envio"):
            conta.data_envio = dados["data_envio"]
            update_fields.append("data_envio")
        if dados.get("competencia"):
            conta.competencia = str(dados["competencia"])[:7]
            update_fields.append("competencia")
        conta.save(update_fields=update_fields)

    contas_limpas.add(conta.id)
    cache[chave] = conta
    return conta


def _get_or_create_procedimento(dados: dict[str, Any], conta, cache: dict):
    from apps.contas.models import Procedimento

    codigo = dados.get("codigo_procedimento") or dados.get("codigo_item")
    if not codigo:
        return None

    codigo_str = str(codigo).strip()[:20]
    chave = (conta.id, codigo_str)
    if chave in cache:
        return cache[chave]

    procedimento, _ = Procedimento.objects.get_or_create(
        conta=conta,
        codigo_tuss=codigo_str,
        defaults={
            "descricao": str(dados.get("descricao_procedimento") or dados.get("descricao") or "")[
                :500
            ],
            "data_realizacao": dados.get("data_atendimento"),
            "valor": Decimal("0.00"),
        },
    )
    cache[chave] = procedimento
    return procedimento


def _criar_item_conta(dados: dict[str, Any], conta, procedimento):
    from apps.contas.models import ItemConta, TipoItem

    codigo_item = str(dados.get("codigo_item") or dados.get("codigo_procedimento") or "").strip()
    descricao = str(dados.get("descricao") or dados.get("descricao_procedimento") or "").strip()
    tipo_raw = str(dados.get("tipo_item") or TipoItem.OUTRO.value).lower()
    if tipo_raw not in TipoItem.values:
        tipo_raw = TipoItem.OUTRO.value

    valor_rrg = dados.get("valor_rrg")
    valor_recuperado = (
        valor_rrg if (valor_rrg is not None and valor_rrg > Decimal("0.00")) else Decimal("0.00")
    )
    quantidade = (
        dados.get("quantidade") if dados.get("quantidade") is not None else Decimal("1.000")
    )
    valor_liberado = (
        dados.get("valor_liberado") if dados.get("valor_liberado") is not None else Decimal("0.00")
    )
    valor_glosado = (
        dados.get("valor_glosado") if dados.get("valor_glosado") is not None else Decimal("0.00")
    )

    return ItemConta(
        conta=conta,
        procedimento=procedimento,
        linha_origem=int(dados["linha_origem"]),
        dados_brutos=sanitizar_dados_brutos_pii(dados.get("dados_brutos") or {}),
        codigo_tabela=str(dados.get("codigo_tabela") or "TUSS")[:20],
        codigo_item=codigo_item[:50],
        descricao=descricao[:500],
        descricao_normalizada=_normalizar_descricao(descricao)[:500],
        tipo_item=tipo_raw,
        classificacao_origem=str(dados.get("classificacao_origem") or "nao_classificado")[:30],
        classificacao_score=int(dados.get("classificacao_score") or 0),
        classificacao_motivo=str(dados.get("classificacao_motivo") or ""),
        registro_anvisa=str(dados.get("registro_anvisa") or "")[:50],
        lote=str(dados.get("lote") or "")[:50],
        fabricante=str(dados.get("fabricante") or "")[:200],
        quantidade=quantidade,
        valor_unitario=_calcular_valor_unitario(dados),
        valor_total=dados["valor_total"],
        valor_liberado=valor_liberado,
        valor_glosado=valor_glosado,
        valor_recuperado=valor_recuperado,
        data_utilizacao=dados.get("data_atendimento"),
        valor_rrg=valor_rrg,
        valor_mantido=dados.get("valor_mantido"),
        codigo_operadora=str(dados.get("codigo_operadora") or "")[:100],
        motivo_glosa=str(dados.get("motivo_glosa") or "")[:500],
        justificativa=dados.get("justificativa") or "",
        possivel_duplicidade=bool(dados.get("possivel_duplicidade", False)),
        ordem_repeticao=int(dados.get("ordem_repeticao") or 1),
    )


def _salvar_lote(itens: list, erros: list) -> None:
    from apps.contas.models import ItemConta
    from apps.importacao.models import LinhaImportacaoErro

    if itens:
        ItemConta.objects.bulk_create(itens, batch_size=LOTE_TAMANHO)
    if erros:
        LinhaImportacaoErro.objects.bulk_create(erros, batch_size=LOTE_TAMANHO)


def _extrair_codigo_e_descricao_motivo(motivo_texto: str | None) -> tuple[str, str]:
    texto = str(motivo_texto or "").strip()
    if not texto:
        return "9999", "Motivo não especificado"

    if "-" in texto:
        partes = texto.split("-", 1)
        codigo = partes[0].strip()[:20] or "9999"
        descricao = partes[1].strip()[:200] or f"Motivo TISS {codigo}"
        return codigo, descricao

    codigo = texto[:20]
    return codigo, f"Motivo TISS {codigo}"[:200]


def _tem_divergencia_codigo_operadora(item) -> bool:
    cod_op = str(item.codigo_operadora or "").strip()
    if not cod_op:
        return False
    if "|" in cod_op:
        return True
    mot = str(item.motivo_glosa or "").strip()
    mot_cod = mot.split("-", 1)[0].strip() if "-" in mot else mot
    return bool(mot_cod and cod_op != mot_cod)


def _executar_pos_importacao(conta_ids: list, importacao=None) -> None:
    """
    Pipeline automático pós-importação (INV-05):
    1. Classificação em lote via ClassificadorAvancado (+ fila ClassificacaoRevisao)
    2. Atualização do SearchVectorField (PostgreSQL)
    3. Geração automática de Glosa para itens com valor_glosado > 0
    4. Geração automática de Recebimento derivado para itens com valor_liberado > 0
    5. Recálculo SQL atômico (Sum/Subquery) dos totais e status de ContaMedica
    """
    if not conta_ids:
        return

    from apps.catalogo.services.classificador import ClassificadorAvancado
    from apps.contas.models import (
        ClassificacaoOrigem,
        ContaMedica,
        ItemConta,
        StatusConta,
        TipoItem,
    )
    from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
    from apps.pagamentos.models import OrigemRecebimento, RecebimentoConvenio

    itens_criados = list(ItemConta.objects.filter(conta_id__in=conta_ids).select_related("conta"))

    # 1. Classificação avançada em lote
    classificador = ClassificadorAvancado()
    if hasattr(classificador, "classificar_lote"):
        classificador.classificar_lote(itens_criados)
    else:  # pragma: no cover - fallback defensivo
        mapa_origem = {
            "catalogo": ClassificacaoOrigem.CATALOGO.value,
            "regex": ClassificacaoOrigem.REGRA_PALAVRA_CHAVE.value,
            "regex_sugestao": ClassificacaoOrigem.REGRA_PALAVRA_CHAVE.value,
            "similaridade": ClassificacaoOrigem.REGRA_SIMILARIDADE.value,
            "similaridade_sugestao": ClassificacaoOrigem.REGRA_SIMILARIDADE.value,
        }
        para_atualizar = []
        for item in itens_criados:
            if item.tipo_item == TipoItem.AGREGADO_MAT_MED_OPME.value:
                continue
            res = classificador.classificar(item)
            if res.precisa_revisao and item.classificacao_score < 50:
                classificador.criar_ou_atualizar_revisao(item, res)
            elif (
                not res.precisa_revisao
                and res.tipo in TipoItem.values
                and (res.score > item.classificacao_score or item.tipo_item == TipoItem.OUTRO.value)
            ):
                item.tipo_item = res.tipo
                item.classificacao_score = res.score
                item.classificacao_origem = mapa_origem.get(res.origem, item.classificacao_origem)
                para_atualizar.append(item)
        if para_atualizar:
            ItemConta.objects.bulk_update(
                para_atualizar,
                ["tipo_item", "classificacao_score", "classificacao_origem"],
                batch_size=LOTE_TAMANHO,
            )

    # 2. Preenchimento explícito de SearchVectorField no PostgreSQL
    if connection.vendor == "postgresql":
        ItemConta.objects.filter(conta_id__in=conta_ids).update(
            search_vector=SearchVector(
                "descricao_normalizada",
                "codigo_item",
                "registro_anvisa",
                "lote",
                "fabricante",
                config="portuguese",
            )
        )

    # 3. Criação automática de Glosa para itens com valor_glosado > 0
    motivos_cache: dict[str, MotivoGlosa] = {m.codigo: m for m in MotivoGlosa.objects.all()}
    glosas_novas: list[Glosa] = []
    for item in itens_criados:
        if not item.valor_glosado or item.valor_glosado <= Decimal("0.00"):
            continue

        codigo_mot, desc_mot = _extrair_codigo_e_descricao_motivo(item.motivo_glosa)
        motivo_obj = motivos_cache.get(codigo_mot)
        if motivo_obj is None:
            motivo_obj, _ = MotivoGlosa.objects.get_or_create(
                codigo=codigo_mot,
                defaults={"descricao": desc_mot},
            )
            motivos_cache[codigo_mot] = motivo_obj

        valor_rec = item.valor_recuperado or Decimal("0.00")
        if valor_rec >= item.valor_glosado and valor_rec > Decimal("0.00"):
            status_glosa = StatusGlosa.RECUPERADA_TOTAL
        elif valor_rec > Decimal("0.00"):
            status_glosa = StatusGlosa.RECUPERADA_PARCIAL
        else:
            status_glosa = StatusGlosa.APLICADA

        glosas_novas.append(
            Glosa(
                item=item,
                conta_id=item.conta_id,
                data_glosa=item.data_utilizacao or item.conta.data_atendimento,
                valor_glosado=item.valor_glosado,
                motivo=motivo_obj,
                codigo_motivo=motivo_obj.codigo,
                descricao_motivo=desc_mot
                if codigo_mot != "9999" and "-" in str(item.motivo_glosa or "")
                else motivo_obj.descricao,
                status=status_glosa,
                justificativa=item.justificativa or "",
                valor_recuperado=valor_rec,
            )
        )

    if glosas_novas:
        Glosa.objects.bulk_create(glosas_novas, batch_size=LOTE_TAMANHO)

    # 4. Geração automática de Recebimento derivado para contas com valor liberado
    if importacao is not None:
        data_liquidacao = (
            getattr(importacao, "data_referencia_liquidacao", None) or timezone.now().date()
        )
        origem_pag = {
            "xml": OrigemRecebimento.INGESTAO_XML_TISS,
            "pdf": OrigemRecebimento.INGESTAO_PDF_TISS,
        }.get(getattr(importacao, "tipo_arquivo", ""), OrigemRecebimento.INGESTAO_PLANILHA)
        # Idempotência em reprocessamento / reimportação: remove recebimentos
        # automáticos anteriores das contas afetadas para nunca dobrar valor_pago.
        RecebimentoConvenio.objects.filter(
            conta_id__in=conta_ids, arquivo_importacao__isnull=False
        ).delete()
        contas_liberadas = (
            ItemConta.objects.filter(conta_id__in=conta_ids, valor_liberado__gt=Decimal("0.00"))
            .values("conta_id")
            .annotate(total_liberado=Sum("valor_liberado"))
        )
        pagamentos_novos: list[RecebimentoConvenio] = []
        for c_lib in contas_liberadas:
            pagamentos_novos.append(
                RecebimentoConvenio(
                    conta_id=c_lib["conta_id"],
                    arquivo_importacao=importacao,
                    data_recebimento=data_liquidacao,
                    valor_recebido=c_lib["total_liberado"],
                    referencia_lote=getattr(importacao, "nome_original", "")[:100],
                    origem=origem_pag,
                    observacao=f"Liquidação automática via {getattr(importacao, 'nome_original', '')}",
                )
            )
        if pagamentos_novos:
            RecebimentoConvenio.objects.bulk_create(pagamentos_novos, batch_size=LOTE_TAMANHO)

    # 5. Recálculo SQL atômico dos totais e status das ContaMedica afetadas
    zero_dec = Value(Decimal("0.00"), output_field=DecimalField(max_digits=18, decimal_places=2))
    itens_sub = ItemConta.objects.filter(conta_id=OuterRef("pk")).values("conta_id")
    pag_sub = RecebimentoConvenio.objects.filter(conta_id=OuterRef("pk")).values("conta_id")

    ContaMedica.objects.filter(id__in=conta_ids).update(
        valor_apresentado=Coalesce(
            Subquery(itens_sub.annotate(s=Sum("valor_total")).values("s")[:1]),
            zero_dec,
            output_field=DecimalField(max_digits=18, decimal_places=2),
        ),
        valor_glosado=Coalesce(
            Subquery(itens_sub.annotate(s=Sum("valor_glosado")).values("s")[:1]),
            zero_dec,
            output_field=DecimalField(max_digits=18, decimal_places=2),
        ),
        valor_recuperado=Coalesce(
            Subquery(itens_sub.annotate(s=Sum("valor_recuperado")).values("s")[:1]),
            zero_dec,
            output_field=DecimalField(max_digits=18, decimal_places=2),
        ),
        valor_pago=Coalesce(
            Subquery(pag_sub.annotate(s=Sum("valor_recebido")).values("s")[:1]),
            zero_dec,
            output_field=DecimalField(max_digits=18, decimal_places=2),
        ),
    )
    ContaMedica.objects.filter(id__in=conta_ids, valor_glosado__gt=Decimal("0.00")).update(
        status_conta=StatusConta.COM_GLOSA
    )
    ContaMedica.objects.filter(id__in=conta_ids, valor_glosado__lte=Decimal("0.00")).update(
        status_conta=StatusConta.PROCESSADA
    )


def _executar_importacao(importacao_id: str, formato: str) -> None:
    from apps.contas.models import ItemConta, Procedimento, TipoItem
    from apps.pagamentos.models import RecebimentoConvenio
    from apps.importacao.models import (
        ArquivoImportacao,
        LinhaImportacaoErro,
        StatusImportacao,
    )
    from apps.importacao.parsers import PDFParser, ValidationError, XLSXParser, XMLParser

    try:
        importacao = ArquivoImportacao.objects.select_related("unidade", "convenio").get(
            id=importacao_id
        )
    except ArquivoImportacao.DoesNotExist:
        logger.error("Importação %s não encontrada", importacao_id)
        return

    importacao.status = StatusImportacao.PROCESSANDO
    importacao.iniciado_em = timezone.now()
    importacao.save(update_fields=["status", "iniciado_em"])

    try:
        if not importacao.convenio:
            from apps.importacao.services.operator_detector import detectar_operadora_arquivo

            try:
                with open(importacao.arquivo_original.path, "rb") as f_det:
                    amostra = f_det.read(50000)
                res_op = detectar_operadora_arquivo(amostra, formato=formato)
                if res_op.convenio_id:
                    importacao.convenio_id = res_op.convenio_id
                    importacao.operadora_detectada_id = res_op.convenio_id
                    importacao.confianca_deteccao_operadora = res_op.confianca
                    importacao.save(
                        update_fields=[
                            "convenio",
                            "operadora_detectada",
                            "confianca_deteccao_operadora",
                        ]
                    )
            except Exception as e_det:
                logger.warning("Falha na detecção de operadora: %s", e_det)

        mapeamento = _obter_mapeamento_ativo(importacao)
        parser_cls = {"xml": XMLParser, "pdf": PDFParser}.get(formato, XLSXParser)
        parser = parser_cls(importacao, mapeamento)
        arquivo_path = importacao.arquivo_original.path

        with transaction.atomic():
            # Limpeza idempotente de execuções anteriores / reimportações force=True
            LinhaImportacaoErro.objects.filter(arquivo=importacao).delete()
            ids_limpeza = [importacao.id]
            if importacao.reimportacao_de_id:
                ids_limpeza.append(importacao.reimportacao_de_id)
            ItemConta.objects.filter(conta__arquivo_importacao_id__in=ids_limpeza).delete()
            Procedimento.objects.filter(conta__arquivo_importacao_id__in=ids_limpeza).delete()
            RecebimentoConvenio.objects.filter(
                arquivo_importacao_id__in=ids_limpeza
            ).delete()

            lotes_itens: list = []
            lotes_erros: list = []

            somas = {
                "valor_processado": Decimal("0.00"),
                "valor_liberado": Decimal("0.00"),
                "valor_glosa": Decimal("0.00"),
            }
            contadores = {
                "linhas_ok": 0,
                "linhas_erro": 0,
                "possivel_duplicidade": 0,
                "agregado_opme": 0,
                "agregado_opme_glosa": Decimal("0.00"),
                "divergencias_codigo_operadora": 0,
                "divergencias_rrg_soma": 0,
                "sem_rrg": 0,
                "sem_justificativa": 0,
            }

            contas_cache: dict = {}
            contas_limpas: set = set()
            procedimentos_cache: dict = {}

            for dados_linha in parser.parse(arquivo_path):
                if isinstance(dados_linha, ValidationError):
                    lotes_erros.append(
                        LinhaImportacaoErro(
                            arquivo=importacao,
                            linha_numero=max(int(dados_linha.linha or 1), 1),
                            coluna=str(dados_linha.coluna or "")[:100],
                            campo_sistema=str(dados_linha.campo_sistema or "")[:100],
                            motivo=str(dados_linha.motivo or "")[:255],
                            valor_encontrado=str(dados_linha.valor_encontrado or ""),
                        )
                    )
                    contadores["linhas_erro"] += 1
                    if len(lotes_erros) >= LOTE_TAMANHO:
                        _salvar_lote([], lotes_erros)
                        lotes_erros = []
                    continue

                conta = _get_or_create_conta(dados_linha, importacao, contas_cache, contas_limpas)
                procedimento = _get_or_create_procedimento(dados_linha, conta, procedimentos_cache)
                item = _criar_item_conta(dados_linha, conta, procedimento)
                lotes_itens.append(item)

                somas["valor_processado"] += item.valor_total or Decimal("0.00")
                somas["valor_liberado"] += item.valor_liberado or Decimal("0.00")
                somas["valor_glosa"] += item.valor_glosado or Decimal("0.00")

                if item.tipo_item == TipoItem.AGREGADO_MAT_MED_OPME.value:
                    contadores["agregado_opme"] += 1
                    contadores["agregado_opme_glosa"] += item.valor_glosado or Decimal("0.00")

                if item.possivel_duplicidade:
                    contadores["possivel_duplicidade"] += 1

                if _tem_divergencia_codigo_operadora(item):
                    contadores["divergencias_codigo_operadora"] += 1

                if (
                    item.valor_rrg is not None
                    and item.valor_mantido is not None
                    and item.valor_glosado is not None
                    and abs((item.valor_rrg + item.valor_mantido) - item.valor_glosado)
                    > Decimal("0.01")
                ):
                    contadores["divergencias_rrg_soma"] += 1

                if item.valor_rrg is None:
                    contadores["sem_rrg"] += 1

                if not item.justificativa:
                    contadores["sem_justificativa"] += 1

                contadores["linhas_ok"] += 1

                if len(lotes_itens) >= LOTE_TAMANHO:
                    _salvar_lote(lotes_itens, lotes_erros)
                    lotes_itens, lotes_erros = [], []

            if lotes_itens or lotes_erros:
                _salvar_lote(lotes_itens, lotes_erros)

            # Pipeline pós-importação completo (classificação + search_vector + Glosa + Pagamentos + ContaMedica)
            conta_ids = [c.id for c in contas_cache.values()]
            _executar_pos_importacao(conta_ids, importacao=importacao)

            importacao.total_linhas = contadores["linhas_ok"] + contadores["linhas_erro"]
            importacao.linhas_ok = contadores["linhas_ok"]
            importacao.linhas_erro = contadores["linhas_erro"]
            importacao.soma_valor_processado = somas["valor_processado"]
            importacao.soma_valor_liberado = somas["valor_liberado"]
            importacao.soma_valor_glosa = somas["valor_glosa"]
            importacao.linhas_possivel_duplicidade = contadores["possivel_duplicidade"]
            importacao.linhas_agregado_opme = contadores["agregado_opme"]
            importacao.valor_agregado_opme_glosa = contadores["agregado_opme_glosa"]
            importacao.divergencias_codigo_operadora = contadores["divergencias_codigo_operadora"]
            importacao.divergencias_rrg_soma = contadores["divergencias_rrg_soma"]
            importacao.linhas_sem_rrg = contadores["sem_rrg"]
            importacao.linhas_sem_justificativa = contadores["sem_justificativa"]

            conferencia_pdf = getattr(parser, "conferencia", None)
            if (
                contadores["linhas_erro"] > 0
                or contadores["divergencias_codigo_operadora"] > 0
                or contadores["divergencias_rrg_soma"] > 0
                or (conferencia_pdf is not None and conferencia_pdf.divergencias)
            ):
                importacao.status = StatusImportacao.CONCLUIDO_COM_ERROS
            else:
                importacao.status = StatusImportacao.CONCLUIDO

            importacao.concluido_em = timezone.now()
            importacao.save()

        logger.info(
            "Importação %s (%s) concluída com status %s",
            importacao_id,
            formato.upper(),
            importacao.status,
        )

    except Exception:
        logger.exception("Erro na importação %s (%s)", importacao_id, formato.upper())
        importacao.status = StatusImportacao.FALHOU
        importacao.concluido_em = timezone.now()
        importacao.save(update_fields=["status", "concluido_em"])
        raise


@shared_task(
    bind=True, max_retries=3, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=600
)
def processar_xlsx(self, importacao_id: str):
    _executar_importacao(importacao_id, formato="xlsx")


@shared_task(
    bind=True, max_retries=3, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=600
)
def processar_xml(self, importacao_id: str):
    _executar_importacao(importacao_id, formato="xml")


@shared_task(
    bind=True, max_retries=3, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=600
)
def processar_pdf(self, importacao_id: str):
    _executar_importacao(importacao_id, formato="pdf")
