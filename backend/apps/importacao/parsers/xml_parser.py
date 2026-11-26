import hashlib
import logging
import math
import re
from collections.abc import Generator
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from typing import Any, ClassVar
from xml.etree import ElementTree as StdET

from defusedxml import ElementTree as DefusedET
from defusedxml.common import DefusedXmlException

from apps.contas.models import TipoItem
from apps.importacao.parsers.xlsx_parser import ParseError, ValidationError

try:
    from config.utils import parse_decimal_monetario, sanitizar_dados_brutos_pii
except ImportError:  # pragma: no cover
    from apps.importacao.parsers.xlsx_parser import (
        parse_decimal_monetario,
        sanitizar_dados_brutos_pii,
    )

logger = logging.getLogger(__name__)


def _local_tag(tag: str) -> str:
    if "}" in tag:
        return tag.rsplit("}", 1)[1]
    if ":" in tag:
        return tag.rsplit(":", 1)[1]
    return tag


class XMLParser:
    """
    Parser seguro por streaming (`defusedxml.ElementTree.iterparse`) para arquivos XML
    no padrão TISS (`DEMONSTRATIVO_ANALISE_CONTA`), bloqueando XXE, DTD e Entity Bombs.
    """

    NS: ClassVar[dict[str, str]] = {
        "ans": "http://www.ans.gov.br/padroes/tiss/schemas",
        "xsi": "http://www.w3.org/2001/XMLSchema-instance",
    }

    CAMPOS_SISTEMA: ClassVar[dict[str, list[str]]] = {
        "conta": ["numeroGuiaPrestador", "numero_guia_prestador"],
        "senha": ["numeroGuiaOperadora", "numero_guia_operadora", "senha"],
        "codigo_tabela": ["codigoTabela", "codigo_tabela"],
        "codigo_procedimento": ["codigoProcedimento", "codigo_procedimento"],
        "descricao_procedimento": ["descricaoProcedimento", "descricao_procedimento"],
        "valor_informado": ["valorInformado", "valor_informado"],
        "quantidade": ["qtdExecutada", "qtd_executada", "quantidade"],
        "valor_processado": ["valorProcessado", "valor_processado"],
        "valor_liberado": ["valorLiberado", "valor_liberado"],
        "valor_glosa": ["valorGlosa", "valor_glosa"],
        "tipo_glosa": ["tipoGlosa", "tipo_glosa"],
        "data_realizacao": ["dataRealizacao", "data_realizacao"],
        "sequencial_item": ["sequencialItem", "sequencial_item"],
    }

    _PROTOCOLO_SCALAR_TAGS = frozenset(
        {
            "numeroLotePrestador",
            "numeroProtocolo",
            "dataProtocolo",
            "situacaoProtocolo",
            "valorInformadoProtocolo",
            "valorProcessadoProtocolo",
            "valorLiberadoProtocolo",
        }
    )

    def __init__(self, arquivo_importacao, mapeamento: dict[str, str] | None = None):
        self.arquivo = arquivo_importacao
        self.mapeamento = mapeamento or {}
        self._contadores_linha: dict[str, int] = {}
        self._demonstrativo_info: dict[str, str | None] = {}
        self._protocolo_atual: dict[str, str | None] = {}
        self._linha_seq: int = 0

    def parse(self, arquivo_path: str) -> Generator[dict[str, Any] | ValidationError, None, None]:
        self._contadores_linha.clear()
        self._demonstrativo_info = {}
        self._protocolo_atual = {}
        self._linha_seq = 0

        saw_demonstrativo = False
        saw_dados_conta = False
        in_protocolo = False

        try:
            context = DefusedET.iterparse(
                arquivo_path,
                events=("start", "end"),
                forbid_dtd=True,
                forbid_entities=True,
                forbid_external=True,
            )
            for event, elem in context:
                local = _local_tag(elem.tag)

                if event == "start":
                    if local == "demonstrativoAnaliseConta":
                        saw_demonstrativo = True
                    elif local == "dadosConta":
                        saw_dados_conta = True
                    elif local == "dadosProtocolo":
                        in_protocolo = True
                        self._protocolo_atual = {}
                    continue

                # event == 'end'
                if local == "cabecalhoDemonstrativo":
                    self._extrair_cabecalho_demonstrativo(elem)
                    elem.clear()
                elif local == "dadosPrestador":
                    self._extrair_dados_prestador(elem)
                    elem.clear()
                elif in_protocolo and local in self._PROTOCOLO_SCALAR_TAGS:
                    self._protocolo_atual[local] = elem.text.strip() if elem.text else None
                elif local == "relacaoGuias":
                    guia_info = self._extrair_dados_guia(elem)
                    for detalhe in self._iter_children_by_local(elem, "detalhesGuia"):
                        self._linha_seq += 1
                        try:
                            yield self._processar_item(detalhe, guia_info, self._linha_seq)
                        except ValidationError as exc:
                            yield exc
                    elem.clear()
                elif local == "dadosProtocolo":
                    in_protocolo = False
                    elem.clear()
        except (DefusedXmlException, StdET.ParseError, OSError) as exc:
            raise ParseError(f"Erro ao parsear XML: {exc}") from exc

        if not saw_demonstrativo:
            raise ParseError("Elemento demonstrativoAnaliseConta não encontrado")
        if not saw_dados_conta:
            raise ParseError("Elemento dadosConta não encontrado")

    @staticmethod
    def _iter_children_by_local(elem, local_name: str):
        for child in elem:
            if _local_tag(child.tag) == local_name:
                yield child

    def _find_by_local(self, elem, local_name: str):
        for child in elem:
            if _local_tag(child.tag) == local_name:
                return child
        return None

    def _get_text(self, elem, local_or_qname: str) -> str | None:
        target = _local_tag(local_or_qname)
        child = self._find_by_local(elem, target)
        if child is not None and child.text:
            texto = child.text.strip()
            return texto if texto != "" else None
        return None

    def _extrair_cabecalho_demonstrativo(self, cabecalho) -> None:
        self._demonstrativo_info.update(
            {
                "registroANS": self._get_text(cabecalho, "registroANS"),
                "numeroDemonstrativo": self._get_text(cabecalho, "numeroDemonstrativo"),
                "numeroCNPJ": self._get_text(cabecalho, "numeroCNPJ"),
                "dataEmissao": self._get_text(cabecalho, "dataEmissao"),
            }
        )
        if self.arquivo is not None and not getattr(
            self.arquivo, "data_referencia_liquidacao", None
        ):
            dt_emissao = self._normalizar_data(self._demonstrativo_info.get("dataEmissao"))
            if dt_emissao:
                self.arquivo.data_referencia_liquidacao = dt_emissao
                self.arquivo.competencia_referencia = dt_emissao.strftime("%Y-%m")
                try:
                    self.arquivo.save(
                        update_fields=["data_referencia_liquidacao", "competencia_referencia"]
                    )
                except Exception:
                    pass

    def _extrair_dados_prestador(self, dados_prestador) -> None:
        contratado = self._find_by_local(dados_prestador, "dadosContratado")
        if contratado is not None:
            self._demonstrativo_info["cnpjContratado"] = self._get_text(
                contratado, "cnpjContratado"
            )
        self._demonstrativo_info["CNES"] = self._get_text(dados_prestador, "CNES")

    def _extrair_dados_guia(self, guia_elem) -> dict[str, str | None]:
        return {
            "numeroGuiaPrestador": self._get_text(guia_elem, "numeroGuiaPrestador"),
            "numeroGuiaOperadora": self._get_text(guia_elem, "numeroGuiaOperadora"),
            "senha": self._get_text(guia_elem, "senha"),
            "dataInicioFat": self._get_text(guia_elem, "dataInicioFat"),
            "dataFimFat": self._get_text(guia_elem, "dataFimFat"),
            "situacaoGuia": self._get_text(guia_elem, "situacaoGuia"),
            "valorInformadoGuia": self._get_text(guia_elem, "valorInformadoGuia"),
            "valorProcessadoGuia": self._get_text(guia_elem, "valorProcessadoGuia"),
            "valorLiberadoGuia": self._get_text(guia_elem, "valorLiberadoGuia"),
            "observacao": self._get_text(guia_elem, "observacao"),
        }

    def _processar_item(
        self, detalhe_elem, guia_info: dict[str, str | None], linha_origem: int
    ) -> dict[str, Any]:
        dados: dict[str, Any] = {}

        procedimento = self._find_by_local(detalhe_elem, "procedimento")
        if procedimento is not None:
            dados["codigo_tabela"] = self._get_text(procedimento, "codigoTabela")
            dados["codigo_procedimento"] = self._get_text(procedimento, "codigoProcedimento")
            dados["descricao_procedimento"] = self._get_text(procedimento, "descricaoProcedimento")

        dados["valor_informado"] = self._get_text(detalhe_elem, "valorInformado")
        dados["quantidade"] = self._get_text(detalhe_elem, "qtdExecutada")
        dados["valor_processado"] = self._get_text(detalhe_elem, "valorProcessado")
        dados["valor_liberado"] = self._get_text(detalhe_elem, "valorLiberado")
        dados["data_realizacao"] = self._get_text(detalhe_elem, "dataRealizacao")
        dados["sequencial_item"] = self._get_text(detalhe_elem, "sequencialItem")

        if not dados.get("valor_processado") and dados.get("valor_informado") is not None:
            dados["valor_processado"] = dados["valor_informado"]
        if dados.get("valor_liberado") is None:
            dados["valor_liberado"] = "0.00"

        glosa = self._find_by_local(detalhe_elem, "relacaoGlosa")
        if glosa is not None:
            dados["valor_glosa"] = self._get_text(glosa, "valorGlosa")
            dados["tipo_glosa"] = self._get_text(glosa, "tipoGlosa")
        else:
            dados["valor_glosa"] = None
            dados["tipo_glosa"] = None

        dados_normalizados = self._mapear_campos(dados, linha_origem)

        senha_guia = guia_info.get("numeroGuiaOperadora") or guia_info.get("senha")
        data_atendimento = self._normalizar_data(dados_normalizados.get("data_atendimento"))
        data_protocolo = self._normalizar_data(self._protocolo_atual.get("dataProtocolo"))

        # Dados brutos estritamente livres de PII (zero numeroCarteira / nomeBeneficiario / nomeOperadora)
        dados_brutos = sanitizar_dados_brutos_pii(
            {
                "sequencialItem": dados.get("sequencial_item"),
                "codigoTabela": dados.get("codigo_tabela"),
                "protocolo": self._protocolo_atual.get("numeroProtocolo"),
                "lote": self._protocolo_atual.get("numeroLotePrestador"),
                "dataProtocolo": data_protocolo.isoformat() if data_protocolo else None,
                "demonstrativoNumero": self._demonstrativo_info.get("numeroDemonstrativo"),
                "demonstrativoData": self._demonstrativo_info.get("dataEmissao"),
                "registroANS": self._demonstrativo_info.get("registroANS"),
                "operadoraCNPJ": self._demonstrativo_info.get("numeroCNPJ"),
                "prestadorCNPJ": self._demonstrativo_info.get("cnpjContratado"),
                "prestadorCNES": self._demonstrativo_info.get("CNES"),
            }
        )

        dados_normalizados.update(
            {
                "conta": guia_info.get("numeroGuiaPrestador"),
                "senha": senha_guia,
                "data_atendimento": data_atendimento,
                "protocolo": self._protocolo_atual.get("numeroProtocolo"),
                "lote": self._protocolo_atual.get("numeroLotePrestador") or "",
                "data_protocolo": data_protocolo,
                "demonstrativo_numero": self._demonstrativo_info.get("numeroDemonstrativo"),
                "demonstrativo_data": self._demonstrativo_info.get("dataEmissao"),
                "operadora_cnpj": self._demonstrativo_info.get("numeroCNPJ"),
                "prestador_cnpj": self._demonstrativo_info.get("cnpjContratado"),
                "prestador_cnes": self._demonstrativo_info.get("CNES"),
                "linha_origem": linha_origem,
                "dados_brutos": dados_brutos,
            }
        )

        if self.arquivo is not None:
            dados_normalizados["arquivo_importacao_id"] = str(self.arquivo.id)

        self._validar_linha(dados_normalizados, linha_origem)
        self._detectar_duplicidade(dados_normalizados)
        self._classificar_tipo_item(dados_normalizados)

        return dados_normalizados

    def _mapear_campos(self, dados: dict[str, Any], linha_origem: int) -> dict[str, Any]:
        mapeado: dict[str, Any] = {
            "codigo_item": dados.get("codigo_procedimento"),
            "codigo_procedimento": dados.get("codigo_procedimento"),
            "descricao": dados.get("descricao_procedimento"),
            "descricao_procedimento": dados.get("descricao_procedimento"),
            "codigo_tabela": dados.get("codigo_tabela") or "TUSS",
            "motivo_glosa": dados.get("tipo_glosa") or "",
            "data_atendimento": dados.get("data_realizacao"),
        }

        raw_total = dados.get("valor_processado")
        if raw_total is None:
            mapeado["valor_total"] = None
        else:
            mapeado["valor_total"] = self._normalizar_decimal(
                "valor_total", raw_total, linha=linha_origem, allow_empty_zero=False
            )

        mapeado["valor_liberado"] = self._normalizar_decimal(
            "valor_liberado", dados.get("valor_liberado"), linha=linha_origem
        )
        mapeado["quantidade"] = (
            self._normalizar_decimal(
                "quantidade",
                dados.get("quantidade"),
                linha=linha_origem,
                quantize_places=Decimal("0.001"),
            )
            if dados.get("quantidade") is not None
            else Decimal("1.000")
        )

        if dados.get("valor_glosa") is not None:
            mapeado["valor_glosado"] = self._normalizar_decimal(
                "valor_glosado", dados.get("valor_glosa"), linha=linha_origem
            )
        elif mapeado["valor_total"] is not None:
            glosa_implicita = (mapeado["valor_total"] - mapeado["valor_liberado"]).quantize(
                Decimal("0.01")
            )
            mapeado["valor_glosado"] = max(Decimal("0.00"), glosa_implicita)
        else:
            mapeado["valor_glosado"] = Decimal("0.00")

        return mapeado

    def _normalizar_decimal(
        self,
        campo: str,
        valor: Any,
        *,
        linha: int = 0,
        quantize_places: Decimal = Decimal("0.01"),
        allow_empty_zero: bool = True,
    ) -> Decimal:
        """
        Normaliza valor monetário/quantidade TISS preservando `Decimal` já calculado
        e diferenciando ponto decimal ISO/TISS (`"427.8"`, `"81.48"`) de formato pt-BR (`"1.234,56"`).
        """
        if valor is None:
            if allow_empty_zero:
                return Decimal(0).quantize(quantize_places)
            raise ValidationError(linha, campo, campo, "Campo obrigatório ausente", "")

        if isinstance(valor, bool):
            raise ValidationError(
                linha, campo, campo, "Tipo booleano inválido para decimal", str(valor)
            )

        if isinstance(valor, Decimal):
            if valor.is_nan() or valor.is_infinite():
                raise ValidationError(linha, campo, campo, "Decimal não finito", str(valor))
            return valor.quantize(quantize_places)

        if isinstance(valor, (int, float)):
            if isinstance(valor, float) and (math.isnan(valor) or math.isinf(valor)):
                raise ValidationError(linha, campo, campo, "Valor numérico não finito", str(valor))
            return Decimal(str(valor)).quantize(quantize_places)

        if isinstance(valor, str):
            limpo = re.sub(r"^\s*R\$\s*", "", valor, flags=re.IGNORECASE).strip()
            if limpo == "":
                if allow_empty_zero:
                    return Decimal(0).quantize(quantize_places)
                raise ValidationError(linha, campo, campo, "Campo obrigatório ausente", "")
            if limpo.lower() in {"nan", "inf", "-inf", "none", "null"}:
                raise ValidationError(linha, campo, campo, "Valor decimal inválido", valor)
            try:
                convertido = parse_decimal_monetario(
                    limpo, quantize_places=quantize_places, allow_none=False
                )
            except (InvalidOperation, ValueError, TypeError) as exc:
                raise ValidationError(linha, campo, campo, "Valor decimal inválido", valor) from exc
            if convertido is None:
                raise ValidationError(linha, campo, campo, "Valor decimal inválido", valor)
            return convertido

        raise ValidationError(
            linha, campo, campo, "Tipo não suportado para decimal", str(type(valor))
        )

    @staticmethod
    def _normalizar_data(valor: Any) -> date | None:
        if valor is None:
            return None
        if isinstance(valor, datetime):
            return valor.date()
        if isinstance(valor, date):
            return valor
        if isinstance(valor, str):
            texto = valor.strip()
            if not texto:
                return None
            base = texto.split(".")[0]
            for fmt in ("%Y-%m-%d", "%d/%m/%Y", "%Y-%m-%dT%H:%M:%S"):
                try:
                    return datetime.strptime(base, fmt).date()
                except ValueError:
                    continue
        logger.warning("Data XML inválida ignorada: %s", valor)
        return None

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
        partes = [
            str(dados.get("conta", "")),
            str(dados.get("senha", "")),
            str(dados.get("codigo_item", "")),
            str(dados.get("quantidade", "")),
            str(dados.get("valor_total", "")),
        ]
        return hashlib.sha256("|".join(partes).encode("utf-8")).hexdigest()

    @staticmethod
    def _classificar_tipo_item(dados: dict[str, Any]) -> None:
        codigo = str(dados.get("codigo_item", "")).strip()
        descricao = str(dados.get("descricao", "")).upper()
        codigo_tabela = str(dados.get("codigo_tabela", "")).strip()

        if codigo in ("88888882", "88888883") or "MAT/MED/OPME" in descricao:
            dados["tipo_item"] = TipoItem.AGREGADO_MAT_MED_OPME.value
            dados["classificacao_origem"] = "regra_codigo_agregado"
            dados["classificacao_score"] = 100
            dados["classificacao_motivo"] = (
                "Código de agregado OPME (88888882/88888883) ou descrição MAT/MED/OPME"
            )
        elif codigo_tabela == "20":
            dados["tipo_item"] = TipoItem.MEDICAMENTO.value
            dados["classificacao_origem"] = "regra_tabela"
            dados["classificacao_score"] = 75
            dados["classificacao_motivo"] = "Tabela 20 (medicamentos)"
        elif codigo_tabela == "19":
            dados["tipo_item"] = TipoItem.MATERIAL_COMUM.value
            dados["classificacao_origem"] = "regra_tabela"
            dados["classificacao_score"] = 75
            dados["classificacao_motivo"] = "Tabela 19 (materiais/OPME)"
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

    @staticmethod
    def _validar_linha(dados: dict[str, Any], linha: int) -> None:
        campos_obrigatorios = ("conta", "senha", "codigo_item", "descricao", "valor_total")
        for campo in campos_obrigatorios:
            valor = dados.get(campo)
            if campo == "valor_total":
                if valor is None:
                    raise ValidationError(linha, "", campo, "Campo obrigatório ausente", "")
            elif not valor:
                raise ValidationError(linha, "", campo, "Campo obrigatório ausente", "")
