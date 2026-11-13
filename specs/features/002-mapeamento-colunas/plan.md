# Feature 002: Mapeamento de Colunas — Plano Técnico

## Visão Geral

Implementar CRUD de mapeamentos de colunas + endpoint de detecção automática. Backend (já tem modelo/serializer/viewset) precisa de ajustes finos + endpoint `/detectar/`. Frontend: tela de listagem + modal de confirmação de mapeamento detectado.

---

## Backend — Ajustes Necessários

### 1. Serializer — Validação de campos obrigatórios

**Arquivo:** `backend/apps/importacao/serializers.py`

Adicionar validação no `MapeamentoColunaSerializer`:

```python
def validate_mapeamento(self, value):
    """Garante que campos obrigatórios estão mapeados."""
    campos_obrigatorios = ['conta', 'senha', 'codigo_item', 'descricao', 'valor_total']
    mapeados = set(value.values())
    faltando = [c for c in campos_obrigatorios if c not in mapeados]
    if faltando:
        raise serializers.ValidationError(
            f"Mapeamento deve incluir campos obrigatórios: {', '.join(faltando)}"
        )
    return value
```

### 2. ViewSet — Desativar anterior ao ativar

**Arquivo:** `backend/apps/importacao/views.py` — `MapeamentoColunaViewSet`

```python
def perform_create(self, serializer):
    # Desativa mapeamentos anteriores para mesma combinação
    MapeamentoColuna.objects.filter(
        unidade=serializer.validated_data['unidade'],
        convenio=serializer.validated_data.get('convenio'),
        tipo_arquivo=serializer.validated_data['tipo_arquivo'],
        ativo=True
    ).update(ativo=False)
    serializer.save()

def perform_update(self, serializer):
    if serializer.validated_data.get('ativo') and not self.get_object().ativo:
        # Se está ativando, desativa outros
        MapeamentoColuna.objects.filter(
            unidade=serializer.instance.unidade,
            convenio=serializer.instance.convenio,
            tipo_arquivo=serializer.instance.tipo_arquivo,
            ativo=True
        ).exclude(pk=serializer.instance.pk).update(ativo=False)
    serializer.save()
```

### 3. Novo Endpoint — Detecção Automática

**Arquivo:** `backend/apps/importacao/views.py` — Novo método no `MapeamentoColunaViewSet`

```python
@action(detail=False, methods=['post'], url_path='detectar')
def detectar(self, request):
    """
    Recebe headers do arquivo e retorna sugestão de mapeamento.
    Body: {"headers": ["Conta", "Senha", "Código Item", ...], "tipo_arquivo": "xlsx"}
    """
    headers = request.data.get('headers', [])
    tipo = request.data.get('tipo_arquivo', 'xlsx')
    unidade_id = request.data.get('unidade_id')
    
    # Busca mapeamento existente
    if unidade_id:
        from apps.unidades.models import Unidade
        unidade = Unidade.objects.get(id=unidade_id)
        mapeamento_existente = MapeamentoColuna.objects.filter(
            unidade=unidade, tipo_arquivo=tipo, ativo=True
        ).first()
        if mapeamento_existente:
            return Response({
                'existe': True,
                'mapeamento': mapeamento_existente.mapeamento,
                'nome': mapeamento_existente.nome
            })
    
    # Detecta automaticamente
    from apps.importacao.parsers.xlsx_parser import XLSXParser
    parser = XLSXParser(None)  # Parser temporário só para detectar
    parser.headers_detectados = headers
    mapeamento = parser._detectar_mapeamento_automatico()
    
    # Calcula score de confiança
    score = len(mapeamento) / max(len(headers), 1)
    
    return Response({
        'existe': False,
        'mapeamento_sugerido': mapeamento,
        'score': round(score, 2),
        'headers_nao_mapeados': [h for h in headers if h not in mapeamento]
    })
```

### 4. URL — Adicionar rota

**Arquivo:** `backend/apps/importacao/urls.py`

```python
router.register(r'mapeamentos', MapeamentoColunaViewSet, basename='mapeamento')
# Já existe, só adicionar no router
```

---

## Frontend — Telas

### 1. Lista de Mapeamentos (`features/importacao/tela_mapeamentos_lista.dart`)

- Tabela paginada com filtros: Unidade, Convênio, Tipo, Status
- Colunas: Nome, Unidade, Convênio, Tipo, Status, Ações
- Botão "Novo Mapeamento" → abre modal

### 2. Modal Novo/Editar Mapeamento (`features/importacao/modal_mapeamento.dart`)

- Dropdown Unidade (obrigatório)
- Dropdown Convênio (opcional)
- Dropdown Tipo (XLSX/XML)
- Nome do mapeamento
- Tabela de mapeamento: Coluna Arquivo ↔ Campo Sistema (com dropdown de campos disponíveis)
- Botão "Detectar Automaticamente" → chama `/detectar/`
- Switch "Ativo" (ao ativar, avisa que desativará anterior)

### 3. Modal Confirmação Detecção (`features/importacao/modal_confirmar_mapeamento.dart`)

- Recebe sugestão do `/detectar/`
- Tabela lado a lado: Header do Arquivo ↔ Campo Sugerido (com score)
- Permite editar sugestões antes de confirmar
- Botão "Confirmar e Salvar" → POST `/mapeamentos/`

---

## Tasks

| # | Task | Descrição | Critério |
|---|------|-----------|----------|
| **T001** | Validação serializer | `validate_mapeamento` no serializer | Erro se faltar campo obrigatório |
| **T002** | Desativar anterior | `perform_create`/`perform_update` no ViewSet | Anterior desativado ao ativar novo |
| **T003** | Endpoint /detectar/ | Nova action no ViewSet | Retorna mapeamento sugerido + score |
| **T004** | Validação campos obrigatórios | No serializer e no detectar | Erro se faltar conta/senha/codigo/desc/valor |
| **T005** | Fallback convenio=null | Busca mapeamento sem convênio | Fallback funciona |
| **T006** | Tela lista mapeamentos | Flutter: tabela + filtros | CRUD visual funciona |
| **T007** | Modal novo/editar | Form + tabela mapeamento | Salva/edita mapeamento |
| **T008** | Modal detectar/confirmar | Chama /detectar/, mostra sugestão | Confirmação salva mapeamento |
| **T009** | Testes | Pytest + Flutter test | AC-001 a AC-007 passando |

---

## Estimativa

| Fase | Tasks | Estimativa |
|------|-------|------------|
| Backend ajustes | 4 | 1 dia |
| Endpoint /detectar/ | 1 | 0.5 dia |
| Frontend telas | 3 | 1.5 dias |
| Testes | 1 | 0.5 dia |
| **Total** | **9** | **~3.5 dias** |

---

## Dependências

- Feature 001 concluída (parser XLSX funcionando)
- Modelos/Serializers/ViewSets já criados na Feature 001
- `XLSXParser._detectar_mapeamento_automatico()` já implementado