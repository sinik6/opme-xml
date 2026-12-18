# Feature 017: Pagamentos — Matriz de Competências (Escopo Convênio Único Servir)

> **Base:** `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` (SPEC-011, §2.3/§3.2/§4 INV-01 a INV-06, §6, §7 AC-04 a AC-09 e AC-21).
> **Escopo simplificado:** sem conciliação bancária nem controle de recebíveis complexo; operação inicial focada em **um único convênio (Servir)**.
> **Status:** Concluída / Substituída por `opme-xml-refactor-2026` (Fechada em 2026-12-18).

---

## Contexto e Objetivo

A aba **Pagamentos** precisa apresentar a **visão cronológica de referências** do hospital selecionado, consolidada dentro do convênio Servir: uma **linha do tempo / tabela sequencial das Competências/Referências** (Mês 1, Mês 2, Mês 3, ... em ordem contínua). Cada linha da matriz expõe exclusivamente:

- **identificação do Mês/Referência paga** (competência `MM/AAAA`);
- **quantidade/volume faturado** naquela referência;
- **quantidade/volume pago** naquela referência;
- **quantidade e valor de glosas** registradas naquela referência.

O objetivo é dar ao faturamento uma leitura rápida e sequencial do histórico de pagamentos por competência, sem os mecanismos complexos de conciliação bancária ou gestão de recebíveis.

> **Princípio:** "Código é texto" (CONST-004), "Decimal para dinheiro" (CONST-001), "Unidade sempre visível" (CONST-012), "Rastreabilidade total" (CONST-003), "Escopo único antes de generalizar" (YAGNI).

---

## Estado Atual

- `apps/pagamentos` já expõe `PagamentoViewSet` (`GET/POST/.../`) e `PrevisaoPagamentoViewSet`, com `_sincronizar_valor_pago_conta` persistindo `conta.valor_pago` via `Sum`.
- `Pagamento` (`apps/pagamentos/models.py`) possui: `conta` (FK `ContaMedica`), `data_pagamento` (DateField, `db_index`), `valor_pago` (Decimal 18,2), `referencia_lote` (CharField). Também existem `PrevisaoPagamento` e `VelocidadePagamentoOperadora`.
- `ContaMedica` (`apps/contas/models.py`) possui `valor_apresentado`, `valor_glosado`, `valor_recuperado`, `valor_pago`, `data_atendimento` (DateField) — **competência derivada de `data_atendimento`** — além de `unidade` e `convenio` (FKs).
- **Não existe** agregação por competência (matriz cronológica), nem regra de convênio único aplicada como filtro de apresentação.

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-017-01** | **Competência derivada** | Competência da referência = mês/ano de `ContaMedica.data_atendimento`. Ausência de `data_atendimento` → linha "Sem Referência" ou excluída conforme política de exibição; nunca falha a matriz. |
| **RN-017-02** | **Matriz cronológica contínua** | A matriz ordena as competências em sequência contínua e crescente (Mês 1, Mês 2, Mês 3, ...). Não há lacunas de ordenação; referências consolidadas dentro do convênio único Servir. |
| **RN-017-03** | **Volume faturado = volume pago** | No escopo Servir (demonstrativos já processados/pagos), `volume_faturado` e `volume_pago` refletem a quantidade de contas naquela competência; `valor` de pagamento vem de `Pagamento.valor_pago`. Sem conciliação de diferenças. |
| **RN-017-04** | **Glosas por referência** | `qtd_glosas` e `valor_glosas` somam, por competência, as contas glosadas (`valor_glosado > 0`) e o respectivo `valor_glosado`. |
| **RN-017-05** | **Escopo convênio único** | O escopo único Servir é **regra de apresentação/filtragem, não novo modelo**. Aplica-se `Convenio` padrão Servir como constante, configurável via `CONVENIO_PADRAO_SERVIR` (env). Isolamento por `unidade_id` obrigatório. |

---

## Arquitetura Técnica

### Serviço novo (apps/pagamentos/services/matriz_competencias.py)

