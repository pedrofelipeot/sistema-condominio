# Postman: testes e documentação da API

A pasta `postman/` traz a coleção da API e os ambientes. **Postman** é a ferramenta para chamar a API, escrever testes automáticos de cada rota e gerar a documentação.

| Arquivo | Para que serve |
| --- | --- |
| `sistema-condominio.postman_collection.json` | Coleção: 52 requisições em 8 pastas, cada uma com testes e documentação |
| `ambiente-local.postman_environment.json` | Aponta para `http://localhost:8080` (Docker local), já com as credenciais de desenvolvimento |
| `ambiente-staging.postman_environment.json` | Staging na AWS (preencher IP e senhas) |
| `ambiente-producao.postman_environment.json` | Produção na AWS (preencher IP e senhas) |

## Como usar

1. Postman → **Import** → arraste os arquivos da pasta `postman/`.
2. Escolha o ambiente (canto superior direito) e confira os valores. Em staging/produção, troque os `COLE_...` pelos dados reais, que estão no `.env` do servidor:
   `ssh ... "grep -E 'ADMIN|CRON_SECRET|SEED_MORADOR' /opt/condominio/staging/.env"`.
3. Clique com o botão direito na coleção → **Run collection** → **Run**. Rode **todas as pastas, na ordem**: cada pasta usa dados guardados pelas anteriores (login, ids).
4. O resultado mostra os testes de cada requisição (aba *Test Results*). A coleção pode ser executada quantas vezes quiser: ela devolve o banco ao estado anterior (casa, aviso e morador de teste).

Os testes assumem o banco com o **seed de demonstração** (`SEED_MODE=demo`): admin e a moradora `maria@exemplo.com`. Em produção (`SEED_MODE=minimo`) não há moradores de demonstração: cadastre um morador, defina a senha pelo convite e use-o no ambiente `producao`.

## O que a coleção cobre

| Pasta | Rotas | O que verifica |
| --- | --- | --- |
| 0. Saúde | `GET /api/health` | App e banco ok |
| 1. Autenticação | `POST /api/auth/login`, `logout` | Login válido, inválido (400), senha errada (401), cookie `HttpOnly`, acesso sem login (401) |
| 2. Casas | `GET /api/casas`, `GET/PATCH /api/casas/:id`, `ocupacoes`, `cobrancas` | Lista de 20 casas, campos, 404, edição e restauração, corpo vazio (400) |
| 3. Moradores e convites | `POST /api/morador`, `.../convite`, `POST /api/auth/definir-senha`, `PATCH /api/morador/:id` | Fluxo completo do convite de uso único (cadastro → senha → login → saída), 409 e 404 |
| 4. Cobranças | `GET /api/cobrancas`, `PATCH /api/cobrancas/:id/pagamento` | Baixa de pagamento, pagamento repetido (409), forma inválida (400), 404 |
| 5. Avisos | `GET/POST /api/avisos`, `GET/PATCH/DELETE /api/avisos/:id` | CRUD completo, busca, validação (400), 404 após excluir |
| 6. Rotina mensal | `GET /api/cron/gerar-cobrancas` | 401 sem token ou com token errado; 200 com `CRON_SECRET` |
| 7. Área do morador | `GET /api/morador/*`, permissões, logout | Dados do morador, 403 em rotas de admin, 401 depois do logout |

Há também um teste de tempo de resposta (menos de 3 s) aplicado a todas as requisições.

## Rodar pela linha de comando (Newman)

**Newman** executa a coleção sem abrir o Postman (útil para provar que os testes passam e para o CI):

```bash
npx newman run postman/sistema-condominio.postman_collection.json \
  -e postman/ambiente-local.postman_environment.json
# outro servidor:  --env-var baseUrl=http://IP_DA_EC2:8080 --env-var cronSecret=...
```

Verificado: 52 requisições e 148 testes passando (também em uma segunda execução seguida).

## Gerar e publicar a documentação

Cada requisição tem descrição (autorização, corpo, respostas) e um exemplo de resposta real. Para publicar:

1. Coleção → menu `...` → **View documentation** (ou o ícone de documentação na barra lateral).
2. Selecione o ambiente e clique em **Publish**. O Postman gera uma página pública com um link para colocar na documentação do Teams.

> A publicação usa a conta de vocês no Postman, então precisa ser feita por alguém da equipe.
