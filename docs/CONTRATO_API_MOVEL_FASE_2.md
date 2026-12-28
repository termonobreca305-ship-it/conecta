# ORBILINK Mobile — Contrato da API móvel v1 (Fase 2)

## Estado
A aplicação Flutter está preparada para consumir estes endpoints. **A plataforma ORBILINK v0.4 fornecida ainda não implementa `/mobile/v1/*`.** O programador do backend deve implementar este contrato para que a integração real funcione.

A APP não chama diretamente `/api/*` do painel web. O header `X-ORBILINK` não é autenticação e não deve ser usado como substituto de Bearer.

## Base URL
Exemplo em rede local de desenvolvimento: `http://192.168.1.20:8000`.
Em qualquer ambiente fora da LAN de desenvolvimento, usar HTTPS válido. Não expor o painel atual diretamente à Internet.

## Formato comum
- JSON UTF-8.
- Datas em ISO-8601 UTC.
- Erros: `{ "detail": "mensagem" }`.
- Endpoints protegidos exigem `Authorization: Bearer <access_token>`.
- Tokens revogáveis, com expiração e hash guardado no servidor.

## Endpoints

### Saúde da API (público, sem dados privados)
`GET /mobile/v1/health`

Resposta: `{ "service": "orbilink-mobile-api", "api_version": "v1", "status": "ok" }`.

### Autenticação
`POST /mobile/v1/auth/register`
Body: `{ "display_name": "Nome", "password": "mínimo definido pelo servidor", "provincia": "01" }`.
A província é obrigatória no registo e usa código estável de `01` a `21` conforme a tabela oficial abaixo. O Core cria a conta e atribui o número automaticamente, numa única transação. Resposta obrigatória: `{ "access_token": "...", "token_type": "Bearer", "user": { "orbid": "ORB-...", "numero": "ORB-...", "provincia": "01", "display_name": "Nome" } }`. O número tem de ser único e permanente; não pode ser gerado no cliente.

`POST /mobile/v1/auth/login`
Body: `{ "orbid": "ORB-...", "password": "..." }`.
Resposta igual ao registo.

`GET /mobile/v1/auth/me` — devolve o utilizador autenticado e os seus dispositivos autorizados.

`POST /mobile/v1/auth/logout` — revoga o token/sessão atual.

### Dados da plataforma (todos protegidos)
- `GET /mobile/v1/status` — estado resumido dos motores.
- `GET /mobile/v1/identity` — identidade/nó visível para o utilizador autenticado.
- `GET /mobile/v1/peers` — pares e estado de confiança.
- `GET /mobile/v1/events` — eventos recentes permitidos ao utilizador.
- `GET /mobile/v1/mesh` — rotas e estatísticas Mesh.

### Contactos por número ORBILINK
`POST /mobile/v1/contacts/lookup` body `{ "numero": "ORB-..." }` — pesquisa um número exato e devolve apenas os campos públicos mínimos: `{ "user": { "numero": "ORB-...", "orbid": "ORB-...", "display_name": "Nome" } }`. Não revela e-mail, telefone externo, credenciais ou dados privados.

`POST /mobile/v1/contacts` body `{ "numero": "ORB-..." }` — guarda o utilizador encontrado nos contactos da conta autenticada. Deve ser idempotente, impedir adicionar a própria identidade e rejeitar números inexistentes.

`GET /mobile/v1/contacts` — lista os contactos guardados, incluindo estado online/offline e identificador para abrir conversa.

A lista de contactos pertence à conta, não ao armazenamento local do telefone; deve reaparecer após novo login noutro dispositivo.

### Mensagens
- `GET /mobile/v1/peers/{node_id}/messages` — histórico permitido.
- `POST /mobile/v1/peers/{node_id}/messages` body `{ "text": "..." }` — envia mensagem e devolve `message_id`, `status` e `created_at`.
- `POST /mobile/v1/peers/connect` body `{ "host": "...", "port": 1234 }` — solicitar ligação de nó, sujeita a política de segurança.
- `POST /mobile/v1/peers/{node_id}/approve` — aprovar par, apenas se o utilizador tiver permissão.

### Assistente
`POST /mobile/v1/assistant/messages`
Body: `{ "text": "..." }`.
Resposta: objeto estruturado da resposta IA. Ações sensíveis devem continuar a exigir confirmação explícita do utilizador e autorização no servidor.

## Regras de autorização obrigatórias
1. Cada token está associado a uma conta e a um dispositivo.
2. O servidor determina o utilizador pelo token; nunca aceitar `user_id` enviado pela APP como autoridade.
3. Validar propriedade/permissão em cada `node_id` e conversa. Não permitir acesso horizontal entre contas.
4. Hash de palavra-passe com Argon2id (preferível) ou bcrypt.
5. Tokens aleatórios, curtos, revogáveis; guardar apenas hash no backend.
6. Rate limit no registo, login, envio de mensagens e IA.
7. Limites de tamanho e validação de conteúdo em todos os pedidos.
8. Não registar palavras-passe, tokens ou conteúdo privado nos logs.
9. Mensagens P2P devem preservar a autenticação e a criptografia ponta a ponta do motor; a API não deve declarar entrega quando o motor não a confirmou.
10. CORS não substitui autenticação; para APP nativa, aplicar autenticação, TLS e autorização no servidor.

## Próxima extensão em tempo real (não consumida nesta fase)
Quando o backend estiver pronto, definir WebSocket autenticado em `/mobile/v1/realtime` para eventos de mensagens, presença e estado de ligação. A APP atual usa pedidos HTTP para carregar e enviar mensagens; não deve ser anunciado como tempo real até existir esta extensão.

## Mapeamento com a ORBILINK v0.4 atual
A v0.4 disponibiliza rotas internas em `/api/*` (status, identity, peers, messages, events, mesh e IA), mas não implementa utilizadores, tokens Bearer, isolamento por conta nem a camada `/mobile/v1/*`. O backend deve criar uma camada móvel autenticada que invoque os motores existentes de forma controlada. Não basta renomear ou fazer proxy aberto das rotas `/api/*`.


## Códigos de província usados pelo Mobile 1.0.0
A aplicação envia um código numérico estável de dois dígitos. O Core deve manter exatamente este mapeamento, sem depender da ordem alfabética apresentada no ecrã:

| Código | Província |
|---|---|
| 01 | Cabinda |
| 02 | Zaire |
| 03 | Uíge |
| 04 | Bengo |
| 05 | Luanda |
| 06 | Icolo e Bengo |
| 07 | Cuanza-Norte |
| 08 | Malanje |
| 09 | Lunda-Norte |
| 10 | Lunda-Sul |
| 11 | Cuanza-Sul |
| 12 | Benguela |
| 13 | Huambo |
| 14 | Bié |
| 15 | Moxico |
| 16 | Moxico Leste |
| 17 | Cuando |
| 18 | Cubango |
| 19 | Namibe |
| 20 | Huíla |
| 21 | Cunene |

**Obrigação do Core:** atribuir número em sequência/transação atómica, com restrição UNIQUE na base de dados e política definida para concorrência. A APP não deve fabricar números nem assumir que um pedido foi concluído sem resposta confirmada do Core.
