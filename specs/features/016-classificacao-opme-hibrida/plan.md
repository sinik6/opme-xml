# Feature 016: Classificação de OPME — Plano Técnico

## Visão Geral

Implementar o motor híbrido de classificação de OPME (Camada determinística + Camada de Dicionário Dinâmico com aprendizado contínuo), fechar o ciclo de persistência de correção manual, expor o cadastro manual do dicionário e aplicar a Regra de Foco Global (OPME-first) nas listagens de contas/itens.

---

## Arquitetura

### Serviço novo: `apps/catalogo/services/dicionario_dinamico.py`

```python
# apps/catalogo/services/dicionario_dinamico.py
from django.db import transaction
from django.db.models import F, Q

from apps.catalogo.models import ClassificacaoAprendida, RegraClassificacao, TipoRegra

# Origem persistida: origem_regra='dicionario_usuario'
ORIGEM_REGRA_DICIONARIO = "dicionario_usuario"


@transaction.atomic
def registrar_regra_dicionario(
    item_conta,
    tipo_item: str,
    owner,
    *,
    scope: str = "global",
) -> dict:
    """
    Fecha o ciclo de aprendizado: a correção manual do usuário vira uma
    RegraClassificacao persistida e uma ClassificacaoAprendida (ou incremento).

    - Upsert de RegraClassificacao com select_for_update (evita corrida).
    - tipo_regra = 'codigo_exato' se há codigo_item; senão 'palavra_chave'
      baseada na descricao_normalizada.
    - Não-OPME usa bloqueio_falso_positivo=True (RN-016-05).
    """
    codigo = (getattr(item_conta, "codigo_item", "") or "").strip()
    desc_norm = getattr(item_conta, "descricao_normalizada", "") or ""
    tipo_norm = (tipo_item or "outro").strip().lower()
    eh_nao_opme = tipo_norm not in ("opme",)

    regra, created = RegraClassificacao.objects.select_for_update().get_or_create(
        tipo_regra=TipoRegra.CODIGO_EXATO if codigo else TipoRegra.PALAVRA_CHAVE,
        padrao=codigo or desc_norm,
        termo_especifico=desc_norm,
        origem_regra=ORIGEM_REGRA_DICIONARIO,
        owner=owner,
        scope=scope,
        defaults={
            "tipo_resultado": tipo_norm,
            "prioridade": 100,  # precedência sobre heurísticas estáticas (RN-016-01)
            "peso_heuristicas": 100,
            "bloqueio_falso_positivo": eh_nao_opme,
            "ativo": True,
            "descricao": f"Dicionário usuário ({owner}): {codigo or desc_norm[:60]}",
        },
    )
    if not created:
        regra.tipo_resultado = tipo_norm
        regra.bloqueio_falso_positivo = eh_nao_opme
        regra.save(update_fields=["tipo_resultado", "bloqueio_falso_positivo", "atualizado_em"])

    aprendida, created_a = ClassificacaoAprendida.objects.get_or_create(
        codigo_item=codigo,
        descricao_normalizada=desc_norm,
        tipo_item=tipo_norm,
        defaults={"origem": "manual", "contador_usos": 1},
    )
    if not created_a:
        ClassificacaoAprendida.objects.filter(pk=aprendida.pk).update(
            contador_usos=F("contador_usos") + 1
        )
    return {
        "regra_id": str(regra.id),
        "aprendida_id": str(aprendida.id),
        "created": created or created_a,
    }


@transaction.atomic
def aplicar_regras(item_conta, owner, *, scope: str = "global") -> bool:
    """
    Camada 2 (dicionário dinâmico) — consulta regras do dicionário do usuário
    (owner + scope + origem_regra='dicionario_usuario') e aplica em caso de
    match exato por código ou descricao_normalizada.

    Retorna True se alguma regra foi aplicada (tipo_item/classificacao atualizados).
    """
    from django.utils import timezone

    codigo = (getattr(item_conta, "codigo_item", "") or "").strip()
    desc_norm = getattr(item_conta, "descricao_normalizada", "") or ""

    qs = RegraClassificacao.objects.filter(
        ativo=True,
        origem_regra=ORIGEM_REGRA_DICIONARIO,
        owner=owner,
        scope=scope,
    ).order_by("-prioridade")

    for regra in qs:
        match = False
        if regra.tipo_regra == TipoRegra.CODIGO_EXATO:
            match = codigo and regra.padrao == codigo
        else:  # PALAVRA_CHAVE
            match = desc_norm and regra.padrao in desc_norm
        if not match:
            continue
        item_conta.tipo_item = regra.tipo_resultado
        item_conta.classificacao_origem = "regra_dicionario_usuario"
        item_conta.classificacao_score = 100
        item_conta.classificacao_motivo = (
            f"Dicionário do usuário (score 100) [origem dicionario_usuario]"
        )
        item_conta.atualizado_em = timezone.now()
        item_conta.save(
            update_fields=[
                "tipo_item",
                "classificacao_origem",
                "classificacao_score",
                "classificacao_motivo",
                "atualizado_em",
            ]
        )
        return True
    return False
```

### Hook no endpoint de categoria (Feature 012 — `apps/contas/views.py`)

