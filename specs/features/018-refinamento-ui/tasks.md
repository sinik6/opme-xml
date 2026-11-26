# Feature 018: Refinamento de UI — Tasks

> Ordem de execução: uma task por vez, testes passando antes de avançar.

---

## Fase 1: Tema e Ícones Monocromáticos

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T018-01** | Remover gradientes decorativos (`brandGradient`) de ícones, badges e containers de ícones | RN-018-02, AC-018-02 | Sem `LinearGradient` decorativo em ícones/badges/containers |
| **T018-02** | Reduzir saturação: ícones monocromáticos (slate/neutro `onSurfaceVariant` ou primária em baixa opacidade) | RN-018-02, AC-018-02 | Ícones usam `monochrome_icons.dart` |
| **T018-03** | Criar `monochrome_icons.dart` com destaque cromático restrito a indicadores críticos (glosa vs recuperado) | RN-018-02/03, AC-018-02 | Helper `monochromeIcon(icon, context, {critical})` |

---

## Fase 2: Avatar Vetorial

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T018-04** | Criar `avatar_perfil.dart` (ícone vetorial de silhueta/usuário em traço fino, paleta discreta) | RN-018-03, AC-018-03 | Avatar sem iniciais textuais ("AD"/"OP") |
| **T018-05** | Substituir `CircleAvatar` textual no `app_shell.dart` pelo `AvatarPerfil` | RN-018-03, AC-018-03 | Perfil usa avatar vetorial sóbrio |

---

## Fase 3: Micro-interações

| Task | Descrição | RN/AC | Critério de Pronto |
|------|-----------|-------|-------------------|
| **T018-06** | Padronizar tokens de animação (`AppDurations`): curva `easeOutCubic` e duração ~180–220ms | RN-018-04, AC-018-04 | Transições (drawers, KPIs, abas, hover) com curva/dúração padronizadas |
| **T018-07** | Revisar `animations.dart` e `filter_chips.dart` para usar tokens e remover gradientes | RN-018-02/04 | `AnimatedKpiCard`/badges/chips sóbrios e fluidos |

---

## Fase 4: Testes e Validação

| Task | Descrição | Critério de Pronto |
|------|-----------|-------------------|
| **T018-08** | Testes widget `ui_sobriedade_test.dart` | Avatar vetorial; ausência de gradiente; ícones monocromáticos; destaque só em críticos |
| **T018-09** | Testes widget `animacoes_test.dart` | Curva e duração alvo nas transições |
| **T018-10** | Lint `flutter analyze` + `flutter test` | Zero erros, testes verdes |

---

## Rastreabilidade

| Regra | Tasks | Testes |
|-------|-------|--------|
| RN-018-01 (Invariância de layout) | todas | snapshot de layout |
| RN-018-02 (Ícones e cores sóbrios) | T018-01, T018-02, T018-03, T018-07 | `test_icones_monocromaticos` |
| RN-018-03 (Avatar vetorial) | T018-04, T018-05 | `test_avatar_vetorial` |
| RN-018-04 (Micro-interações) | T018-06, T018-07 | `test_animacoes` |

---

## Arquivos a Criar/Modificar

```
frontend/lib/
├── core/theme/app_theme.dart              # MODIFICAR (remover gradiente decorativo)
├── shared/widgets/avatar_perfil.dart       # NOVO
├── shared/widgets/monochrome_icons.dart    # NOVO
├── shared/widgets/app_shell.dart           # MODIFICAR (AvatarPerfil)
├── shared/widgets/animations.dart          # MODIFICAR
└── shared/widgets/filter_chips.dart        # MODIFICAR
frontend/test/
├── ui_sobriedade_test.dart                 # NOVO
└── animacoes_test.dart                     # NOVO
```

---

## Status: 📋 **Planejado — Aguardando Priorização**