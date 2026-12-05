# Docker: como rodar, publicar e operar

**Docker** empacota o app e suas dependências em *containers* (ambientes isolados e idênticos em qualquer máquina). **Docker Compose** sobe vários containers de uma vez a partir de um arquivo (`docker-compose.yml`).

## O que é preciso ter na máquina

Apenas o **Docker com Compose v2** (`docker compose version`) e internet na primeira execução. Não é preciso instalar Node, npm nem PostgreSQL:

- as imagens do PostgreSQL e do Nginx são baixadas pelo Compose;
- o `Dockerfile` baixa o Node, instala as dependências (`npm ci`), gera o cliente do Prisma e compila o app.

Se a máquina já tiver um PostgreSQL próprio, não há conflito: o banco do Docker não publica porta no seu computador.

## Visão geral

```
Navegador ──► nginx (porta 8080) ──► app (Next.js, interno) ──► db (PostgreSQL, interno)
                                          ▲
                        migrate (cria as tabelas) ─► seed (dados iniciais)  [rodam uma vez e encerram]
```

| Serviço | O que faz | Publica porta? |
| --- | --- | --- |
| `db` | PostgreSQL 16, dados em volume persistente (`db-data`) | Não |
| `migrate` | Aplica as migrations do Prisma e encerra | Não |
| `seed` | Carga inicial de dados conforme `SEED_MODE` e encerra | Não |
| `app` | Front (React) + API (rotas `/api/*`) do Next.js | Não (só via nginx) |
| `nginx` | Proxy reverso: porta de entrada, repassa ao `app` | Sim (`HTTP_PORT`) |

O healthcheck (verificação de saúde) do `app` consulta `GET /api/health`: responde `200` quando app e banco estão ok e `503` quando o banco não responde. A ordem de subida é automática: `db` saudável → `migrate` → `seed` → `app` → `nginx`.

## 1. Rodar localmente (um comando)

```bash
cp .env.example .env          # valores de desenvolvimento já preenchidos
docker compose up -d --build
docker compose ps             # tudo "running"/"healthy" (migrate e seed ficam "exited (0)": é normal)
curl http://localhost:8080/api/health    # {"status":"ok","banco":"ok"}
```

Acesse `http://localhost:8080`. Logins criados pelo seed de demonstração:

| Perfil | E-mail | Senha |
| --- | --- | --- |
| Admin | `admin@condominio.test` | `Admin123456` |
| Morador | `maria@exemplo.com` | `Morador123456` (pede troca no 1º acesso) |

Comandos úteis:

```bash
docker compose logs -f app    # logs do app
docker compose down           # para tudo (mantém os dados)
docker compose down -v        # para e APAGA o banco (volume); o próximo "up" recria e repopula
```

## 2. De onde vêm as senhas

Tudo vem do arquivo **`.env`**, que o Compose lê sozinho:

- `POSTGRES_USER`, `POSTGRES_PASSWORD` e `POSTGRES_DB` são usados pelo container do banco **para criar** o usuário e o banco na primeira subida. O `app` recebe a mesma senha pela URL de conexão, que o Compose monta sozinho. Não existe senha "previamente configurada" no Postgres.
- **A senha só vale na criação do volume.** Se mudar `POSTGRES_PASSWORD` depois que o banco já existe, o banco continua com a antiga e o app deixa de conectar. Para trocar: `docker compose down -v` (apaga os dados) e suba de novo.
- `ADMIN_EMAIL` / `ADMIN_PASSWORD` / `SEED_MORADOR_PASSWORD` são as senhas dos usuários do sistema, criadas pelo `seed`.
- Os valores do `.env.example` são de desenvolvimento e fáceis de propósito. Em staging/produção use os modelos de `deploy/` com segredos próprios (`openssl rand -hex 32`).
- Use só letras e números nas senhas do banco (caracteres como `@ : /` quebram a URL de conexão).

## 3. Carga inicial de dados (`SEED_MODE`)

O serviço `seed` roda sozinho a cada `up` e é seguro repetir (usa upsert, não duplica nem apaga):

