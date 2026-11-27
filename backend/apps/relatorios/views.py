from typing import ClassVar

from django.conf import settings
from django.db import transaction
from django.db.models import Count, Q, Sum
from django.http import FileResponse, Http404, HttpResponse
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import PermissionDenied, ValidationError
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.pagination import PageNumberPagination
from rest_framework.response import Response

from apps.accounts.models import Perfil
from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa
from apps.importacao.models import LinhaImportacaoErro
from apps.pagamentos.models import RecebimentoConvenio
from config.permissions import IsActiveAuthenticated, IsFaturamentoOuAdminOrReadOnly, validar_acesso_unidade

from .exporters import CONTENT_TYPES, FILE_EXTENSIONS
from .filters import (
    FILTER_SCHEMAS,
    FilterEngine,
    FilterValidationError,
    apply_safe_ordering,
    apply_unidade_scope,
)
from .models import FiltroSalvo, RelatorioExportacao, TipoRelatorio
from .serializers import (
    ContaGlosadaSerializer,
    FiltroSalvoSerializer,
    MetricasSerializer,
    RankMotivosSerializer,
    RankOfensoresSerializer,
    RelatorioExportacaoCreateSerializer,
    RelatorioExportacaoSerializer,
    RelatorioMestreExportarSerializer,
)
from .services.bi_analitico import (
    contas_glosadas,
    gerar_mestre,
    metricas,
    rank_motivos,
    rank_ofensores,
)
from .tasks import _get_base_queryset, gerar_relatorio_exportacao


