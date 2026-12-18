# Feature 015: Arquitetura de Usuários, Permissões e Isolamento de Dados (Multi-tenancy por owner)

> **Base:** `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` (SPEC-011) e decisão do usuário.
> **Dependência base:** Feature 012 (Contas TISS) consome o `owner` de edições de itens e filtros.
> **Status:** Concluída (Fechada em 2026-12-18).

---

## Contexto e Objetivo

A feature consolida a **arquitetura de usuários** e o **isolamento lógico de dados** (multi-tenancy por `owner`). Ela substitui o modelo anterior baseado em **hierarquia de perfis operacionais** por um modelo de **acesso pleno igualitário** para todos os usuários ativos, mantendo o **isolamento estrito por workspace**: cada usuário enxerga e edita apenas os artefatos que criou.

O objetivo é duplo:

1. **Abolir gate por perfil**: não existe mais distinção de permissão funcional entre `Admin`, `Faturamento/Glosa` e `Consulta`. Todos os usuários autenticados e ativos têm o **mesmo nível pleno** de acesso às funcionalidades internas (leitura, edição, importação, configuração, relatórios).
2. **Isolar por `owner`**: embora o nível de acesso seja o mesmo, os usuários **não enxergam** os dados/importações/edições/configurações/relatórios uns dos outros. O isolamento é feito por um campo `owner` (FK para `accounts.Usuario`) nas entidades de artefato de ação do usuário.

> **Princípio:** "Código é texto" (CONST-004), "Rastreabilidade total" (CONST-003), "Segurança por padrão — nega por padrão" (segurança zero-trust), "Anti-IDOR/BOLA".

---

## Estado Atual

- `apps/accounts/models.py` define `Usuario(AbstractUser)` com: `perfil` (choices `administrador` / `faturamento_glosa` / `consulta`), `unidades` (M2M), `telefone`, `ativo`, timestamps.
- `config/permissions.py` define gates por perfil: `IsAdminPerfil`, `IsAdminOrReadOnly`, `IsFaturamentoOuAdmin`, `IsFaturamentoOuAdminOrReadOnly`, `PodeImportar`; além do isolamento por unidade: `validar_acesso_unidade`, `filtrar_queryset_por_unidade`, `UnidadeScopedMixin`.
- Não existe hoje um campo `owner` nas entidades de artefato; o isolamento se dá **apenas** por unidade/hospital (quando aplicável), não por usuário.

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-015-01** | **Acesso pleno igualitário** | Nenhum gate por `perfil` restringe funcionalidade operacional. Todos os usuários autenticados e ativos têm o mesmo nível pleno de acesso (leitura, edição, importação, configuração, relatórios). O campo `perfil` deixa de ser gate de permissão; o valor efetivo considerado passa a `ADMINISTRADOR`. |
| **RN-015-02** | **Só o raiz cria contas** | O usuário raiz (Admin principal, flag `eh_raiz=True`) é o **único** capaz de criar novas contas de usuário e listar a gestão de usuários. `POST /api/v1/auth/usuarios/` exige `eh_raiz=True` (senão `403`). `GET /api/v1/auth/usuarios/` também é restrito ao raiz. |
| **RN-015-03** | **Isolamento estrito por owner** | Entidades de artefato de ação do usuário (importações, mapeamentos, regras, classificações, glosas manuais, filtros salvos, relatórios exportados) são isoladas por `owner`. Nenhum usuário enxerga ou modifica artefatos de outro. |
| **RN-015-04** | **Contexto hospitalar compartilhado em leitura** | Os registros de **domínio compartilhado** (dados dos 2 hospitais: Santa Thereza e Palmas) são isolados por `unidade_id` e **não** por `owner`. Todos os usuários (nível pleno) enxergam esses dados de domínio. O isolamento por `owner` aplica-se apenas aos artefatos de ação do usuário. |
| **RN-015-05** | **Anti-IDOR/BOLA no owner** | Toda operação (leitura/escrita) em artefato com `owner` valida que `owner == request.user`. Qualquer tentativa de acessar artefato de outro usuário via ID responde `404` (não `403`), sem vazar existência. |

---

## Arquitetura Técnica

### 1. Modelo `Usuario` (apps/accounts/models.py)

Novo campo **`eh_raiz`** (flag do Admin principal):

```python
class Usuario(AbstractUser):
    email = models.EmailField(_("e-mail"), unique=True)
    perfil = models.CharField(...)          # mantido por compatibilidade, NÃO é mais gate
    eh_raiz = models.BooleanField(_("usuário raiz"), default=False)
    unidades = models.ManyToManyField("unidades.Unidade", ...)
    ativo = models.BooleanField(_("ativo"), default=True)
    criado_em = models.DateTimeField(auto_now_add=True)
    atualizado_em = models.DateTimeField(auto_now=True)

    @property
    def perfil_efetivo(self) -> str:
        """Abolição da hierarquia: valor efetivo é sempre ADMINISTRADOR."""
        return Perfil.ADMINISTRADOR
```

- **Depreciação do gate:** `pode_editar()` / `pode_importar()` / `tem_acesso_unidade()` deixam de condicionar por `perfil`. Passam a exigir apenas usuário autenticado e ativo.
- **`perfil` existente:** valor antigo (`administrador`/`faturamento_glosa`/`consulta`) é migrado/sobrescrito para `ADMINISTRADOR` via data migration (RN-015-01).

### 2. Entidades de artefato com `owner` (FK accounts.Usuario)

