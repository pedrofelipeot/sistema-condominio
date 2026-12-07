#!/usr/bin/env bash
# Roda NO SERVIDOR (EC2), chamado pelo workflow .github/workflows/deploy.yml.
# Atualiza as imagens do ambiente, reinicia a stack e confere se o app ficou saudável.
#
# Uso: deploy-remote.sh <staging|production> <prefixo-das-imagens> <tag>
# Ex.: deploy-remote.sh staging ghcr.io/dono/repo 1a2b3c4d5e6f
set -euo pipefail

AMBIENTE="${1:?Uso: $0 <staging|production> <prefixo-das-imagens> <tag>}"
PREFIXO="${2:?Informe o prefixo das imagens (ex.: ghcr.io/dono/repo)}"
TAG="${3:?Informe a tag das imagens}"

BASE="${DEPLOY_BASE:-/opt/condominio}"
DIR="$BASE/$AMBIENTE"

[ -d "$DIR" ] || { echo "Pasta $DIR não existe. Rode scripts/setup-ec2.sh no servidor." >&2; exit 1; }
cd "$DIR"
[ -f .env ] || { echo "Falta $DIR/.env. Rode scripts/setup-ec2.sh no servidor." >&2; exit 1; }

# Grava no .env a versão (tag) das imagens, para comandos manuais usarem a mesma versão
definir_var() {
  grep -v "^$1=" .env > .env.tmp || true
  echo "$1=$2" >> .env.tmp
  mv .env.tmp .env
  chmod 600 .env
}
definir_var APP_IMAGE "$PREFIXO/app:$TAG"
definir_var MIGRATE_IMAGE "$PREFIXO/migrate:$TAG"

DC=(docker compose --env-file .env)

echo ">> [$AMBIENTE] Baixando imagens ($TAG)..."
"${DC[@]}" pull

echo ">> [$AMBIENTE] Subindo a stack (migrations e seed rodam sozinhos)..."
"${DC[@]}" up -d --no-build --remove-orphans

PORTA="$(grep -E '^HTTP_PORT=' .env | tail -n1 | cut -d= -f2- | tr -d '"' || true)"
PORTA="${PORTA:-80}"

echo ">> [$AMBIENTE] Aguardando http://127.0.0.1:$PORTA/api/health ..."
for _ in $(seq 1 "${HEALTH_TENTATIVAS:-30}"); do
  if curl -fsS -m 5 "http://127.0.0.1:$PORTA/api/health" >/dev/null 2>&1; then
    echo ">> [$AMBIENTE] App saudável. Deploy concluído."
    docker image prune -f >/dev/null 2>&1 || true
    exit 0
  fi
  sleep "${HEALTH_INTERVALO:-5}"
done

echo "ERRO: o app não respondeu no health check. Estado e logs recentes:" >&2
"${DC[@]}" ps >&2 || true
"${DC[@]}" logs --tail=60 migrate seed app >&2 || true
exit 1
