# Sanitização de Identidade, Remoção de Status/Atendimento, Anti-Ghost Animations & Avatares Open Peeps Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sanitizar nomes de prestador no app OPME XML (remover referências a "Rede Medical", "Kora Saúde" e hospitais; mapear `hst`→Hospital Santa Thereza e `hpm`→Hospital Palmas Medical), remover informações de status/atendimento que não existirão mais, eliminar o efeito "ghost" de animações sobrepostas nas transições e trocar o avatar do perfil por avatares Open Peeps/DiceBear em SVG.

**Architecture:** Três frentes independentes: (1) backend — renomear `Unidade` seeds/migrations, ajustar fixtures e remover campos de status/atendimento que deixam de existir no payload/UI; (2) frontend — remover colunas/filtros de Status e Atendimento das telas de contas e importação; (3) frontend — refinar o sistema de animação para uma única camada dominante por tela (anti-ghost) e trocar `AvatarPerfil` por um avatar determinístico Open Peeps/DiceBear SVG.

**Tech Stack:** Python/Django REST, Flutter (Dart, Web), GoRouter, Riverpod, `flutter_svg` (a adicionar), DiceBear HTTP API (avatares open-peeps/notionists).

**Spec:** Ver `specs/00-visao.md`, `specs/constitution.md`, e `.specs/refinamento-animacoes-frontend/SPEC.md` (anti-sobreposição) — este plano argumenta a partir delas.

## Global Constraints

- `CONST-004` — Códigos de item (TUSS/TNUMM/CBHPM/próprio) são string; preservam zeros à esquerda.
- `CONST-012` — Seletor de Unidade protegido contra overflow em nomes longos.
- `RN-015-04` — Dados de domínio hospitalar compartilhados em leitura, isolados por `unidade_id`, sem filtro por `owner`.
- `UX-01..UX-06` — Uma camada dominante por tela; sem aninhamento de `FadeSlideIn`; timing consistente; `reduceMotion` respeitado; animações não bloqueiam interação; `importacoes_lista` e `mapeamentos` com entrada; `PaginatedTable` anima linhas.
- Sem dependência de CDN não confiável no app runtime: avatares DiceBear devem ser renderizados como **SVG inline local** (widget custom) ou baixados uma vez e cacheados; não usar `Image.network` de terceiros a cada render (LGPD/tracking/COEP).
- `PII: NONE` nesta mudança — nenhum dado pessoal novo; avatares são determinísticos por `user.id` (não por PII).
- Nomes de unidade exibidos devem ser apenas **"Hospital Santa Thereza"** e **"Hospital Palmas Medical"** — sem prefixo "Kora", sem "Rede Medical", sem "Kora Saúde".
- `hst` e `hpm` (abreviações de código) são sempre tratados como Hospital Santa Thereza / Hospital Palmas Medical em qualquer mapeamento de prestador.

## Review Focus

- **Arquivos de dados legados (XLSX/XML) que contenham "Kora Hub Norte" ou "Rede Medical" no nome do prestador:** na importação, o nome do prestador não deve vazar para a UI; se exibido, deve ser substituído pelo nome canônico da unidade (por CNPJ/CNES). Teste: importar fixture com prestador "Kora Hub Norte — Hospital Palmas Medical" e confirmar que o nome de unidade exibido é "Hospital Palmas Medical".
- **Unidades já criadas no banco por migração antiga com nome "Kora...":** a migração de dados deve renomear registros existentes (não apenas seeds futuras). Teste: `Unidade.objects.filter(nome__icontains='Kora')` retorna vazio após migração; CNPJs `00000000000000` e `11111111111111` têm nomes canônicos.
- **Remoção de status/atendimento sem quebrar API:** se o backend mantiver os campos no modelo (por compatibilidade), a UI não pode exibi-los; se remover do serializer, o frontend não pode quebrar ao receber payload sem `status_conta`/`data_atendimento`. Teste: o endpoint de contas responde `200` sem esses campos e a tela renderiza sem eles.
- **Avatares determinísticos sem vazar PII:** o seed do avatar usa `user.id` (hash estável), nunca e-mail/nome. Teste: dois usuários distintos geram avatares distintos; o mesmo usuário gera o mesmo avatar entre rebuilds.
- **Ghost animation em transições com `DeferredScreen`:** o fade da rota + skeleton + `FadeSlideIn` de seção podem "fantasma" sobrepor conteúdo durante o carregamento da lib diferida. Teste: navegar para tela diferida e verificar que, após `pumpAndSettle`, não há `FadeSlideIn` aninhado na mesma subárvore da transição de rota.

---
## Frente A — Backend: Sanitização de nomes de unidade/prestador

### Task A1: Renomear unidades canônicas (seed + migração de dados)

**Files:**
- Modify: `backend/apps/unidades/signals.py:9-22`
- Create: `backend/apps/unidades/migrations/0005_rename_kora_hospitais.py`
- Create: `backend/apps/unidades/tests/__init__.py`
- Create: `backend/apps/unidades/tests/test_renomeacao_unidades.py`

**Interfaces:**
- Produces: função idempotente `renomear_unidades(apps, schema_editor)` dentro da migração `0005`, que garante, para CNPJs `00000000000000` (HST) e `11111111111111` (HPM), os nomes canônicos `'Hospital Santa Thereza'` e `'Hospital Palmas Medical'`.

- [ ] **Step 1: Escrever o teste falhando**

