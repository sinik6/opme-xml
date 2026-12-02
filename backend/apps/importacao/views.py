import hashlib

from django.conf import settings
from django.db import transaction
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import NotFound, PermissionDenied
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.response import Response

from apps.accounts.models import Perfil
from apps.unidades.models import Convenio, Unidade

from .models import (
    ArquivoImportacao,
    MapeamentoColuna,
    StatusImportacao,
)
from .serializers import (
    ArquivoImportacaoListSerializer,
    ArquivoImportacaoSerializer,
    ImportacaoUploadSerializer,
    LinhaImportacaoErroSerializer,
    MapeamentoColunaSerializer,
)
from .tasks import processar_pdf, processar_xlsx, processar_xml

try:
    from config.permissions import (
        IsActiveAuthenticated,
        IsFaturamentoOuAdminOrReadOnly,
        PodeImportar,
        OwnerScopedMixin,
        filtrar_queryset_por_unidade,
        validar_acesso_unidade,
    )
except ImportError:  # pragma: no cover
    IsActiveAuthenticated = permissions.IsAuthenticated

    class IsFaturamentoOuAdminOrReadOnly(permissions.BasePermission):
        def has_permission(self, request, view):
            user = request.user
            if not (
                user
                and user.is_authenticated
                and getattr(user, "is_active", False)
                and getattr(user, "ativo", True)
            ):
                return False
            if request.method in permissions.SAFE_METHODS:
                return True
            return user.perfil in (Perfil.ADMINISTRADOR, Perfil.FATURAMENTO_GLOSA)

    class PodeImportar(permissions.BasePermission):
        def has_permission(self, request, view):
            user = request.user
            return bool(
                user
                and user.is_authenticated
                and getattr(user, "is_active", False)
                and getattr(user, "ativo", True)
                and user.pode_importar()
            )

    class OwnerScopedMixin:
        owner_lookup: str = "owner"

        def get_queryset(self):
            qs = super().get_queryset()
            if not is_active_authenticated(self.request.user):
                return qs.none()
            return qs.filter(**{self.owner_lookup: self.request.user})

        def perform_create(self, serializer):
            serializer.save(owner=self.request.user)

    def validar_acesso_unidade(user, unidade_or_id):
        unidade_id = getattr(unidade_or_id, "pk", unidade_or_id)
        if not user.tem_acesso_unidade(unidade_id):
            raise PermissionDenied("Sem permissão para esta unidade.")

    def filtrar_queryset_por_unidade(queryset, user, lookup="unidade"):
        if user.perfil == Perfil.ADMINISTRADOR:
            return queryset
        return queryset.filter(**{f"{lookup}__in": user.unidades.all()})


def _detectar_tipo_arquivo(nome_arquivo: str) -> str:
    nome = nome_arquivo.lower()
    if nome.endswith(".xml"):
        return "xml"
    if nome.endswith(".pdf"):
        return "pdf"
    return "xlsx"


_TASKS_POR_TIPO = {"xml": processar_xml, "pdf": processar_pdf, "xlsx": processar_xlsx}


def _disparar_task_importacao(tipo_arquivo: str, importacao_id: str) -> None:
    task_fn = _TASKS_POR_TIPO.get(tipo_arquivo, processar_xlsx)
    if getattr(settings, "CELERY_TASK_ALWAYS_EAGER", False):
        task_fn.delay(importacao_id)
    else:
        transaction.on_commit(lambda: task_fn.delay(importacao_id))


