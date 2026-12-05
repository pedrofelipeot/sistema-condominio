#!/usr/bin/env bash
# Dispara a geração mensal de cobranças.
# Chama a rota protegida /api/cron/gerar-cobrancas do próprio servidor, com o CRON_SECRET.
#
# Uso:    scripts/cron-gerar-cobrancas.sh /caminho/do/.env.production
# Agenda: crontab -e  e adicione (dia 1 de cada mês, 06:00 UTC, igual ao agendamento original):
#   0 6 1 * * /opt/condominio/scripts/cron-gerar-cobrancas.sh /opt/condominio/.env.production >> /var/log/condominio-cron.log 2>&1
set -euo pipefail

ENV_FILE="${1:?Uso: $0 /caminho/do/arquivo.env}"
[ -f "$ENV_FILE" ] || { echo "Arquivo não encontrado: $ENV_FILE" >&2; exit 1; }

# Lê só as chaves necessárias (sem "source", para não quebrar com espaços/aspas em outros valores)
le_valor() { grep -E "^$1=" "$ENV_FILE" | tail -n1 | cut -d= -f2- | sed -e 's/^"//' -e 's/"$//'; }

CRON_SECRET="$(le_valor CRON_SECRET)"
HTTP_PORT="$(le_valor HTTP_PORT)"
[ -n "$CRON_SECRET" ] || { echo "CRON_SECRET não definido em $ENV_FILE" >&2; exit 1; }

echo "[$(date -u +%FT%TZ)] Gerando cobranças..."
curl --fail --silent --show-error --max-time 60 \
  -H "Authorization: Bearer ${CRON_SECRET}" \
  "http://127.0.0.1:${HTTP_PORT:-80}/api/cron/gerar-cobrancas"
echo