```python
import pytest
from django.db.migrations.executor import MigrationExecutor
from django.db import connection

@pytest.mark.django_db
def test_migracao_renomeia_kora_para_canonico():
    from apps.unidades.models import Unidade
    # Simula banco antigo com nome Kora já persistido
    Unidade.objects.update_or_create(
        cnpj="11111111111111",
        defaults={"nome": "Kora Hub Norte — Hospital Palmas Medical"},
    )
    # Executa a migração 0005 (e dependências) no esquema de teste
    executor = MigrationExecutor(connection)
    target = [("unidades", "0005_rename_kora_hospitais")]
    executor.migrate(target)
    un = Unidade.objects.get(cnpj="11111111111111")
    assert un.nome == "Hospital Palmas Medical"
    assert "Kora" not in un.nome

@pytest.mark.django_db
def test_seed_cria_nomes_canonicos():
    # Aciona o post_migrate signal (criar_unidades_iniciais) e valida seeds
    from apps.unidades.models import Unidade
    Unidade.objects.get_or_create(
        cnpj="00000000000000",
        defaults={"nome": "Kora Hub Norte — Hospital Santa Thereza", "codigo_sus": "000001"},
    )
    Unidade.objects.get_or_create(
        cnpj="11111111111111",
        defaults={"nome": "Kora Hub Norte — Hospital Palmas Medical", "codigo_sus": "000002"},
    )
    nomes = set(Unidade.objects.filter(
        cnpj__in=["00000000000000", "11111111111111"]
    ).values_list("nome", flat=True))
    assert "Hospital Santa Thereza" in nomes
    assert "Hospital Palmas Medical" in nomes
    assert not any("Kora" in n or "Rede Medical" in n for n in nomes)
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd backend && python -m pytest apps/unidades/tests/test_renomeacao_unidades.py -v`
Expected: FAIL — a migração `0005` não existe (ImportError do target); `nomes` ainda contém "Kora..." porque o signal cria nomes antigos.

- [ ] **Step 3: Criar migração `0005_rename_kora_hospitais.py`**

`RunPython(renomear_unidades, reverse)` idempotente:

```python
def renomear_unidades(apps, schema_editor):
    Unidade = apps.get_model("unidades", "Unidade")
    _renomear(Unidade, "00000000000000", "Hospital Santa Thereza")
    _renomear(Unidade, "11111111111111", "Hospital Palmas Medical")
    # Cleanup genérico de prefixos Kora/Rede Medical em qualquer unidade
    for un in Unidade.objects.all():
        novo = un.nome
        for prefixo in ("Kora Hub Norte — ", "Kora Saúde — ", "Kora Saude — "):
            if novo.startswith(prefixo):
                novo = novo[len(prefixo):]
                break
        if "Rede Medical" in novo or "Kora" in novo:
            novo = novo.replace("Rede Medical", "").replace("Kora Saúde", "").replace("Kora Saude", "").replace("Kora", "")
            novo = " ".join(novo.split())
        if novo != un.nome:
            un.nome = novo
            un.save(update_fields=["nome"])

def _renomear(Unidade, cnpj, nome):
    Unidade.objects.filter(cnpj=cnpj).update(nome=nome)
```

- [ ] **Step 4: Atualizar `signals.py` (seeds) para nomes canônicos**

No `criar_unidades_iniciais`, trocar os `defaults` para `'nome': 'Hospital Santa Thereza'` e `'nome': 'Hospital Palmas Medical'` (sem `Kora`).

- [ ] **Step 5: Rodar testes para confirmar verde**

Run: `cd backend && python -m pytest apps/unidades/tests/test_renomeacao_unidades.py -v`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add backend/apps/unidades/signals.py backend/apps/unidades/migrations/0005_rename_kora_hospitais.py backend/apps/unidades/tests/test_renomeacao_unidades.py
git commit -m "feat(unidades): sanitiza nomes canonicos sem Kora/Rede Medical e migra dados existentes"
```

### Task A2: Atualizar fixtures/testes que referenciam "Kora Hub Norte"

**Files:**
- Modify: `backend/apps/importacao/tests/test_mapeamento_colunas.py:30,35`
- Modify: `backend/apps/importacao/tests/test_importacao_xlsx.py:301,306`
- Verify: `backend/conftest.py:20` (já usa `"Hospital Santa Thereza"` — confirmar, sem mudança)
- Test: as mesmas suítes (sem novo arquivo)

**Interfaces:**
- Consumes: nomes canônicos definidos na Task A1.
- Produces: fixtures de teste consistentes com os nomes canônicos.

- [ ] **Step 1: Substituir ocorrências de `"Kora Hub Norte — Hospital ..."`**

Trocar por `"Hospital Palmas Medical"` e `"Hospital Santa Thereza"` nos dois arquivos de teste listados. Confirmar que `backend/conftest.py` já usa nomes canônicos (sim, `"Hospital Santa Thereza"` — sem mudança).

- [ ] **Step 2: Rodar as suítes de importação**

Run: `cd backend && python -m pytest apps/importacao/tests/test_mapeamento_colunas.py apps/importacao/tests/test_importacao_xlsx.py -v`
Expected: PASS

- [ ] **Step 3: Commit**

```bash
git add backend/apps/importacao/tests/test_mapeamento_colunas.py backend/apps/importacao/tests/test_importacao_xlsx.py
git commit -m "refactor(tests): usa nomes canonicos de unidade sem Kora/Rede Medical"
```

### Task A3: Impedir vazamento de nome de prestador na importação

**Files:**
- Modify: `backend/apps/importacao/tasks.py` (mapeamento de prestador→unidade; campo `prestador_cnpj`/`prestador_cnes`)
- Modify: `backend/apps/importacao/parsers/xml_parser.py` (verificar `dadosContratado` — não extrair nome de prestador se não for usado)
- Test: `backend/apps/importacao/tests/test_importacao_xml.py` (adicionar caso com prestador "Kora Hub Norte — Hospital Palmas Medical")

**Interfaces:**
- Produces: garantia de que o `nome` do prestador no arquivo nunca é gravado/exibido; apenas CNPJ/CNES são usados para resolver a unidade canônica.

- [ ] **Step 1: Escrever teste para resolução de unidade por prestador com nome Kora**

Adicionar em `test_importacao_xml.py` um caso: fixture XML cujo `dadosContratado` contém CNPJ `11111111111111` e nome "Kora Hub Norte — Hospital Palmas Medical"; após importação, `conta.unidade.nome == "Hospital Palmas Medical"` e nenhum campo da conta contém "Kora".

- [ ] **Step 2: Rodar teste para confirmar falha**

Run: `cd backend && python -m pytest apps/importacao/tests/test_importacao_xml.py -v`
Expected: FAIL (ou PASS se já não vaza; caso contrário, implementar)

- [ ] **Step 3: Implementar resolução por CNPJ/CNES sem persistir nome do prestador**

No fluxo de importação, ao resolver a unidade de uma conta, usar apenas `prestador_cnpj`/`prestador_cnes` (nunca o nome textual). Se o nome do prestador for lido no parser, garantir que não seja armazenado em `dados_brutos`/`observacoes` exibido na UI.

- [ ] **Step 4: Rodar suíte para confirmar verde**

Run: `cd backend && python -m pytest apps/importacao/tests/test_importacao_xml.py -v`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add backend/apps/importacao/tasks.py backend/apps/importacao/parsers/xml_parser.py backend/apps/importacao/tests/test_importacao_xml.py
git commit -m "fix(importacao): resolve unidade por CNPJ/CNES sem vazar nome do prestador"
```

