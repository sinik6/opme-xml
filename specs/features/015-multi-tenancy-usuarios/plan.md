# Feature 015: Multi-tenancy por owner — Plano Técnico

## Visão Geral

Implementar a arquitetura de usuários com **acesso pleno igualitário** (abolição do gate por perfil) e **isolamento lógico por `owner`**. O usuário raiz (`eh_raiz=True`) é o único que cria/lista contas. Os artefatos de ação do usuário (importações, mapeamentos, regras, classificações, glosas manuais, filtros salvos, relatórios) ganham campo `owner` e são filtrados por `OwnerScopedMixin` (anti-IDOR/BOLA). Os dados de domínio hospitalar (Santa Thereza, Palmas) permanecem isolados apenas por `unidade_id`.

---

## Arquitetura

### 1. Migração — campo `eh_raiz` em `accounts.Usuario`

```python
# apps/accounts/migrations/00XX_usuario_eh_raiz.py
from django.db import migrations, models

class Migration(migrations.Migration):
    dependencies = [("accounts", "00XX_anterior")]
    operations = [
        migrations.AddField(
            model_name="usuario",
            name="eh_raiz",
            field=models.BooleanField(default=False, verbose_name="usuário raiz"),
        ),
    ]
```

**Data migration** que sobrescreve `perfil` existente para `ADMINISTRADOR` (RN-015-01):

```python
# apps/accounts/migrations/00XY_normalizar_perfil_administrador.py
from django.db import migrations

def normalizar_perfil(apps, schema_editor):
    Usuario = apps.get_model("accounts", "Usuario")
    Usuario.objects.all().update(perfil="administrador")

class Migration(migrations.Migration):
    dependencies = [("accounts", "00XX_usuario_eh_raiz")]
    operations = [migrations.RunPython(normalizar_perfil, migrations.RunPython.noop)]
```

> **Nota:** o campo `perfil` é mantido por compatibilidade de schema, mas deixa de ser gate. O valor efetivo passa a ser `ADMINISTRADOR` (via propriedade `perfil_efetivo`).

### 2. Migração — campo `owner` (FK accounts.Usuario) nas 8 entidades

Exemplo de migração estrutural para cada entidade (ex.: `FiltroSalvo`):

```python
# apps/filtros/migrations/00XX_filtrosalvo_owner.py
import django.db.models.deletion
from django.conf import settings
from django.db import migrations, models

class Migration(migrations.Migration):
    dependencies = [("filtros", "00XX_anterior"), ("accounts", "00XX_usuario_eh_raiz")]
    operations = [
        migrations.AddField(
            model_name="filtrosalvo",
            name="owner",
            field=models.ForeignKey(
                blank=False,
                on_delete=django.db.models.deletion.CASCADE,
                related_name="filtros_salvos",
                to=settings.AUTH_USER_MODEL,
                verbose_name="dono",
            ),
        ),
    ]
```

Entidades contempladas: `ArquivoImportacao`, `MapeamentoColuna`, `RegraClassificacao`, `ClassificacaoAprendida`, `ClassificacaoRevisao`, `Glosa` (edição manual), `FiltroSalvo`, `RelatorioExportacao` (padronizar existentes).

> **Padronização de existentes:** se `RelatorioExportacao` (ou outra entidade) já tiver um campo de usuário (ex.: `usuario`/`criado_por`), renomear para `owner` via `RenameField`, unificando a convenção e permitindo o uso uniforme do `OwnerScopedMixin`.

### 3. Mixin `OwnerScopedMixin` (config/permissions.py)

```python
from rest_framework.permissions import BasePermission
from rest_framework.exceptions import NotFound


def is_active_authenticated(user):
    return bool(
        user and getattr(user, "is_authenticated", False)
        and getattr(user, "is_active", False) and getattr(user, "ativo", True)
    )


class OwnerScopedMixin:
    """Filtra o queryset estritamente pelos artefatos do usuário logado (anti-IDOR/BOLA)."""

    owner_lookup: str = "owner"

    def get_queryset(self):
        qs = super().get_queryset()
        if not is_active_authenticated(self.request.user):
            return qs.none()
        return qs.filter(**{self.owner_lookup: self.request.user})

    def perform_create(self, serializer):
        serializer.save(owner=self.request.user)

    def get_object(self):
        """Garante 404 (não 403) em acesso cross-owner — anti-IDOR (RN-015-05)."""
        qs = self.filter_queryset(self.get_queryset())
        lookup = self.kwargs.get("pk")
        try:
            obj = qs.get(pk=lookup)
        except (qs.model.DoesNotExist, ValueError):
            raise NotFound()
        self.check_object_permissions(self.request, obj)
        return obj
```

