import logging
import re
from decimal import Decimal

from celery import shared_task
from django.utils import timezone

logger = logging.getLogger(__name__)

LOTE_TAMANHO = 1000

@shared_task(bind=True, max_retries=3, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=600)
def processar_xlsx(self, importacao_id: str):

    from apps.importacao.models import (
        ArquivoImportacao,
        LinhaImportacaoErro,
        StatusImportacao,
    )
    from apps.importacao.parsers import ValidationError, XLSXParser
    
    try:
        importacao = ArquivoImportacao.objects.get(id=importacao_id)
    except ArquivoImportacao.DoesNotExist:
        logger.error(f"Importação {importacao_id} não encontrada")
        return

    importacao.status = StatusImportacao.PROCESSANDO
    importacao.iniciado_em = timezone.now()
    importacao.save(update_fields=['status', 'iniciado_em'])

    try:
        # Carregar mapeamento ativo do banco
        from apps.importacao.models import MapeamentoColuna
        mapeamento_obj = MapeamentoColuna.objects.filter(
            unidade=importacao.unidade,
            convenio=importacao.convenio,
            tipo_arquivo=importacao.tipo_arquivo,
            ativo=True
        ).first()
        
        mapeamento = mapeamento_obj.mapeamento if mapeamento_obj else None
        
        parser = XLSXParser(importacao, mapeamento)
        arquivo_path = importacao.arquivo_original.path
        
        lotes_contas = []
        lotes_procedimentos = []
        lotes_itens = []
        lotes_erros = []
        
        somas = {
            'valor_processado': Decimal(0),
            'valor_liberado': Decimal(0),
            'valor_glosa': Decimal(0),
        }
        contadores = {
            'linhas_ok': 0,
            'linhas_erro': 0,
            'possivel_duplicidade': 0,
            'agregado_opme': 0,
            'agregado_opme_glosa': Decimal(0),
            'divergencias_codigo_operadora': 0,
            'divergencias_rrg_soma': 0,
            'sem_rrg': 0,
            'sem_justificativa': 0,
        }
        
        contas_cache = {}
        procedimentos_cache = {}
        
        for dados_linha in parser.parse(arquivo_path):
            if isinstance(dados_linha, ValidationError):
                lotes_erros.append(LinhaImportacaoErro(
                    arquivo=importacao,
                    linha_numero=dados_linha.linha,
                    coluna=dados_linha.coluna,
                    campo_sistema=dados_linha.campo_sistema,
                    motivo=dados_linha.motivo,
                    valor_encontrado=dados_linha.valor_encontrado,
                ))
                contadores['linhas_erro'] += 1
                continue
            
            conta = _get_or_create_conta(dados_linha, importacao, contas_cache)
            if not conta:
                lotes_erros.append(LinhaImportacaoErro(
                    arquivo=importacao,
                    linha_numero=dados_linha['linha_origem'],
                    coluna='',
                    campo_sistema='conta',
                    motivo='Falha ao criar/obter conta',
                    valor_encontrado=str(dados_linha.get('conta', '')),
                ))
                contadores['linhas_erro'] += 1
                continue
            
            procedimento = _get_or_create_procedimento(dados_linha, conta, procedimentos_cache)
            
            item = _criar_item_conta(dados_linha, conta, procedimento)
            lotes_itens.append(item)
            
            somas['valor_processado'] += item.valor_total or Decimal(0)
            somas['valor_liberado'] += item.valor_liberado or Decimal(0)
            somas['valor_glosa'] += item.valor_glosado or Decimal(0)
            
            if item.tipo_item == 'AGREGADO_MAT_MED_OPME':
                contadores['agregado_opme'] += 1
                contadores['agregado_opme_glosa'] += item.valor_glosado or Decimal(0)
            
            if item.possivel_duplicidade:
                contadores['possivel_duplicidade'] += 1
            
            if item.codigo_operadora and '|' in str(item.codigo_operadora):
                contadores['divergencias_codigo_operadora'] += 1
            
            if item.valor_rrg is not None and item.valor_mantido is not None and item.valor_glosado is not None:
                if abs((item.valor_rrg + item.valor_mantido) - item.valor_glosado) > Decimal('0.01'):
                    contadores['divergencias_rrg_soma'] += 1
            
            if item.valor_rrg is None:
                contadores['sem_rrg'] += 1
            
            if not item.justificativa:
                contadores['sem_justificativa'] += 1
            
            contadores['linhas_ok'] += 1
            
            if len(lotes_itens) >= XLSXParser.LOTE_TAMANHO:
                _salvar_lote(lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros)
                lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros = [], [], [], []
                
                importacao.linhas_ok = contadores['linhas_ok']
                importacao.linhas_erro = contadores['linhas_erro']
                importacao.save(update_fields=['linhas_ok', 'linhas_erro'])
        
        if lotes_itens or lotes_erros:
            _salvar_lote(lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros)
        
        importacao.total_linhas = contadores['linhas_ok'] + contadores['linhas_erro']
        importacao.linhas_ok = contadores['linhas_ok']
        importacao.linhas_erro = contadores['linhas_erro']
        importacao.soma_valor_processado = somas['valor_processado']
        importacao.soma_valor_liberado = somas['valor_liberado']
        importacao.soma_valor_glosa = somas['valor_glosa']
        importacao.linhas_possivel_duplicidade = contadores['possivel_duplicidade']
        importacao.linhas_agregado_opme = contadores['agregado_opme']
        importacao.valor_agregado_opme_glosa = contadores['agregado_opme_glosa']
        importacao.divergencias_codigo_operadora = contadores['divergencias_codigo_operadora']
        importacao.divergencias_rrg_soma = contadores['divergencias_rrg_soma']
        importacao.linhas_sem_rrg = contadores['sem_rrg']
        importacao.linhas_sem_justificativa = contadores['sem_justificativa']
        
        if contadores['linhas_erro'] > 0 or contadores['divergencias_codigo_operadora'] > 0 or contadores['divergencias_rrg_soma'] > 0:
            importacao.status = StatusImportacao.CONCLUIDO_COM_ERROS
        else:
            importacao.status = StatusImportacao.CONCLUIDO
        
        importacao.concluido_em = timezone.now()
        importacao.save()
        
        logger.info(f"Importação {importacao_id} concluída: {importacao.status}")
        
    except Exception:
        logger.exception(f"Erro na importação {importacao_id}")
        importacao.status = StatusImportacao.FALHOU
        importacao.concluido_em = timezone.now()
        importacao.save(update_fields=['status', 'concluido_em'])
        raise