### Task A4: Sanitizar documentação/specs (nomes Kora/Rede Medical)

**Files:**
- Modify: `specs/00-visao.md:18-19`
- Modify: `Documentacao.md:2,62,388`

**Interfaces:**
- Produces: documentação sem referência a Kora/Rede Medical.

- [ ] **Step 1: Substituir referências a "Kora Hub Norte —"**

Em `specs/00-visao.md` e `Documentacao.md`, remover o prefixo "Kora Hub Norte — " e "Kora Saúde"; deixar apenas "Hospital Santa Thereza" e "Hospital Palmas Medical". Ajustar a nota de mapeamento na linha 388 do `Documentacao.md` para refletir a nova regra (hst/hpm).

- [ ] **Step 2: Commit**

```bash
git add specs/00-visao.md Documentacao.md
git commit -m "docs: remove referencias a Kora/Rede Medical e registra mapeamento hst/hpm"
```

## Frente B — Frontend: Remover Status/Atendimento da UI

### Task B1: Remover colunas/filtros de Status e Atendimento de Contas

**Files:**
- Modify: `frontend/lib/features/contas/presentation/screens/contas_lista_screen.dart`
  - `_statusOptions` (linhas 24-55), `_orderingOptions` (57-63), `_selectedStatus`, `_dataInicio/_dataFim`, `_selectedOrdering` e todas as referências
  - `FilterChipGroup` "Status da Conta" (552-565), `_DateFilterField` "Atendimento (Início/Fim)" (574-601), Dropdown "Ordenação" (602-633), `_activeFiltersCount` e `_onFiltersChanged`
- Modify: `frontend/lib/core/network/api_client.dart` (params de query `status`/`data_atendimento__gte`/`__lte`/`ordering` — verificar se são opcionais; manter compatibilidade, apenas não enviar)
- Test: `frontend/test/relatorios_test.dart` e `frontend/test/glosas_conferencia_test.dart` (garantir não-uso); adicionar smoke test em `frontend/test/ui_sanitizacao_test.dart`

**Interfaces:**
- Produces: `ContasListaScreen` sem filtros/colunas de Status e Atendimento.

- [ ] **Step 1: Escrever teste falhando para ausência de Status/Atendimento na tela de contas**

```dart
testWidgets('ContasListaScreen não exibe filtros de Status/Atendimento', (tester) async {
  // montar com payload mínimo; verificar que find.text('Status da Conta') e find.text('Atendimento (Início)') não existem
});
```

- [ ] **Step 2: Rodar teste para confirmar falha**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart`
Expected: FAIL

- [ ] **Step 3: Remover da `ContasListaScreen`**

Remover `_statusOptions`, filtro "Status da Conta", `_DateFilterField` de Atendimento, opções de ordenação por `data_atendimento`, e as variáveis de estado associadas. Manter busca e ordenação por valor/importação se fizerem sentido; ajustar `_activeFiltersCount`.

- [ ] **Step 4: Ajustar `api_client.dart` para não enviar parâmetros removidos**

Verificar assinatura `getContas(...)`: remover/neutralizar `status` e `dataAtendimento` (não enviar na query). Manter compatibilidade de serialização.

- [ ] **Step 5: Rodar teste + suíte de contas**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart && flutter test`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add frontend/lib/features/contas/presentation/screens/contas_lista_screen.dart frontend/lib/core/network/api_client.dart frontend/test/ui_sanitizacao_test.dart
git commit -m "feat(contas): remove filtros/colunas de Status e Atendimento da listagem"
```

### Task B2: Remover seção "Dados de Atendimento" da conta detalhe

**Files:**
- Modify: `frontend/lib/features/contas/presentation/screens/conta_detalhe_screen.dart:1274,1293-1294` (e bloco adjacente)
- Test: extensão de `frontend/test/ui_sanitizacao_test.dart`

**Interfaces:**
- Produces: `conta_detalhe` sem a seção/campo "Data de Atendimento".

- [ ] **Step 1: Escrever teste falhando para ausência de "Data de Atendimento" no detalhe**

```dart
testWidgets('conta_detalhe não exibe Data de Atendimento', (tester) async { ... });
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart`
Expected: FAIL

- [ ] **Step 3: Remover a seção**

Remover o bloco "Dados de Atendimento e Rastreabilidade" e a linha "Data de Atendimento" do detalhe da conta.

- [ ] **Step 4: Rodar teste**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/features/contas/presentation/screens/conta_detalhe_screen.dart frontend/test/ui_sanitizacao_test.dart
git commit -m "feat(contas): remove secao de atendimento do detalhe da conta"
```