- **Combinação com `UnidadeScopedMixin`:** para entidades com `owner` **e** `unidade`, a ViewSet deve herdar ambos os mixins e aplicar os dois filtros. Ordem de resolução: `OwnerScopedMixin` isola o artefato; `UnidadeScopedMixin` isola o domínio.

```python
class FiltroSalvoViewSet(OwnerScopedMixin, UnidadeScopedMixin, ModelViewSet):
    queryset = FiltroSalvo.objects.select_related("owner", "unidade")
    permission_classes = [IsActiveAuthenticated]
```

### 4. Permissão `IsUsuarioRaiz` (config/permissions.py)

```python
class IsUsuarioRaiz(BasePermission):
    """Permite acesso apenas ao usuário raiz (eh_raiz=True)."""

    message = "Apenas o usuário raiz pode gerenciar contas."

    def has_permission(self, request, view) -> bool:
        user = request.user
        return is_active_authenticated(user) and bool(user.eh_raiz)
```

### 5. Endpoints de gestão de usuários (apps/auth)

```python
# apps/auth/serializers.py
class UsuarioCreateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Usuario
        fields = ("id", "email", "username", "password", "nome", "eh_raiz", "unidades", "ativo")
        extra_kwargs = {"password": {"write_only": True}}

    def create(self, validated_data):
        unidades = validated_data.pop("unidades", [])
        user = Usuario.objects.create_user(**validated_data)
        user.unidades.set(unidades)
        user.perfil = Perfil.ADMINISTRADOR   # acesso pleno (RN-015-01)
        user.save(update_fields=["perfil"])
        return user
```

```python
# apps/auth/views.py
class UsuarioViewSet(viewsets.ModelViewSet):
    """Gestão de contas — apenas o raiz (RN-015-02)."""
    serializer_class = UsuarioCreateSerializer
    permission_classes = [IsUsuarioRaiz]
    http_method_names = ["get", "post"]

    def get_queryset(self):
        return Usuario.objects.all().order_by("-criado_em")
```

```python
# apps/auth/urls.py
router.register(r"usuarios", UsuarioViewSet, basename="usuario")
```

- `POST /api/v1/auth/usuarios/` — cria conta (só raiz; não-raiz → `403`).
- `GET /api/v1/auth/usuarios/` — lista contas (só raiz).

### 6. Neutralização dos gates por perfil

- Todos os ViewSets internos passam a usar **`IsActiveAuthenticated`** (acesso pleno operacional — RN-015-01).
- Classes `IsAdminPerfil`, `IsAdminOrReadOnly`, `IsFaturamentoOuAdmin`, `IsFaturamentoOuAdminOrReadOnly`, `PodeImportar` são removidas ou mantidas como deprecadas (sem uso), para não restringir acesso.
- `Usuario.pode_editar()`, `Usuario.pode_importar()`, `Usuario.tem_acesso_unidade()` passam a depender **apenas** de `is_active`/`ativo`, retornando `True` para qualquer usuário ativo (contexto hospitalar compartilhado — RN-015-04).

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `test_acesso_pleno.py` | Usuário `consulta`/`faturamento_glosa` executa operações de escrita/importação/configuração sem `403` (RN-015-01) |
| `test_gate_raiz.py` | Não-raiz em `POST/GET /auth/usuarios/` → `403`; raiz executa (RN-015-02) |
| `test_owner_isolamento.py` | Artefatos de A não visíveis a B; `perform_create` grava `owner=request.user` (RN-015-03) |
| `test_dominio_compartilhado.py` | Dados de domínio dos 2 hospitais visíveis, isolados por `unidade_id` (RN-015-04) |
| `test_anti_idor.py` | Acessar artefato de B via ID → `404` (RN-015-05) |

---

## Estimativa de Esforço

| Fase | Esforço |
|------|---------|
| Modelos + migrações (eh_raiz, owner FKs, data migration) | 1 dia |
| Permissões (OwnerScopedMixin, IsUsuarioRaiz, neutralização) | 1 dia |
| Endpoints (auth/usuarios) | 0.5 dia |
| Testes | 1 dia |
| **Total** | **~3.5 dias** |

---

## Status: 📋 **Planejado — Aguardando Priorização**