def _get_or_create_conta(dados, importacao, cache):
    from decimal import Decimal

    from apps.contas.models import ContaMedica
    from apps.unidades.models import Convenio
    
    chave = (dados['conta'], dados.get('senha', ''))
    if chave in cache:
        return cache[chave]
    
    convenio = importacao.convenio
    if not convenio and dados.get('convenio_id'):
        try:
            convenio = Convenio.objects.get(id=dados['convenio_id'])
        except Convenio.DoesNotExist:
            pass
    
    conta, created = ContaMedica.objects.get_or_create(
        unidade=importacao.unidade,
        convenio=convenio,
        numero_conta=dados['conta'],
        numero_guia=dados.get('senha', ''),
        defaults={
            'arquivo_importacao': importacao,
            'paciente_ref': _hash_paciente(dados.get('senha', '')),
            'data_atendimento': dados.get('data_atendimento'),
            'status_conta': 'processada',
            'valor_apresentado': Decimal(0),
            'valor_glosado': Decimal(0),
            'valor_recuperado': Decimal(0),
            'valor_pago': Decimal(0),
        }
    )
    
    if not created:
        conta.arquivo_importacao = importacao
        conta.save(update_fields=['arquivo_importacao'])
    
    cache[chave] = conta
    return conta

def _get_or_create_procedimento(dados, conta, cache):
    from decimal import Decimal

    from apps.contas.models import Procedimento
    
    codigo = dados.get('codigo_procedimento')
    if not codigo:
        return None
    
    chave = (conta.id, codigo)
    if chave in cache:
        return cache[chave]
    
    procedimento, _ = Procedimento.objects.get_or_create(
        conta=conta,
        codigo_tuss=codigo,
        defaults={
            'descricao': dados.get('descricao_procedimento', ''),
            'data_realizacao': dados.get('data_atendimento'),
            'valor': Decimal(0),
        }
    )
    cache[chave] = procedimento
    return procedimento

