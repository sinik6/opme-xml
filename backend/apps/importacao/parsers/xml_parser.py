import hashlib
import logging
import unicodedata
from collections.abc import Generator
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from typing import Any
from xml.etree import ElementTree as ET

logger = logging.getLogger(__name__)


class ParseError(Exception):
    pass


class ValidationError(Exception):
    def __init__(self, linha: int, coluna: str, campo_sistema: str, motivo: str, valor_encontrado: str):
        self.linha = linha
        self.coluna = coluna
        self.campo_sistema = campo_sistema
        self.motivo = motivo
        self.valor_encontrado = valor_encontrado
        super().__init__(f"Linha {linha}, coluna {coluna} ({campo_sistema}): {motivo} - valor: {valor_encontrado}")


class XMLParser:
    """
    Parser para arquivos XML no padrão TISS (DEMONSTRATIVO_ANALISE_CONTA).
    
    Estrutura esperada:
    - cabecalho: informações da operadora, prestador, data
    - demonstrativoAnaliseConta > dadosConta > dadosProtocolo (lotes)
      - relacaoGuias (guias/contas)
        - detalhesGuia (itens/procedimentos)
          - procedimento: codigoTabela, codigoProcedimento, descricaoProcedimento
          - valorInformado, qtdExecutada, valorProcessado, valorLiberado
          - relacaoGlosa (opcional): valorGlosa, tipoGlosa
    """
    
    NS = {
        'ans': 'http://www.ans.gov.br/padroes/tiss/schemas',
        'xsi': 'http://www.w3.org/2001/XMLSchema-instance'
    }
    
    CAMPOS_SISTEMA = {
        'conta': ['numeroGuiaPrestador', 'numero_guia_prestador'],
        'senha': ['numeroGuiaOperadora', 'numero_guia_operadora', 'senha'],
        'paciente': ['numeroCarteira', 'numero_carteira'],
        'codigo_tabela': ['codigoTabela', 'codigo_tabela'],
        'codigo_procedimento': ['codigoProcedimento', 'codigo_procedimento'],
        'descricao_procedimento': ['descricaoProcedimento', 'descricao_procedimento'],
        'valor_informado': ['valorInformado', 'valor_informado'],
        'quantidade': ['qtdExecutada', 'qtd_executada', 'quantidade'],
        'valor_processado': ['valorProcessado', 'valor_processado'],
        'valor_liberado': ['valorLiberado', 'valor_liberado'],
        'valor_glosa': ['valorGlosa', 'valor_glosa'],
        'tipo_glosa': ['tipoGlosa', 'tipo_glosa'],
        'data_realizacao': ['dataRealizacao', 'data_realizacao'],
        'sequencial_item': ['sequencialItem', 'sequencial_item'],
    }

    def __init__(self, arquivo_importacao, mapeamento: dict[str, str] | None = None):
        self.arquivo = arquivo_importacao
        self.mapeamento = mapeamento or {}
        self._contadores_linha = {}
        self._demonstrativo_info = {}
        self._protocolo_atual = {}

    def parse(self, arquivo_path: str) -> Generator[dict[str, Any], None, None]:
        try:
            tree = ET.parse(arquivo_path)
            root = tree.getroot()
        except ET.ParseError as e:
            raise ParseError(f"Erro ao parsear XML: {e}")

        # Extrair informações do cabeçalho do demonstrativo
        self._extrair_cabecalho_demonstrativo(root)
        
        # Navegar até demonstrativoAnaliseConta
        demonstrativo = root.find('.//ans:demonstrativoAnaliseConta', self.NS)
        if demonstrativo is None:
            raise ParseError("Elemento demonstrativoAnaliseConta não encontrado")
        
        # Extrair dados do prestador e conta
        self._extrair_dados_prestador(demonstrativo)
        
        # Processar cada protocolo (lote)
        dados_conta = demonstrativo.find('ans:dadosConta', self.NS)
        if dados_conta is None:
            raise ParseError("Elemento dadosConta não encontrado")
        
        for protocolo in dados_conta.findall('ans:dadosProtocolo', self.NS):
            self._protocolo_atual = self._extrair_dados_protocolo(protocolo)
            
            for guia in protocolo.findall('ans:relacaoGuias', self.NS):
                guia_info = self._extrair_dados_guia(guia)
                
                for detalhe in guia.findall('ans:detalhesGuia', self.NS):
                    try:
                        yield self._processar_item(detalhe, guia_info)
                    except ValidationError as e:
                        raise e

    def _extrair_cabecalho_demonstrativo(self, root):
        """Extrai informações do cabeçalho do demonstrativo."""
        cabecalho = root.find('.//ans:cabecalhoDemonstrativo', self.NS)
        if cabecalho is not None:
            self._demonstrativo_info = {
                'registroANS': self._get_text(cabecalho, 'ans:registroANS'),
                'numeroDemonstrativo': self._get_text(cabecalho, 'ans:numeroDemonstrativo'),
                'nomeOperadora': self._get_text(cabecalho, 'ans:nomeOperadora'),
                'numeroCNPJ': self._get_text(cabecalho, 'ans:numeroCNPJ'),
                'dataEmissao': self._get_text(cabecalho, 'ans:dataEmissao'),
            }

    def _extrair_dados_prestador(self, demonstrativo):
        """Extrai dados do prestador."""
        dados_prestador = demonstrativo.find('ans:dadosPrestador', self.NS)
        if dados_prestador is not None:
            contratado = dados_prestador.find('ans:dadosContratado', self.NS)
            if contratado is not None:
                self._demonstrativo_info['cnpjContratado'] = self._get_text(contratado, 'ans:cnpjContratado')
            self._demonstrativo_info['CNES'] = self._get_text(dados_prestador, 'ans:CNES')

    def _extrair_dados_protocolo(self, protocolo_elem) -> dict:
        """Extrai dados do protocolo/lote."""
        return {
            'numeroLotePrestador': self._get_text(protocolo_elem, 'ans:numeroLotePrestador'),
            'numeroProtocolo': self._get_text(protocolo_elem, 'ans:numeroProtocolo'),
            'dataProtocolo': self._get_text(protocolo_elem, 'ans:dataProtocolo'),
            'situacaoProtocolo': self._get_text(protocolo_elem, 'ans:situacaoProtocolo'),
            'valorInformadoProtocolo': self._get_text(protocolo_elem, 'ans:valorInformadoProtocolo'),
            'valorProcessadoProtocolo': self._get_text(protocolo_elem, 'ans:valorProcessadoProtocolo'),
            'valorLiberadoProtocolo': self._get_text(protocolo_elem, 'ans:valorLiberadoProtocolo'),
        }

    def _extrair_dados_guia(self, guia_elem) -> dict:
        """Extrai dados da guia/conta."""
        return {
            'numeroGuiaPrestador': self._get_text(guia_elem, 'ans:numeroGuiaPrestador'),
            'numeroGuiaOperadora': self._get_text(guia_elem, 'ans:numeroGuiaOperadora'),
            'senha': self._get_text(guia_elem, 'ans:senha'),
            'numeroCarteira': self._get_text(guia_elem, 'ans:numeroCarteira'),
            'dataInicioFat': self._get_text(guia_elem, 'ans:dataInicioFat'),
            'dataFimFat': self._get_text(guia_elem, 'ans:dataFimFat'),
            'situacaoGuia': self._get_text(guia_elem, 'ans:situacaoGuia'),
            'valorInformadoGuia': self._get_text(guia_elem, 'ans:valorInformadoGuia'),
            'valorProcessadoGuia': self._get_text(guia_elem, 'ans:valorProcessadoGuia'),
            'valorLiberadoGuia': self._get_text(guia_elem, 'ans:valorLiberadoGuia'),
            'observacao': self._get_text(guia_elem, 'ans:observacao'),
        }

    def _processar_item(self, detalhe_elem, guia_info: dict) -> dict[str, Any]:
        """Processa um item (detalheGuia) e retorna dados normalizados."""
        dados = {}
        
        # Dados do procedimento
        procedimento = detalhe_elem.find('ans:procedimento', self.NS)
        if procedimento is not None:
            dados['codigo_tabela'] = self._get_text(procedimento, 'ans:codigoTabela')
            dados['codigo_procedimento'] = self._get_text(procedimento, 'ans:codigoProcedimento')
            dados['descricao_procedimento'] = self._get_text(procedimento, 'ans:descricaoProcedimento')
        
        # Valores e quantidades
        dados['valor_informado'] = self._get_text(detalhe_elem, 'ans:valorInformado')
        dados['quantidade'] = self._get_text(detalhe_elem, 'ans:qtdExecutada')
        dados['valor_processado'] = self._get_text(detalhe_elem, 'ans:valorProcessado')
        dados['valor_liberado'] = self._get_text(detalhe_elem, 'ans:valorLiberado')
        dados['data_realizacao'] = self._get_text(detalhe_elem, 'ans:dataRealizacao')
        dados['sequencial_item'] = self._get_text(detalhe_elem, 'ans:sequencialItem')
        
        # Fallback: se não tem valor_processado, usar valor_informado
        if not dados['valor_processado'] and dados['valor_informado']:
            dados['valor_processado'] = dados['valor_informado']
        # Fallback: se não tem valor_liberado, default para 0
        if not dados['valor_liberado']:
            dados['valor_liberado'] = '0'
        
        # Glosas (opcional)
        glosa = detalhe_elem.find('ans:relacaoGlosa', self.NS)
        if glosa is not None:
            dados['valor_glosa'] = self._get_text(glosa, 'ans:valorGlosa')
            dados['tipo_glosa'] = self._get_text(glosa, 'ans:tipoGlosa')
        else:
            dados['valor_glosa'] = None
            dados['tipo_glosa'] = None
        
        # Mapear para campos do sistema
        dados_normalizados = self._mapear_campos(dados)
        
        # Adicionar informações do contexto (guia, protocolo, demonstrativo)
        dados_normalizados.update({
            'conta': guia_info.get('numeroGuiaPrestador'),
            'senha': guia_info.get('numeroGuiaOperadora'),
            'paciente': guia_info.get('numeroCarteira'),
            'data_atendimento': dados_normalizados.get('data_realizacao'),
            'protocolo': self._protocolo_atual.get('numeroProtocolo'),
            'lote': self._protocolo_atual.get('numeroLotePrestador'),
            'data_protocolo': self._protocolo_atual.get('dataProtocolo'),
            'demonstrativo_numero': self._demonstrativo_info.get('numeroDemonstrativo'),
            'demonstrativo_data': self._demonstrativo_info.get('dataEmissao'),
            'operadora_nome': self._demonstrativo_info.get('nomeOperadora'),
            'operadora_cnpj': self._demonstrativo_info.get('numeroCNPJ'),
            'prestador_cnpj': self._demonstrativo_info.get('cnpjContratado'),
            'prestador_cnes': self._demonstrativo_info.get('CNES'),
        })
        
        # Calcular valor_glosado se não veio explícito
        if dados_normalizados.get('valor_glosado') is None:
            vp = dados_normalizados.get('valor_total', Decimal(0))
            vl = dados_normalizados.get('valor_liberado', Decimal(0))
            dados_normalizados['valor_glosado'] = vp - vl if vp and vl else Decimal(0)
        
        # Normalizar e validar
        for campo in ['valor_total', 'valor_liberado', 'valor_glosado', 'quantidade']:
            if campo in dados_normalizados:
                dados_normalizados[campo] = self._normalizar_decimal(campo, dados_normalizados[campo])
        
        if 'data_atendimento' in dados_normalizados:
            dados_normalizados['data_atendimento'] = self._normalizar_data(dados_normalizados['data_atendimento'])
        
        if 'data_protocolo' in dados_normalizados:
            dados_normalizados['data_protocolo'] = self._normalizar_data(dados_normalizados['data_protocolo'])
        
        # Gerar linha de origem (sequencial único)
        dados_normalizados['linha_origem'] = self._gerar_linha_origem(
            guia_info.get('numeroGuiaPrestador', ''),
            dados_normalizados.get('sequencial_item', '')
        )
        
        if self.arquivo:
            dados_normalizados['arquivo_importacao_id'] = str(self.arquivo.id)
        
        # Detectar duplicidade
        self._detectar_duplicidade(dados_normalizados)
        
        # Classificar tipo de item
        self._classificar_tipo_item(dados_normalizados)
        
        # Validar linha
        self._validar_linha(dados_normalizados, dados_normalizados['linha_origem'])
        
        return dados_normalizados

    def _mapear_campos(self, dados: dict) -> dict:
        """Mapeia campos do XML para campos do sistema."""
        mapeado = {}
        
        # Mapeamento direto baseado na estrutura TISS conhecida
        mapa_direto = {
            'codigo_procedimento': 'codigo_item',
            'descricao_procedimento': 'descricao',
            'valor_processado': 'valor_total',
            'valor_liberado': 'valor_liberado',
            'valor_glosa': 'valor_glosado',
            'tipo_glosa': 'motivo_glosa',
            'codigo_tabela': 'codigo_tabela',
            'quantidade': 'quantidade',
            'data_realizacao': 'data_atendimento',
        }
        
        for xml_campo, sistema_campo in mapa_direto.items():
            if xml_campo in dados and dados[xml_campo] is not None:
                mapeado[sistema_campo] = dados[xml_campo]
        
        # Se não tem valor_glosado explícito, calcular
        if 'valor_glosado' not in mapeado and 'valor_total' in mapeado and 'valor_liberado' in mapeado:
            try:
                vp = self._normalizar_decimal('valor_total', mapeado['valor_total'])
                vl = self._normalizar_decimal('valor_liberado', mapeado['valor_liberado'])
                mapeado['valor_glosado'] = vp - vl
            except:
                pass
        
        return mapeado

    def _get_text(self, elem, tag: str) -> str | None:
        """Extrai texto de um elemento XML com namespace."""
        child = elem.find(tag, self.NS)
        if child is not None and child.text:
            return child.text.strip()
        return None

    def _normalizar_decimal(self, campo: str, valor: Any) -> Decimal:
        """Normaliza valor para Decimal."""
        if valor is None:
            return Decimal(0)
        
        if isinstance(valor, (int, float)):
            if isinstance(valor, float) and valor != valor:  # NaN
                return Decimal(0)
            return Decimal(str(valor))
        
        if isinstance(valor, str):
            valor = valor.strip()
            if valor == '':
                return Decimal(0)
            # Formato brasileiro: 1.234,56 ou 1234.56
            valor = valor.replace('.', '').replace(',', '.')
            try:
                return Decimal(valor)
            except InvalidOperation:
                logger.warning(f"Valor decimal inválido para {campo}: {valor}")
                return Decimal(0)
        
        return Decimal(0)

    def _normalizar_data(self, valor: Any) -> date | None:
        """Normaliza valor para date."""
        if valor is None:
            return None
        
        if isinstance(valor, date):
            return valor
        
        if isinstance(valor, datetime):
            return valor.date()
        
        if isinstance(valor, str):
            valor = valor.strip()
            # Formatos comuns: YYYY-MM-DD, DD/MM/YYYY, YYYY-MM-DDTHH:MM:SS
            for fmt in ['%Y-%m-%d', '%d/%m/%Y', '%Y-%m-%dT%H:%M:%S', '%Y-%m-%dT%H:%M:%S.%f']:
                try:
                    return datetime.strptime(valor.split('.')[0], fmt).date()
                except ValueError:
                    continue
        
        logger.warning(f"Data inválida: {valor}")
        return None

    def _gerar_linha_origem(self, conta: str, sequencial: str) -> int:
        """Gera número de linha único baseado na conta e sequencial (max 2^31-1)."""
        chave = f"{conta}|{sequencial}"
        # Usar apenas 7 chars hex (28 bits) para caber em PositiveIntegerField
        return int(hashlib.md5(chave.encode()).hexdigest()[:7], 16) % 2147483647

    def _detectar_duplicidade(self, dados: dict):
        """Detecta possíveis duplicidades."""
        chave = self._gerar_chave_linha(dados)
        if chave in self._contadores_linha:
            self._contadores_linha[chave] += 1
            dados['possivel_duplicidade'] = True
            dados['ordem_repeticao'] = self._contadores_linha[chave]
        else:
            self._contadores_linha[chave] = 1
            dados['possivel_duplicidade'] = False
            dados['ordem_repeticao'] = 1

    def _gerar_chave_linha(self, dados: dict) -> str:
        """Gera chave para detecção de duplicidade."""
        partes = [
            str(dados.get('conta', '')),
            str(dados.get('senha', '')),
            str(dados.get('codigo_item', '')),
            str(dados.get('quantidade', '')),
            str(dados.get('valor_total', '')),
        ]
        return hashlib.md5('|'.join(partes).encode()).hexdigest()

    def _classificar_tipo_item(self, dados: dict):
        """Classifica o tipo de item baseado em código e descrição."""
        codigo = str(dados.get('codigo_item', '')).strip()
        descricao = str(dados.get('descricao', '')).upper()
        codigo_tabela = str(dados.get('codigo_tabela', '')).strip()
        
        # OPME agregado (códigos 88888882, 88888883) - prioridade máxima
        if codigo in ['88888882', '88888883'] or 'MAT/MED/OPME' in descricao:
            dados['tipo_item'] = 'AGREGADO_MAT_MED_OPME'
            dados['classificacao_origem'] = 'regra_codigo_agregado'
            dados['classificacao_score'] = 100
            dados['classificacao_motivo'] = 'Código de agregado OPME (88888882/88888883) ou descrição MAT/MED/OPME'
        
        # Medicamentos (tabela 20) - verificar tabela antes de padrão de código
        elif codigo_tabela == '20':
            dados['tipo_item'] = 'MEDICAMENTO'
            dados['classificacao_origem'] = 'regra_tabela'
            dados['classificacao_score'] = 75
            dados['classificacao_motivo'] = 'Tabela 20 (medicamentos)'
        
        # Materiais (tabela 19) - verificar tabela antes de padrão de código
        elif codigo_tabela == '19':
            dados['tipo_item'] = 'MATERIAL_COMUM'
            dados['classificacao_origem'] = 'regra_tabela'
            dados['classificacao_score'] = 75
            dados['classificacao_motivo'] = 'Tabela 19 (materiais/OPME)'
        
        # Material/medicamento comum (código interno 10 dígitos começando com 0000)
        elif codigo.startswith('0000') and len(codigo) == 10:
            dados['tipo_item'] = 'MATERIAL_COMUM'
            dados['classificacao_origem'] = 'regra_codigo_interno'
            dados['classificacao_score'] = 80
            dados['classificacao_motivo'] = 'Código interno de 10 dígitos iniciando com 0000 (material/medicamento comum)'
        
        # Procedimento TUSS (8 dígitos)
        elif len(codigo) == 8 and codigo.isdigit():
            dados['tipo_item'] = 'TAXA_DIARIA'
            dados['classificacao_origem'] = 'regra_codigo_procedimento'
            dados['classificacao_score'] = 70
            dados['classificacao_motivo'] = 'Código de 8 dígitos (procedimento/TUSS)'
        
        else:
            dados['tipo_item'] = 'OUTRO'
            dados['classificacao_origem'] = 'nao_classificado'
            dados['classificacao_score'] = 0
            dados['classificacao_motivo'] = 'Aguardando classificação (camadas 3-5 na Feature 004)'

    def _validar_linha(self, dados: dict, linha: int):
        """Valida campos obrigatórios."""
        campos_obrigatorios = ['conta', 'senha', 'codigo_item', 'descricao', 'valor_total']
        for campo in campos_obrigatorios:
            valor = dados.get(campo)
            # Para valor_total, Decimal(0) é válido (item com valor zero)
            if campo == 'valor_total':
                if valor is None:
                    raise ValidationError(linha, '', campo, "Campo obrigatório ausente", '')
            else:
                if not valor:
                    raise ValidationError(linha, '', campo, "Campo obrigatório ausente", '')