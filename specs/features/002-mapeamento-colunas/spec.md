# Feature 002: Perfis de Mapeamento de Colunas

> **Status:** Concluída (Fechada em 2026-12-18).

## Contexto e Objetivo

Permitir que usuários configurem e salvem perfis de mapeamento de colunas (coluna do arquivo → campo do sistema) por combinação **unidade + convênio + tipo de arquivo**, eliminando a necessidade de remapear a cada importação.

> **Princípio:** "Cada convênio tem layout diferente" — mapeamento salvo e reutilizado, com detecção automática na primeira vez.

---

## Usuários e Permissões

| Perfil | Permissão |
|--------|-----------|
| **Administrador** | CRUD completo, ver todos os mapeamentos |
| **Faturamento/Glosa** | CRUD nos mapeamentos das suas unidades |
| **Consulta** | Apenas visualizar |

---

## Regras de Negócio

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-001** | **Um mapeamento ativo por combinação** | Unique constraint: (unidade, convenio, tipo_arquivo, ativo=True) |
| **RN-002** | **Ativação desativa anterior** | Ao criar/ativar um mapeamento, o anterior para mesma combinação torna-se inativo |
| **RN-003** | **Detecção automática na primeira importação** | Se não existe mapeamento ativo, sistema detecta por similaridade de nomes e sugere ao usuário |
| **RN-004** | **Confirmação obrigatória** | Mapeamento detectado automaticamente só é salvo após confirmação do usuário |
| **RN-005** | **Colunas não mapeadas vão para dados_brutos** | JSONB preserva tudo que não foi mapeado (CONST-015) |
| **RN-006** | **Validação de campos obrigatórios** | Mapeamento deve cobrir: conta, senha, codigo_item, descricao, valor_total |
| **RN-007** | **Versões de mapeamento** | Histórico via django-simple-history (já no modelo) |
| **RN-008** | **Mapeamento por convênio opcional** | Se convênio=null, serve como fallback para qualquer convênio da unidade |

---

## Fluxo Principal

```mermaid
sequenceDiagram
    actor User
    participant API
    participant DB
    
    User->>API: POST /importacoes/upload/ (file, unidade_id, convenio_id?)
    API->>DB: Busca MapeamentoColuna ativo (unidade, convenio, tipo=xlsx)
    alt Mapeamento existe
        API->>API: Usa mapeamento salvo
    else Mapeamento não existe
        API->>API: Detecta automaticamente (similaridade nomes)
        API-->>User: Retorna sugestão de mapeamento
        User->>API: Confirma/ajusta + POST /mapeamentos/
        API->>DB: Salva MapeamentoColuna (ativo=True)
    end
    API->>Celery: processar_xlsx(importacao_id)
```

---

## API Endpoints

| Método | Endpoint | Descrição |
|------|----------|-----------|
| GET | `/api/v1/importacoes/mapeamentos/` | Lista com filtros (unidade, convenio, tipo, ativo) |
| POST | `/api/v1/importacoes/mapeamentos/` | Cria novo (desativa anterior automaticamente) |
| GET | `/api/v1/importacoes/mapeamentos/{id}/` | Detalhe |
| PATCH | `/api/v1/importacoes/mapeamentos/{id}/` | Atualiza (se ativar, desativa anterior) |
| DELETE | `/api/v1/importacoes/mapeamentos/{id}/` | Soft delete (ativo=False) |
| GET | `/api/v1/importacoes/mapeamentos/detectar/` | Detecta mapeamento automático (para UI de confirmação) |

---

## Modelo de Dados (já implementado)

```python
class MapeamentoColuna(models.Model):
    id = UUIDField(primary_key=True)
    unidade = FK(Unidade)
    convenio = FK(Convenio, null=True, blank=True)
    tipo_arquivo = CharField(choices=[('xlsx','XLSX'),('xml','XML')])
    nome = CharField(max_length=100)
    ativo = BooleanField(default=True)
    mapeamento = JSONField()  # {"coluna_arquivo": "campo_sistema", ...}
    criado_em, atualizado_em
    history = HistoricalRecords()

    class Meta:
        constraints = [
            UniqueConstraint(
                fields=['unidade','convenio','tipo_arquivo','ativo'],
                condition=Q(ativo=True),
                name='unique_ativo_por_unidade_convenio_tipo'
            )
        ]
```

---

## Critérios de Aceite

| # | Cenário | Critério |
|---|---------|----------|
| **AC-001** | **Criar mapeamento** | POST cria mapeamento, anterior desativado automaticamente |
| **AC-002** | **Um ativo por combinação** | Tentar criar 2º ativo para mesma (unidade, convenio, tipo) falha ou desativa anterior |
| **AC-003** | **Detecção automática** | GET /detectar/ retorna sugestão com score por campo |
| **AC-004** | **Confirmação salva** | POST com confirmação salva mapeamento ativo |
| **AC-005** | **Fallback sem convênio** | Mapeamento com convenio=null serve como fallback |
| **AC-006** | **Validação campos obrigatórios** | Erro se mapeamento não cobre conta, senha, codigo_item, descricao, valor_total |
| **AC-007** | **Listagem com filtros** | GET suporta ?unidade=&convenio=&tipo=&ativo= |
| **AC-007** | **Soft delete** | DELETE marca ativo=False, não remove |

---

## Dados de Teste

| Arquivo | Descrição |
|---------|-----------|
| `auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx` | 491 linhas, 21 colunas, Palmas Medical |

---

## Fora de Escopo

- Interface de arrastar-e-soltar para mapeamento (frontend posterior)
- Versionamento semântico de mapeamentos (apenas histórico simples)
- Mapeamento para XML (Feature 006)

---

## Perguntas em Aberto

1. **Interface de confirmação**: Como o frontend vai exibir a sugestão de mapeamento detectado? (tabela lado a lado? modal?)
2. **Score mínimo**: Qual score de similaridade mínimo para sugerir mapeamento automático? (sugestão: 0.7)
3. **Mapeamento compartilhado**: Unidades podem compartilhar mapeamentos? (por enquanto: não, cada unidade tem o seu)