def _criar_item_conta(dados, conta, procedimento):
    from decimal import Decimal

    from apps.contas.models import ItemConta
    from apps.catalogo.services import classificador
    
    # Usa codigo_procedimento como codigo_item (o XLSX não tem campo separado)
    codigo_item = dados.get('codigo_item') or dados.get('codigo_procedimento', '')
    descricao = dados.get('descricao') or dados.get('descricao_procedimento', '')
    
    # Criar item temporário para classificação
    item_temp = ItemConta(
        conta=conta,
        procedimento=procedimento,
        linha_origem=dados['linha_origem'],
        dados_brutos=dados.get('dados_brutos', {}),
        codigo_tabela=dados.get('codigo_tabela', 'TUSS'),
        codigo_item=codigo_item,
        descricao=descricao,
        descricao_normalizada=_normalizar_descricao(descricao),
        tipo_item=dados.get('tipo_item', 'OUTRO'),
        classificacao_origem=dados.get('classificacao_origem', 'nao_classificado'),
        classificacao_score=dados.get('classificacao_score', 0),
        classificacao_motivo=dados.get('classificacao_motivo', ''),
        registro_anvisa=dados.get('registro_anvisa', ''),
        lote=dados.get('lote', ''),
        fabricante=dados.get('fabricante', ''),
        quantidade=dados.get('quantidade', Decimal(1)),
        valor_unitario=_calcular_valor_unitario(dados),
        valor_total=dados['valor_total'],
        valor_liberado=dados.get('valor_liberado', Decimal(0)),
        valor_glosado=dados.get('valor_glosado', Decimal(0)),
        data_utilizacao=dados.get('data_atendimento'),
        valor_rrg=dados.get('valor_rrg'),
        valor_mantido=dados.get('valor_mantido'),
        codigo_operadora=dados.get('codigo_operadora', ''),
        motivo_glosa=dados.get('motivo_glosa', ''),
        justificativa=dados.get('justificativa', ''),
        possivel_duplicidade=dados.get('possivel_duplicidade', False),
        ordem_repeticao=dados.get('ordem_repeticao', 1),
    )
    
    # Aplicar classificação avançada (Feature 004)
    # Usa classificador se item não foi classificado nas camadas 1-2 (parser)
    if item_temp.classificacao_origem == 'nao_classificado' or item_temp.classificacao_score < 50:
        try:
            resultado = classificador.classificar(item_temp)
            item_temp.tipo_item = resultado.tipo
            item_temp.classificacao_origem = resultado.origem
            item_temp.classificacao_score = resultado.score
            item_temp.classificacao_motivo = _formatar_motivo_classificacao(resultado)
            
            # Se precisa revisão, criar entrada na fila (será feito após save)
            item_temp._precisa_revisao = resultado.precisa_revisao
            item_temp._resultado_classificacao = resultado
        except Exception as e:
            logger.warning(f"Erro na classificação avançada: {e}")
    
    return item_temp

def _formatar_motivo_classificacao(resultado) -> str:
    """Formata motivo da classificação para auditoria."""
    origens = {
        'catalogo': 'Catálogo Mestre OPME',
        'regex': 'Regex/Palavras-chave',
        'similaridade': 'Similaridade Textual',
        'manual': 'Manual',
        'nao_classificado': 'Não Classificado',
    }
    origem_str = origens.get(resultado.origem, resultado.origem)
    if resultado.origem == 'catalogo' and 'catalogo' in resultado.evidencias:
        cat = resultado.evidencias['catalogo']
        return f'{origem_str}: {cat.get("codigo_tuss", "")} - {cat.get("descricao", "")[:80]}'
    elif resultado.origem == 'regex' and 'regex' in resultado.evidencias:
        matches = resultado.evidencias['regex'].get('matches', [])
        return f'{origem_str}: matches={matches[:3]}'
    elif resultado.origem == 'similaridade' and 'similaridade' in resultado.evidencias:
        top = resultado.evidencias['similaridade'].get('top3', [])
        if top:
            return f'{origem_str}: {top[0].get("codigo_tuss", "")} ({top[0].get("score", 0)}%)'
    return f'{origem_str}: score={resultado.score}'