| Modelo | Tipo | Campo `owner` |
|--------|------|---------------|
| `ArquivoImportacao` | artefato de ação | `owner` FK |
| `MapeamentoColuna` | artefato de ação | `owner` FK |
| `RegraClassificacao` | artefato de ação | `owner` FK |
| `ClassificacaoAprendida` | artefato de ação | `owner` FK |
| `ClassificacaoRevisao` | artefato de ação | `owner` FK |
| `Glosa` (edição manual) | artefato de ação | `owner` FK |
| `FiltroSalvo` | artefato de ação | `owner` FK |
| `RelatorioExportacao` | artefato de ação | `owner` FK (padronizar existentes) |

- **Mecânica:** campo FK com `on_delete=models.CASCADE`, `null=False`, populado automaticamente com `request.user` na criação (via `perform_create`/`save`).
- **Padronização:** `RelatorioExportacao` (e demais que já possuam campo de usuário) são renomeados/padronizados para `owner`.

### 3. Mixin `OwnerScopedMixin` (config/permissions.py)

```python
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
```

- **Combinação com `UnidadeScopedMixin`:** quando a entidade possuir tanto `owner` quanto `unidade`, aplicar **ambos** os filtros (owner do artefato **e** unidade ativa do domínio). O owner isola o artefato; o unidade isola o registro de domínio vinculado.

### 4. Gates do raiz (apps/auth/views.py, permissions)

```python
class IsUsuarioRaiz(BasePermission):
    """Permite acesso apenas ao usuário raiz (eh_raiz=True)."""

    message = "Apenas o usuário raiz pode gerenciar contas."

    def has_permission(self, request, view) -> bool:
        user = request.user
        return is_active_authenticated(user) and bool(user.eh_raiz)
```

### 5. Endpoints (apps/auth/urls.py)

| Método | Path | Permissão | Propósito |
|--------|------|-----------|-----------|
| `POST` | `/api/v1/auth/usuarios/` | `IsUsuarioRaiz` | Cria nova conta de usuário (RN-015-02). Não-raiz → `403`. |
| `GET` | `/api/v1/auth/usuarios/` | `IsUsuarioRaiz` | Lista a gestão de usuários (RN-015-02). Só raiz. |

### 6. Permissões globais

- Todos os demais endpoints internos passam a usar **`IsActiveAuthenticated`** (acesso pleno operacional, RN-015-01). Gates por perfil (`IsAdminPerfil`, `IsFaturamentoOuAdmin`, `PodeImportar`, etc.) são **removidos/neutralizados**.

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-015-01** | Usuário `consulta` acessa importação/edição/configuração/relatório | Acesso pleno concedido (operação executada sem erro de permissão), pois todos têm o mesmo nível operacional (RN-015-01). |
| **AC-015-02** | Usuário não-raiz chama `POST /api/v1/auth/usuarios/` ou `GET /api/v1/auth/usuarios/` | Resposta `403`; somente `eh_raiz=True` consegue criar/listar contas (RN-015-02). |
| **AC-015-03** | Usuário A e Usuário B com artefatos (ex.: FiltroSalvo, ArquivoImportacao) | `GET` de A retorna apenas artefatos com `owner=A`; B não vê nada de A e vice-versa (RN-015-03). |
| **AC-015-04** | Usuário acessa dados de domínio de Santa Thereza e Palmas | Enxerga registros de domínio dos 2 hospitais, isolados por `unidade_id` (contexto compartilhado), sem filtrar por `owner` (RN-015-04). |
| **AC-015-05** | Usuário A tenta `GET/PATCH/DELETE /artefato/{id_de_B}/` | Resposta `404` (não `403`), sem vazar existência do artefato de B (anti-IDOR/BOLA, RN-015-05). |

---

## Fora de Escopo

- Perfis de acesso granular/finais (ex.: RBAC com papéis específicos) — modelagem atual é de acesso pleno igualitário.
- Multi-tenancy físico (bancos/instâncias separadas por cliente).
- Gestão avançada de usuários (convite, expiração de senha, auditoria de login).
- Novos hospitais além de Santa Thereza / Palmas.

---

## Dependências

| Dependência | Tipo | Uso |
|-------------|------|-----|
| Feature 012 (Contas TISS) | backend | consome `owner` de edições de itens e filtros |
| `apps/accounts` existente | backend | `Usuario`, `Perfil` |
| `config/permissions.py` | backend | `is_active_authenticated`, `UnidadeScopedMixin` |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Modelos + migrações (eh_raiz, owner FKs) | 3 | 1 dia |
| Permissões (OwnerScopedMixin, IsUsuarioRaiz, neutralização de gates) | 3 | 1 dia |
| Endpoints (auth/usuarios) | 2 | 0.5 dia |
| Testes TDD (AC-015-01 a AC-015-05) | 4 | 1 dia |
| **Total** | **12** | **~3.5 dias** |

---

## Próximos Passos (Quando Ativar)

1. Criar branch `feature/015-multi-tenancy-usuarios`.
2. Adicionar `eh_raiz` ao `Usuario`; criar data migration que seta `perfil=ADMINISTRADOR`.
3. Adicionar campo `owner` (FK) às 8 entidades de artefato.
4. Implementar `OwnerScopedMixin`, `IsUsuarioRaiz`; neutralizar gates por perfil.
5. Expor `POST/GET /api/v1/auth/usuarios/`.
6. Testes TDD (AC-015-01 a AC-015-05).