# ORBILINK Mobile — Fase 4: Videochamadas 3D + Motor IA

## O que foi acrescentado

### Backend FastAPI (`/mobile/v1`)
- `POST /calls`: cria uma chamada e publica a oferta SDP.
- `GET /calls/incoming`: lista chamadas recebidas pendentes.
- `GET /calls/{call_id}`: consulta o estado e a negociação da chamada.
- `POST /calls/{call_id}/answer`: publica a resposta SDP.
- `POST /calls/{call_id}/ice`: envia candidatos ICE.
- `GET /calls/{call_id}/ice?after=N`: recebe candidatos ICE do outro participante.
- `POST /calls/{call_id}/end`: termina a chamada.
- Acesso limitado aos dois participantes autenticados; só contactos aprovados podem iniciar chamadas.

### Android / Flutter
- Cliente de sinalização WebRTC.
- Captura de câmara e microfone.
- Vídeo local e remoto.
- Atender chamadas recebidas e iniciar chamadas.
- Controlos de microfone, câmara, altifalante e terminar.
- Palco visual 3D estilizado enquanto aguarda o vídeo remoto.

### Motor IA de chamadas
- Solicita cancelamento de eco (AEC), supressão de ruído (NS) e controlo automático de ganho (AGC) através do processamento nativo WebRTC.
- Contém um controlador adaptativo inicial baseado em perda de pacotes, jitter e RTT para recomendar perfis de qualidade.
- Nesta entrega o controlador é baseado em regras. Ainda não existe um modelo neural treinado para reconstruir rosto, voz ou vídeo em 3D.

## Limites técnicos importantes

1. A chamada de vídeo é WebRTC 2D real. O palco 3D desta versão é uma representação gráfica experimental, não é vídeo volumétrico nem holograma.
2. A reconstrução de avatar 3D a partir da câmara, rastreamento facial e sincronização labial por IA são etapas posteriores e exigem modelos próprios, avaliação de desempenho e consentimento explícito dos participantes.
3. A configuração inicial usa um servidor STUN público. Para chamadas fiáveis entre redes móveis, Wi-Fi com NAT restritivo ou operadoras diferentes, é necessário configurar um servidor TURN próprio/gerido e credenciais temporárias. STUN sozinho não garante ligação em todas as redes.
4. O backend usa polling HTTP para sinalização nesta fase. WebSocket e notificações push serão melhorias posteriores.
5. Não foi possível compilar APK nesta máquina porque Flutter/Dart SDK não estão instalados. O backend foi testado com pytest.

## Dependências Flutter

- `flutter_webrtc: ^0.12.11`
- `permission_handler: ^11.3.1`

O projeto de aplicação precisa de permissões Android para `CAMERA`, `RECORD_AUDIO`, `INTERNET` e `MODIFY_AUDIO_SETTINGS`. O plugin WebRTC também documenta os requisitos de configuração específicos da versão Android usada.

## Como testar

1. Atualizar o backend ORBILINK com o módulo `mobile/service.py` desta entrega.
2. Instalar as dependências Python (`pip install -r requirements.txt`).
3. Iniciar o servidor e confirmar `/mobile/v1/health`.
4. Gerar o projeto Android/Flutter e executar `flutter pub get`.
5. Declarar as permissões Android indicadas acima.
6. Instalar a APP em dois Android, com contas ORB-ID distintas.
7. Adicionar cada utilizador como contacto aprovado.
8. Abrir Chamadas num telemóvel e iniciar a videochamada para o outro.
9. Testar primeiro na mesma rede Wi-Fi. Só depois testar entre redes diferentes com TURN configurado.

## Segurança e privacidade

- A sinalização é autenticada com Bearer token.
- Apenas o chamador e o destinatário podem consultar SDP/ICE da chamada.
- A oferta e resposta SDP e os candidatos ICE não devem ser registados em logs públicos.
- O conteúdo audiovisual é transportado por WebRTC; para garantir confidencialidade, manter DTLS-SRTP ativo e validar certificados/implementação da biblioteca.
- O utilizador deve poder desligar câmara e microfone e terminar a chamada a qualquer momento.