class RelatorioExportacaoViewSet(viewsets.ModelViewSet):
    queryset: ClassVar = RelatorioExportacao.objects.select_related(
        "unidade", "solicitado_por"
    ).all()
    permission_classes: ClassVar = [IsFaturamentoOuAdminOrReadOnly]
    filter_backends: ClassVar = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields: ClassVar = ["tipo", "formato", "status", "unidade"]
    search_fields: ClassVar = ["tipo", "formato", "status", "unidade__nome"]
    ordering_fields: ClassVar = ["criado_em", "concluido_em", "total_registros", "id"]
    ordering: ClassVar = ["-criado_em", "-id"]

    def get_serializer_class(self):
        if self.action == "create":
            return RelatorioExportacaoCreateSerializer
        return RelatorioExportacaoSerializer

    def get_queryset(self):
        user = self.request.user
        qs = self.queryset
        if getattr(user, "eh_raiz", False) and self.request.query_params.get("all_workspaces") == "true":
            return qs
        return qs.filter(Q(owner=user) | Q(solicitado_por=user))

    def _validar_unidade_e_filtros(self, user, unidade, filtros: dict) -> None:
        if unidade is not None:
            validar_acesso_unidade(user, unidade.id)
        elif user.perfil != Perfil.ADMINISTRADOR and not user.unidades.exists():
            raise PermissionDenied("Sem permissão para gerar relatórios sem unidade vinculada.")

        if isinstance(filtros, dict):
            for key in (
                "unidade_id",
                "conta__unidade_id",
                "arquivo__unidade_id",
                "item__conta__unidade_id",
            ):
                val = filtros.get(key)
                if val not in (None, ""):
                    try:
                        uid = int(val)
                    except (TypeError, ValueError) as exc:
                        raise ValidationError({"filtros": [f"Identificador de unidade inválido em '{key}'."]}) from exc
                    validar_acesso_unidade(user, uid)

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        user = request.user
        unidade = serializer.validated_data.get("unidade")
        filtros = serializer.validated_data.get("filtros") or {}
        self._validar_unidade_e_filtros(user, unidade, filtros)

        schema = FILTER_SCHEMAS.get(serializer.validated_data["tipo"])
        if schema:
            engine = FilterEngine(schema)
            valido, erros = engine.validate(filtros)
            if not valido:
                raise ValidationError({"filtros": erros})

        relatorio = serializer.save(owner=user, solicitado_por=user, status="processando")

        if getattr(settings, "CELERY_TASK_ALWAYS_EAGER", False):
            gerar_relatorio_exportacao.delay(str(relatorio.id))
            relatorio.refresh_from_db()
        else:
            rel_id = str(relatorio.id)
            transaction.on_commit(lambda: gerar_relatorio_exportacao.delay(rel_id))

        output = RelatorioExportacaoSerializer(
            relatorio, context=self.get_serializer_context()
        )
        headers = self.get_success_headers(output.data)
        return Response(output.data, status=status.HTTP_201_CREATED, headers=headers)

    def _validar_acesso_relatorio_existente(self, user, instance: RelatorioExportacao) -> None:
        if getattr(user, "eh_raiz", False):
            return
        if instance.owner_id != user.id and instance.solicitado_por_id != user.id:
            raise Http404("Relatório não encontrado.")
        if instance.unidade_id is not None:
            validar_acesso_unidade(user, instance.unidade_id)

    def perform_update(self, serializer):
        instance: RelatorioExportacao = serializer.instance
        user = self.request.user
        self._validar_acesso_relatorio_existente(user, instance)

        nova_unidade = serializer.validated_data.get("unidade", instance.unidade)
        novos_filtros = serializer.validated_data.get("filtros", instance.filtros or {})
        self._validar_unidade_e_filtros(user, nova_unidade, novos_filtros)
        serializer.save()

    def perform_destroy(self, instance: RelatorioExportacao):
        self._validar_acesso_relatorio_existente(self.request.user, instance)
        instance.delete()

    @action(detail=True, methods=["post"])
    def exportar(self, request, pk=None):
        relatorio = self.get_object()
        dados = self._gerar_dados_relatorio(relatorio)
        return Response(
            {
                "relatorio_id": str(relatorio.id),
                "dados": dados[:100],
                "total": len(dados),
            }
        )

    @action(detail=True, methods=["get"])
    def download(self, request, pk=None):
        relatorio = self.get_object()

        if relatorio.status != "concluido" or not relatorio.arquivo:
            return Response(
                {
                    "error": {
                        "code": 404,
                        "message": "Relatório não disponível para download.",
                        "details": {},
                    }
                },
                status=status.HTTP_404_NOT_FOUND,
            )

        formato = (relatorio.formato or "pdf").lower()
        content_type = CONTENT_TYPES.get(formato, "application/octet-stream")
        ext = FILE_EXTENSIONS.get(formato, ".pdf")
        filename = f"relatorio_{relatorio.tipo}_{relatorio.id}{ext}"

        if getattr(settings, "USE_X_ACCEL_REDIRECT", False):
            response = HttpResponse(status=status.HTTP_200_OK, content_type=content_type)
            response["X-Accel-Redirect"] = f"/_protected_media/{relatorio.arquivo.name}"
            response["Content-Disposition"] = f'attachment; filename="{filename}"'
            response["X-Content-Type-Options"] = "nosniff"
            response["Cache-Control"] = "private, no-store"
            return response

        response = FileResponse(
            relatorio.arquivo.open("rb"),
            content_type=content_type,
            as_attachment=True,
            filename=filename,
        )
        response["Content-Length"] = relatorio.arquivo.size
        response["X-Content-Type-Options"] = "nosniff"
        response["Cache-Control"] = "private, no-store"
        return response

    @action(detail=True, methods=["get"])
    def preview(self, request, pk=None):
        relatorio = self.get_object()
        schema = FILTER_SCHEMAS.get(relatorio.tipo)
        if not schema:
            raise ValidationError({"tipo": ["Tipo de relatório não suportado."]})

        filtros = relatorio.filtros or {}
        engine = FilterEngine(schema)
        qs = _get_base_queryset(relatorio.tipo)

        unidades_user = (
            request.user.unidades.all()
            if (relatorio.unidade_id is None and request.user.perfil != Perfil.ADMINISTRADOR)
            else None
        )
        qs = apply_unidade_scope(
            qs,
            relatorio.tipo,
            unidade_id=relatorio.unidade_id,
            unidades_permitidas=unidades_user,
        )

        try:
            qs = engine.build_queryset(qs, filtros)
        except FilterValidationError as exc:
            raise ValidationError({"filtros": exc.errors}) from exc

        qs = apply_safe_ordering(qs, relatorio.tipo, filtros)
        total_estimado = relatorio.total_registros or qs.count()
        data = list(qs[:100].values(*self._get_preview_fields(relatorio.tipo)))

        return Response(
            {
                "preview": data,
                "total_estimado": total_estimado,
            }
        )

    def _get_preview_fields(self, tipo_relatorio: str) -> list[str]:
        fields_map = {
            "itens_glosados": [
                "id",
                "conta__numero_conta",
                "codigo_item",
                "descricao",
                "tipo_item",
                "valor_total",
                "valor_glosado",
                "valor_liberado",
                "valor_recuperado",
                "motivo_glosa",
                "justificativa",
            ],
            "opme_procedimento": [
                "procedimento__codigo_tuss",
                "procedimento__descricao",
                "codigo_item",
                "descricao",
                "valor_total",
                "valor_glosado",
            ],
            "glosa_motivo": [
                "motivo__codigo",
                "motivo__descricao",
                "status",
                "valor_glosado",
                "valor_recuperado",
            ],
            "contas_medicas": [
                "id",
                "numero_conta",
                "numero_guia",
                "paciente_ref",
                "data_atendimento",
                "status_conta",
                "valor_apresentado",
                "valor_glosado",
                "valor_recuperado",
                "valor_pago",
            ],
            "pagamentos": [
                "conta__numero_conta",
                "conta__unidade__nome",
                "conta__convenio__nome",
                "data_pagamento",
                "valor_pago",
                "referencia_lote",
            ],
            "itens_classificar": [
                "id",
                "conta__numero_conta",
                "codigo_item",
                "descricao",
                "classificacao_origem",
                "classificacao_score",
                "classificacao_motivo",
            ],
            "erros_importacao": [
                "arquivo__nome_original",
                "linha_numero",
                "coluna",
                "campo_sistema",
                "motivo",
                "valor_encontrado",
            ],
            "glosa_convenio_unidade": [
                "item__conta__unidade__nome",
                "item__conta__convenio__nome",
                "valor_glosado",
                "valor_recuperado",
            ],
            "recuperacao_glosa": [
                "status",
                "valor_glosado",
                "valor_recuperado",
            ],
        }
        return fields_map.get(tipo_relatorio, [])

    def _gerar_dados_relatorio(self, relatorio):
        tipo = relatorio.tipo
        unidade_id = relatorio.unidade_id
        unidades_user = (
            self.request.user.unidades.all()
            if (unidade_id is None and self.request.user.perfil != Perfil.ADMINISTRADOR)
            else None
        )

        if tipo == TipoRelatorio.CONTAS_MEDICAS:
            qs = apply_unidade_scope(
                ContaMedica.objects.select_related("unidade", "convenio"),
                tipo,
                unidade_id,
                unidades_user,
            )
            return list(
                qs.values(
                    "id",
                    "unidade__nome",
                    "convenio__nome",
                    "numero_conta",
                    "numero_guia",
                    "data_atendimento",
                    "status_conta",
                    "valor_apresentado",
                    "valor_glosado",
                    "valor_recuperado",
                    "valor_pago",
                )[:5000]
            )
        if tipo == TipoRelatorio.ITENS_GLOSADOS:
            qs = apply_unidade_scope(
                ItemConta.objects.filter(valor_glosado__gt=0).select_related(
                    "conta__unidade", "conta__convenio"
                ),
                tipo,
                unidade_id,
                unidades_user,
            )
            return list(
                qs.values(
                    "id",
                    "conta__numero_conta",
                    "codigo_item",
                    "descricao",
                    "tipo_item",
                    "valor_total",
                    "valor_glosado",
                    "valor_liberado",
                    "valor_recuperado",
                    "motivo_glosa",
                    "justificativa",
                )[:5000]
            )
        if tipo == TipoRelatorio.OPME_PROCEDIMENTO:
            qs = apply_unidade_scope(
                ItemConta.objects.filter(
                    tipo_item__in=["opme", "agregado_mat_med_opme"]
                ).select_related("conta__unidade", "conta__convenio", "procedimento"),
                tipo,
                unidade_id,
                unidades_user,
            )
            return list(
                qs.values(
                    "procedimento__codigo_tuss",
                    "procedimento__descricao",
                    "codigo_item",
                    "descricao",
                    "valor_total",
                    "valor_glosado",
                )[:5000]
            )
        if tipo == TipoRelatorio.GLOSA_MOTIVO:
            qs = apply_unidade_scope(
                Glosa.objects.select_related("motivo"), tipo, unidade_id, unidades_user
            )
            return list(
                qs.values("motivo__codigo", "motivo__descricao", "status")
                .annotate(
                    total=Sum("valor_glosado"),
                    recuperado=Sum("valor_recuperado"),
                    count=Count("id"),
                )
                .order_by("-total")[:500]
            )
        if tipo == TipoRelatorio.GLOSA_CONVENIO_UNIDADE:
            qs = apply_unidade_scope(Glosa.objects.all(), tipo, unidade_id, unidades_user)
            return list(
                qs.values("item__conta__unidade__nome", "item__conta__convenio__nome")
                .annotate(
                    total=Sum("valor_glosado"),
                    recuperado=Sum("valor_recuperado"),
                    count=Count("id"),
                )
                .order_by("-total")[:500]
            )
        if tipo == TipoRelatorio.RECUPERACAO_GLOSA:
            qs = apply_unidade_scope(Glosa.objects.all(), tipo, unidade_id, unidades_user)
            return list(
                qs.values("status")
                .annotate(
                    total=Sum("valor_glosado"),
                    recuperado=Sum("valor_recuperado"),
                    count=Count("id"),
                )
                .order_by("-total")
            )
        if tipo == TipoRelatorio.PAGAMENTOS:
            qs = apply_unidade_scope(
                RecebimentoConvenio.objects.select_related("conta__unidade", "conta__convenio"),
                tipo,
                unidade_id,
                unidades_user,
            )
            return list(
                qs.values(
                    "conta__numero_conta",
                    "conta__numero_guia",
                    "conta__unidade__nome",
                    "conta__convenio__nome",
                    "data_recebimento",
                    "valor_recebido",
                    "referencia_lote",
                )[:5000]
            )
        if tipo == TipoRelatorio.ITENS_CLASSIFICAR:
            qs = apply_unidade_scope(
                ItemConta.objects.filter(tipo_item="outro").select_related("conta__unidade"),
                tipo,
                unidade_id,
                unidades_user,
            )
            return list(
                qs.values(
                    "id",
                    "conta__numero_conta",
                    "codigo_item",
                    "descricao",
                    "classificacao_origem",
                    "classificacao_score",
                    "classificacao_motivo",
                )[:5000]
            )
        if tipo == TipoRelatorio.ERROS_IMPORTACAO:
            qs = apply_unidade_scope(
                LinhaImportacaoErro.objects.select_related("arquivo__unidade"),
                tipo,
                unidade_id,
                unidades_user,
            )
            return list(
                qs.values(
                    "arquivo__nome_original",
                    "linha_numero",
                    "coluna",
                    "campo_sistema",
                    "motivo",
                    "valor_encontrado",
                )[:5000]
            )
        return []


