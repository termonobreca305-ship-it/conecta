# Integração ORBILINK MOBILE 1.0.2 ↔ CENTRAL v0.7.2

## Topologia nesta fase
- O servidor central corre no PC do utilizador.
- A API móvel corre separada do painel, em `0.0.0.0:8100`.
- O Android liga-se a `http://IP_DO_PC_NA_REDE:8100`; não usar `localhost`/`127.0.0.1` no telefone.
- A API móvel usa `/mobile/v1/*`, Bearer token e JSON. O painel administrativo não é exposto à APP.

## Arranque no PC
1. Executar `INICIAR_ORBILINK.bat` para preparar o ambiente.
2. Executar `INICIAR_API_MOVEL.bat`.
3. Consultar o IPv4 do adaptador Wi-Fi/LAN mostrado na janela.
4. Permitir TCP 8100 na Firewall do Windows para rede privada.
5. No Android, configurar `http://IP_DO_PC:8100` e tocar em testar/guardar.
6. O ecrã de autenticação valida `GET /mobile/v1/health` antes do registo/login.

## Endpoints alinhados
- Saúde: `GET /mobile/v1/health`
- Registo/login/sessão: `/auth/register`, `/auth/login`, `/auth/me`, `/auth/logout`
- Identidade e número: `/identity`, `/identity/number`
- Contactos por número: `POST /contacts/lookup`, `POST /contacts`, `GET /contacts`
- Pares e mensagens: `/peers`, `/peers/{id}/messages`
- Dispositivos e sincronização: `/devices/register`, `/devices/heartbeat`, `/sync/snapshot`, `/sync/push`
- Eventos: `/ws` (WebSocket autenticado), `/events`
- Chamadas: `/calls`, `/calls/incoming`, `/calls/{id}`, `/answer`, `/ice`, `/end`
- Configuração WebRTC: `/webrtc/config`
- Estado de rotas: `/network/routes`
- Estado resumido do Core: `GET /core`
- Actividade recente persistida: `GET /events`
- Estado Mesh publicado: `GET /mesh`
- Assistente móvel: `POST /assistant/messages` (modo de regras, não LLM)
- Estado resumido dos motores/serviços: `GET /core` (telemetria só é apresentada como actualizada quando existe publicação recente)
- Actividade recente: `GET /events` (derivada de mensagens e chamadas guardadas)
- Malha: `GET /mesh` (usa apenas medições publicadas e recentes)
- Assistente: `POST /assistant/messages` (modo de regras com respostas de identidade, estado e ajuda; não é ainda o Qwen/TinyLlama)

## Regras dos contactos e mensagens
A pesquisa devolve apenas ORB-ID, número e nome público. Adicionar contacto cria a relação no lado de quem adiciona. Para iniciar mensagens ou chamadas, os dois utilizadores têm de se adicionar mutuamente. A API verifica isso no servidor.

Mensagens entre contas ORBILINK usam Internet/rede local e não precisam de SMS de operadora. Para alcançar o PC fora da rede local é necessário acesso de rede ao servidor, DNS/HTTPS e regras de firewall/router adequadas. Para WebRTC através de NAT restritivo, configurar TURN.

## Estado e limitações conhecidas
- A APP já chama o cliente HTTP autenticado, regista o dispositivo, envia heartbeat, sincroniza cache e usa WebSocket com polling de recuperação.
- O servidor implementa a sinalização WebRTC; o áudio/vídeo é transportado entre os telemóveis por WebRTC, não passa pelo MQTT nem pelo endpoint HTTP.
- O assistente móvel responde agora em modo de regras para perguntas sobre identidade, estado e ajuda. A ligação ao motor generativo Qwen/TinyLlama ainda não está feita nesta API separada.
- `POST /peers/connect` continua indisponível: não é seguro fingir que um pedido P2P foi executado quando a API móvel não controla directamente o processo central.
- `/events` apresenta actividade persistida de mensagens e chamadas; `/mesh` e `/network/routes` dependem de medições recentes publicadas pelo 6G LAB. `/core` informa o estado da API e só apresenta telemetria de motores se o processo central publicar o ficheiro de estado esperado.
- A rota `/network/routes` pode devolver `unavailable` ou `stale` se não houver medições reais recentes do 6G LAB.
- Não foi possível executar `flutter analyze` nem compilar APK neste ambiente porque Flutter/Android SDK não estão instalados. O ZIP contém o código-fonte; a validação final exige `flutter pub get`, `flutter analyze`, `flutter test` e teste com dois Android.
- O endereço pode mudar no futuro para HTTPS/domínio da nuvem sem alterar os contratos da API; a APP permite guardar outro URL.