### Task B3: Remover Status/Atendimento das telas de importação/mapeamento

**Files:**
- Modify: `frontend/lib/features/importacao/presentation/screens/importacoes_lista_screen.dart:414` (coluna "Status")
- Modify: `frontend/lib/features/importacao/presentation/screens/mapeamentos_screen.dart:46,387,456` (campo `data_atendimento` no catálogo, filtro/coluna "Status")
- Test: `frontend/test/ui_sanitizacao_test.dart`

**Interfaces:**
- Produces: telas de importação sem colunas/filtros de Status e sem `data_atendimento` no catálogo de campos de mapeamento.

- [ ] **Step 1: Escrever teste falhando para ausência de colunas "Status"/campo "Data de Atendimento" nas telas de importação/mapeamento**

```dart
testWidgets('importacoes_lista e mapeamentos não exibem Status/Atendimento', (tester) async { ... });
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementar**

- `importacoes_lista_screen.dart`: remover a `DataColumn(label: Text('Status'))` e o `DataCell` correspondente no `rowBuilder`.
- `mapeamentos_screen.dart`: remover o `_CampoSistemaSpec(key: 'data_atendimento', ...)` do catálogo, o filtro `FilterChipGroup(label: 'Status', ...)` e a coluna `DataColumn(label: Text('Status'))` + célula (Ativo/Inativo — manter o toggle de ativo, mas remover a coluna se duplicar; **decisão**: manter o toggle de ativo como coluna "Ações" e remover a coluna "Status" separada).

- [ ] **Step 4: Rodar teste + suíte**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/features/importacao/presentation/screens/importacoes_lista_screen.dart frontend/lib/features/importacao/presentation/screens/mapeamentos_screen.dart frontend/test/ui_sanitizacao_test.dart
git commit -m "feat(importacao): remove Status/Atendimento das telas de importacao e mapeamento"
```

## Frente C — Frontend: Anti-Ghost (transições com camada única)

### Task C1: Envolver `DeferredScreen` para não animar skeleton + conteúdo simultaneamente

**Files:**
- Modify: `frontend/lib/core/router/deferred_screen.dart`
- Test: `frontend/test/animation_layer_test.dart` (adicionar caso)

**Interfaces:**
- Produces: durante o carregamento diferido, o skeleton/loading NÃO participa da animação de entrada; apenas o conteúdo final anima (via `buildSmoothTransitionPage` ou `StaggeredEntrance`).

- [ ] **Step 1: Escrever teste falhando — loading diferido não produz fade duplo**