def _processar_classificacao_pos_save(item, precisa_revisao, resultado_classificacao):
    """Processa classificação após item ser salvo (cria fila de revisão se necessário)."""
    if precisa_revisao and resultado_classificacao:
        from apps.catalogo.services import classificador
        try:
            classificador.criar_ou_atualizar_revisao(item, resultado_classificacao)
        except Exception as e:
            logger.warning(f"Erro ao criar revisão para item {item.id}: {e}")

def _salvar_lote(contas, procedimentos, itens, erros):
    from apps.contas.models import ContaMedica, ItemConta, Procedimento
    from apps.importacao.models import LinhaImportacaoErro
    
    if contas:
        ContaMedica.objects.bulk_create(contas, ignore_conflicts=True)
    if procedimentos:
        Procedimento.objects.bulk_create(procedimentos, ignore_conflicts=True)
    if itens:
        ItemConta.objects.bulk_create(itens)
        # Processar classificação avançada pós-save
        for item in itens:
            if hasattr(item, '_precisa_revisao') and item._precisa_revisao:
                _processar_classificacao_pos_save(
                    item, 
                    item._precisa_revisao, 
                    getattr(item, '_resultado_classificacao', None)
                )
    if erros:
        LinhaImportacaoErro.objects.bulk_create(erros)

def _hash_paciente(senha: str) -> str:
    import hashlib
    return hashlib.sha256(senha.encode()).hexdigest()[:16]

def _normalizar_descricao(desc: str) -> str:
    import unicodedata
    if not desc:
        return ''
    desc = desc.upper()
    desc = unicodedata.normalize('NFD', desc)
    desc = ''.join(c for c in desc if unicodedata.category(c) != 'Mn')
    desc = re.sub(r'[^\w\s]', ' ', desc)
    desc = re.sub(r'\s+', ' ', desc)
    return desc.strip()

def _calcular_valor_unitario(dados):
    from decimal import Decimal
    qtd = dados.get('quantidade', Decimal(1))
    total = dados.get('valor_total', Decimal(0))
    if qtd and qtd > 0:
        return total / qtd
    return Decimal(0)


