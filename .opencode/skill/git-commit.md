---
name: git-commit
description: 'Use esta skill quando o usuário quiser fazer um commit Git ou dividir alterações em mais de um commit. Use também quando o usuário digitar "/commit" ou pedir um commit convencional. A skill examina o diff, stageia os arquivos relacionados, escreve uma mensagem Conventional Commits e executa o git commit. Não use quando o usuário quiser apenas uma mensagem de commit sem fazer o commit. Não use para push, abrir pull request, rebase ou alterar o histórico de commits.'
license: MIT
compatibility: 'Requer Git. A opção `--resolved` do `git add` requer Git 2.56 ou posterior. Versões mais antigas usam o fallback no passo 3.'
allowed-tools: shell(git:*)
---

# 📝 Git Commit com Conventional Commits

Faça commits Git que seguem a especificação [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/). Obtenha o tipo, o escopo e o resumo do diff.

## 📋 Formato da Mensagem

```text
<tipo>(<escopo>): <resumo>

<corpo>

<rodapé>
```

- O escopo, o corpo e o rodapé são opcionais. Sem escopo, escreva `<tipo>: <resumo>`.
- Escreva o resumo no modo imperativo: "add", não "added" ou "adds".
- Mantenha a primeira linha com 72 caracteres ou menos. Não coloque ponto no final.
- No corpo, diga o que mudou e por quê.
- Escreva cada rodapé como `Token: valor` ou `Token #valor`, por exemplo `Refs: #456` ou `Closes #123`. Conventional Commits aceita as duas formas, mas o Git lê apenas `Token: valor` como trailer. Em um token, use `-` no lugar de espaço.

## 🏷️ Tipos