```dart
testWidgets('DeferredScreen loading não anima em camada competitiva com a rota', (tester) async {
  // montar DeferredScreen com loader que nunca completa; pump 50ms;
  // garantir que não há FadeTransition dentro de FadeTransition na subárvore.
});
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/animation_layer_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementar**

No `_DeferredScreenState.build`, quando `!_ready && _error == null`, renderizar o loading em um `SizedBox.shrink`/estado estável **fora** de `FadeTransition`. Quando `_ready`, o `builder` retorna o conteúdo que já é animado pela rota (`buildSmoothTransitionPage`). Evitar que o `CircularProgressIndicator` do loading fique sob uma `FadeTransition` da rota ao mesmo tempo que o conteúdo. Usar `TickerMode(enabled: false)` no loading para pausar animações não desejadas.

- [ ] **Step 4: Rodar teste + suíte de animação**

Run: `cd frontend && flutter test test/animation_layer_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/core/router/deferred_screen.dart frontend/test/animation_layer_test.dart
git commit -m "fix(anims): DeferredScreen nao anima loading em camada competitiva com a rota"
```

### Task C2: Remover `FadeSlideIn` aninhados/competitivos nas telas-chave

**Files:**
- Modify: `frontend/lib/features/importacao/presentation/screens/importacoes_lista_screen.dart:180`
- Modify: `frontend/lib/features/importacao/presentation/screens/mapeamentos_screen.dart:308`
- Modify: `frontend/lib/features/pagamentos/presentation/screens/recebimentos_screen.dart:216-230`
- Modify: `frontend/lib/features/relatorios/presentation/screens/relatorios_historico_screen.dart:329`
- Modify: `frontend/lib/features/relatorios/presentation/screens/relatorios_screen.dart:764`
- Modify: `frontend/lib/features/classificacao/presentation/screens/classificacao_fila_screen.dart:867`
- Test: `frontend/test/animation_layer_test.dart` (extender AC-01/AC-02 para cobrir estas telas)

**Interfaces:**
- Produces: cada tela com no máximo uma camada de entrada ativa (a rota OU um `StaggeredEntrance` por seção), nunca `FadeSlideIn` aninhado.

- [ ] **Step 1: Escrever/estender teste — nenhuma subárvore com `FadeSlideIn` aninhado nas telas listadas**

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/animation_layer_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementar**

Para cada tela listada, converter múltiplos `FadeSlideIn` sequenciais (com delays 0/60/100ms) em um único `StaggeredEntrance` envolvendo os filhos, ou remover os `FadeSlideIn` quando a rota já anima. Seguir a regra do `SPEC` (uma camada dominante).

- [ ] **Step 4: Rodar teste + suíte**

Run: `cd frontend && flutter test test/animation_layer_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/features/importacao/presentation/screens/importacoes_lista_screen.dart frontend/lib/features/importacao/presentation/screens/mapeamentos_screen.dart frontend/lib/features/pagamentos/presentation/screens/recebimentos_screen.dart frontend/lib/features/relatorios/presentation/screens/relatorios_historico_screen.dart frontend/lib/features/relatorios/presentation/screens/relatorios_screen.dart frontend/lib/features/classificacao/presentation/screens/classificacao_fila_screen.dart frontend/test/animation_layer_test.dart
git commit -m "fix(anims): remove FadeSlideIn aninhados/competitivos em telas-chave (anti-ghost)"
```

## Frente D — Frontend: Avatares Open Peeps/DiceBear SVG

### Task D1: Adicionar dependência `flutter_svg` e utilitário de avatar determinístico

**Files:**
- Modify: `frontend/pubspec.yaml`
- Create: `frontend/lib/shared/widgets/avatar_peeps.dart`
- Test: `frontend/test/avatar_peeps_test.dart`

**Interfaces:**
- Produces: classe `PeepAvatar` (StatelessWidget) com construtor `PeepAvatar({required int seed, double radius = 15, Color? backgroundColor})`, que renderiza um SVG Open Peeps determinístico.
- Produces: função `int avatarSeedForUser(int userId)` — retorna `userId` estável (ou hash determinístico) como seed.

- [ ] **Step 1: Escrever teste falhando**

```dart
testWidgets('PeepAvatar renderiza SVG e é determinístico por seed', (tester) async {
  // pumpWidget com PeepAvatar(seed: 1) e PeepAvatar(seed: 2);
  // verificar que o widget existe e que dois seeds distintos produzem imagens distintas
  // (comparar o widget string/bytes gerados, ou verificar presença de SvgPicture).
});
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/avatar_peeps_test.dart`
Expected: FAIL

- [ ] **Step 3: Adicionar dependência**

Adicionar `flutter_svg: ^2.0.10` em `pubspec.yaml` (versão a validar com `flutter pub add flutter_svg`).

- [ ] **Step 4: Implementar `avatar_peeps.dart`**

Duas opções (escolher a **Opção B** para produção, conforme dica do usuário):
- **Opção A (inicial, offline):** embutir um conjunto mínimo de traços Open Peeps como widgets `CustomPainter`/`SvgPicture.asset` determinístico por seed (escolhendo cabelo, óculos, roupa a partir do seed).
- **Opção B (recomendada):** usar a API DiceBear (`https://api.dicebear.com/9.x/open-peeps/svg?seed=<seed>`), baixando uma vez e cacheando o SVG (via `flutter_svg` `SvgPicture.network` + cache em disco, ou buscando com `http` e armazenando em `shared_preferences`/memória). Para COEP/offline, preferir baixar e embutir como asset local no build (script gera presets), ou cache em runtime.

**Decisão de implementação:** Para respeitar COEP (`require-corp`) e funcionamento offline sem depender de CDN em runtime, o plano adota: gerar **um sprite/preset local** de avatares Open Peeps (assets SVG baixados uma vez via script) e escolher por `seed % N`. Se a equipe preferir runtime, o fallback é `SvgPicture.network` com cache em memória (única chamada por seed).

- [ ] **Step 5: Rodar teste**

