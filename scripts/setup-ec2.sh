#!/usr/bin/env bash
# Prepara uma EC2 Ubuntu (24.04) para receber o deploy: swap, Docker, pastas, arquivos .env
# com segredos gerados e o agendamento mensal das cobranças. Pode ser repetido sem problema.
#
# Uso (no servidor, depois de copiar o script com scp):
#   sudo bash setup-ec2.sh
#   sudo DEPLOY_PUBKEY="ssh-ed25519 AAAA... deploy" bash setup-ec2.sh   # também autoriza a chave do CI/CD
#
# Variáveis opcionais: ADMIN_EMAIL (padrão admin@condominio.test), IP_PUBLICO (se a detecção falhar),
# DEPLOY_BASE (padrão /opt/condominio), SKIP_SWAP=1 e SKIP_DOCKER=1 (usados em testes do script).
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Rode com sudo: sudo bash $0" >&2; exit 1; }

DEPLOY_USER="${SUDO_USER:-ubuntu}"
BASE="${DEPLOY_BASE:-/opt/condominio}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@condominio.test}"

# ---------------------------------------------------------------- 1. Swap (memória de emergência em disco)
if [ "${SKIP_SWAP:-0}" != "1" ]; then
  if swapon --show=NAME --noheadings | grep -q '^/swapfile$'; then
    echo ">> Swap já configurado."
  else
    echo ">> Criando swap de 2 GB..."
    fallocate -l 2G /swapfile
    chmod 600 /swapfile
    mkswap /swapfile >/dev/null
    swapon /swapfile
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    sysctl -w vm.swappiness=10 >/dev/null
    echo 'vm.swappiness=10' > /etc/sysctl.d/99-swappiness.conf
  fi
fi

# ---------------------------------------------------------------- 2. Docker + Compose
if [ "${SKIP_DOCKER:-0}" != "1" ]; then
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    echo ">> Docker já instalado."
  else
    echo ">> Instalando Docker (repositório oficial)..."
    apt-get update -y
    apt-get install -y ca-certificates curl
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    # shellcheck disable=SC1091
    CODENAME="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")"
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $CODENAME stable" \
      > /etc/apt/sources.list.d/docker.list
    apt-get update -y
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    systemctl enable --now docker
  fi
  usermod -aG docker "$DEPLOY_USER"
fi

# ---------------------------------------------------------------- 3. Pastas dos ambientes
for amb in staging production; do
  mkdir -p "$BASE/$amb"
  chown -R "$DEPLOY_USER":"$DEPLOY_USER" "$BASE/$amb"
done

# ---------------------------------------------------------------- 4. Chave SSH do CI/CD (opcional)
if [ -n "${DEPLOY_PUBKEY:-}" ]; then
  HOME_DIR="$(getent passwd "$DEPLOY_USER" | cut -d: -f6)"
  install -d -m 700 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_DIR/.ssh"
  touch "$HOME_DIR/.ssh/authorized_keys"
  grep -qxF "$DEPLOY_PUBKEY" "$HOME_DIR/.ssh/authorized_keys" || echo "$DEPLOY_PUBKEY" >> "$HOME_DIR/.ssh/authorized_keys"
  chown "$DEPLOY_USER":"$DEPLOY_USER" "$HOME_DIR/.ssh/authorized_keys"
  chmod 600 "$HOME_DIR/.ssh/authorized_keys"
  echo ">> Chave do CI/CD autorizada para o usuário $DEPLOY_USER."
fi

# ---------------------------------------------------------------- 5. Arquivos .env (segredos gerados aqui, nunca vão ao Git)
ip_publico() {
  if [ -n "${IP_PUBLICO:-}" ]; then echo "$IP_PUBLICO"; return; fi
  local token ip
  token="$(curl -fsS -m 3 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' 2>/dev/null || true)"
  ip="$(curl -fsS -m 3 -H "X-aws-ec2-metadata-token: $token" http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null || true)"
  echo "${ip:-localhost}"
}
IP="$(ip_publico)"
[ "$IP" != "localhost" ] || echo "AVISO: não foi possível descobrir o IP público; APP_URL ficará com 'localhost'. Edite o .env ou rode com IP_PUBLICO=x.x.x.x" >&2

gerar_env() { # gerar_env <ambiente> <porta> <seed> <projeto> <url> <com_moradores_demo>
  local amb="$1" porta="$2" seed="$3" projeto="$4" url="$5" demo="$6"
  local arq="$BASE/$amb/.env"
  if [ -f "$arq" ]; then echo ">> $arq já existe (mantido)."; return; fi
  {
    echo "# Gerado por scripts/setup-ec2.sh. Contém segredos: não envie para o Git."
    echo "COMPOSE_PROJECT_NAME=$projeto"
    echo "HTTP_PORT=$porta"
    echo "POSTGRES_USER=condominio"
    echo "POSTGRES_PASSWORD=$(openssl rand -hex 16)"
    echo "POSTGRES_DB=condominio"
    echo "SESSION_SECRET=$(openssl rand -hex 32)"
    echo "CRON_SECRET=$(openssl rand -hex 32)"
    echo "APP_URL=$url"
    echo "COOKIE_SECURE=false"
    echo "PIX_CHAVE=chave-pix-de-teste"
    echo "PIX_NOME_RECEBEDOR=\"Condominio Exemplo\""
    echo "PIX_CIDADE=\"Sao Paulo\""
    echo "SEED_MODE=$seed"
    echo "ADMIN_EMAIL=$ADMIN_EMAIL"
    echo "ADMIN_PASSWORD=Admin$(openssl rand -hex 4)"
    if [ "$demo" = "sim" ]; then echo "SEED_MORADOR_PASSWORD=Morador$(openssl rand -hex 4)"; fi
    echo "SEED_RESET=false"
  } > "$arq"
  chown "$DEPLOY_USER":"$DEPLOY_USER" "$arq"
  chmod 600 "$arq"
  echo ">> Criado $arq"
}
gerar_env staging 8080 demo condominio-staging "http://$IP:8080" sim
gerar_env production 80 minimo condominio-prod "http://$IP" nao

# ---------------------------------------------------------------- 6. Cron mensal das cobranças (produção)
touch /var/log/condominio-cron.log
chown "$DEPLOY_USER":"$DEPLOY_USER" /var/log/condominio-cron.log
if [ -d /etc/cron.d ]; then
  echo "0 6 1 * * $DEPLOY_USER $BASE/production/scripts/cron-gerar-cobrancas.sh $BASE/production/.env >> /var/log/condominio-cron.log 2>&1" > /etc/cron.d/condominio
  chmod 644 /etc/cron.d/condominio
fi

# ---------------------------------------------------------------- Resumo
valor() { grep -E "^$2=" "$BASE/$1/.env" | tail -n1 | cut -d= -f2-; }
echo
echo "================ PRONTO ================"
echo "Staging:   http://$IP:8080   admin: $(valor staging ADMIN_EMAIL) / $(valor staging ADMIN_PASSWORD)   moradores demo: $(valor staging SEED_MORADOR_PASSWORD)"
echo "Produção:  http://$IP        admin: $(valor production ADMIN_EMAIL) / $(valor production ADMIN_PASSWORD)"
echo "(As senhas ficam em $BASE/<ambiente>/.env.) Saia e entre de novo no SSH para o grupo 'docker' valer."
echo "Próximo passo: cadastrar os secrets no GitHub e fazer o primeiro push em staging (docs/aws.md)."
