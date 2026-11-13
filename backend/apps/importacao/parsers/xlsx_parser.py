import hashlib
import logging
import unicodedata
from collections.abc import Generator
from datetime import date, datetime, timedelta
from decimal import Decimal, InvalidOperation
from typing import Any

import openpyxl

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


class XLSXParser:
    LOTE_TAMANHO = 1000
    PALAVRAS_CHAVE_TOTAL = ['total', 'subtotal', 'soma', 'total geral', 'sub total']

    CAMPOS_SISTEMA = {
        'conta': ['numero conta', 'n\u00famero conta', 'conta', 'n_conta', 'num_conta'],
        'senha': ['senha', 'carteirinha', 'id_paciente', 'paciente_id'],
        'codigo_procedimento': ['c\u00f3d. procedimento', 'cod. procedimento', 'codigo procedimento', 'cod procedimento', 'tuss_procedimento'],
        'descricao_procedimento': ['desc. procedimento', 'desc procedimento', 'descricao procedimento', 'descricao_procedimento', 'procedimento'],
        'quantidade': ['qtd. executada', 'qtd executada', 'quantidade', 'qtd', 'qtde', 'qtd_item'],
        'valor_total': ['valor processado item', 'valor processado', 'valor_total', 'valor', 'vl_total', 'vl_item', 'valor_item', 'processado'],
        'valor_liberado': ['valor liberado item', 'valor liberado', 'valor_liberado', 'liberado', 'vl_liberado', 'pago', 'valor_pago'],
        'valor_glosado': ['valor glosa', 'valor_glosado', 'vl_glosa', 'vl_glosado', 'glosado'],
        'data_atendimento': ['atendimento', 'data_atendimento', 'dt_atendimento', 'data'],
        'motivo_glosa': ['motivo de glosa padronizado', 'motivo de glosa', 'motivo_glosa', 'motivo', 'cod_motivo', 'codigo_motivo'],
        'justificativa': ['justificativa item (recurso)', 'justificativa item', 'justificativa', 'just', 'obs', 'observacao'],
        'codigo_operadora': ['glosa item - c\u00f3d. operadora', 'glosa item - cod. operadora', 'codigo_operadora', 'cod_operadora', 'operadora_cod'],
        'valor_rrg': ['valor glosa recuperada (rrg)', 'valor glosa recuperada rrg', 'valor_rrg', 'rrg', 'recuperado', 'valor_recuperado'],
        'valor_mantido': ['valor glosa mantida (rrg)', 'valor glosa mantida rrg', 'valor_mantido', 'mantido', 'glosa_mantida'],
        'situacao_item_treplica': ['situa\u00e7\u00e3o item tr\u00e9plica', 'situacao item treplica', 'situacao_item_treplica', 'treplica', 'situacao_treplica'],
        'numero_protocolo_alerta': ['n\u00famero protocolo alerta', 'numero protocolo alerta', 'protocolo_alerta', 'alerta'],
        'classificacao_cancelamento_erp': ['classifica\u00e7\u00e3o cancelamento erp', 'classificacao cancelamento erp', 'cancelamento_erp', 'classificacao_erp'],
    }

    def __init__(self, arquivo_importacao, mapeamento: dict[str, str] | None = None):
        self.arquivo = arquivo_importacao
        self.mapeamento = mapeamento or {}
        self.headers_detectados = []
        self.header_row_idx = None
        self._contadores_linha = {}  # para chave de duplicidade

    def parse(self, arquivo_path: str) -> Generator[dict[str, Any], None, None]:
        wb = openpyxl.load_workbook(arquivo_path, read_only=True, data_only=True)
        ws = wb.active

        self.header_row_idx, self.headers_detectados = self._detectar_cabecalho(ws)
        if not self.headers_detectados:
            wb.close()
            raise ParseError("Cabeçalho não detectado no arquivo")

        self._validar_mapeamento()

        for row_idx, row in enumerate(ws.iter_rows(min_row=self.header_row_idx + 1, values_only=True), start=self.header_row_idx + 1):
            if self._eh_linha_total(row):
                continue
            if self._eh_linha_vazia(row):
                continue

            try:
                yield self._processar_linha(row_idx, row)
            except ValidationError as e:
                raise e

        wb.close()

    def _detectar_cabecalho(self, ws) -> tuple[int, list[str]]:
        for idx, row in enumerate(ws.iter_rows(max_row=20, values_only=True), start=1):
            valores_nao_vazios = sum(1 for v in row if v is not None and str(v).strip() != '')
            if valores_nao_vazios >= 5:
                headers = [str(v).strip() if v is not None else '' for v in row]
                logger.info(f"Cabeçalho detectado na linha {idx}: {headers}")
                return idx, headers
        return None, []

    def _normalizar_para_comparacao(self, texto: str) -> str:
        """Normaliza texto para comparação case-insensitive e sem acentos."""
        if not texto:
            return ''
        texto = str(texto).strip()
        # Remove acentos
        texto = unicodedata.normalize('NFD', texto)
        texto = ''.join(c for c in texto if unicodedata.category(c) != 'Mn')
        return texto.lower()

    def _validar_mapeamento(self):
        # Se não há mapeamento, usar detecção automática
        if not self.mapeamento:
            self.mapeamento = self._detectar_mapeamento_automatico()
            return

        # Validar mapeamento existente
        if self._mapeamento_contem_campos_obrigatorios():
            return

        # Se não tem campos obrigatórios, tentar detecção automática
        logger.warning("Mapeamento não contém campos obrigatórios. Usando detecção automática.")
        self.mapeamento = self._detectar_mapeamento_automatico()
        
        # Re-validar após detecção automática
        if not self._mapeamento_contem_campos_obrigatorios():
            logger.error("Detecção automática também não encontrou campos obrigatórios")

    def _mapeamento_contem_campos_obrigatorios(self) -> bool:
        """Verifica se o mapeamento atual contém todos os campos obrigatórios."""
        if not self.mapeamento:
            return False

        # Criar mapeamento normalizado dos headers detectados
        headers_normalizados = {}
        for h in self.headers_detectados:
            norm = self._normalizar_para_comparacao(h)
            if norm:
                headers_normalizados[norm] = h

        # Normalizar mapeamento para corresponder aos headers
        mapeamento_normalizado = {}
        for coluna_arquivo, campo_sistema in self.mapeamento.items():
            coluna_norm = self._normalizar_para_comparacao(coluna_arquivo)
            if coluna_norm in headers_normalizados:
                mapeamento_normalizado[headers_normalizados[coluna_norm]] = self.mapeamento[coluna_arquivo]

        # Verificar se todos os campos obrigatórios estão presentes
        # Campos baseados no que EXISTE no arquivo real
        campos_obrigatorios = ['conta', 'senha', 'codigo_procedimento', 'descricao_procedimento', 'valor_total']
        for campo in campos_obrigatorios:
            if campo not in mapeamento_normalizado.values():
                return False
        return True

    def _detectar_mapeamento_automatico(self) -> dict[str, str]:
        mapeamento = {}
        # Usar normalização para comparação (remove acentos e case-insensitive)
        headers_normalizados = [self._normalizar_para_comparacao(h) for h in self.headers_detectados]
        logger.info(f"Headers normalizados: {headers_normalizados}")
        logger.info(f"Headers originais: {self.headers_detectados}")

        for campo_sistema, palavras_chave in self.CAMPOS_SISTEMA.items():
            logger.debug(f"Procurando campo: {campo_sistema} com palavras: {palavras_chave}")
            # Flag para saber se já encontrou este campo
            campo_encontrado = False
            for idx, header_norm in enumerate(headers_normalizados):
                # Pular headers que já foram mapeados
                if self.headers_detectados[idx] in mapeamento:
                    continue
                    
                for palavra in palavras_chave:
                    palavra_norm = self._normalizar_para_comparacao(palavra)
                    logger.debug(f"  Comparando: palavra='{palavra}' (norm='{palavra_norm}') com header_idx={idx} header_norm='{header_norm}' -> {'MATCH' if palavra_norm in header_norm else 'no match'}")
                    if palavra_norm in header_norm:
                        mapeamento[self.headers_detectados[idx]] = campo_sistema
                        logger.info(f"Match: campo={campo_sistema}, palavra={palavra}, header_original={self.headers_detectados[idx]}, header_norm={header_norm}")
                        campo_encontrado = True
                        break
                if campo_encontrado:
                    break

        logger.info(f"Mapeamento automático detectado: {mapeamento}")
        return mapeamento

    def _eh_linha_total(self, row: tuple) -> bool:
        for val in row:
            if val is not None:
                texto = str(val).strip().lower()
                for palavra in self.PALAVRAS_CHAVE_TOTAL:
                    if palavra in texto:
                        return True
        return False

    def _eh_linha_vazia(self, row: tuple) -> bool:
        return all(v is None or str(v).strip() == '' for v in row)

    def _processar_linha(self, linha_num: int, row: tuple) -> dict[str, Any]:
        dados = {}

        for idx, header in enumerate(self.headers_detectados):
            if idx >= len(row):
                valor = None
            else:
                valor = row[idx]

            campo_sistema = self.mapeamento.get(header)
            if campo_sistema:
                dados[campo_sistema] = self._normalizar_valor(campo_sistema, valor, linha_num, header)
            else:
                if 'dados_brutos' not in dados:
                    dados['dados_brutos'] = {}
                dados['dados_brutos'][header] = valor

        dados['linha_origem'] = linha_num
        dados['arquivo_importacao_id'] = str(self.arquivo.id)

        self._validar_linha(dados, linha_num)
        self._detectar_duplicidade(dados)
        self._classificar_tipo_item(dados)

        return dados

    def _normalizar_valor(self, campo: str, valor: Any, linha: int, coluna: str) -> Any:
        if valor is None:
            return None

        if isinstance(valor, str):
            valor = valor.strip()
            if valor == '':
                return None

        try:
            if campo in ['valor_total', 'valor_liberado', 'valor_glosado', 'valor_rrg', 'valor_mantido', 'quantidade']:
                return self._normalizar_decimal(valor, linha, coluna, campo)
            elif campo in ['data_atendimento']:
                return self._normalizar_data(valor, linha, coluna, campo)
            elif campo in ['codigo_item', 'codigo_procedimento', 'registro_anvisa', 'lote', 'senha']:
                return self._normalizar_codigo(valor, linha, coluna, campo)
            elif campo in ['descricao', 'descricao_procedimento', 'justificativa', 'motivo_glosa'] or campo in ['fabricante']:
                return self._normalizar_texto(valor)
            elif campo == 'codigo_operadora':
                return self._normalizar_codigo(valor, linha, coluna, campo)
        except ValidationError:
            raise
        except Exception as e:
            raise ValidationError(linha, coluna, campo, f"Erro na normalização: {e!s}", str(valor))

        return valor

    def _normalizar_decimal(self, valor: Any, linha: int, coluna: str, campo: str) -> Decimal:
        if isinstance(valor, (int, float)):
            if isinstance(valor, float) and valor != valor:  # NaN
                raise ValidationError(linha, coluna, campo, "Valor NaN", str(valor))
            return Decimal(str(valor))

        if isinstance(valor, str):
            valor = valor.replace('.', '').replace(',', '.')
            try:
                return Decimal(valor)
            except InvalidOperation:
                raise ValidationError(linha, coluna, campo, "Valor decimal inválido", str(valor))

        raise ValidationError(linha, coluna, campo, "Tipo não suportado para decimal", str(type(valor)))

    def _normalizar_data(self, valor: Any, linha: int, coluna: str, campo: str) -> date | None:
        if isinstance(valor, date):
            return valor
        if isinstance(valor, datetime):
            return valor.date()
        if isinstance(valor, (int, float)):
            try:
                base = datetime(1899, 12, 30)
                dias = int(valor)
                # Validação: serial do Excel razoável (entre 1900 e 2100 aprox)
                if 1 <= dias <= 73000:  # ~200 anos
                    return (base + timedelta(days=dias)).date()
            except:
                pass
        if isinstance(valor, str):
            for fmt in ['%d/%m/%Y', '%Y-%m-%d', '%d/%m/%y', '%Y%m%d']:
                try:
                    return datetime.strptime(valor, fmt).date()
                except ValueError:
                    continue
        # Em vez de falhar, retorna None e loga warning
        logger.warning(f"Data inválida na linha {linha}, coluna {coluna}: {valor}. Usando None.")
        return None

    def _normalizar_codigo(self, valor: Any, linha: int, coluna: str, campo: str) -> str:
        if isinstance(valor, (int, float)):
            if isinstance(valor, float):
                if valor == int(valor):
                    return str(int(valor))
            return str(valor).strip()
        return str(valor).strip()

    def _normalizar_texto(self, valor: Any) -> str:
        if valor is None:
            return ''
        return str(valor).strip()

    def _validar_linha(self, dados: dict, linha: int):
        # Campos obrigatórios baseados no que existe no arquivo real
        campos_obrigatorios = ['conta', 'senha', 'codigo_procedimento', 'descricao_procedimento', 'valor_total']
        for campo in campos_obrigatorios:
            if not dados.get(campo):
                raise ValidationError(linha, '', campo, "Campo obrigatório ausente", '')

    def _detectar_duplicidade(self, dados: dict):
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
        partes = [
            str(dados.get('conta', '')),
            str(dados.get('senha', '')),
            str(dados.get('codigo_item', '')),
            str(dados.get('quantidade', '')),
            str(dados.get('valor_total', '')),
        ]
        return hashlib.md5('|'.join(partes).encode()).hexdigest()

    def _classificar_tipo_item(self, dados: dict):
        codigo = str(dados.get('codigo_item', '')).strip()
        descricao = str(dados.get('descricao', '')).upper()

        if codigo in ['88888882', '88888883'] or 'MAT/MED/OPME' in descricao:
            dados['tipo_item'] = 'AGREGADO_MAT_MED_OPME'
            dados['classificacao_origem'] = 'regra_codigo_agregado'
            dados['classificacao_score'] = 100
            dados['classificacao_motivo'] = 'Código de agregado OPME (88888882/88888883) ou descrição MAT/MED/OPME'
        elif codigo.startswith('0000') and len(codigo) == 10:
            dados['tipo_item'] = 'MATERIAL_COMUM'
            dados['classificacao_origem'] = 'regra_codigo_interno'
            dados['classificacao_score'] = 80
            dados['classificacao_motivo'] = 'Código interno de 10 dígitos iniciando com 0000 (material/medicamento comum)'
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