Run: `cd frontend && flutter test test/avatar_peeps_test.dart`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add frontend/pubspec.yaml frontend/pubspec.lock frontend/lib/shared/widgets/avatar_peeps.dart frontend/test/avatar_peeps_test.dart
git commit -m "feat(avatares): adiciona PeepAvatar Open Peeps deterministico em SVG"
```

### Task D2: Usar `PeepAvatar` no perfil do AppShell e na lista de usuários

**Files:**
- Modify: `frontend/lib/shared/widgets/app_shell.dart:7,370`
- Modify: `frontend/lib/features/configuracoes/presentation/screens/configuracoes_screen.dart:1435` (substituir `CircleAvatar` com iniciais por `PeepAvatar`)
- Modify: `frontend/lib/shared/widgets/avatar_perfil.dart` (manter como fallback ou deprecar)
- Test: `frontend/test/ui_sobriedade_test.dart`, `frontend/test/avatar_peeps_test.dart`, e extensão de `frontend/test/ui_sanitizacao_test.dart`

**Interfaces:**
- Consumes: `PeepAvatar(seed: avatarSeedForUser(user.id))`.
- Produces: o menu do usuário no header e a lista de usuários em configurações mostram avatares Open Peeps determinísticos; sem iniciais textuais.

- [ ] **Step 1: Escrever teste falhando — AppShell renderiza PeepAvatar (não CircleAvatar com iniciais)**

Estender `ui_sobriedade_test.dart` para verificar presença de `PeepAvatar` e ausência de `CircleAvatar` com texto no header. Estender `ui_sanitizacao_test.dart` para verificar que a tela de configurações (lista de usuários) não usa `CircleAvatar` com iniciais.

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/ui_sobriedade_test.dart && flutter test test/ui_sanitizacao_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementar**

No `_buildUserMenu`, substituir `AvatarPerfil(radius: 15)` por `PeepAvatar(seed: avatarSeedForUser(user?.id ?? 0), radius: 15)`. Na tela de configurações, substituir o `CircleAvatar` (linha 1435) por `PeepAvatar(seed: avatarSeedForUser(id ?? 0), radius: 15)`, mantendo o `SizedBox(width: 10)` e a coluna de nome. Manter `AvatarPerfil` como fallback (import não quebrado).

- [ ] **Step 4: Rodar teste + suíte**

Run: `cd frontend && flutter test test/ui_sobriedade_test.dart && flutter test test/ui_sanitizacao_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/shared/widgets/app_shell.dart frontend/lib/features/configuracoes/presentation/screens/configuracoes_screen.dart frontend/test/ui_sobriedade_test.dart frontend/test/ui_sanitizacao_test.dart
git commit -m "feat(avatares): usa PeepAvatar Open Peeps no perfil e lista de usuarios"
```

## Frente E — Verificação Final

### Task E1: Suíte completa + análise estática

**Files:**
- (nenhum)

**Interfaces:**
- Consumes: todas as frentes A–D.

- [ ] **Step 1: Rodar backend completo**

Run: `cd backend && python -m pytest -q`
Expected: PASS (exit 0)

- [ ] **Step 2: Rodar frontend completo**

Run: `cd frontend && flutter test && flutter analyze`
Expected: PASS (exit 0)

- [ ] **Step 3: Confirmar ausência global de "Kora"/"Rede Medical" no código de produção**

Run: `grep -rni "kora\|rede medical\|kora saude" backend/apps frontend/lib --include="*.py" --include="*.dart"`
Expected: nenhum match em código de produção (testes e docs atualizados nas Tasks A2/A4).

- [ ] **Step 4: Commit final**

```bash
git add -A
git commit -m "chore: verifica suíte completa apos sanitizacao, anti-ghost e avatares"
```

---

# PARTE 2 — Desempenho do Frontend & Remoção de Glosa/Atendimento (execução via subagent-driven)

> **Contexto:** o usuário relatou que o front trava ao selecionar "Contas Médicas" e ao alternar para o modo claro; e reafirmou que a aba de **Glosas** em contas médicas ainda aparece e que **Atendimento** deve ser removido. Esta Parte 2 é o escopo efetivo desta execução. As Frentes A–D (sanitização Kora, avatares) ficam **adiadas** até novo pedido.

## Global Constraints (Parte 2)

- `UX-01..UX-06` — uma camada dominante por tela; sem animação competitiva.
- **Desempenho:** a lista de contas não pode travar ao abrir/rolar com milhares de registros; a troca de tema (light/dark) deve ser instantânea.
- **Sem "Glosas" em contas médicas:** o detalhe da conta exibe apenas "Itens" (lista) e "Resumo & Composição"; remover a seção "Glosas e Recursos da Conta" e a aba que a contém.
- **Sem "Atendimento" em contas:** remover coluna, filtro de data, ordenação por `data_atendimento` e a linha "Data de Atendimento" no detalhe.
- O trabalho não commitado na working tree (`contas_lista` paginação, `app_shell`, tema) é base para estas tasks — construir em cima, não reverter.

## Review Focus (Parte 2)

- **Freeze ao abrir/rolar contas:** `DataTable` dentro de `SingleChildScrollView` renderiza todas as linhas de uma vez; `PaginatedRowEntrance` por linha adiciona per-row `AnimationController`. Com milhares de linhas, qualquer rebuild (inclusive scroll) trava. Teste: montar tabela com 2000+ linhas e garantir que `pump` não estoura tempo/`dropFrame`; verificar que linhas fora da viewport não são animadas (virtualização).
- **Freeze na troca de tema:** `themeAnimationDuration: 250ms` no `MaterialApp.router` anima TODA a árvore a cada tema; combinado com tabelas grandes = congelamento. Teste: `themeAnimationDuration: Duration.zero` (ou `kThemeAnimationDuration` reduzido) e `ThemeData` memoizado por `(brightness, compact)` para evitar rebuild caro.
- **Remoção da aba Glosas:** remover `_buildGlosasTab`, `_glosas*` state, `_loadGlosas`, o bloco "Glosas e Recursos da Conta" e a aba "Itens & Glosas". O `TabController(length: 2)` vira `length: 1` (ou remove-se o TabBar). Teste: montar `conta_detalhe` e verificar que `find.text('Glosas e Recursos da Conta')` e `find.textContaining('glosas')` não existem; que a tela ainda renderiza itens e resumo.
- **Remoção de Atendimento:** remover `_orderingOptions` com `data_atendimento`, `_DateFilterField` de Atendimento, `_pickDate`, `_dataInicio/_dataFim`, e a `_DetailInfoRow` "Data de Atendimento". Teste: `find.text('Atendimento (Início)')`, `find.text('Atendimento (Fim)')`, `find.text('Data de Atendimento')` ausentes.
- **Regressão:** `flutter test` e `flutter analyze` verdes; backend `pytest` verde (se backend tocado).

### Task P1: Corrigir freeze na lista de Contas Médicas (virtualização + animação por linha)

**Files:**
- Modify: `frontend/lib/shared/widgets/paginated_table.dart` (desktop `DataTable` — parar animação por linha quando `PaginatedRowEntrance` não é necessário, usar `RepaintBoundary` e `AnimatedBuilder` somente para linhas visíveis; adicionar virtualização/builder lazy)
- Modify: `frontend/lib/shared/widgets/animations.dart` (`PaginatedRowEntrance` — tornar delay/controller opcional/leve)
- Modify: `frontend/lib/features/contas/presentation/screens/contas_lista_screen.dart` (garantir página de 50; evitar `setState` desnecessários)
- Test: `frontend/test/performance_contas_test.dart` (novo)

**Interfaces:**
- Produces: `PaginatedTable` que renderiza de forma eficiente (linhas animadas apenas na carga inicial, `RepaintBoundary` por linha, sem `AnimationController` por linha em scroll).

- [ ] **Step 1: Escrever teste falhando — tabela desktop não cria AnimationController por célula/linha**

```dart
testWidgets('PaginatedTable desktop não usa PaginatedRowEntrance (sem controller por célula)', (tester) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final rows = List.generate(60, (i) => {'conta': '$i', 'valor': '$i.00'});
  await tester.pumpWidget(/* PaginatedTable com 60 linhas, modo desktop */);
  await tester.pumpAndSettle();

  // Freeze: PaginatedRowEntrance cria AnimationController + Timer por CÉLULA no
  // DataTable (60 linhas × N colunas = centenas de controllers). Não deve existir.
  expect(
    find.descendant(of: find.byType(DataTable), matching: find.byType(PaginatedRowEntrance)),
    findsNothing,
  );
  expect(tester.takeException(), isNull);
});

