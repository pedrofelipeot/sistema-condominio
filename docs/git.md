# Git e GitHub: branches e fluxo de trabalho

## Criação automática do repositório e das branches

O script `scripts/setup-git.sh` cria o repositório no GitHub, envia o código e cria as três branches de uma vez (e pode ser repetido sem problema):

```bash
gh auth login                      # uma vez: login no GitHub CLI (https://cli.github.com)
scripts/setup-git.sh DONO/REPOSITORIO --colaboradores ana,bruno,carla,davi
```

Opções: `--publico` (padrão: privado), `--colaboradores` (convida com permissão de escrita) e `--proteger` (exige pull request em `main` e `staging`; o GitHub só permite isso em repositório público ou plano pago). No Windows, use o Git Bash ou o WSL. O script se recusa a commitar um `.env` real.

Sem o script, o equivalente manual (com o repositório já criado e a `main` enviada):

```bash
git checkout -b staging && git push -u origin staging
git checkout -b develop && git push -u origin develop
```

## Branches

| Branch | Para que serve | Deploy automático |
| --- | --- | --- |
| `main` | Produção (o "Master" da atividade) | Sim, ambiente de produção |
| `staging` | Testes antes de ir para produção | Sim, ambiente de staging |
| `develop` | Integração do trabalho do dia a dia | Não (só testes) |
| `feature/*` | Uma tarefa por pessoa, criada a partir da `develop` | Não |

## Fluxo

Cada pessoa trabalha em uma `feature/*` e abre um **pull request** (pedido de revisão para juntar o código a outra branch):

```
feature/zabbix  ──PR──►  develop  ──PR──►  staging  ──PR──►  main
                                              │                 │
                                       deploy staging     deploy produção
```

Para o professor ver a contribuição de todos, cada integrante deve fazer commits e PRs das próprias tarefas.
