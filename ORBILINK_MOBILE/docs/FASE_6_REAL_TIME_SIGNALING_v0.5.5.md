# ORBILINK Mobile v0.5.5 — Real-Time Signaling

## Implementado nesta evolução
- Canal WebSocket autenticado por token Bearer em `/mobile/v1/ws`.
- Eventos privados por ORB-ID: `call.incoming`, `call.answered`, `call.ice` e `call.ended`.
- A APP Flutter abre o canal de eventos no ecrã de chamadas e durante a chamada.
- Os eventos recebidos acionam a sincronização de SDP/ICE pela API autenticada.
- O polling HTTP continua ativo como fallback para perda do WebSocket.
- Configuração ICE obtida do backend em `/mobile/v1/webrtc/config`.
- STUN público de desenvolvimento mantido; TURN pode ser configurado por variáveis de ambiente.

## Configurar TURN
Definir no ambiente do servidor:
- `ORBILINK_TURN_URLS`: lista separada por vírgulas de URLs `turn:`/`turns:`.
- `ORBILINK_TURN_USERNAME`: utilizador TURN.
- `ORBILINK_TURN_CREDENTIAL`: credencial TURN.

O backend só publica TURN quando as três configurações estão preenchidas. Não colocar credenciais TURN no código Flutter nem no repositório.

## Instalação e validação
1. Atualizar a pasta `ORBILINK` preservando o ficheiro de base de dados e o `.env` de produção.
2. Instalar dependências com `pip install -r requirements.txt`.
3. Reiniciar o servidor.
4. Na pasta `ORBILINK_MOBILE`, executar `flutter pub get`.
5. Compilar e instalar nos dois Android.
6. Iniciar sessão com dois ORB-ID diferentes e testar chamada na mesma Wi-Fi.
7. Repetir com redes diferentes e TURN configurado.
8. Verificar logs e estados ICE/WebRTC nos dois dispositivos.

## Segurança e limites
- WebSocket exige sessão Bearer válida; cada evento é enviado apenas ao outro participante da chamada.
- WebSocket transporta notificações de sinalização, não áudio/vídeo.
- Áudio/vídeo continuam a ser transportados pelo WebRTC.
- O polling HTTP foi mantido como recuperação; a aplicação não depende exclusivamente do WebSocket.
- TURN não está ativo por defeito: o administrador precisa fornecer um serviço TURN real e credenciais válidas.
- Ainda não foi possível executar Flutter analyze, gerar APK ou testar dois Android físicos neste ambiente.
- Esta entrega não comprova P2P em todas as redes, Mesh móvel ou operação comercial.