class FiltroSalvoViewSet(viewsets.ModelViewSet):
    queryset: ClassVar = FiltroSalvo.objects.select_related("usuario").all()
    serializer_class: ClassVar = FiltroSalvoSerializer
    permission_classes: ClassVar = [IsFaturamentoOuAdminOrReadOnly]
    filter_backends: ClassVar = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields: ClassVar = ["endpoint", "compartilhado"]
    search_fields: ClassVar = ["nome", "descricao"]
    ordering_fields: ClassVar = ["criado_em", "atualizado_em", "nome", "id"]
    ordering: ClassVar = ["-criado_em", "-id"]

    def get_queryset(self):
        user = self.request.user
        if user.perfil == Perfil.ADMINISTRADOR:
            return self.queryset
        return self.queryset.filter(Q(usuario=user) | Q(compartilhado=True))

    def perform_create(self, serializer):
        serializer.save(usuario=self.request.user)

    def perform_update(self, serializer):
        user = self.request.user
        if user.perfil != Perfil.ADMINISTRADOR and serializer.instance.usuario_id != user.id:
            raise PermissionDenied("Apenas o autor ou um administrador pode alterar este filtro.")
        serializer.save()

    def perform_destroy(self, instance):
        user = self.request.user
        if user.perfil != Perfil.ADMINISTRADOR and instance.usuario_id != user.id:
            raise PermissionDenied("Apenas o autor ou um administrador pode excluir este filtro.")
        instance.delete()