class ImportacaoUploadView(viewsets.GenericViewSet):
    parser_classes = (MultiPartParser, FormParser)
    permission_classes = (IsActiveAuthenticated, PodeImportar)
    serializer_class = ImportacaoUploadSerializer

    def create(self, request):
        serializer = ImportacaoUploadSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        file = serializer.validated_data["file"]
        unidade_id = serializer.validated_data["unidade_id"]
        convenio_id = serializer.validated_data.get("convenio_id")
        force = serializer.validated_data.get("force", False)

        # Anti-BOLA/IDOR: validar acesso do usuário à unidade antes de ler/gravar o arquivo
        validar_acesso_unidade(request.user, unidade_id)

        try:
            unidade = Unidade.objects.get(id=unidade_id)
        except Unidade.DoesNotExist as exc:
            raise NotFound("Unidade não encontrada.") from exc

        convenio = None
        if convenio_id is not None:
            convenio = Convenio.objects.filter(id=convenio_id, ativo=True).first()
        if convenio is None:
            # Sistema opera exclusivamente com o plano SERVIR.
            convenio = Convenio.objects.filter(nome__iexact="SERVIR", ativo=True).first()

        tipo_arquivo = _detectar_tipo_arquivo(file.name)

        hasher = hashlib.sha256()
        file.seek(0)
        for chunk in file.chunks():
            hasher.update(chunk)
        file_hash = hasher.hexdigest()
        file.seek(0)

        # Detecção de duplicidade com escopo estrito por unidade (SPEC 3.2)
        existing = (
            ArquivoImportacao.objects.filter(unidade=unidade, hash_sha256=file_hash)
            .order_by("-criado_em")
            .first()
        )
        if existing and existing.status in ("recebido", "processando"):
            return Response(
                {
                    "error": {
                        "code": 409,
                        "message": "Arquivo já está em processamento nesta unidade.",
                        "details": {
                            "importacao_id": str(existing.id),
                            "nome_original": existing.nome_original,
                            "status": existing.status,
                            "criado_em": existing.criado_em,
                        },
                    }
                },
                status=status.HTTP_409_CONFLICT,
            )
        if existing and not force:
            return Response(
                {
                    "error": {
                        "code": 409,
                        "message": "Arquivo já importado nesta unidade (hash idêntico)",
                        "details": {
                            "importacao_id": str(existing.id),
                            "nome_original": existing.nome_original,
                            "status": existing.status,
                            "criado_em": existing.criado_em,
                        },
                    }
                },
                status=status.HTTP_409_CONFLICT,
            )

        with transaction.atomic():
            importacao = ArquivoImportacao.objects.create(
                unidade=unidade,
                convenio=convenio,
                tipo_arquivo=tipo_arquivo,
                nome_original=file.name,
                hash_sha256=file_hash,
                reimportacao_de=existing if (existing and force) else None,
                tamanho_bytes=file.size,
                status=StatusImportacao.RECEBIDO,
                usuario=request.user,
                owner=request.user,
            )
            importacao.arquivo_original.save(file.name, file, save=True)
            _disparar_task_importacao(tipo_arquivo, str(importacao.id))

        return Response(
            {
                "importacao_id": str(importacao.id),
                "status": importacao.status,
                "tipo_arquivo": tipo_arquivo,
                "reimportacao_de": str(importacao.reimportacao_de_id)
                if importacao.reimportacao_de_id
                else None,
                "message": f"Arquivo {tipo_arquivo.upper()} recebido. Processamento iniciado em background.",
            },
            status=status.HTTP_202_ACCEPTED,
        )


class ImportacaoViewSet(OwnerScopedMixin, viewsets.ReadOnlyModelViewSet):
    queryset = ArquivoImportacao.objects.select_related("unidade", "convenio", "usuario").all()
    permission_classes = (IsActiveAuthenticated,)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("unidade", "convenio", "status", "tipo_arquivo")
    search_fields = ("nome_original", "hash_sha256")
    ordering_fields = ("criado_em", "status", "total_linhas")
    ordering = ("-criado_em", "-id")

    def get_serializer_class(self):
        if self.action == "list":
            return ArquivoImportacaoListSerializer
        return ArquivoImportacaoSerializer

    @action(detail=True, methods=["get"])
    def erros(self, request, pk=None):
        importacao = self.get_object()
        erros = importacao.erros.order_by("-criado_em", "-id")

        page = self.paginate_queryset(erros)
        if page is not None:
            serializer = LinhaImportacaoErroSerializer(page, many=True)
            return self.get_paginated_response(serializer.data)

        serializer = LinhaImportacaoErroSerializer(erros, many=True)
        return Response(serializer.data)

    @action(detail=True, methods=["get"])
    def conferencia(self, request, pk=None):
        importacao = self.get_object()
        serializer = ArquivoImportacaoSerializer(importacao)
        return Response(serializer.data.get("conferencia", {}))