testWidgets('PaginatedTable com 120 linhas não trava (sem frame drop/timeout)', (tester) async {
  // stress moderado: DataTable 120 linhas renderiza sem timeout
});
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/performance_contas_test.dart`
Expected: FAIL — `PaginatedRowEntrance` presente dentro do `DataTable` (controller por célula).

- [ ] **Step 3: Implementar no `paginated_table.dart`**

- No desktop (`_buildDesktopTable`), **remover** o `PaginatedRowEntrance` por linha no `DataTable` (as linhas são poucas por página — 50 — e a animação por linha em scroll causa rebuild). Substituir por `RepaintBoundary(key: ValueKey(item))` simples por linha, sem controller.
- Manter `PaginatedRowEntrance` APENAS no mobile cards (`_buildMobileCards`), onde `ListView.builder` já virtualiza.
- Garantir que `DataTable` receba apenas a página atual (50 linhas), não todas as contas acumuladas — já é o caso com cursor pagination.

- [ ] **Step 4: Rodar teste + suíte**

Run: `cd frontend && flutter test test/performance_contas_test.dart && flutter test test/animation_layer_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/shared/widgets/paginated_table.dart frontend/lib/shared/widgets/animations.dart frontend/lib/features/contas/presentation/screens/contas_lista_screen.dart frontend/test/performance_contas_test.dart
git commit -m "perf(contas): virtualiza linhas do PaginatedTable e remove animacao por linha no scroll"
```

### Task P2: Corrigir freeze na troca de tema (light/dark)

**Files:**
- Modify: `frontend/lib/main.dart` (`themeAnimationDuration` → `Duration.zero`; memoizar temas)
- Modify: `frontend/lib/core/theme/app_theme.dart` (cachear `buildTheme` por `(brightness, compact)`)
- Test: `frontend/test/theme_switch_performance_test.dart` (novo)

**Interfaces:**
- Produces: `AppTheme.buildTheme` memoizado; `MaterialApp.router` sem animação de tema custosa.

- [ ] **Step 1: Escrever teste falhando — troca de tema é instantânea e não recria tema**

```dart
testWidgets('troca de tema usa tema cacheado e sem animacao longa', (tester) async {
  // montar MaterialApp com themeModeProvider; togglar para light/dark;
  // verificar que themeAnimationDuration é zero e que buildTheme retorna instância idêntica para mesmo (brightness, compact)
});
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/theme_switch_performance_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementar**

- Em `app_theme.dart`, adicionar `static final Map<(Brightness, bool), ThemeData> _cache = {};` e fazer `buildTheme` retornar/gravar do cache.
- Em `main.dart`, trocar `themeAnimationDuration: const Duration(milliseconds: 250)` por `Duration.zero` (ou `kThemeAnimationDuration` pequeno) para evitar animação da árvore inteira. Manter `Curves.easeOutCubic` removido se desnecessário.

- [ ] **Step 4: Rodar teste + suíte**

Run: `cd frontend && flutter test test/theme_switch_performance_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/main.dart frontend/lib/core/theme/app_theme.dart frontend/test/theme_switch_performance_test.dart
git commit -m "perf(theme): memoiza ThemeData e remove animacao de tema custosa (light/dark instantaneo)"
```

### Task R1: Remover aba/sessão de Glosas do detalhe de Contas Médicas

**Files:**
- Modify: `frontend/lib/features/contas/presentation/screens/conta_detalhe_screen.dart`
  - Remover `_buildGlosasTab`, `_buildActiveTabContent` case 0 incl. bloco "Glosas e Recursos da Conta", `_loadGlosas`, `_glosas*` state, `_glosaStatusOptions`, `_selectedGlosaStatus`, `getGlosas` call, `_glosasNextCursor`, `_glosasHasMore`
  - `TabController(length: 2)` → `length: 1`; `_buildTabNavigationCard` → apenas 1 aba (Itens) ou remover TabBar; `_activeTabIndex`/`_handleTabChanged` simplificar
- Modify: `frontend/lib/core/network/api_client.dart` — `getGlosas` permanece (usada por tela de glosas global), mas verificar se ainda é chamada aqui
- Test: `frontend/test/ui_sanitizacao_test.dart` (estender com casos de ausência de Glosa no detalhe da conta)

