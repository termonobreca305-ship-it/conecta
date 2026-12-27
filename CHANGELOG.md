# Changelog ORBILINK Mobile

## 0.5.8+13
- O perfil mostra o número ORBILINK; contas sem número escolhem a província para o obter.

## 0.5.7+12
- Porta predefinida 8100 (API móvel do ORBILINK).

## 0.5.6+11 — Sincronização Mob ↔ Core
- Adicionado snapshot autenticado de sincronização entre o Android e o Core central.
- Adicionado envio de lotes de operações com identificadores idempotentes.
- Adicionada fila local persistente para mensagens e aprovação de contactos offline.
- Adicionado cache local do último snapshot confirmado.
- Sincronização automática no arranque, a cada 30 segundos, ao regressar ao primeiro plano e após eventos WebSocket.
- O estado móvel passou a ser guardado no ficheiro central `orbilink.db`.
- Migração automática e não destrutiva dos registos da antiga `mobile_users.db`.
- Mantidos WebRTC, sinalização WebSocket, fallback HTTP e módulos Dual Vision existentes.

## 0.5.5+10 — Sinalização em tempo real
- WebSocket autenticado e eventos de chamadas.
- Configuração centralizada STUN/TURN e fallback HTTP.


## 1.0.0+14 — Primeira versão móvel integrada (preparação)
- Atualizada a versão da aplicação para 1.0.0.
- Normalização da resposta de autenticação/registo para ler identidade devolvida dentro de `user` ou no objeto principal.
- O ecrã de registo deixa de mostrar silenciosamente “sem número”; informa quando o Core não atribui/devolve o número.
- Contactos: fluxo de pesquisa por número ORBILINK, visualização da identidade encontrada e ação para guardar contacto.
- O estado inicial do painel deixa de afirmar “Plataforma conectada” sem confirmação do Core.
- Atualizado o contrato da API com província obrigatória, atribuição central de número e endpoints de contactos.
- A integração efetiva depende da implementação destes endpoints no ORBILINK Core.

\n## 1.0.1 — Integração com Central v0.7
- URL inicial pode ser definida com `--dart-define=ORBILINK_API_URL=...`.
- Validação do endpoint `/mobile/v1/health` antes do registo/login.
- Cliente inclui leitura de estado das rotas `/mobile/v1/network/routes`.
- Documentada a topologia PC local → Android e migração futura para nuvem.
- API Central passa a implementar pesquisa, adição e listagem de contactos por número ORBILINK.

## 1.0.2 — 2026-12-27
- Actualizado o painel para consultar também estado Core e rotas durante a actualização dos dados.
- Resposta do Assistente apresentada de forma legível, incluindo indicação explícita de modo de regras.
- Contrato de integração actualizado para os novos endpoints de eventos, Mesh, Core e Assistente.
