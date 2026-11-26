# Feature 017: Pagamentos — Plano Técnico

## Visão Geral

Implementar a **Matriz de Competências** na aba Pagamentos: uma linha do tempo / tabela sequencial das referências (Mês 1, Mês 2, Mês 3, ...) consolidadas dentro do **convênio único Serpram**, expondo exclusivamente identificação da referência paga, volume faturado/pago, e quantidade/valor de glosas. Escopo simplificado: **sem conciliação bancária nem controle de recebíveis complexo**. O convênio único é regra de apresentação/filtragem (não novo modelo), configurável via `CONVENIO_PADRAO_SERRAM`.

---

## Arquitetura

### Serviço (apps/pagamentos/services/matriz_competencias.py)

```python
# apps/pagamentos/services/matriz_competencias.py
from decimal import Decimal

from django.conf import settings
from django.db.models import Count, Q, Sum
from django.db.models.functions import ExtractMonth, ExtractYear

from apps.contas.models import ContaMedica


def convenio_padrao_serpram() -> str:
    """Constante do convênio padrão Serpram, configurável por env (RN-017-05)."""
    return getattr(settings, "CONVENIO_PADRAO_SERRAM", "serpram")


def montar_matriz_competencias(*, unidade_id, convenio=None) -> list[dict]:
    """
    Matriz cronológica de referências consolidadas dentro do convênio único Serpram.

    Agrupa por competência (mês/ano derivado de ContaMedica.data_atendimento — RN-017-01),
    em ordem contínua e crescente (Mês 1, Mês 2, Mês 3, ... — RN-017-02).
    Volume faturado = volume pago no escopo Serpram (RN-017-03); glosas somam qtd/valor (RN-017-04).
    Sem conciliação/recebíveis complexos.
    """
    convenio = convenio or convenio_padrao_serpram()

    contas = ContaMedica.objects.filter(
        unidade_id=unidade_id,
        convenio__slug=convenio,          # filtro de apresentação (RN-017-05)
        data_atendimento__isnull=False,   # competência derivada; sem data => fora (RN-017-01)
    )

    por_competencia = (
        contas.annotate(ano=ExtractYear("data_atendimento"), mes=ExtractMonth("data_atendimento"))
        .values("ano", "mes")
        .annotate(
            volume_faturado=Count("id"),                              # contas na referência
            volume_pago=Count("id"),                                  # escopo pago (RN-017-03)
            qtd_glosas=Count("id", filter=Q(valor_glosado__gt=Decimal("0.00"))),
            valor_glosas=Sum("valor_glosado"),
        )
        .order_by("ano", "mes")                                       # ordem contínua (RN-017-02)
    )

    return [
        {
            "competencia": f"{linha['mes']:02d}/{linha['ano']}",
            "volume_faturado": linha["volume_faturado"],
            "volume_pago": linha["volume_pago"],
            "qtd_glosas": linha["qtd_glosas"],
            "valor_glosas": linha["valor_glosas"] or Decimal("0.00"),
        }
        for linha in por_competencia
    ]
```

### Endpoint (apps/pagamentos/views.py, urls.py)

```python
# apps/pagamentos/views.py
from apps.pagamentos.services.matriz_competencias import montar_matriz_competencias

class PagamentoViewSet(viewsets.ModelViewSet):
    # ... definições existentes preservadas ...

    @action(detail=False, methods=["get"], url_path="matriz-competencias")
    def matriz_competencias(self, request):
        unidade_id = request.query_params.get("unidade_id") \
            or getattr(request, "unidade_id_ativa", None)
        convenio = request.query_params.get("convenio")  # default Serpram via env (RN-017-05)
        if not unidade_id:
            return Response({"code": "UNIDADE_OBRIGATORIA"}, status=400)
        return Response(montar_matriz_competencias(unidade_id=unidade_id, convenio=convenio))
```

- A `@action` de `detail=False` é registrada automaticamente pelo `DefaultRouter` do `PagamentoViewSet`; nenhuma mudança em `urls.py` é obrigatória, apenas a confirmação da rota `matriz-competencias/`.
- Serializer: resposta é lista plana de dicts (agregação); não requer `ModelSerializer`.

### Configuração

- `CONVENIO_PADRAO_SERRAM` (env / settings) = `"serpram"` (default). Usado por `convenio_padrao_serpram()` quando `?convenio` ausente (RN-017-05).

### Migração

- Nenhuma migração estrutural: competência é derivada via `ExtractYear/ExtractMonth` sobre `data_atendimento` já existente. Índice `(unidade, convenio, data_atendimento)` já existe.

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `test_matriz_competencias.py` | Ordem contínua crescente (01/2026, 02/2026); volume faturado=pago; glosas qtd/valor; isolamento por convênio e unidade; `400` sem `unidade_id` |

---

## Estimativa de Esforço

| Fase | Esforço |
|------|---------|
| Serviço `matriz_competencias.py` | 0.5 dia |
| Endpoint + configuração env | 0.5 dia |
| Testes | 0.5 dia |
| **Total** | **~1.5 dias** |

---

## Status: 📋 **Planejado — Aguardando Priorização**