```python
from apps.catalogo.services.dicionario_dinamico import registrar_regra_dicionario

@action(detail=True, methods=["post"], url_path="itens/(?P<item_id>[^/.]+)/categoria")
def set_categoria(self, request, pk=None, item_id=None):
    item = self.get_queryset().get(pk=pk).itens.get(pk=item_id)
    tipo = request.data.get("tipo_item")
    item.tipo_item = "opme" if tipo == "opme" else "outro"
    # Efeito colateral → dicionário dinâmico (Feature 016) — fecha o ciclo (RN-016-02)
    registrar_regra_dicionario(item, item.tipo_item, owner=request.user)
    item.save(update_fields=["tipo_item", "atualizado_em"])
    return Response(ItemContaSerializer(item).data)
```

### Endpoints do dicionário (apps/catalogo/views.py, urls.py)

```python
class DicionarioViewSet(viewsets.ModelViewSet):
    serializer_class = DicionarioSerializer
    http_method_names = ["get", "post", "head", "options"]

    def get_queryset(self):
        # Isolamento por owner (RN-016-06)
        qs = RegraClassificacao.objects.filter(
            origem_regra="dicionario_usuario", owner=self.request.user
        )
        scope = self.request.query_params.get("scope")
        q = self.request.query_params.get("q")
        if scope:
            qs = qs.filter(scope=scope)
        if q:
            qs = qs.filter(Q(padrao__icontains=q) | Q(termo_especifico__icontains=q))
        return qs

    def create(self, request, *a, **kw):
        data = request.data
        codigo = (data.get("codigo_item") or "").strip()
        desc = (data.get("descricao_normalizada") or "").strip()
        tipo = (data.get("tipo_item") or "").strip()
        scope = (data.get("scope") or "global").strip()
        if not (codigo or desc):
            return Response({"code": "REQUER_CODIGO_OU_DESCRICAO"}, status=422)
        existe = RegraClassificacao.objects.filter(
            origem_regra="dicionario_usuario",
            owner=request.user,
            scope=scope,
            tipo_regra=TipoRegra.CODIGO_EXATO if codigo else TipoRegra.PALAVRA_CHAVE,
            padrao=codigo or desc,
            termo_especifico=desc,
            tipo_resultado=tipo,
        ).exists()
        if existe:
            return Response({"code": "REGRA_DUPLICADA"}, status=409)  # RN-016-03
        regra = RegraClassificacao.objects.create(
            tipo_regra=TipoRegra.CODIGO_EXATO if codigo else TipoRegra.PALAVRA_CHAVE,
            padrao=codigo or desc,
            termo_especifico=desc,
            tipo_resultado=tipo,
            prioridade=100,
            origem_regra="dicionario_usuario",
            owner=request.user,
            scope=scope,
            bloqueio_falso_positivo=(tipo != "opme"),
            descricao=f"Dicionário usuário ({request.user}): {codigo or desc[:60]}",
        )
        return Response(DicionarioSerializer(regra).data, status=201)
```

### OPME-first (Regra de Foco Global)

```python
# Backend: ordenação default OPME primeiro nas listagens de itens/contas (RN-016-04)
# Ex.: ItemConta — OPME primeiro, depois demais; sempre expondo flag eh_opme.

class ItemContaQuerySet(models.QuerySet):
    def opme_first(self):
        from django.db.models import Case, When, Value, IntegerField
        return self.annotate(
            _eh_opme_ord=Case(
                When(tipo_item="opme", then=Value(0)),
                default=Value(1),
                output_field=IntegerField(),
            )
        ).order_by("_eh_opme_ord", "-valor_apresentado")
```

O backend expõe a **flag `eh_opme`** (bool) no serializer e suporta ordenação `opme_first`. A UI abre com a ordenação OPME-first e oferece toggle para os demais itens (`categoria=demais`).

### Migração

- Se `origem_regra` e `owner`/`scope` não existirem em `RegraClassificacao`, adicionar campos com migração Django (`AddField`). Verificar schema atual antes de assumir (possível ajuste de migration).

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `test_dicionario_registrar.py` | `registrar_regra_dicionario` cria regra + aprendida; upsert/incremento; Não-OPME → `bloqueio_falso_positivo=True` |
| `test_dicionario_aplicar.py` | `aplicar_regras` match por código/descrição; precedência sobre determinística; sem match → False |
| `test_dicionario_endpoint.py` | GET lista por owner/scope; POST cria; duplicado → `409`; sem código/descrição → `422` |
| `test_hook_categoria.py` | `POST /contas/{id}/itens/{item}/categoria/` persiste regra (fecha ciclo) |
| `test_opme_first.py` | Ordenação default OPME primeiro; toggle demais; flag `eh_opme` presente |
| `test_isolamento_owner.py` | Regra do usuário A não aplica ao usuário B |

---

## Estimativa de Esforço

| Fase | Esforço |
|------|---------|
| Dicionário dinâmico (serviço) | 1 dia |
| Endpoints do dicionário | 0.5 dia |
| Hook no categoria | 0.5 dia |
| OPME-first (backend) | 0.5 dia |
| Testes | 1 dia |
| Validação/lint | 0.5 dia |
| **Total** | **~4 dias** |

---

## Status: 📋 **Planejado — Aguardando Priorização**