```python
# apps/pagamentos/services/matriz_competencias.py
from datetime import date
from decimal import Decimal

from django.conf import settings
from django.db.models import Count, Q, Sum

from apps.contas.models import ContaMedica
from apps.pagamentos.models import Pagamento


def convenio_padrao_serpram() -> str:
    """Constante do convênio padrão Servir, configurável por env (RN-017-05)."""
    return getattr(settings, "CONVENIO_PADRAO_SERVIR", "serpram")


def montar_matriz_competencias(*, unidade_id, convenio=None) -> list[dict]:
    """
    Matriz cronológica de referências consolidadas dentro do convênio único Servir.
    Agrupa por competência (mês/ano derivado de ContaMedica.data_atendimento — RN-017-01),
    em ordem contínua e crescente (RN-017-02). Volume faturado = volume pago (RN-017-03);
    glosas somam qtd/valor (RN-017-04). Sem conciliação/recebíveis complexos.
    """
    convenio = convenio or convenio_padrao_serpram()

    contas = ContaMedica.objects.filter(
        unidade_id=unidade_id,
        convenio__slug=convenio,          # filtro de apresentação (RN-017-05)
        data_atendimento__isnull=False,
    )

    por_competencia = (
        contas.annotate(ano=ExtractYear("data_atendimento"), mes=ExtractMonth("data_atendimento"))
        .values("ano", "mes")
        .annotate(
            volume_faturado=Count("id"),                       # contas na referência
            volume_pago=Count("id"),                           # escopo pago (RN-017-03)
            qtd_glosas=Count("id", filter=Q(valor_glosado__gt=Decimal("0.00"))),
            valor_glosas=Sum("valor_glosado"),
        )
        .order_by("ano", "mes")                                # ordem contínua (RN-017-02)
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

> Uso de `ExtractYear`/`ExtractMonth` (django.db.models.functions) para derivar a competência sem migração; todos os valores monetários em `Decimal` (CONST-001).

### Endpoint (apps/pagamentos/views.py, urls.py)

| Método | Path | Propósito |
|--------|------|-----------|
| `GET` | `/api/v1/pagamentos/matriz-competencias/?convenio=serpram&unidade_id=<uuid>` | Retorna a matriz cronológica `[{competencia, volume_faturado, volume_pago, qtd_glosas, valor_glosas}]`, ordenada por mês/ano. |

```python
# apps/pagamentos/views.py
from apps.pagamentos.services.matriz_competencias import montar_matriz_competencias

class PagamentoViewSet(viewsets.ModelViewSet):
    # ... existente ...

    @action(detail=False, methods=["get"], url_path="matriz-competencias")
    def matriz_competencias(self, request):
        unidade_id = request.query_params.get("unidade_id") \
            or getattr(request, "unidade_id_ativa", None)
        convenio = request.query_params.get("convenio")  # default Servir via env (RN-017-05)
        if not unidade_id:
            return Response({"code": "UNIDADE_OBRIGATORIA"}, status=400)
        return Response(montar_matriz_competencias(unidade_id=unidade_id, convenio=convenio))
```

- Registro da rota em `urls.py`: adicionar a action `matriz-competencias` ao router do `PagamentoViewSet` (rota de detail=False já registrada automaticamente pelo `@action`).

### Permissões

- `IsAuthenticated` + `IsFaturamentoOuAdminOrReadOnly` (GET é leitura; acesso pleno operacional — Feature 015).
- `unidade_id` obrigatório (CONST-012); queryset filtrado pelo hospital ativo (`RN-017-05`).
- Convenio default Servir via `settings.CONVENIO_PADRAO_SERVIR` (`RN-017-05`).

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-017-01** | Contas em `01/2026` (fev em `02/2026`) pagas no convênio Servir de uma unidade | Matriz retorna 2 linhas `01/2026` e `02/2026`, em ordem contínua crescente, com `volume_faturado`/`volume_pago` e glosas corretos (RN-017-01/02/03/04). |
| **AC-017-02** | Requisição sem `unidade_id` | `GET /pagamentos/matriz-competencias/` → `400 UNIDADE_OBRIGATORIA` (RN-017-05). |
| **AC-017-03** | Contas de outro convênio / outra unidade no mesmo mês | Não aparecem na matriz Servir da unidade selecionada (isolamento por convênio e unidade — RN-017-05). |
| **AC-017-04** | Conta com `valor_glosado > 0` | `qtd_glosas` conta essa referência e `valor_glosas` soma seu `valor_glosado` (RN-017-04). |

---

## Fora de Escopo

- Conciliação bancária.
- Controle de recebíveis complexo (faturas, duplicatas, amortizações).
- Múltiplos convênios simultâneos (opera-se Servir único por ora; convênio default configurável por env, não novo modelo).

---

## Dependências

| Dependência | Tipo | Uso |
|-------------|------|-----|
| Feature 015 (multi-tenancy owner) | backend | `unidade_id` ativo / isolamento por hospital |
| `apps/pagamentos` existente | backend | `Pagamento`, `PrevisaoPagamento`, `VelocidadePagamentoOperadora` |
| `apps/contas` existente | backend | `ContaMedica` (competência derivada de `data_atendimento`) |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Serviço (matriz competências) | 1 | 0.5 dia |
| Endpoint + rota | 1 | 0.5 dia |
| Testes TDD | 2 | 0.5 dia |
| **Total** | **4** | **~1.5 dias** |

---

## Próximos Passos (Quando Ativar)

1. Criar branch `feature/017-pagamentos-serpram`.
2. Implementar `matriz_competencias.py` (serviço).
3. Expor `GET /pagamentos/matriz-competencias/` e configurar `CONVENIO_PADRAO_SERVIR`.
4. Testes TDD (AC-017-01 a AC-017-04).
5. Integração frontend (linha do tempo da Matriz de Competências).