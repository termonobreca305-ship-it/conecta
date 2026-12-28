# ORBILINK Mob ↔ ORBILINK Core — Sincronização v0.5.6

## Objetivo
Manter o ORBILINK Mob ligado ao estado autoritativo do ORBILINK Core, com sincronização nos dois sentidos e tolerância a interrupções temporárias de Internet.

## Arquitetura
- A base móvel passa a partilhar o ficheiro central `orbilink.db` do ORBILINK Core.
- Na inicialização, os registos existentes em `mobile_users.db` são migrados para `orbilink.db` com `INSERT OR IGNORE`; o ficheiro antigo não é apagado.
- O Android conserva uma fila local de operações pendentes e uma cópia local do último snapshot confirmado.
- A sincronização usa HTTPS/HTTP autenticado por Bearer Token; o WebSocket apenas avisa que há alterações. O Mob volta a consultar o snapshot por HTTP.
- O ciclo automático executa no arranque, a cada 30 segundos, quando a aplicação regressa ao primeiro plano e após eventos `sync.changed`.

## Endpoints
- `GET /mobile/v1/sync/snapshot?device_id=...` — devolve identidade, contactos, pares, até 500 mensagens recentes, chamadas recebidas, cursor e estado do Core.
- `POST /mobile/v1/sync/push` — envia um lote de até 100 operações pendentes.
- `WS /mobile/v1/ws` — notifica alterações para acelerar a sincronização; o polling HTTP permanece como fallback.

## Operações offline suportadas
- `message.send`: mensagem guardada localmente e enviada quando a ligação regressar.
- `contact.approve`: pedido de aprovação guardado localmente e enviado quando a ligação regressar.

Cada operação tem `op_id`; o Core grava o efeito e o resultado na mesma transação SQLite, com reserva de escrita (`BEGIN IMMEDIATE`), para evitar duplicação em reenvios concorrentes ou repetidos. O dispositivo tem de estar registado e associado ao ORB-ID autenticado.

## Dados sincronizados no snapshot
- Identidade do utilizador.
- Contactos guardados pelo utilizador e pares conhecidos.
- Histórico recente de mensagens (máximo 500 por utilizador).
- Chamadas recebidas pendentes.
- Estado resumido do Core: nó central, nós conhecidos, estatísticas Mesh e contador de mensagens do Core.

## Segurança e consistência
- Todas as rotas de sincronização exigem sessão Bearer válida.
- O `device_id` tem de pertencer ao utilizador autenticado.
- O servidor é a fonte de verdade; o cache local é uma cópia de leitura e uma fila de operações ainda não confirmadas.
- Operações não suportadas ou inválidas são devolvidas como `rejected`; não são silenciosamente tratadas como concluídas.

## Limites desta fase
- Chamadas de áudio/vídeo não são enfileiradas offline; dependem de ligação ativa.
- A fila offline está implementada para mensagens e aprovação de contactos, não para todos os comandos possíveis da aplicação.
- A sincronização periódica requer que a aplicação esteja aberta ou volte ao primeiro plano; não foi configurado um serviço Android de execução permanente.
- O snapshot é completo para os domínios listados, mas ainda não sincroniza ficheiros multimédia, reconstrução 3D, modelos IA ou todos os dados internos de cada motor.
- Flutter/Dart SDK não está disponível neste ambiente; é necessário executar `flutter analyze` e `flutter build apk` num ambiente Android/Flutter antes de distribuir a aplicação.


## Compatibilidade com Mobile 1.0.0
O snapshot deve preferencialmente incluir `contacts` como lista de contactos ORBILINK guardados pelo utilizador. A APP mantém fallback temporário para `peers` durante a migração. A lista canónica deve ser a relação de contactos por conta, e não todos os dispositivos/nós descobertos na rede.
