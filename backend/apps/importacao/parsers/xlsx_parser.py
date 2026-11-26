import hashlib
import logging
import math
import re
import unicodedata
from collections.abc import Generator
from datetime import date, datetime, timedelta
from decimal import Decimal, InvalidOperation
from typing import Any, ClassVar

import openpyxl

from apps.contas.models import TipoItem

try:
    from config.utils import (
        eh_coluna_pii,
        normalizar_chave_coluna,
        parse_decimal_monetario,
        sanitizar_dados_brutos_pii,
    )
except ImportError:  # pragma: no cover

    def normalizar_chave_coluna(chave: str | None) -> str:
        if not chave:
            return ""
        texto = unicodedata.normalize("NFD", str(chave).strip())
        return "".join(c for c in texto if unicodedata.category(c) != "Mn").lower()

    def eh_coluna_pii(chave: str | None) -> bool:
        if not chave:
            return False
        norm = normalizar_chave_coluna(re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", str(chave)))
        compacta = norm.replace("_", " ").replace("-", " ")
        for sub in (
            "nome",
            "beneficiario",
            "paciente",
            "cpf",
            "carteira",
            "carteirinha",
            "nascimento",
            "telefone",
            "celular",
            "email",
            "e-mail",
            "endereco",
        ):
            if sub in norm or sub in compacta:
                return True
        tokens = {tok for tok in re.split(r"[^a-z0-9]+", compacta) if tok}
        return bool(tokens & {"rg", "cns", "mae", "pai", "dn"})

    def sanitizar_dados_brutos_pii(dados: dict[str, Any] | None) -> dict[str, Any]:
        if not dados or not isinstance(dados, dict):
            return {}
        return {str(k): v for k, v in dados.items() if not eh_coluna_pii(str(k))}

    def parse_decimal_monetario(
        valor: Any, *, quantize_places=None, allow_none: bool = True
    ) -> Decimal | None:
        if valor is None:
            return None if allow_none else Decimal("0.00")
        if isinstance(valor, Decimal):
            res = valor
        elif isinstance(valor, (int, float)):
            res = Decimal(str(valor))
        elif isinstance(valor, str):
            s = valor.strip()
            if "," in s and "." in s:
                s = (
                    s.replace(".", "").replace(",", ".")
                    if s.rfind(",") > s.rfind(".")
                    else s.replace(",", "")
                )
            elif "," in s:
                s = s.replace(",", ".")
            res = Decimal(s)
        else:
            raise InvalidOperation("Tipo inválido")
        return res.quantize(Decimal(str(quantize_places))) if quantize_places is not None else res


logger = logging.getLogger(__name__)


class ParseError(Exception):
    pass


class ValidationError(Exception):
    def __init__(
        self, linha: int, coluna: str, campo_sistema: str, motivo: str, valor_encontrado: str
    ):
        self.linha = linha
        self.coluna = coluna
        self.campo_sistema = campo_sistema
        self.motivo = motivo
        self.valor_encontrado = valor_encontrado
        super().__init__(
            f"Linha {linha}, coluna {coluna} ({campo_sistema}): {motivo} - valor: {valor_encontrado}"
        )


def _serializar_valor_bruto(valor: Any) -> Any:
    if valor is None or isinstance(valor, (str, int, float, bool)):
        if isinstance(valor, float) and (math.isnan(valor) or math.isinf(valor)):
            return None
        return valor
    if isinstance(valor, (datetime, date)):
        return valor.isoformat()
    if isinstance(valor, Decimal):
        return str(valor)
    return str(valor)


class XLSXParser:
    LOTE_TAMANHO = 1000
    PALAVRAS_CHAVE_TOTAL = ("total geral", "sub total", "subtotal", "total", "soma")

    CAMPOS_SISTEMA: ClassVar[dict[str, list[str]]] = {
        "conta": ["numero conta", "número conta", "conta", "n_conta", "num_conta"],
        "senha": ["senha", "id_paciente", "paciente_id"],
        "codigo_procedimento": [
            "cód. procedimento",
            "cod. procedimento",
            "codigo procedimento",
            "cod procedimento",
            "tuss_procedimento",
            "código item",
            "codigo item",
            "codigo_item",
        ],
        "descricao_procedimento": [
            "desc. procedimento",
            "desc procedimento",
            "descricao procedimento",
            "descricao_procedimento",
            "procedimento",
            "descrição item",
            "descricao item",
            "descrição",
            "descricao",
        ],
        "quantidade": ["qtd. executada", "qtd executada", "quantidade", "qtd", "qtde", "qtd_item"],
        "valor_total": [
            "valor processado item",
            "valor processado",
            "valor_total",
            "valor",
            "vl_total",
            "vl_item",
            "valor_item",
            "processado",
        ],
        "valor_liberado": [
            "valor liberado item",
            "valor liberado",
            "valor_liberado",
            "liberado",
            "vl_liberado",
            "pago",
            "valor_pago",
        ],
        "valor_glosado": ["valor glosa", "valor_glosado", "vl_glosa", "vl_glosado", "glosado"],
        "data_atendimento": ["atendimento", "data_atendimento", "dt_atendimento", "data"],
        "motivo_glosa": [
            "motivo de glosa padronizado",
            "motivo de glosa",
            "motivo_glosa",
            "motivo",
            "cod_motivo",
            "codigo_motivo",
        ],
        "justificativa": [
            "justificativa item (recurso)",
            "justificativa item",
            "justificativa",
            "just",
            "obs",
            "observacao",
        ],
        "codigo_operadora": [
            "glosa item - cód. operadora",
            "glosa item - cod. operadora",
            "codigo_operadora",
            "cod_operadora",
            "operadora_cod",
        ],
        "valor_rrg": [
            "valor glosa recuperada (rrg)",
            "valor glosa recuperada rrg",
            "valor_rrg",
            "rrg",
            "recuperado",
            "valor_recuperado",
        ],
        "valor_mantido": [
            "valor glosa mantida (rrg)",
            "valor glosa mantida rrg",
            "valor_mantido",
            "mantido",
            "glosa_mantida",
        ],
        "situacao_item_treplica": [
            "situação item tréplica",
            "situacao item treplica",
            "situacao_item_treplica",
            "treplica",
            "situacao_treplica",
        ],
        "numero_protocolo_alerta": [
            "número protocolo alerta",
            "numero protocolo alerta",
            "protocolo_alerta",
            "alerta",
        ],
        "classificacao_cancelamento_erp": [
            "classificação cancelamento erp",
            "classificacao cancelamento erp",
            "cancelamento_erp",
            "classificacao_erp",
        ],
    }

    def __init__(self, arquivo_importacao, mapeamento: dict[str, str] | None = None):
        self.arquivo = arquivo_importacao
        self.mapeamento = dict(mapeamento) if mapeamento else {}
        self.headers_detectados: list[str] = []
        self.header_row_idx: int | None = None
        self._contadores_linha: dict[str, int] = {}
        self._indices_identificacao: tuple[int, ...] = ()

    def parse(self, arquivo_path: str) -> Generator[dict[str, Any] | ValidationError, None, None]:
        wb = openpyxl.load_workbook(arquivo_path, read_only=True, data_only=True)
        try:
            ws = wb.active
            self.header_row_idx, self.headers_detectados = self._detectar_cabecalho(ws)
            if not self.headers_detectados or self.header_row_idx is None:
                raise ParseError("Cabeçalho não detectado no arquivo")

            self._validar_mapeamento()
            self._atualizar_indices_identificacao()

            for row_idx, row in enumerate(
                ws.iter_rows(min_row=self.header_row_idx + 1, values_only=True),
                start=self.header_row_idx + 1,
            ):
                if self._eh_linha_vazia(row):
                    continue
                if self._eh_linha_total(row):
                    continue

                try:
                    yield self._processar_linha(row_idx, row)
                except ValidationError as exc:
                    yield exc
        finally:
            wb.close()

    def _detectar_cabecalho(self, ws) -> tuple[int | None, list[str]]:
        for idx, row in enumerate(ws.iter_rows(max_row=20, values_only=True), start=1):
            valores_nao_vazios = sum(1 for v in row if v is not None and str(v).strip() != "")
            if valores_nao_vazios >= 5:
                headers = [str(v).strip() if v is not None else "" for v in row]
                logger.info("Cabeçalho XLSX detectado na linha %s (%s colunas)", idx, len(headers))
                return idx, headers
        return None, []

    def _normalizar_para_comparacao(self, texto: str) -> str:
        return normalizar_chave_coluna(texto)

    def _alinhar_mapeamento_aos_headers(self, mapeamento: dict[str, str]) -> dict[str, str]:
        headers_por_norm = {}
        for h in self.headers_detectados:
            norm = self._normalizar_para_comparacao(h)
            if norm and norm not in headers_por_norm:
                headers_por_norm[norm] = h

        alinhado: dict[str, str] = {}
        for coluna_arquivo, campo_sistema in mapeamento.items():
            if coluna_arquivo in self.headers_detectados:
                alinhado[coluna_arquivo] = campo_sistema
            else:
                norm = self._normalizar_para_comparacao(coluna_arquivo)
                if norm in headers_por_norm:
                    alinhado[headers_por_norm[norm]] = campo_sistema
        return alinhado

    def _validar_mapeamento(self) -> None:
        if not self.mapeamento:
            self.mapeamento = self._detectar_mapeamento_automatico()
            return

        alinhado = self._alinhar_mapeamento_aos_headers(self.mapeamento)
        if self._campos_obrigatorios_presentes(set(alinhado.values())):
            self.mapeamento = alinhado
            return

        logger.warning(
            "Mapeamento informado incompleto para os cabeçalhos; aplicando detecção automática."
        )
        self.mapeamento = self._detectar_mapeamento_automatico()

    @staticmethod
    def _campos_obrigatorios_presentes(valores_mapeados: set[str]) -> bool:
        tem_conta = "conta" in valores_mapeados
        tem_senha = "senha" in valores_mapeados
        tem_codigo = "codigo_procedimento" in valores_mapeados or "codigo_item" in valores_mapeados
        tem_desc = "descricao_procedimento" in valores_mapeados or "descricao" in valores_mapeados
        tem_valor = "valor_total" in valores_mapeados
        return tem_conta and tem_senha and tem_codigo and tem_desc and tem_valor

    def _mapeamento_contem_campos_obrigatorios(self) -> bool:
        if not self.mapeamento:
            return False
        alinhado = self._alinhar_mapeamento_aos_headers(self.mapeamento)
        return self._campos_obrigatorios_presentes(set(alinhado.values()))

    def _detectar_mapeamento_automatico(self) -> dict[str, str]:
        mapeamento: dict[str, str] = {}
        headers_normalizados = [
            self._normalizar_para_comparacao(h) for h in self.headers_detectados
        ]

        for campo_sistema, palavras_chave in self.CAMPOS_SISTEMA.items():
            campo_encontrado = False
            for idx, header_norm in enumerate(headers_normalizados):
                header_original = self.headers_detectados[idx]
                if not header_norm or header_original in mapeamento:
                    continue
                # Nunca mapear coluna claramente PII de nome/CPF/carteira para campo operacional genérico
                if campo_sistema != "senha" and eh_coluna_pii(header_original):
                    continue

                for palavra in palavras_chave:
                    palavra_norm = self._normalizar_para_comparacao(palavra)
                    if palavra_norm and palavra_norm in header_norm:
                        mapeamento[header_original] = campo_sistema
                        campo_encontrado = True
                        break
                if campo_encontrado:
                    break

        return mapeamento

    def _atualizar_indices_identificacao(self) -> None:
        campos_id = {"conta", "codigo_procedimento", "codigo_item"}
        indices = [
            idx
            for idx, header in enumerate(self.headers_detectados)
            if self.mapeamento.get(header) in campos_id
        ]
        self._indices_identificacao = tuple(indices)

    def _eh_linha_total(self, row: tuple) -> bool:
        """
        Descarta exclusivamente linhas de rodapé/sumário onde tanto `conta` quanto
        `codigo_procedimento`/`codigo_item` estão vazios E o rótulo inicial é total/subtotal/soma.
        Jamais descarta procedimentos ou pacientes contendo "TOTAL" ou "SOMA" (INV-02 / CONST-002).
        """
        for idx in self._indices_identificacao:
            if idx < len(row) and row[idx] is not None and str(row[idx]).strip() != "":
                return False

        for val in row:
            if val is not None and str(val).strip() != "":
                texto = re.sub(r"\s+", " ", self._normalizar_para_comparacao(str(val))).strip()
                for palavra in self.PALAVRAS_CHAVE_TOTAL:
                    if texto == palavra or texto.startswith(
                        (f"{palavra}:", f"{palavra} -", f"{palavra} (")
                    ):
                        return True
                return False
        return False

    @staticmethod
    def _eh_linha_vazia(row: tuple) -> bool:
        return all(v is None or str(v).strip() == "" for v in row)

    def _processar_linha(self, linha_num: int, row: tuple) -> dict[str, Any]:
        dados: dict[str, Any] = {}
        dados_brutos: dict[str, Any] = {}

        for idx, header in enumerate(self.headers_detectados):
            valor = row[idx] if idx < len(row) else None
            campo_sistema = self.mapeamento.get(header)
            if campo_sistema:
                dados[campo_sistema] = self._normalizar_valor(
                    campo_sistema, valor, linha_num, header
                )
            elif header and not eh_coluna_pii(header):
                dados_brutos[header] = _serializar_valor_bruto(valor)

        dados["dados_brutos"] = sanitizar_dados_brutos_pii(dados_brutos)

        # Garantir equivalência bidirecional codigo_procedimento <-> codigo_item e descricao_procedimento <-> descricao
        if not dados.get("codigo_item") and dados.get("codigo_procedimento"):
            dados["codigo_item"] = dados["codigo_procedimento"]
        if not dados.get("codigo_procedimento") and dados.get("codigo_item"):
            dados["codigo_procedimento"] = dados["codigo_item"]

        if not dados.get("descricao") and dados.get("descricao_procedimento"):
            dados["descricao"] = dados["descricao_procedimento"]
        if not dados.get("descricao_procedimento") and dados.get("descricao"):
            dados["descricao_procedimento"] = dados["descricao"]

        dados["linha_origem"] = linha_num
        if self.arquivo is not None:
            dados["arquivo_importacao_id"] = str(self.arquivo.id)

        self._validar_linha(dados, linha_num)
        self._detectar_duplicidade(dados)
        self._classificar_tipo_item(dados)

        return dados

    def _normalizar_valor(self, campo: str, valor: Any, linha: int, coluna: str) -> Any:
        if valor is None:
            return None

        if isinstance(valor, str):
            valor = valor.strip()
            if valor == "":
                return None

        try:
            if campo in (
                "valor_total",
                "valor_liberado",
                "valor_glosado",
                "valor_rrg",
                "valor_mantido",
                "quantidade",
            ):
                return self._normalizar_decimal(valor, linha, coluna, campo)
            if campo == "data_atendimento":
                return self._normalizar_data(valor, linha, coluna, campo)
            if campo in (
                "conta",
                "codigo_item",
                "codigo_procedimento",
                "registro_anvisa",
                "lote",
                "senha",
                "codigo_operadora",
            ):
                return self._normalizar_codigo(valor, linha, coluna, campo)
            if campo in (
                "descricao",
                "descricao_procedimento",
                "justificativa",
                "motivo_glosa",
                "fabricante",
            ):
                return self._normalizar_texto(valor)
        except ValidationError:
            raise
        except Exception as exc:
            raise ValidationError(
                linha, coluna, campo, f"Erro na normalização: {exc!s}", str(valor)
            ) from exc

        return valor

    def _normalizar_decimal(self, valor: Any, linha: int, coluna: str, campo: str) -> Decimal:
        if isinstance(valor, bool):
            raise ValidationError(
                linha, coluna, campo, "Tipo booleano inválido para decimal", str(valor)
            )

        if isinstance(valor, float) and (math.isnan(valor) or math.isinf(valor)):
            raise ValidationError(linha, coluna, campo, "Valor numérico não finito", str(valor))

        valor_entrada = valor
        if isinstance(valor, str):
            limpo = re.sub(r"^\s*R\$\s*", "", valor, flags=re.IGNORECASE).strip()
            if not limpo or limpo.lower() in {"nan", "inf", "-inf", "none", "null"}:
                raise ValidationError(linha, coluna, campo, "Valor decimal inválido", str(valor))
            valor_entrada = limpo

        casas = Decimal("0.001") if campo == "quantidade" else Decimal("0.01")
        try:
            convertido = parse_decimal_monetario(
                valor_entrada, quantize_places=casas, allow_none=False
            )
        except (InvalidOperation, ValueError, TypeError) as exc:
            raise ValidationError(
                linha, coluna, campo, "Valor decimal inválido", str(valor)
            ) from exc

        if convertido is None:
            raise ValidationError(linha, coluna, campo, "Valor decimal inválido", str(valor))
        return convertido

    def _normalizar_data(self, valor: Any, linha: int, coluna: str, campo: str) -> date | None:
        if isinstance(valor, datetime):
            return valor.date()
        if isinstance(valor, date):
            return valor
        if isinstance(valor, (int, float)) and not isinstance(valor, bool):
            try:
                dias = int(valor)
                if 1 <= dias <= 73000:
                    return (datetime(1899, 12, 30) + timedelta(days=dias)).date()
            except (ValueError, OverflowError):
                pass
        if isinstance(valor, str):
            texto = valor.strip()
            for fmt in (
                "%d/%m/%Y",
                "%Y-%m-%d",
                "%d/%m/%y",
                "%Y%m%d",
                "%Y-%m-%d %H:%M:%S",
                "%d/%m/%Y %H:%M:%S",
            ):
                try:
                    return datetime.strptime(texto, fmt).date()
                except ValueError:
                    continue
        logger.warning("Data inválida na linha %s, coluna %s; assumindo None.", linha, coluna)
        return None

    @staticmethod
    def _normalizar_codigo(valor: Any, linha: int, coluna: str, campo: str) -> str:
        if isinstance(valor, (int, float)) and not isinstance(valor, bool):
            if isinstance(valor, float) and valor == int(valor):
                return str(int(valor))
            return str(valor).strip()
        return str(valor).strip()

    @staticmethod
    def _normalizar_texto(valor: Any) -> str:
        if valor is None:
            return ""
        return str(valor).strip()

    @staticmethod
    def _validar_linha(dados: dict[str, Any], linha: int) -> None:
        if not dados.get("conta"):
            raise ValidationError(linha, "", "conta", "Campo obrigatório ausente", "")
        if not dados.get("senha"):
            raise ValidationError(linha, "", "senha", "Campo obrigatório ausente", "")
        if not (dados.get("codigo_item") or dados.get("codigo_procedimento")):
            raise ValidationError(linha, "", "codigo_procedimento", "Campo obrigatório ausente", "")
        if not (dados.get("descricao") or dados.get("descricao_procedimento")):
            raise ValidationError(
                linha, "", "descricao_procedimento", "Campo obrigatório ausente", ""
            )
        # valor_total == Decimal('0.00') é perfeitamente válido (INV-02 / EC-03)
        if dados.get("valor_total") is None:
            raise ValidationError(linha, "", "valor_total", "Campo obrigatório ausente", "")

    def _detectar_duplicidade(self, dados: dict[str, Any]) -> None:
        chave = self._gerar_chave_linha(dados)
        if chave in self._contadores_linha:
            self._contadores_linha[chave] += 1
            dados["possivel_duplicidade"] = True
            dados["ordem_repeticao"] = self._contadores_linha[chave]
        else:
            self._contadores_linha[chave] = 1
            dados["possivel_duplicidade"] = False
            dados["ordem_repeticao"] = 1

    @staticmethod
    def _gerar_chave_linha(dados: dict[str, Any]) -> str:
        codigo = dados.get("codigo_item") or dados.get("codigo_procedimento", "")
        partes = [
            str(dados.get("conta", "")),
            str(dados.get("senha", "")),
            str(codigo),
            str(dados.get("quantidade", "")),
            str(dados.get("valor_total", "")),
        ]
        return hashlib.sha256("|".join(partes).encode("utf-8")).hexdigest()

    @staticmethod
    def _classificar_tipo_item(dados: dict[str, Any]) -> None:
        codigo = str(dados.get("codigo_item") or dados.get("codigo_procedimento", "")).strip()
        descricao = str(dados.get("descricao") or dados.get("descricao_procedimento", "")).upper()

        if codigo in ("88888882", "88888883") or "MAT/MED/OPME" in descricao:
            dados["tipo_item"] = TipoItem.AGREGADO_MAT_MED_OPME.value
            dados["classificacao_origem"] = "regra_codigo_agregado"
            dados["classificacao_score"] = 100
            dados["classificacao_motivo"] = (
                "Código de agregado OPME (88888882/88888883) ou descrição MAT/MED/OPME"
            )
        elif codigo.startswith("0000") and len(codigo) == 10:
            dados["tipo_item"] = TipoItem.MATERIAL_COMUM.value
            dados["classificacao_origem"] = "regra_codigo_interno"
            dados["classificacao_score"] = 80
            dados["classificacao_motivo"] = (
                "Código interno de 10 dígitos iniciando com 0000 (material/medicamento comum)"
            )
        elif len(codigo) == 8 and codigo.isdigit():
            dados["tipo_item"] = TipoItem.TAXA_DIARIA.value
            dados["classificacao_origem"] = "regra_codigo_procedimento"
            dados["classificacao_score"] = 70
            dados["classificacao_motivo"] = "Código de 8 dígitos (procedimento/TUSS)"
        else:
            dados["tipo_item"] = TipoItem.OUTRO.value
            dados["classificacao_origem"] = "nao_classificado"
            dados["classificacao_score"] = 0
            dados["classificacao_motivo"] = "Aguardando classificação avançada"
