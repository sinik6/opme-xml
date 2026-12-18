# Feature 016: Classificação de OPME — Motor Híbrido e Priorização Global (OPME-first)

> **Base:** `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` (SPEC-011, §2.3/§3.2/§4 INV-01 a INV-06, §6, §7 AC-04 a AC-09 e AC-21).
> **Depende:** Feature 015 (Multi-tenancy por owner) e Feature 012 (Contas Médicas — hook de categoria OPME vs demais).
> **Status:** Concluída (Fechada em 2026-12-18).

---

## Contexto e Objetivo

A classificação automática de OPME hoje depende de camadas **determinísticas estáticas** (tabelas/grupos padrão TISS, palavras-chave da descrição, similaridade textual). O problema: esse motor **não aprende** com a correção humana. Toda vez que um usuário marca/corrige um item como OPME ou Não-OPME, esse conhecimento é **descartado** — a mesma correção precisa ser refeita em contas futuras e importações seguintes.

A **Feature 016** introduz um **motor híbrido de classificação** que combina:

1. **Camada 1 — Determinística/XML (regras estáticas):** extração automática de materiais enquadrados nas tabelas/grupos padrão TISS de OPME/Materiais Especiais e por palavras-chave técnicas da descrição do item.
2. **Camada 2 — Dicionário Dinâmico / Aprendizado Contínuo:** base de conhecimento interna (catálogo de classificação por código/descrição normalizada) que **persiste cada correção do usuário** e reaplica a regra automaticamente em **todas as contas atuais e próximas importações de XML**.

Além do aprendizado, a feature introduz a **Regra de Foco Global (OPME-first)**: em toda tela com listagem de contas ou detalhamento de itens, a ordenação/filtro **padrão ao abrir a página prioriza os itens OPME em primeiro lugar**, mantendo a opção de alternar/expandir para os demais itens da conta.

> **Princípio:** "Código é texto" (CONST-004), "Decimal para dinheiro" (CONST-001), "Unidade sempre visível" (CONST-012), "Rastreabilidade total" (CONST-003), "Aprendizado é persistido" (Específico desta feature).

---

## Estado Atual

- `apps/catalogo/models.py` já define o modelo real da base de conhecimento:
  - `RegraClassificacao` — `tipo_regra`, `padrao`, `tipo_resultado`, `prioridade`, `termo_especifico`, `anvisa_exato`, `peso_heuristicas`, `bloqueio_falso_positivo`, `ativo`.
  - `ClassificacaoAprendida` — `codigo_item`, `descricao_normalizada`, `tipo_item`, `origem` (`manual`/`regra_criada`), `contador_usos`.
  - `CatalogoOPME` — catálogo TISS/materiais especiais vigente.
  - `ClassificacaoRevisao` — fila de revisão humana.
- `apps/catalogo/services/classificador.py` (classe `ClassificadorAvancado`) já implementa **Camada 0 (aprendizado)** via `ClassificacaoAprendida` + regras determinísticas administrativas (`RegraClassificacao`) + catálogo + regex/similaridade.
- **Gap:** não existe persistência de **regra de dicionário por usuário** (`origem_regra='dicionario_usuario'`, `owner`) disparada por correção manual no endpoint de categoria — o **ciclo de aprendizado não fecha**. Também não existe endpoint de cadastro manual do dicionário nem a **ordenação default OPME-first** nas listagens.
- **Não existe** serviço `dicionario_dinamico.py` nem endpoints `/api/v1/catalogo/dicionario/`.

---

## Arquitetura Técnica

### Motor Híbrido

**Camada 1 — Determinística/XML** (já existente, mantida): extração automática via `CatalogoOPME` (tabelas/grupos padrão TISS de OPME/Materiais Especiais) e palavras-chave técnicas da `descricao_normalizada` (RegexEngine). Score 100 e origem `catalogo`/`regra_palavra_chave`.

**Camada 2 — Dicionário Dinâmico / Aprendizado Contínuo** (novo): o serviço `dicionario_dinamico.py` consulta primeiro as regras do dicionário de usuário (por `owner`, `scope` e `origem_regra='dicionario_usuario'`) e, quando há match, retorna a classificação aprendida (score 100). As regras do dicionário têm **precedência sobre as heurísticas estáticas** da Camada 1, pois refletem a correção humana explícita.