@shared_task(bind=True, max_retries=3, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=600)
def processar_xml(self, importacao_id: str):

    from apps.importacao.models import (
        ArquivoImportacao,
        LinhaImportacaoErro,
        StatusImportacao,
    )
    from apps.importacao.parsers import ValidationError, XMLParser
    
    try:
        importacao = ArquivoImportacao.objects.get(id=importacao_id)
    except ArquivoImportacao.DoesNotExist:
        logger.error(f"Importação {importacao_id} não encontrada")
        return

    importacao.status = StatusImportacao.PROCESSANDO
    importacao.iniciado_em = timezone.now()
    importacao.save(update_fields=['status', 'iniciado_em'])

    try:
        # Carregar mapeamento ativo do banco (para XML não usamos mapeamento de colunas,
        # mas mantemos a estrutura para consistência)
        from apps.importacao.models import MapeamentoColuna
        mapeamento_obj = MapeamentoColuna.objects.filter(
            unidade=importacao.unidade,
            convenio=importacao.convenio,
            tipo_arquivo=importacao.tipo_arquivo,
            ativo=True
        ).first()
        
        mapeamento = mapeamento_obj.mapeamento if mapeamento_obj else None
        
        parser = XMLParser(importacao, mapeamento)
        arquivo_path = importacao.arquivo_original.path
        
        lotes_contas = []
        lotes_procedimentos = []
        lotes_itens = []
        lotes_erros = []
        
        somas = {
            'valor_processado': Decimal(0),
            'valor_liberado': Decimal(0),
            'valor_glosa': Decimal(0),
        }
        contadores = {
            'linhas_ok': 0,
            'linhas_erro': 0,
            'possivel_duplicidade': 0,
            'agregado_opme': 0,
            'agregado_opme_glosa': Decimal(0),
            'divergencias_codigo_operadora': 0,
            'divergencias_rrg_soma': 0,
            'sem_rrg': 0,
            'sem_justificativa': 0,
        }
        
        contas_cache = {}
        procedimentos_cache = {}
        
        for dados_linha in parser.parse(arquivo_path):
            if isinstance(dados_linha, ValidationError):
                lotes_erros.append(LinhaImportacaoErro(
                    arquivo=importacao,
                    linha_numero=dados_linha.linha,
                    coluna=dados_linha.coluna,
                    campo_sistema=dados_linha.campo_sistema,
                    motivo=dados_linha.motivo,
                    valor_encontrado=dados_linha.valor_encontrado,
                ))
                contadores['linhas_erro'] += 1
                continue
            
            conta = _get_or_create_conta(dados_linha, importacao, contas_cache)
            if not conta:
                lotes_erros.append(LinhaImportacaoErro(
                    arquivo=importacao,
                    linha_numero=dados_linha['linha_origem'],
                    coluna='',
                    campo_sistema='conta',
                    motivo='Falha ao criar/obter conta',
                    valor_encontrado=str(dados_linha.get('conta', '')),
                ))
                contadores['linhas_erro'] += 1
                continue
            
            procedimento = _get_or_create_procedimento(dados_linha, conta, procedimentos_cache)
            
            item = _criar_item_conta(dados_linha, conta, procedimento)
            lotes_itens.append(item)
            
            somas['valor_processado'] += item.valor_total or Decimal(0)
            somas['valor_liberado'] += item.valor_liberado or Decimal(0)
            somas['valor_glosa'] += item.valor_glosado or Decimal(0)
            
            if item.tipo_item == 'AGREGADO_MAT_MED_OPME':
                contadores['agregado_opme'] += 1
                contadores['agregado_opme_glosa'] += item.valor_glosado or Decimal(0)
            
            if item.possivel_duplicidade:
                contadores['possivel_duplicidade'] += 1
            
            if item.codigo_operadora and '|' in str(item.codigo_operadora):
                contadores['divergencias_codigo_operadora'] += 1
            
            if item.valor_rrg is not None and item.valor_mantido is not None and item.valor_glosado is not None:
                if abs((item.valor_rrg + item.valor_mantido) - item.valor_glosado) > Decimal('0.01'):
                    contadores['divergencias_rrg_soma'] += 1
            
            if item.valor_rrg is None:
                contadores['sem_rrg'] += 1
            
            if not item.justificativa:
                contadores['sem_justificativa'] += 1
            
            contadores['linhas_ok'] += 1
            
            if len(lotes_itens) >= LOTE_TAMANHO:
                _salvar_lote(lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros)
                lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros = [], [], [], []
                
                importacao.linhas_ok = contadores['linhas_ok']
                importacao.linhas_erro = contadores['linhas_erro']
                importacao.save(update_fields=['linhas_ok', 'linhas_erro'])
        
        if lotes_itens or lotes_erros:
            _salvar_lote(lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros)
        
        importacao.total_linhas = contadores['linhas_ok'] + contadores['linhas_erro']
        importacao.linhas_ok = contadores['linhas_ok']
        importacao.linhas_erro = contadores['linhas_erro']
        importacao.soma_valor_processado = somas['valor_processado']
        importacao.soma_valor_liberado = somas['valor_liberado']
        importacao.soma_valor_glosa = somas['valor_glosa']
        importacao.linhas_possivel_duplicidade = contadores['possivel_duplicidade']
        importacao.linhas_agregado_opme = contadores['agregado_opme']
        importacao.valor_agregado_opme_glosa = contadores['agregado_opme_glosa']
        importacao.divergencias_codigo_operadora = contadores['divergencias_codigo_operadora']
        importacao.divergencias_rrg_soma = contadores['divergencias_rrg_soma']
        importacao.linhas_sem_rrg = contadores['sem_rrg']
        importacao.linhas_sem_justificativa = contadores['sem_justificativa']
        
        if contadores['linhas_erro'] > 0 or contadores['divergencias_codigo_operadora'] > 0 or contadores['divergencias_rrg_soma'] > 0:
            importacao.status = StatusImportacao.CONCLUIDO_COM_ERROS
        else:
            importacao.status = StatusImportacao.CONCLUIDO
        
        importacao.concluido_em = timezone.now()
        importacao.save()
        
        logger.info(f"Importação XML {importacao_id} concluída: {importacao.status}")
        
    except Exception:
        logger.exception(f"Erro na importação XML {importacao_id}")
        importacao.status = StatusImportacao.FALHOU
        importacao.concluido_em = timezone.now()
        importacao.save(update_fields=['status', 'concluido_em'])
        raise