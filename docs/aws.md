# Deploy na AWS com GitHub Actions

Este guia leva do zero (conta AWS vazia) até o **deploy automático**: um push na branch `staging` publica o ambiente de staging, e um push na `main` publica a produção. Tudo em **uma** EC2 (servidor virtual da AWS), com cada ambiente em sua própria stack Docker.

```mermaid
flowchart LR
  A[push em staging ou main] --> B[GitHub Actions]
  B -->|1. build das imagens| C[(GHCR: registro de imagens do GitHub)]
  B -->|2. SSH| D
  C -->|3. docker pull| D
  subgraph D[EC2 na AWS]
    S[staging: porta 8080]
    P[produção: porta 80]
  end
```

| Branch | Ambiente | Porta | Pasta no servidor | Dados iniciais (`SEED_MODE`) |
| --- | --- | --- | --- | --- |
| `staging` | staging | 8080 | `/opt/condominio/staging` | `demo` (fictícios) |
| `main` | produção | 80 | `/opt/condominio/production` | `minimo` (só casas + admin) |

## 1. Antes de criar o servidor

1. No console da AWS, abra **Billing** e confira o tipo da conta (créditos do free plan ou cobrança normal).
2. Crie um **Budget** (orçamento) com alerta de gasto, por exemplo US$ 5 por mês, com aviso por e-mail. Assim nenhuma cobrança surpresa passa despercebida.
3. Escolha **uma região** e use sempre a mesma (canto superior direito do console). Confira no passo 2 se o tipo de instância aparece como elegível ao free tier nela.

## 2. Criar a EC2

Console → **EC2** → **Launch instance**:

| Campo | Valor |
| --- | --- |
| Name | `condominio` |
| AMI (sistema) | **Ubuntu Server 24.04 LTS** |
| Instance type | `t3.small` (2 GB de RAM). Use o que aparecer como **Free tier eligible**; evite 1 GB (`t3.micro`), que não comporta dois ambientes |
| Key pair | **Create new key pair** (RSA, `.pem`). Guarde o arquivo: é a única forma de entrar. Não envie ao Git |
| Network settings | **Create security group** com as regras abaixo |
| Storage | **20 GiB** gp3 |

**Security Group** (o firewall da instância) com estas regras de entrada:

| Tipo | Porta | Origem |
| --- | --- | --- |
| SSH | 22 | **My IP** (cada pessoa que precisar acessar pode ter a sua regra) |
| Custom TCP | 80 | Anywhere (`0.0.0.0/0`) |
| Custom TCP | 8080 | Anywhere (`0.0.0.0/0`) |

> O GitHub Actions entra por SSH vindo de IPs variáveis. Se o deploy der *timeout* no SSH, o motivo é quase sempre a regra da porta 22: veja a seção 8.

## 3. IP fixo (Elastic IP)

O IP público muda quando a instância é parada e ligada. Para ter um IP fixo: EC2 → **Elastic IPs** → **Allocate** → **Associate** com a instância `condominio`. Confira no Billing se há cobrança pelo IPv4 público. Se mudar de IP depois, atualize o `APP_URL` nos arquivos `.env` do servidor e o secret `EC2_HOST` do GitHub.

## 4. Chave SSH exclusiva do deploy

Em vez de entregar o `.pem` ao GitHub, gere uma chave só para o CI/CD (no seu computador, no Git Bash ou terminal):

```bash
ssh-keygen -t ed25519 -f deploy_key -N "" -C "github-actions-deploy"
# deploy_key      = chave PRIVADA (vai para o secret do GitHub; nunca para o Git)
# deploy_key.pub  = chave PÚBLICA (vai para o servidor, no passo 5)
```

## 5. Preparar o servidor

Do seu computador, na pasta do projeto (`minha-chave.pem` é a chave da AWS do passo 2; troque `IP_DA_EC2`):

```bash
chmod 400 minha-chave.pem
scp -i minha-chave.pem scripts/setup-ec2.sh ubuntu@IP_DA_EC2:~
ssh -i minha-chave.pem ubuntu@IP_DA_EC2
```

Já dentro do servidor, rode o script colocando entre aspas o **conteúdo** do `deploy_key.pub`:

```bash
sudo DEPLOY_PUBKEY="ssh-ed25519 AAAA...conteúdo do deploy_key.pub... github-actions-deploy" bash setup-ec2.sh
```

O script, que pode ser repetido sem problema:

