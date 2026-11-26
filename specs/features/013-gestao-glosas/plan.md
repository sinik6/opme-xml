# Feature 013: Gestão de Glosas — Plano Técnico

## Visão Geral

Implementar a aba Gestão de Glosas: KPIs macro minimalistas + drill-down de Pareto por código/motivo + listagem vinculada de contas por causa-raiz.

---

## Arquitetura

### Serviço (apps/glosas/services/gestao_pareto.py)

Ver `spec.md` para o código de `kpis_gestao()`, `pareto_motivos()` e `contas_por_motivo()`.

### Endpoints (apps/glosas/views.py, urls.py)

```python
class GestaoGlosaViewSet(ReadOnlyModelViewSet):
    serializer_class = GestaoGlosaSerializer
    permission_classes = [IsActiveAuthenticated]

    def get_queryset(self):
        unidade_id = self.request.query_params.get('unidade_id')
        qs = Glosa.objects.filter(item__conta__unidade_id=unidade_id)
        comp = self.request.query_params.get('competencia')
        if comp:
            c = normalizar_competencia(comp)
            qs = qs.filter(data_glosa__range=(c.inicio, c.fim))
        return qs.select_related('item', 'item__conta')

    @action(detail=False, methods=['get'], url_path='gestao')
    def gestao(self, request):
        return Response(kpis_gestao(self.get_queryset()))

    @action(detail=False, methods=['get'], url_path='gestao/pareto')
    def pareto(self, request):
        return Response(list(pareto_motivos(self.get_queryset())))

    @action(detail=False, methods=['get'], url_path=r'gestao/pareto/(?P<codigo>[^/.]+)/contas')
    def contas_por_motivo(self, request, codigo=None):
        qs = contas_por_motivo(codigo, request.query_params.get('unidade_id'))
        page = self.paginate_queryset(qs)
        return self.get_paginated_response(self.get_serializer(page, many=True).data)
```

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `test_gestao_pareto.py` | KPIs macro; ordenação por impacto; representatividade %; índice de recuperabilidade; listagem vinculada; isolamento por hospital |

---

## Estimativa de Esforço

| Fase | Esforço |
|------|---------|
| Serviço | 0.5 dia |
| Endpoints | 0.5 dia |
| Testes | 0.5 dia |
| **Total** | **~1.5 dias** |

---

## Status: 📋 **Planejado — Aguardando Priorização**