**Fluxo do ciclo de aprendizado (fechamento do ciclo):**

```
Usuário corrige item (marca OPME / Não-OPME)
        │
        ▼
POST /api/v1/contas/{id}/itens/{item_id}/categoria/
        │  → set_categoria()
        │  → chama registrar_regra_dicionario(item, tipo, user)
        │       → dentro de transaction.atomic() + select_for_update
        │       → upsert em RegraClassificacao (origem_regra='dicionario_usuario', owner)
        │       → upsert/incremento em ClassificacaoAprendida
        ▼
Próxima importação de XML / contas atuais
        │
        ▼
classificar_lote() → Camada 0/2 (dicionário) → reaplica a regra automaticamente
```

### Serviço novo (apps/catalogo/services/dicionario_dinamico.py)

```python
# apps/catalogo/services/dicionario_dinamico.py
from django.db import transaction
from django.db.models import Q
from django.utils import timezone

def registrar_regra_dicionario(
    item_conta,
    tipo_item: str,
    owner,
    *,
    scope: str = "global",
) -> dict:
    """
    Persiste a correção manual do usuário no dicionário dinâmico.
    - Cria/atualiza RegraClassificacao com origem_regra='dicionario_usuario',
      tipo_regra='codigo_exato' (ou 'palavra_chave' se só descrição), owner, scope.
    - Cria/incrementa ClassificacaoAprendida.
    - Tudo em transaction.atomic() com select_for_update para evitar corrida.
    Retorna {'regra_id', 'aprendida_id', 'created'}.
    """

@transaction.atomic
def aplicar_regras(item_conta, owner) -> bool:
    """
    Camada 2 (dicionário dinâmico) — consulta regras do dicionário de usuário
    (owner + scope) com prioridade e aplica se houver match exato por código ou
    descrição normalizada. Retorna True se uma regra foi aplicada.
    """
```

### Endpoints (apps/catalogo/views.py, urls.py)

| Método | Path | Propósito |
|--------|------|-----------|
| `GET` | `/api/v1/catalogo/dicionario/` | Lista regras do dicionário dinâmico (por `owner`, opcional `scope`, `q`). |
| `POST` | `/api/v1/catalogo/dicionario/` | Cadastro manual direto de termo/código para alimentar o motor. Body: `{codigo_item, descricao_normalizada, tipo_item, scope}`. **Conflito → `409`** (código+descrição+tipo já existentes para o mesmo owner/scope). |

### Regra de Foco Global (OPME-first)

- Em **toda tela** com listagem de contas ou detalhamento de itens, ao abrir a página a ordenação **default** coloca **itens OPME em primeiro lugar** (via flag/ordenação `eh_opme` ou `tipo_item='opme'` desc no backend).
- Mantém a **opção de alternar/expandir** para os demais itens da conta (filtro `categoria=demais` / toggle).
- O backend expõe a **flag `eh_opme`** e suporta **ordenação default OPME-first** nos querysets de contas e itens.

### Permissões

