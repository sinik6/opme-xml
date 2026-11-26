# Feature 015: Multi-tenancy por owner — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.
> Cada task referencia a regra (RN) e critério de aceite (AC) que cumpre.

---

## Fase 1: Modelos e Migrações

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T015-01** | Adicionar campo `eh_raiz` (`BooleanField`, default `False`) a `accounts.Usuario` + migração | RN-015-02, AC-015-02 | `makemigrations`/`migrate` verdes; campo presente em `usuarios` |
| **T015-02** | Data migration que sobrescreve `perfil` existente para `ADMINISTRADOR`; adicionar propriedade `perfil_efetivo` | RN-015-01, AC-015-01 | Todos os `usuario.perfil == "administrador"`; `perfil_efetivo` retorna `ADMINISTRADOR` |
| **T015-03** | Adicionar campo `owner` (FK `accounts.Usuario`, CASCADE) em: `ArquivoImportacao`, `MapeamentoColuna`, `RegraClassificacao`, `ClassificacaoAprendida`, `ClassificacaoRevisao`, `Glosa`, `FiltroSalvo`, `RelatorioExportacao` | RN-015-03, AC-015-03 | Migrações verdes; `owner` `not null` em todas as 8 entidades |
| **T015-04** | Padronizar `RelatorioExportacao` (e demais existentes com campo de usuário) para `owner` via `RenameField` | RN-015-03 | Campo unificado como `owner`; sem duplicidade de nomenclatura |

---

## Fase 2: Permissões

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T015-05** | Criar `OwnerScopedMixin` em `config/permissions.py` (`get_queryset` filtra por `owner=request.user`; `perform_create` grava `owner`; `get_object` → `404` em cross-owner) | RN-015-03/05, AC-015-03/05 | Artefato de B inacessível a A via queryset e via `get_object` (`404`) |
| **T015-06** | Criar `IsUsuarioRaiz` (`BasePermission`) exigindo `eh_raiz=True` | RN-015-02, AC-015-02 | Permissão retorna `False` para não-raiz ativo |
| **T015-07** | Neutralizar gates por perfil: trocar `IsAdminPerfil`/`IsFaturamentoOuAdmin`/`IsFaturamentoOuAdminOrReadOnly`/`PodeImportar`/`IsAdminOrReadOnly` por `IsActiveAuthenticated` em todos os ViewSets internos | RN-015-01, AC-015-01 | Nenhum endpoint interno restringe por `perfil`; `pode_editar()`/`pode_importar()` dependem apenas de `ativo`/`is_active` |
| **T015-08** | Ajustar `Usuario.pode_editar()`, `pode_importar()`, `tem_acesso_unidade()` para acesso pleno (usuário ativo) + contexto hospitalar compartilhado | RN-015-01/04, AC-015-01/04 | Métodos retornam `True` para qualquer usuário ativo; domínio isolado por `unidade_id` |

---

## Fase 3: Endpoints de Gestão de Usuários

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T015-09** | Criar `UsuarioViewSet` (`apps/auth/views.py`) com `permission_classes=[IsUsuarioRaiz]`, `http_method_names=["get","post"]` | RN-015-02, AC-015-02 | `POST/GET /api/v1/auth/usuarios/` restrito ao raiz; não-raiz → `403` |
| **T015-10** | Criar `UsuarioCreateSerializer` (`apps/auth/serializers.py`) — `create_user`, `perfil=ADMINISTRADOR`, `unidades` M2M | RN-015-01/02 | Nova conta criada com perfil `ADMINISTRADOR` e `eh_raiz` opcional |
| **T015-11** | Registrar rota `usuarios` em `apps/auth/urls.py` | RN-015-02 | Rotas `POST`/`GET` ativas e documentadas |

---

## Fase 4: Testes TDD

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T015-12** | `test_acesso_pleno.py` — usuário `consulta`/`faturamento_glosa` faz escrita/importação/configuração | RN-015-01, AC-015-01 | Sem `403`; operação executada |
| **T015-13** | `test_gate_raiz.py` — não-raiz em `POST/GET /auth/usuarios/` → `403`; raiz executa | RN-015-02, AC-015-02 | `403` para não-raiz; `200/201` para raiz |
| **T015-14** | `test_owner_isolamento.py` — artefatos de A não visíveis a B; `perform_create` grava `owner=request.user` | RN-015-03, AC-015-03 | Lista/detalhe de A retornam só `owner=A` |
| **T015-15** | `test_dominio_compartilhado.py` — dados dos 2 hospitais visíveis, isolados por `unidade_id` | RN-015-04, AC-015-04 | Domínio de Santa Thereza/Palmas acessível; sem filtro por `owner` |
| **T015-16** | `test_anti_idor.py` — acessar artefato de B via ID → `404` (não `403`) | RN-015-05, AC-015-05 | Resposta `404`; sem vazar existência |

---

## Fase 5: Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T015-17** | Lint `ruff check apps/accounts apps/auth config` + `dart analyze` | Zero erros |
| **T015-18** | Atualizar `openapi.yaml` (endpoints `auth/usuarios`) | Diff limpo |
| **T015-19** | Testes E2E de aceite | AC-015-01 a AC-015-05 verdes |

---

## Rastreabilidade (Regra → Task → Teste)

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-015-01 (Acesso pleno igualitário) | T015-02, T015-07, T015-08, T015-10 | `test_acesso_pleno` |
| RN-015-02 (Só o raiz cria contas) | T015-01, T015-06, T015-09, T015-10, T015-11 | `test_gate_raiz` |
| RN-015-03 (Isolamento estrito por owner) | T015-03, T015-04, T015-05, T015-14 | `test_owner_isolamento` |
| RN-015-04 (Contexto hospitalar compartilhado) | T015-08, T015-15 | `test_dominio_compartilhado` |
| RN-015-05 (Anti-IDOR/BOLA no owner) | T015-05, T015-16 | `test_anti_idor` |

---

## Arquivos a Criar/Modificar

```
backend/
├── apps/
│   ├── accounts/
│   │   ├── models.py                            # MODIFICAR (eh_raiz, perfil_efetivo, pode_*)
│   │   ├── migrations/
│   │   │   ├── 00XX_usuario_eh_raiz.py          # NOVO
│   │   │   └── 00XY_normalizar_perfil_admin.py  # NOVO
│   │   └── tests/
│   │       ├── test_acesso_pleno.py             # NOVO
│   │       ├── test_gate_raiz.py                # NOVO
│   │       └── test_dominio_compartilhado.py    # NOVO
│   ├── auth/
│   │   ├── views.py                             # MODIFICAR (UsuarioViewSet)
│   │   ├── serializers.py                       # MODIFICAR (UsuarioCreateSerializer)
│   │   ├── urls.py                              # MODIFICAR (rota usuarios)
│   │   └── tests/
│   │       └── test_gate_raiz.py                # NOVO
│   ├── importacoes/ (ArquivoImportacao)         # MODIFICAR (owner + OwnerScopedMixin)
│   ├── mapeamentos/ (MapeamentoColuna)          # MODIFICAR
│   ├── classificacoes/ (Regra, Aprendida, Revisao)  # MODIFICAR
│   ├── glosas/ (Glosa)                          # MODIFICAR
│   ├── filtros/ (FiltroSalvo)                   # MODIFICAR
│   └── relatorios/ (RelatorioExportacao)        # MODIFICAR (padronizar owner)
├── config/
│   └── permissions.py                           # MODIFICAR (OwnerScopedMixin, IsUsuarioRaiz)
└── openapi.yaml                                 # MODIFICAR
```