- cria 2 GB de **swap** (memória de emergência em disco);
- instala o **Docker** e o Compose;
- cria as pastas `/opt/condominio/staging` e `/opt/condominio/production`;
- gera os arquivos `.env` de cada ambiente com **senhas e segredos aleatórios**;
- autoriza a chave do deploy e agenda a geração mensal de cobranças (cron) em produção.

No final ele mostra os logins de admin de cada ambiente (as senhas ficam nos `.env`). Saia e entre de novo no SSH para o grupo `docker` valer.

## 6. Secrets no GitHub

No repositório: **Settings → Secrets and variables → Actions → New repository secret**:

| Secret | Valor |
| --- | --- |
| `EC2_HOST` | IP público (ou Elastic IP) da EC2 |
| `EC2_USER` | `ubuntu` |
| `EC2_SSH_KEY` | Conteúdo **completo** do arquivo `deploy_key` (inclui as linhas `-----BEGIN ... KEY-----` e `-----END ... KEY-----`) |

Enquanto esses secrets não existirem, o workflow constrói as imagens e **pula** o deploy com um aviso amarelo (não fica vermelho).

## 7. Primeiro deploy

1. Abra um PR de `develop` para `staging` e faça o merge. A aba **Actions** mostra o workflow **Deploy**: `Construir imagens` (a primeira vez demora alguns minutos) e depois `Publicar na EC2`.
2. Quando ficar verde, teste: `http://IP_DA_EC2:8080/api/health` deve responder `{"status":"ok","banco":"ok"}` e `http://IP_DA_EC2:8080` abre o sistema.
3. Repita com um PR de `staging` para `main`. Produção fica em `http://IP_DA_EC2`.
4. Logins: os que o `setup-ec2.sh` mostrou. Para rever: `ssh ... "grep -E 'ADMIN|SEED_MORADOR' /opt/condominio/staging/.env"`.

A cada novo push o fluxo se repete sozinho: constrói as imagens com a tag do commit, envia ao GHCR, baixa na EC2 e reinicia a stack. Se o `/api/health` não responder em cerca de 2,5 minutos, o deploy **falha** e o log mostra o estado dos containers.

## 8. Problemas comuns

| Sintoma | Causa provável e solução |
| --- | --- |
| `Construir imagens` falha | Erro de build do Docker: o log mostra o passo. Mande o trecho final do log para análise |
| `ssh: connect ... timed out` | A porta 22 do Security Group não aceita o IP do GitHub. Libere `0.0.0.0/0` na 22 só durante os testes (a chave SSH continua protegendo) e restrinja depois |
| `Permission denied (publickey)` | `EC2_SSH_KEY` incompleto, ou a chave pública não foi autorizada (refaça o passo 5 com `DEPLOY_PUBKEY`) |
| `Falta /opt/condominio/.../.env` | O `setup-ec2.sh` ainda não foi rodado |
| `pull access denied` / `unauthorized` ao baixar a imagem | O pacote no GHCR não permite acesso ao repositório: GitHub → pacote → **Package settings → Manage Actions access** |
| `permission denied` no Docker | Faltou sair e entrar de novo no SSH depois do setup (grupo `docker`) |
| Site abre, mas o login volta para `/login` | `COOKIE_SECURE` está `true` no `.env` e o acesso é por HTTP |
| Deploy falha no health check | `ssh ... "cd /opt/condominio/staging && docker compose --env-file .env logs --tail=100 app migrate seed"` |

## 9. Operação

```bash
# no servidor, dentro de /opt/condominio/<ambiente>
docker compose --env-file .env ps                      # estado dos containers
docker compose --env-file .env logs -f app             # logs do app
docker compose --env-file .env restart app             # reiniciar só o app
```

**Voltar para uma versão anterior (rollback):** as imagens de cada commit ficam no GHCR. No servidor, troque a tag em `APP_IMAGE` e `MIGRATE_IMAGE` no `.env` pela de um commit anterior e rode `docker compose --env-file .env up -d --no-build`.

## 10. Depois da apresentação

Para não gerar custo: **Stop** ou **Terminate** a instância, **libere** o Elastic IP (Release) e confira o Billing. Para guardar os dados antes, faça um snapshot do volume.

## Evidências para a documentação

Prints úteis para a entrega: aba **Actions** com os deploys verdes de `staging` e `main`; **Settings → Environments** (histórico de deployments); console EC2 com a instância e o Security Group; página **Packages** do repositório (imagens no GHCR); `docker compose ps` no servidor; o sistema aberto nos dois ambientes.