- `IsActiveAuthenticated` (acesso pleno operacional — Feature 015 abole gate por perfil).
- Regras do dicionário são **isoladas por `owner`** (`RN-016-06`); `unidade_id` obrigatório quando aplicável (CONST-012).

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-016-01** | **Motor híbrido** | Classificação combina Camada 1 (determinística/XML) + Camada 2 (dicionário dinâmico). A Camada 2 tem precedência sobre heurísticas estáticas por refletir correção humana explícita. |
| **RN-016-02** | **Fechamento do ciclo** | Toda correção manual (marcar/cadastrar/corrigir OPME ou Não-OPME) persiste uma `RegraClassificacao` com `origem_regra='dicionario_usuario'` e `owner`, e é reaplicada automaticamente em todas as contas atuais e próximas importações de XML. |
| **RN-016-03** | **Cadastro manual do dicionário** | `POST /api/v1/catalogo/dicionario/` aceita `{codigo_item, descricao_normalizada, tipo_item, scope}`. Se a combinação código+descrição+tipo já existir para o mesmo owner/scope → `409`. |
| **RN-016-04** | **Regra de Foco Global (OPME-first)** | Ao abrir qualquer tela com listagem de contas ou detalhamento de itens, a ordenação default prioriza itens OPME em primeiro lugar, mantendo a opção de alternar/expandir para os demais itens da conta. |
| **RN-016-05** | **Confiança da regra do dicionário** | Regras do dicionário de usuário são aplicadas com score 100 (match exato por código e/ou descrição normalizada). Não-OPME bloqueia falso-positivo via `bloqueio_falso_positivo=True`. |
| **RN-016-06** | **Isolamento por owner** | Regras do dicionário são isoladas por `owner`/`scope`; o aprendizado de um usuário não vaza para outro. |

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-016-01** | Item com código/descrição nas tabelas padrão TISS de OPME | Classificado como OPME automaticamente pela Camada 1 (determinística), score 100, origem `catalogo` (RN-016-01). |
| **AC-016-02** | Usuário corrige um item que a Camada 1 errou como Não-OPME | A correção persiste `RegraClassificacao` (`origem_regra='dicionario_usuario'`, `owner`) e `ClassificacaoAprendida`; uma nova importação com o mesmo código/descrição é classificada como OPME (RN-016-02). |
| **AC-016-03** | `POST /api/v1/catalogo/dicionario/` com `{codigo_item, descricao_normalizada, tipo_item, scope}` | Regra criada e aplicada nas próximas classificações; nova chamada com a mesma combinação → `409` (RN-016-03). |
| **AC-016-04** | Abrir tela de listagem de contas/detalhamento de itens com itens mistos | Itens OPME aparecem **em primeiro lugar** na ordenação default; botão/toggle permite alternar para os demais itens da conta (RN-016-04). |
| **AC-016-05** | Correção manual "Não-OPME" em item com forte similaridade a OPME | A regra do dicionário (`bloqueio_falso_positivo=True`) prevalece e o item permanece Não-OPME mesmo em contas futuras (RN-016-05). |
| **AC-016-06** | Usuário A aprende uma regra; Usuário B importa o mesmo código | A regra de A **não** é aplicada ao contexto de B (isolamento por `owner`) (RN-016-06). |

---

## Fora de Escopo

- Re-treinamento de embeddings vetoriais do `CatalogoOPME` (mantém similaridade textual vigente).
- Aprovação de fila de revisão humana em massa (Feature separada de auditoria de classificação).
- Compartilhamento cross-tenant de regras de dicionário (isolamento estrito por owner/scope).

---

## Dependências

| Dependência | Tipo | Uso |
|-------------|------|-----|
| Feature 012 (Contas TISS) | backend | Hook `set_categoria` dispara `registrar_regra_dicionario` |
| Feature 015 (multi-tenancy owner) | backend | `owner`/`scope` das regras de dicionário |
| `apps/catalogo/models.py` | backend | `RegraClassificacao`, `ClassificacaoAprendida`, `CatalogoOPME`, `ClassificacaoRevisao` |
| `apps/catalogo/services/classificador.py` | backend | `ClassificadorAvancado` (Camada 0 + determinísticas) |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Dicionário dinâmico (serviço) | 3 | 1 dia |
| Endpoints do dicionário | 2 | 0.5 dia |
| Hook de persistência no categoria | 1 | 0.5 dia |
| OPME-first (backend + flag) | 2 | 0.5 dia |
| Testes TDD | 4 | 1 dia |
| Validação/lint | 2 | 0.5 dia |
| **Total** | **14** | **~4 dias** |

---

## Próximos Passos (Quando Ativar)

1. Criar branch `feature/016-classificacao-opme-hibrida`.
2. Implementar `apps/catalogo/services/dicionario_dinamico.py`.
3. Integrar hook no endpoint `categoria` (Feature 012).
4. Expor endpoints `GET`/`POST /api/v1/catalogo/dicionario/`.
5. Aplicar ordenação default OPME-first nas listagens de contas/itens.
6. Testes TDD (AC-016-01 a AC-016-06).