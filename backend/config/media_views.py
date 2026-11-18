import logging
import mimetypes
from pathlib import Path, PurePosixPath

import redis
from django.conf import settings
from django.db import DatabaseError, connection
from django.http import FileResponse, HttpResponse
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers, status
from rest_framework.exceptions import NotFound, PermissionDenied
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import Perfil
from config.permissions import IsActiveAuthenticated

logger = logging.getLogger(__name__)


class HealthCheckView(APIView):
    """
    Endpoint público de verificação de saúde (`/health/` e `/api/v1/health/`).
    Valida conectividade real com PostgreSQL (`SELECT 1`) e Redis (`PING`).
    """

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        responses={
            200: inline_serializer(
                name="HealthCheckResponse",
                fields={
                    "status": serializers.CharField(),
                    "database": serializers.CharField(),
                    "redis": serializers.CharField(),
                },
            ),
            503: inline_serializer(
                name="HealthCheckDegradedResponse",
                fields={
                    "status": serializers.CharField(),
                    "database": serializers.CharField(),
                    "redis": serializers.CharField(),
                },
            ),
        },
    )
    def get(self, request, *args, **kwargs):
        db_status = "ok"
        redis_status = "ok"

        try:
            with connection.cursor() as cursor:
                cursor.execute("SELECT 1")
                cursor.fetchone()
        except (DatabaseError, OSError):
            logger.warning("Healthcheck: falha na conexão com PostgreSQL")
            db_status = "error"

        try:
            broker_url = getattr(settings, "CELERY_BROKER_URL", "redis://localhost:6379/0")
            redis_client = redis.Redis.from_url(
                broker_url,
                socket_connect_timeout=2,
                socket_timeout=2,
            )
            try:
                if not redis_client.ping():
                    redis_status = "error"
            finally:
                redis_client.close()
        except (redis.RedisError, OSError, ValueError):
            logger.warning("Healthcheck: falha na conexão com Redis")
            redis_status = "error"

        all_healthy = db_status == "ok" and redis_status == "ok"
        payload = {
            "status": "ok" if all_healthy else "degraded",
            "database": db_status,
            "redis": redis_status,
        }
        http_status = (
            status.HTTP_200_OK if all_healthy else status.HTTP_503_SERVICE_UNAVAILABLE
        )
        return Response(payload, status=http_status)


@extend_schema(exclude=True)
class BlockPublicMediaView(APIView):
    """Bloqueia acesso público direto a `/media/*` com HTTP 403 (defesa em profundidade)."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    def get(self, request, *args, **kwargs):
        return Response(
            {
                "error": {
                    "code": 403,
                    "message": "Acesso público direto a arquivos de mídia é proibido.",
                    "details": {},
                }
            },
            status=status.HTTP_403_FORBIDDEN,
        )


class ProtectedMediaView(APIView):
    """
    Entrega protegida de arquivos de mídia (`GET /api/v1/media/<path:file_path>`).
    Exige JWT ativo, valida vínculo de unidade (anti-BOLA/IDOR), bloqueia path traversal
    e emite `X-Accel-Redirect: /_protected_media/<path>` quando atrás do Nginx.
    """

    permission_classes = (IsActiveAuthenticated,)

    def _resolve_safe_relative_path(self, raw_path: str) -> tuple[str, Path]:
        if not raw_path or "\x00" in raw_path or "\\" in raw_path:
            raise PermissionDenied("Caminho de arquivo inválido.")

        cleaned = raw_path.strip("/")
        if not cleaned:
            raise NotFound("Arquivo não encontrado.")

        posix_parts = PurePosixPath(cleaned).parts
        if any(part in ("..", ".") for part in posix_parts):
            raise PermissionDenied("Tentativa de path traversal bloqueada.")

        media_root = Path(settings.MEDIA_ROOT).resolve()
        resolved = (media_root / cleaned).resolve()
        if not resolved.is_relative_to(media_root) or resolved == media_root:
            raise PermissionDenied("Caminho fora do diretório permitido.")

        normalized_rel = resolved.relative_to(media_root).as_posix()
        return normalized_rel, resolved

    def _authorize_media_access(self, user, normalized_rel: str) -> None:
        from apps.glosas.models import AnexosGlosa
        from apps.importacao.models import ArquivoImportacao
        from apps.relatorios.models import RelatorioExportacao

        unidade_id = None
        owner_user_id = None
        found = False

        relatorio = (
            RelatorioExportacao.objects.only("id", "unidade_id", "solicitado_por_id", "arquivo")
            .filter(arquivo=normalized_rel)
            .first()
        )
        if relatorio is not None:
            found = True
            unidade_id = relatorio.unidade_id
            owner_user_id = relatorio.solicitado_por_id

        if not found:
            importacao = (
                ArquivoImportacao.objects.only("id", "unidade_id", "usuario_id", "arquivo_original")
                .filter(arquivo_original=normalized_rel)
                .first()
            )
            if importacao is not None:
                found = True
                unidade_id = importacao.unidade_id
                owner_user_id = importacao.usuario_id

        if not found:
            anexo = (
                AnexosGlosa.objects.select_related("glosa__conta", "glosa__item__conta")
                .filter(arquivo=normalized_rel)
                .first()
            )
            if anexo is not None:
                found = True
                owner_user_id = anexo.enviado_por_id
                conta = anexo.glosa.conta or (
                    anexo.glosa.item.conta if anexo.glosa.item_id else None
                )
                unidade_id = conta.unidade_id if conta is not None else None

        if not found:
            raise NotFound("Arquivo não encontrado.")

        if user.perfil == Perfil.ADMINISTRADOR:
            return

        if unidade_id is not None:
            if not user.tem_acesso_unidade(unidade_id):
                raise PermissionDenied("Sem permissão para esta unidade.")
        elif owner_user_id != user.id:
            raise PermissionDenied("Sem permissão para acessar este arquivo.")

    @extend_schema(
        responses={(200, "application/octet-stream"): OpenApiTypes.BINARY},
    )
    def get(self, request, file_path: str, *args, **kwargs):
        normalized_rel, resolved_path = self._resolve_safe_relative_path(file_path)
        self._authorize_media_access(request.user, normalized_rel)

        content_type = mimetypes.guess_type(normalized_rel)[0] or "application/octet-stream"
        filename = Path(normalized_rel).name

        if getattr(settings, "USE_X_ACCEL_REDIRECT", False):
            response = HttpResponse(status=status.HTTP_200_OK, content_type=content_type)
            response["X-Accel-Redirect"] = f"/_protected_media/{normalized_rel}"
            response["Content-Disposition"] = f'attachment; filename="{filename}"'
            response["Cache-Control"] = "private, no-store"
            return response

        if not resolved_path.is_file():
            raise NotFound("Arquivo não encontrado no armazenamento.")

        response = FileResponse(
            resolved_path.open("rb"),
            content_type=content_type,
            as_attachment=True,
            filename=filename,
        )
        response["Cache-Control"] = "private, no-store"
        return response