Conventional Commits define apenas `feat` e `fix`. Os outros tipos vêm da convenção Angular ([`@commitlint/config-conventional`](https://github.com/conventional-changelog/commitlint/tree/master/%40commitlint/config-conventional)). Se o repositório tem sua própria lista, use essa lista.

| Tipo       | Use para                                      |
| ---------- | ---------------------------------------------- |
| `feat`     | Uma nova funcionalidade                        |
| `fix`      | Uma correção de bug                            |
| `docs`     | Apenas documentação                            |
| `style`    | Apenas formatação, sem mudança na lógica       |
| `refactor` | Mudança de código que não é feature nem fix    |
| `perf`     | Uma melhoria de performance                    |
| `test`     | Testes novos ou alterados                      |
| `build`    | O sistema de build ou as dependências          |
| `ci`       | A configuração de CI                           |
| `chore`    | Outras manutenções                             |
| `revert`   | Reversão de um commit anterior                 |

## 💥 Breaking Changes

Coloque `!` antes dos dois pontos, ou adicione um rodapé `BREAKING CHANGE:`. Escreva o token em maiúsculas. `BREAKING-CHANGE:` também está correto.

```text
feat(api)!: remove os endpoints v1

BREAKING CHANGE: Clientes devem usar os endpoints v2.
```

## 🔄 Fluxo de Trabalho

### 1️⃣ Leia as regras do repositório

Encontre as regras de commit antes de escrever a mensagem:

- Uma configuração de commitlint, por exemplo `commitlint.config.js` ou `.commitlintrc.json`.
- `CONTRIBUTING.md`.
- As mensagens recentes: `git log --oneline -10`.

Se uma regra do repositório for diferente desta skill, use a regra do repositório.

### 2️⃣ Examine as alterações

```bash
git status --porcelain
git diff --staged
git diff
```

Se não houver alterações, execute as verificações no início do passo 3. Se encontrarem `MERGE_HEAD`, continue. Se não, diga ao usuário o que `git status --long` mostra. Não faça um commit vazio.

### 3️⃣ Stageie os arquivos

Primeiro, verifique se há uma operação em andamento. Execute cada comando sozinho. Não os encadeie com `&&`. Em um subdiretório, execute cada comando neste passo como `git -C <raiz> ...`. `git rev-parse --show-toplevel` imprime a raiz.

```bash
git rev-parse -q --verify --symbolic-full-name MERGE_HEAD
git rev-parse -q --verify --symbolic-full-name CHERRY_PICK_HEAD
git rev-parse -q --verify --symbolic-full-name REVERT_HEAD
git diff --name-only --diff-filter=U --no-relative
git status --long
```

Um comando `rev-parse` imprime o nome da ref se sua operação está em andamento. Se não, o comando não imprime nada e sai com status 1. O comando `git diff` lista arquivos não mesclados. Encontra conflitos sem ref, por exemplo de `git stash pop`. `git status --long` mostra os outros casos.

**Se uma operação está em andamento ou há arquivos não mesclados**, não desfaça o stage dos arquivos. Não divida o commit. O índice mantém o resultado da operação. Se você desfizer o stage de um arquivo, o Git descarta as alterações do outro lado ou remove uma entrada de conflito.

- Pare e avise o usuário se `git status --long` mostra "rebase in progress", "You are in the middle of an am session", "Cherry-pick currently in progress", ou "Revert currently in progress".
- Execute `git status --porcelain=v2`. Uma linha que começa com `u` mostra um arquivo não mesclado. Você pode resolver o arquivo apenas se todas estas condições forem verdadeiras:
  - A linha começa com `u UU N...` ou `u AA N...`.
  - Cada modo na linha é `100644`, `100755`, ou `000000`.
  - `git diff --no-relative` não mostra `Binary files differ` para o arquivo.
- Pergunte ao usuário como resolver todos os outros arquivos não mesclados. O Git não encontra marcadores de conflito nestes arquivos. `git add --resolved` e as verificações abaixo stageiam estes arquivos sem aviso. Stageie cada um destes arquivos apenas após o usuário resolvê-lo: `git add -- <caminho>`.
- Com Git 2.56 ou posterior, stageie os arquivos que você pode resolver com `git add --resolved -- <caminhos>`.
- Com Git mais antigo, verifique esses arquivos e stageie-os:

```bash
git diff --check -- caminho/para/arquivo1 caminho/para/arquivo2
git add -- caminho/para/arquivo1 caminho/para/arquivo2
```

- Stageie os arquivos apenas se `git diff --check` não encontrar linha "leftover conflict marker". Ignore avisos de whitespace do outro branch.
- Então, com qualquer versão do Git, execute `git diff --name-only --no-relative` e `git ls-files --others --exclude-standard`. Eles listam edições em outros arquivos. Pule os arquivos que ainda estão não mesclados.
- Mostre estes caminhos ao usuário. Pergunte se pertencem ao commit. Stageie apenas os caminhos aprovados com `git add -- <caminhos>`.
- O Git coloca aspas em alguns caminhos, por exemplo caminhos com caracteres não-ASCII. `git add` falha para um caminho com aspas. Pergunte ao usuário sobre estes arquivos.

**Se não há operação e nenhum arquivo não mesclado**, coloque uma mudança lógica em cada commit. Se os arquivos staged contêm mais de uma mudança, primeiro desfaça o stage dos arquivos das outras mudanças. Depois stageie os arquivos para esta mudança:

```bash
git reset -q -- caminho/para/outro-arquivo1 caminho/para/outro-arquivo2
git add -- caminho/para/arquivo1 caminho/para/arquivo2
git add -- '*.test.*'
git add -- src/components/
```

- Coloque um glob entre aspas. Sem aspas, o shell expande o glob e não encontra os arquivos em subdiretórios.
- Não use `git add -p` ou `git add -i`. Estes comandos esperam entrada de uma pessoa.
- Examine a lista de arquivos staged com `git diff --staged --name-only`. Não comite segredos, por exemplo arquivos `.env`, `credentials.json`, ou chaves privadas.

### 4️⃣ Escreva a mensagem

Obtenha cada parte do diff:

- **Tipo**: O tipo de mudança.
- **Escopo**: O módulo ou a área que a mudança afeta.
- **Resumo**: O que mudou, em uma linha.

### 5️⃣ Faça o commit

Quando o passo 3 encontra `MERGE_HEAD`, `CHERRY_PICK_HEAD`, ou `REVERT_HEAD`, execute `git commit --no-edit` sem caminhos e sem opção `--cleanup`. Isso mantém a mensagem que o Git preparou. Não escreva uma nova mensagem `-m`. A mensagem pode manter as linhas de comentário `Conflicts:` do Git. Não as remova.

Em todos os outros casos:

Dê cada parágrafo com uma opção `-m` diferente. O Git coloca uma linha em branco entre os parágrafos. Este comando funciona no Bash, PowerShell e outros shells.

```bash
git commit -m "feat(auth): adiciona renovação de token"
git commit -m "fix(parser): aceita entrada vazia" -m "Um arquivo vazio causava crash." -m "Closes: #123"
```

Para uma mensagem longa, escreva a mensagem em um arquivo temporário. Depois execute `git commit -F <arquivo>`.

### 6️⃣ Verifique se o commit está correto

```bash
git log -1 --stat --first-parent
git status --porcelain
```

## 🛡️ Regras de Segurança

- Não altere a configuração do Git.
- Não use `--no-verify` a menos que o usuário diga para usar. Hooks podem estar em `.git/hooks` ou na configuração do Git.
- Se um hook falhar, o Git não faz o commit. Corrija o problema, stageie os arquivos novamente e execute o mesmo comando `git commit` novamente. Não use `--amend`, porque muda o commit anterior.
- Não altere o histórico de commits a menos que o usuário diga para fazer. Não use `git reset --hard`, `git rebase`, ou o experimental `git history`.
- Não faça push a menos que o usuário diga para fazer. Não force push para o branch padrão.