# syntax=docker/dockerfile:1
#
# Imagem do sistema-condominio, em estágios (multi-stage): cada FROM abaixo é uma etapa,
# e a imagem final só leva o que o app precisa para rodar (menor e mais segura).
#
#   deps     -> instala as dependências (npm ci)
#   builder  -> gera o cliente Prisma e compila o Next.js (modo standalone)
#   migrate  -> imagem de apoio: aplica migrations e roda seeds (precisa do Prisma CLI)
#   runner   -> imagem FINAL do app (alvo padrão, é a última do arquivo)
#
# Build local:   docker build -t condominio-app:local .
# Só migrations: docker build --target migrate -t condominio-migrate:local .

ARG NODE_VERSION=24

FROM node:${NODE_VERSION}-bookworm-slim AS base
WORKDIR /app
ENV NEXT_TELEMETRY_DISABLED=1
# openssl e certificados: exigidos pelo Prisma (schema engine) e por conexões TLS
RUN apt-get update \
 && apt-get install -y --no-install-recommends openssl ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# ---------- deps ----------
FROM base AS deps
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

# ---------- builder ----------
FROM deps AS builder
COPY . .
# O build só importa os módulos para compilar; não conecta no banco.
# SESSION_SECRET precisa existir porque lib/sessao.ts valida a variável ao ser importado.
# Este valor existe SÓ neste estágio e não vai para a imagem final.
# `npm run build` executa antes o `prisma generate` (script "prebuild").
RUN SESSION_SECRET=build-time-placeholder npm run build

# ---------- migrate ----------
# Parte de "deps" (dependências completas, incluindo Prisma CLI e tsx).
# Não define NODE_ENV=production: o prisma/seed.ts de demonstração se recusa a rodar assim.
FROM deps AS migrate
COPY . .
RUN npx prisma generate --config prisma.config.ts
CMD ["npx", "prisma", "migrate", "deploy", "--config", "prisma.config.ts"]

# ---------- runner (imagem final) ----------
FROM base AS runner
ENV NODE_ENV=production \
    PORT=3000 \
    HOSTNAME=0.0.0.0

# O modo standalone já traz o servidor (server.js) e só as dependências usadas.
COPY --from=builder --chown=node:node /app/.next/standalone ./
COPY --from=builder --chown=node:node /app/.next/static ./.next/static
COPY --from=builder --chown=node:node /app/public ./public
RUN mkdir -p .next/cache && chown -R node:node .next

USER node
EXPOSE 3000

# O Docker marca o container como "healthy" quando /api/health responde 200 (app + banco ok).
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+process.env.PORT+'/api/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

CMD ["node", "server.js"]
