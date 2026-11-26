from django.db import transaction
from django_filters.rest_framework import DjangoFilterBackend
from drf_spectacular.utils import extend_schema
from rest_framework import permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.views import TokenObtainPairView, TokenRefreshView

from config.permissions import IsActiveAuthenticated, IsAdminPerfil, IsUsuarioRaiz

from .models import Usuario
from .serializers import (
    FORBIDDEN_ME_FIELDS,
    ChangePasswordSerializer,
    CustomTokenObtainPairSerializer,
    CustomTokenRefreshSerializer,
    LogoutSerializer,
    MeSerializer,
    MeUpdateSerializer,
    UsuarioCreateSerializer,
    UsuarioSerializer,
    UsuarioUpdateSerializer,
)


class UsuarioViewSet(viewsets.ModelViewSet):
    queryset = Usuario.objects.prefetch_related("unidades").all()
    permission_classes = (IsUsuarioRaiz,)
    filter_backends = (DjangoFilterBackend, SearchFilter, OrderingFilter)
    filterset_fields = ("perfil", "ativo", "unidades")
    search_fields = ("username", "email", "first_name", "last_name")
    ordering_fields = ("criado_em", "username", "email")
    ordering = ("-criado_em",)

    def get_serializer_class(self):
        if self.action == "create":
            return UsuarioCreateSerializer
        if self.action in ("update", "partial_update"):
            return UsuarioUpdateSerializer
        if self.action == "me":
            return MeUpdateSerializer if self.request.method == "PATCH" else MeSerializer
        return UsuarioSerializer

    @action(
        detail=False,
        methods=["get", "patch"],
        permission_classes=[IsActiveAuthenticated],
    )
    def me(self, request):
        if request.method == "GET":
            return Response(MeSerializer(request.user).data)

        if isinstance(request.data, dict):
            forbidden_sent = set(request.data.keys()) & FORBIDDEN_ME_FIELDS
        else:
            forbidden_sent = set()

        if forbidden_sent:
            return Response(
                {
                    "error": {
                        "code": 403,
                        "message": "Campos de privilégio não podem ser alterados via /me/.",
                        "details": {
                            field: ["Alteração não permitida neste endpoint."]
                            for field in sorted(forbidden_sent)
                        },
                    }
                },
                status=status.HTTP_403_FORBIDDEN,
            )

        serializer = MeUpdateSerializer(request.user, data=request.data, partial=True)
        serializer.is_valid(raise_exception=True)
        with transaction.atomic():
            serializer.save()
        request.user.refresh_from_db()
        return Response(MeSerializer(request.user).data)

    @action(
        detail=False,
        methods=["post"],
        permission_classes=[IsActiveAuthenticated],
    )
    def change_password(self, request):
        serializer = ChangePasswordSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = request.user
        if not user.check_password(serializer.validated_data["old_password"]):
            return Response(
                {
                    "error": {
                        "code": 400,
                        "message": "Erro na requisição",
                        "details": {"old_password": ["Senha atual incorreta."]},
                    }
                },
                status=status.HTTP_400_BAD_REQUEST,
            )
        with transaction.atomic():
            user.set_password(serializer.validated_data["new_password"])
            user.save(update_fields=["password", "atualizado_em"])
        return Response({"message": "Senha alterada com sucesso."})

    @action(
        detail=True,
        methods=["post"],
        permission_classes=[IsAdminPerfil],
    )
    def toggle_ativo(self, request, pk=None):
        with transaction.atomic():
            user = Usuario.objects.select_for_update().get(pk=self.get_object().pk)
            user.ativo = not user.ativo
            user.is_active = user.ativo
            user.save(update_fields=["ativo", "is_active", "atualizado_em"])
        return Response(
            {
                "ativo": user.ativo,
                "is_active": user.is_active,
                "message": f'Usuário {"ativado" if user.ativo else "desativado"}.',
            }
        )


class CustomTokenObtainPairView(TokenObtainPairView):
    permission_classes = (permissions.AllowAny,)
    serializer_class = CustomTokenObtainPairSerializer


class CustomTokenRefreshView(TokenRefreshView):
    permission_classes = (permissions.AllowAny,)
    serializer_class = CustomTokenRefreshSerializer


class LogoutView(APIView):
    permission_classes = (permissions.IsAuthenticated,)
    serializer_class = LogoutSerializer

    @extend_schema(request=LogoutSerializer, responses={204: None})
    def post(self, request, *args, **kwargs):
        serializer = LogoutSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(status=status.HTTP_204_NO_CONTENT)