| `SEED_MODE` | O que cria |
| --- | --- |
| `demo` (padrão local/staging) | 20 casas, admin, moradores, cobranças e avisos fictícios |
| `minimo` (padrão produção) | Só 20 casas e o admin |
| `none` | Nada |

Detalhe do modo `demo`: a cada execução ele gera novos links de convite para moradores pendentes (os anteriores deixam de valer). `SEED_RESET=true` apaga e recria os dados de demonstração; mantenha `false`.

## 4. Staging e produção no mesmo servidor

O mesmo `docker-compose.yml` serve para os dois. O que muda é o arquivo de variáveis, passado com `--env-file`:

| | Staging | Produção |
| --- | --- | --- |
| Modelo | `deploy/env.staging.example` | `deploy/env.production.example` |
| Arquivo real (no servidor, fora do Git) | `.env.staging` | `.env.production` |
| `COMPOSE_PROJECT_NAME` | `condominio-staging` | `condominio-prod` |
| Porta | `8080` | `80` |
| `SEED_MODE` | `demo` | `minimo` |

O `COMPOSE_PROJECT_NAME` prefixa containers, rede e volumes: os dois ambientes **não se misturam**.

```bash
docker compose --env-file .env.staging    up -d --build
docker compose --env-file .env.production up -d --build
```

No servidor, abra no Security Group (firewall da AWS) as portas 80 e 8080. A porta 22 (SSH) deve ficar restrita aos IPs da equipe. O banco nunca é exposto.

## 5. Geração mensal de cobranças (cron)

A rota `/api/cron/gerar-cobrancas` é chamada todo dia 1 pelo **cron do servidor** (agendador do Linux). Rode `crontab -e` no servidor e adicione (uma linha por ambiente):

```cron
0 6 1 * * /opt/condominio/scripts/cron-gerar-cobrancas.sh /opt/condominio/.env.production >> /var/log/condominio-cron.log 2>&1
```

Teste manual: `scripts/cron-gerar-cobrancas.sh .env` (local). Resposta esperada: JSON como `{"competencia":"2026-12","total":0}`.

## 6. HTTP e o cookie de sessão

Sem domínio e certificado, o acesso é por HTTP. Por padrão, em produção o cookie de login é `secure` (só trafega por HTTPS) e o login **não funcionaria por HTTP**. Por isso os modelos trazem `COOKIE_SECURE=false`. Com HTTPS configurado, mude para `true`.

> Com `COOKIE_SECURE=false` o cookie pode ser interceptado em redes não confiáveis. Aceitável para a demonstração acadêmica; registre isso na documentação.

## 7. Testes automatizados

Os testes (Vitest e Playwright) usam um PostgreSQL separado, nunca o banco da aplicação. No GitHub Actions isso já está configurado. Para rodar na sua máquina, suba um Postgres descartável e aponte `.env.test` para ele:

```bash
docker run -d --name pg-teste -e POSTGRES_PASSWORD=teste -e POSTGRES_DB=condominio_test -p 5433:5432 postgres:16-alpine
# .env.test: DATABASE_URL="postgresql://postgres:teste@localhost:5433/condominio_test" (veja os demais campos no ci.yml)
npm run test:db:migrate && npm test
```

## 8. Problemas comuns

| Sintoma | Causa provável |
| --- | --- |
| `defina POSTGRES_PASSWORD no env-file` | Falta o `.env` (`cp .env.example .env`) ou, em staging/produção, o `--env-file` |
| `port is already allocated` | A porta `HTTP_PORT` já está em uso: mude no `.env` (e o `APP_URL` junto) |
| Login não persiste (volta para `/login`) | `COOKIE_SECURE=true` com acesso por HTTP |
| `migrate` ou `app` não conectam no banco | Senha mudada depois da criação do volume (veja a seção 2) ou caracteres especiais na senha |
| `seed` falha com "Defina ADMIN_EMAIL..." | Falta `ADMIN_EMAIL`/`ADMIN_PASSWORD` (ou `SEED_MORADOR_PASSWORD` no modo `demo`) no `.env` |
| Container reiniciando / falta de memória | Servidor pequeno: crie swap e/ou ajuste `APP_MEM_LIMIT` e `DB_MEM_LIMIT` |