**Interfaces:**
- Produces: `conta_detalhe` com apenas "Itens" e "Resumo & Composição"; sem qualquer referência visual a glosa na conta.

- [ ] **Step 1: Escrever teste falhando — ausência de "Glosas" no detalhe da conta**

```dart
testWidgets('conta_detalhe não exibe aba/sessão de Glosas', (tester) async {
  // montar conta_detalhe com payload; verificar find.textContaining('Glosas') findsNothing
});
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementar**

- Remover o estado `_glosas*` e `_loadGlosas`.
- `_loadAll` passa a `Future.wait([...])` apenas header+resumo, e depois `_loadItens`.
- `_buildActiveTabContent`: case 0 vira apenas `_buildItensTab`.
- `_buildTabNavigationCard`: remover a aba "Itens & Glosas" (com contagem de glosas); ficar com apenas "Itens" e "Resumo & Composição", ou remover TabBar se 1 aba. **Decisão:** manter 2 abas — "Itens da Conta" e "Resumo & Composição" — sem nenhuma menção a glosa.
- Remover a constante `_glosaStatusOptions`.

- [ ] **Step 4: Rodar teste + suíte**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/features/contas/presentation/screens/conta_detalhe_screen.dart frontend/test/ui_sanitizacao_test.dart
git commit -m "feat(contas): remove aba/sessao de glosas do detalhe da conta medica"
```

### Task R2: Remover Status e Atendimento de contas (lista + detalhe)

**Files:**
- Modify: `frontend/lib/features/contas/presentation/screens/contas_lista_screen.dart`
  - Remover `_statusOptions` (linhas 24-55), `_selectedStatus`, `FilterChipGroup` "Status da Conta" (552-565), `_resolveContaStatusGlyph` (se não mais usada)
  - Remover `_orderingOptions` (linhas 57-63) com `data_atendimento`; `_selectedOrdering`; `_DateFilterField` Atendimento (Início/Fim); `_pickDate`; `_dataInicio/_dataFim`; `_activeFiltersCount` sem contar status/data; `_clearAllFilters` sem status/data; `_onFiltersChanged`
  - Ajustar chamada `api.getContas(...)` para não enviar `status`/`dataInicio`/`dataFim`/`ordering`
- Modify: `frontend/lib/features/contas/presentation/screens/conta_detalhe_screen.dart` (remover `_DetailInfoRow` "Data de Atendimento" e bloco "Dados de Atendimento e Rastreabilidade")
- Test: `frontend/test/ui_sanitizacao_test.dart` (estender)

**Interfaces:**
- Produces: telas de contas sem qualquer referência a "Status da Conta", "Atendimento", "Status" ou "Data de Atendimento".

- [ ] **Step 1: Escrever teste falhando — ausência de Status e Atendimento**

```dart
testWidgets('contas não exibem Status nem Atendimento', (tester) async {
  // verificar find.text('Status da Conta'), find.text('Atendimento (Início)'),
  // find.text('Atendimento (Fim)'), find.text('Data de Atendimento') todos findsNothing
});
```

- [ ] **Step 2: Rodar para confirmar falha**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementar**

- Em `contas_lista_screen.dart`, remover `_statusOptions`, `_selectedStatus`, o `FilterChipGroup` "Status da Conta", `_orderingOptions`, `_selectedOrdering`, `_dataInicio`, `_dataFim`, `_pickDate`, `_DateFilterField` de Atendimento, `_resolveContaStatusGlyph` (se não usada), e ajustar `_clearAllFilters`/`_activeFiltersCount`/`_onFiltersChanged`. Remover os params `status`/`dataInicio`/`dataFim`/`ordering` da chamada `api.getContas` (ou deixá-los opcionais null e não passá-los).
- Em `conta_detalhe_screen.dart`, remover o bloco "Dados de Atendimento e Rastreabilidade" e a `_DetailInfoRow` "Data de Atendimento". **Decisão:** renomear o cabeçalho para "Dados da Conta e Rastreabilidade" (mantém Unidade/Convênio/Internação/Alta/Envio) e remover apenas a linha "Data de Atendimento".

- [ ] **Step 4: Rodar teste + suíte**

Run: `cd frontend && flutter test test/ui_sanitizacao_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add frontend/lib/features/contas/presentation/screens/contas_lista_screen.dart frontend/lib/features/contas/presentation/screens/conta_detalhe_screen.dart frontend/test/ui_sanitizacao_test.dart
git commit -m "feat(contas): remove Status e Atendimento da listagem e do detalhe de contas"
```

### Task V1: Verificação final (suíte + análise estática)

**Files:**
- (nenhum)

**Interfaces:**
- Consumes: P1, P2, R1, R2.

- [ ] **Step 1: Rodar backend completo**

Run: `cd backend && python -m pytest -q`
Expected: PASS (exit 0)

- [ ] **Step 2: Rodar frontend completo**

Run: `cd frontend && flutter test && flutter analyze`
Expected: PASS (exit 0)

- [ ] **Step 3: Confirmar ausência de "Glosa"/"Status"/"Atendimento" nas telas de contas**

Run: `grep -rni "glosas e recursos da conta\|data de atendimento\|atendimento (início)\|atendimento (fim)\|status da conta" frontend/lib/features/contas`
Expected: nenhum match

- [ ] **Step 4: Commit final**

```bash
git add -A
git commit -m "chore: verifica suíte completa apos correcoes de performance e remocao glosa/atendimento"
```