class MapeamentoColunaViewSet(OwnerScopedMixin, viewsets.ModelViewSet):
    queryset = MapeamentoColuna.objects.select_related("unidade", "convenio").all()
    serializer_class = MapeamentoColunaSerializer
    permission_classes = (IsActiveAuthenticated, IsFaturamentoOuAdminOrReadOnly)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("unidade", "convenio", "tipo_arquivo", "ativo")
    search_fields = ("nome",)
    ordering_fields = ("criado_em", "nome")
    ordering = ("-criado_em", "-id")

    def perform_create(self, serializer):
        unidade = serializer.validated_data["unidade"]
        validar_acesso_unidade(self.request.user, unidade)

        with transaction.atomic():
            if serializer.validated_data.get("ativo", True):
                MapeamentoColuna.objects.select_for_update().filter(
                    unidade=unidade,
                    convenio=serializer.validated_data.get("convenio"),
                    tipo_arquivo=serializer.validated_data["tipo_arquivo"],
                    ativo=True,
                ).update(ativo=False)
            serializer.save(owner=self.request.user)

    def perform_update(self, serializer):
        instance = self.get_object()
        validar_acesso_unidade(self.request.user, instance.unidade_id)
        nova_unidade = serializer.validated_data.get("unidade", instance.unidade)
        validar_acesso_unidade(self.request.user, nova_unidade)

        novo_convenio = serializer.validated_data.get("convenio", instance.convenio)
        novo_tipo = serializer.validated_data.get("tipo_arquivo", instance.tipo_arquivo)
        novo_ativo = serializer.validated_data.get("ativo", instance.ativo)

        with transaction.atomic():
            if novo_ativo:
                MapeamentoColuna.objects.select_for_update().filter(
                    unidade=nova_unidade,
                    convenio=novo_convenio,
                    tipo_arquivo=novo_tipo,
                    ativo=True,
                ).exclude(pk=instance.pk).update(ativo=False)
            serializer.save()

    def perform_destroy(self, instance):
        validar_acesso_unidade(self.request.user, instance.unidade_id)
        instance.delete()

    @staticmethod
    def _buscar_mapeamento_ativo_com_fallback(unidade: Unidade, tipo_arquivo: str, convenio_id):
        if convenio_id is not None:
            try:
                convenio = Convenio.objects.get(id=convenio_id)
            except (ValueError, TypeError, Convenio.DoesNotExist):
                convenio = None

            if convenio is not None:
                especifico = MapeamentoColuna.objects.filter(
                    unidade=unidade,
                    convenio=convenio,
                    tipo_arquivo=tipo_arquivo,
                    ativo=True,
                ).first()
                if especifico is not None:
                    return especifico

        return MapeamentoColuna.objects.filter(
            unidade=unidade,
            convenio__isnull=True,
            tipo_arquivo=tipo_arquivo,
            ativo=True,
        ).first()

    @action(detail=False, methods=["post"], url_path="detectar")
    def detectar(self, request):
        tipo = request.data.get("tipo_arquivo", "xlsx")
        unidade_id = request.data.get("unidade_id")
        convenio_id = request.data.get("convenio_id")

        if not unidade_id:
            return Response(
                {"error": {"code": 400, "message": "unidade_id é obrigatório", "details": {}}},
                status=status.HTTP_400_BAD_REQUEST,
            )

        try:
            unidade = Unidade.objects.get(id=unidade_id)
        except (ValueError, TypeError, Unidade.DoesNotExist):
            return Response(
                {"error": {"code": 404, "message": "Unidade não encontrada", "details": {}}},
                status=status.HTTP_404_NOT_FOUND,
            )

        # Anti-BOLA/IDOR: exige acesso à unidade consultada
        validar_acesso_unidade(request.user, unidade)

        if tipo == "xml":
            return self._detectar_xml_tiss(unidade, convenio_id)
        if tipo == "pdf":
            return Response(
                {
                    "existe": False,
                    "mapeamento_sugerido": {
                        "12. Número da Guia/Senha": "conta / senha",
                        "15. Data Realização": "data_atendimento",
                        "16. Descrição do Serviço": "descricao",
                        "17. Tab.": "codigo_tabela",
                        "18. Cód. Serv.": "codigo_item",
                        "20. Qtd Exec.": "quantidade",
                        "21. Vlr Proc.": "valor_total",
                        "22. Vlr Lib": "valor_liberado",
                        "23. Vlr Glosa": "valor_glosado",
                        "24. Cód Glosa": "motivo_glosa",
                    },
                    "score": 1.0,
                    "campos_contexto": [
                        "competencia (Referência)",
                        "fatura/protocolo",
                        "lote",
                        "data_envio_lote",
                        "demonstrativo_numero",
                        "demonstrativo_data",
                        "operadora_cnpj",
                        "prestador_codigo",
                        "prestador_cnes",
                    ],
                    "observacao": "PDF Demonstrativo de Análise da Conta Médica - layout fixo, "
                    "não requer mapeamento de colunas",
                }
            )

        headers = request.data.get("headers", [])
        if not headers:
            return Response(
                {
                    "error": {
                        "code": 400,
                        "message": "headers é obrigatório para arquivos XLSX",
                        "details": {},
                    }
                },
                status=status.HTTP_400_BAD_REQUEST,
            )

        mapeamento_existente = self._buscar_mapeamento_ativo_com_fallback(
            unidade, tipo, convenio_id
        )
        if mapeamento_existente:
            return Response(
                {
                    "existe": True,
                    "mapeamento": mapeamento_existente.mapeamento,
                    "nome": mapeamento_existente.nome,
                    "id": str(mapeamento_existente.id),
                }
            )

        from apps.importacao.parsers.xlsx_parser import XLSXParser

        parser = XLSXParser(None)
        parser.headers_detectados = [str(h) for h in headers]
        mapeamento = parser._detectar_mapeamento_automatico()
        valores_mapeados = set(mapeamento.values())

        faltando = []
        if "conta" not in valores_mapeados:
            faltando.append("conta")
        if "senha" not in valores_mapeados:
            faltando.append("senha")
        if "codigo_item" not in valores_mapeados and "codigo_procedimento" not in valores_mapeados:
            faltando.append("codigo_item")
        if "descricao" not in valores_mapeados and "descricao_procedimento" not in valores_mapeados:
            faltando.append("descricao")
        if "valor_total" not in valores_mapeados:
            faltando.append("valor_total")

        score = (5 - len(faltando)) / 5.0
        headers_nao_mapeados = [h for h in headers if h not in mapeamento]

        return Response(
            {
                "existe": False,
                "mapeamento_sugerido": mapeamento,
                "score": round(score, 2),
                "headers_nao_mapeados": headers_nao_mapeados,
                "campos_obrigatorios_faltando": faltando,
            }
        )

    def _detectar_xml_tiss(self, unidade: Unidade, convenio_id):
        mapeamento_existente = self._buscar_mapeamento_ativo_com_fallback(
            unidade, "xml", convenio_id
        )
        if mapeamento_existente:
            return Response(
                {
                    "existe": True,
                    "mapeamento": mapeamento_existente.mapeamento,
                    "nome": mapeamento_existente.nome,
                    "id": str(mapeamento_existente.id),
                }
            )

        mapeamento_tiss = {
            "numeroGuiaPrestador": "conta",
            "numeroGuiaOperadora": "senha",
            "codigoTabela": "codigo_tabela",
            "codigoProcedimento": "codigo_item",
            "descricaoProcedimento": "descricao",
            "valorProcessado": "valor_total",
            "valorLiberado": "valor_liberado",
            "valorGlosa": "valor_glosado",
            "tipoGlosa": "motivo_glosa",
            "qtdExecutada": "quantidade",
            "dataRealizacao": "data_atendimento",
            "sequencialItem": "sequencial_item",
        }
        campos_contexto = [
            "protocolo",
            "lote",
            "data_protocolo",
            "demonstrativo_numero",
            "demonstrativo_data",
            "operadora_cnpj",
            "prestador_cnpj",
            "prestador_cnes",
        ]
        return Response(
            {
                "existe": False,
                "mapeamento_sugerido": mapeamento_tiss,
                "score": 1.0,
                "campos_contexto": campos_contexto,
                "observacao": "XML TISS DEMONSTRATIVO_ANALISE_CONTA - estrutura fixa, não requer mapeamento de colunas",
            }
        )
