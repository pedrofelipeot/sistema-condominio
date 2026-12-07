#!/usr/bin/env bash
# Cria o repositório no GitHub e as branches main, staging e develop, tudo de uma vez.
# Pode ser executado de novo sem problema: só cria o que ainda não existe.
#
# Pré-requisitos (uma vez): Git e GitHub CLI ("gh", https://cli.github.com) instalados
# e login feito com:  gh auth login
# No Windows, rode pelo Git Bash ou WSL.
#
# Uso:
#   scripts/setup-git.sh DONO/REPOSITORIO [--publico] [--colaboradores user1,user2,...] [--proteger]
# Exemplo:
#   scripts/setup-git.sh tomaz/sistema-condominio --colaboradores ana,bruno,carla,davi
#
# --publico         cria o repositório público (padrão: privado)
# --colaboradores   convida essas pessoas (permissão de escrita)
# --proteger        exige pull request para alterar main e staging
#                   (o GitHub só permite isso em repositório público ou em plano pago)
set -euo pipefail

REPO="${1:-}"; shift || true
[ -n "$REPO" ] && [[ "$REPO" == */* ]] || { sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

VISIBILIDADE="--private"; COLABORADORES=""; PROTEGER="nao"
while [ $# -gt 0 ]; do
  case "$1" in
    --publico) VISIBILIDADE="--public" ;;
    --colaboradores) COLABORADORES="${2:?informe os usuários separados por vírgula}"; shift ;;
    --proteger) PROTEGER="sim" ;;
    *) echo "Opção desconhecida: $1" >&2; exit 1 ;;
  esac
  shift
done

command -v git >/dev/null || { echo "Git não encontrado." >&2; exit 1; }
command -v gh  >/dev/null || { echo "GitHub CLI (gh) não encontrado: https://cli.github.com" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Faça login antes: gh auth login" >&2; exit 1; }
[ -n "$(git config user.email || true)" ] && [ -n "$(git config user.name || true)" ] || {
  echo "Configure sua identidade no Git antes:" >&2
  echo '  git config --global user.name "Seu Nome"' >&2
  echo '  git config --global user.email "seu@email.com"' >&2
  exit 1
}

# 1) Repositório Git local, com a main como branch principal
[ -d .git ] || git init -b main >/dev/null
git rev-parse --verify main >/dev/null 2>&1 || git checkout -b main >/dev/null 2>&1 || true

# 2) Segurança: nunca versionar arquivos .env reais
git add -A
if git diff --cached --name-only | grep -E '(^|/)\.env($|\.)' | grep -vE '\.env\.example$|\.example$' | grep -q .; then
  echo "ERRO: há arquivo .env real prestes a ser commitado. Confira o .gitignore." >&2
  git diff --cached --name-only | grep -E '(^|/)\.env($|\.)' | grep -vE '\.example$' >&2
  exit 1
fi
git rev-parse HEAD >/dev/null 2>&1 || git commit -q -m "Projeto inicial"

# 3) Repositório remoto no GitHub (só cria se ainda não houver remote "origin")
if ! git remote get-url origin >/dev/null 2>&1; then
  gh repo create "$REPO" $VISIBILIDADE --source=. --remote=origin
fi

# 4) Branches: main, staging e develop (staging e develop nascem da main)
git push -u origin main
for b in staging develop; do
  git show-ref --verify --quiet "refs/heads/$b" || git branch "$b" main
  git push -u origin "$b"
done
git checkout -q develop   # dia a dia começa na develop

# 5) Colaboradores (opcional)
if [ -n "$COLABORADORES" ]; then
  IFS=',' read -ra USERS <<< "$COLABORADORES"
  for u in "${USERS[@]}"; do
    gh api -X PUT "repos/$REPO/collaborators/$u" -f permission=push >/dev/null \
      && echo "Convite enviado: $u" || echo "AVISO: não foi possível convidar $u" >&2
  done
fi

# 6) Proteção de branches (opcional): alterações em main e staging só via pull request
if [ "$PROTEGER" = "sim" ]; then
  for b in main staging; do
    gh api -X PUT "repos/$REPO/branches/$b/protection" --input - >/dev/null <<JSON \
      && echo "Proteção ativada: $b" || echo "AVISO: não foi possível proteger $b (plano do GitHub?)" >&2
{"required_status_checks":null,"enforce_admins":false,"required_pull_request_reviews":{"required_approving_review_count":1},"restrictions":null}
JSON
  done
fi

echo
echo "Pronto: https://github.com/$REPO"
git branch -r