class RelatorioAnaliticoViewSet(viewsets.ViewSet):
    """
    Endpoints analíticos de BI operacional (Feature 014).

    Todos os endpoints exigem autenticação (IsActiveAuthenticated) e
    isolamento por unidade_id (CONST-012).
    """

    permission_classes = [IsActiveAuthenticated]

    def _validar_unidade(self, unidade_id):
        if not unidade_id:
            raise ValidationError({"unidade_id": ["Parâmetro unidade_id é obrigatório."]})
        try:
            return int(unidade_id)
        except (TypeError, ValueError) as exc:
            raise ValidationError({"unidade_id": ["Identificador de unidade inválido."]}) from exc

    @action(detail=False, methods=["get"], url_path="rank-ofensores")
    def rank_ofensores(self, request):
        unidade_id = self._validar_unidade(request.query_params.get("unidade_id"))
        competencia = request.query_params.get("competencia")
        ordenar_por = request.query_params.get("ordenar_por", "volume")

        dados = rank_ofensores(
            unidade_id=unidade_id,
            competencia=competencia,
            ordenar_por=ordenar_por,
        )
        serializer = RankOfensoresSerializer(dados, many=True)
        return Response({"results": serializer.data})

    @action(detail=False, methods=["get"], url_path="rank-motivos")
    def rank_motivos(self, request):
        unidade_id = self._validar_unidade(request.query_params.get("unidade_id"))
        competencia = request.query_params.get("competencia")

        dados = rank_motivos(unidade_id=unidade_id, competencia=competencia)
        serializer = RankMotivosSerializer(dados, many=True)
        return Response({"results": serializer.data})

    @action(detail=False, methods=["get"], url_path="contas-glosadas")
    def contas_glosadas(self, request):
        unidade_id = self._validar_unidade(request.query_params.get("unidade_id"))
        competencia = request.query_params.get("competencia")
        data_inicio = request.query_params.get("data_inicio")
        data_fim = request.query_params.get("data_fim")
        status_recuperacao = request.query_params.get("status_recuperacao")

        qs = contas_glosadas(
            unidade_id=unidade_id,
            competencia=competencia,
            data_inicio=data_inicio,
            data_fim=data_fim,
            status_recuperacao=status_recuperacao,
        )
        paginator = self.paginator if hasattr(self, "paginator") else None
        if paginator is None:
            from config.pagination import OpmeCursorPagination

            paginator = OpmeCursorPagination()
        page = paginator.paginate_queryset(qs, request, view=self)

        dados = []
        for conta in page or qs:
            # status_recuperacao: pega o status da glosa mais recente vinculada
            status_rec = ""
            glosa_recente = (
                conta.glosas.order_by("-data_glosa", "-criado_em").first()
                if hasattr(conta, "glosas")
                else None
            )
            if glosa_recente:
                status_rec = glosa_recente.status
            dados.append(
                {
                    "numero_conta": conta.numero_conta,
                    "numero_guia": conta.numero_guia,
                    "paciente_ref": conta.paciente_ref,
                    "competencia": conta.competencia,
                    "data_atendimento": conta.data_atendimento,
                    "valor_apresentado": conta.valor_apresentado,
                    "valor_glosado": conta.valor_glosado,
                    "valor_recuperado": conta.valor_recuperado,
                    "status_recuperacao": status_rec,
                }
            )

        if page is not None:
            serializer = ContaGlosadaSerializer(dados, many=True)
            return paginator.get_paginated_response(serializer.data)

        serializer = ContaGlosadaSerializer(dados, many=True)
        return Response(serializer.data)

    @action(detail=False, methods=["get"], url_path="metricas")
    def metricas(self, request):
        unidade_id = self._validar_unidade(request.query_params.get("unidade_id"))
        competencia = request.query_params.get("competencia")

        dados = metricas(unidade_id=unidade_id, competencia=competencia)
        serializer = MetricasSerializer(dados)
        return Response(serializer.data)

    @action(detail=False, methods=["post"], url_path="mestre/exportar")
    def mestre_exportar(self, request):
        serializer = RelatorioMestreExportarSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        unidade_id = self._validar_unidade(
            (serializer.validated_data.get("filtros") or {}).get("unidade_id")
            or request.query_params.get("unidade_id")
        )
        formato = serializer.validated_data["formato"]
        filtros = serializer.validated_data.get("filtros") or {}

        relatorio = gerar_mestre(
            filtros=filtros,
            formato=formato,
            unidade_id=unidade_id,
            usuario=request.user,
        )

        return Response(
            {
                "relatorio_id": str(relatorio.id),
                "status": relatorio.status,
            },
            status=status.HTTP_201_CREATED,
        )
