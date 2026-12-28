# ORBILINK Mobile 1.0.1

Aplicação Flutter Android cliente da plataforma ORBILINK.

## Funcionalidades nesta entrega
- Autenticação ORB-ID e armazenamento seguro do token.
- Descoberta de contactos e mensagens da Fase 3.
- Ecrã de videochamadas WebRTC com áudio/vídeo local e remoto.
- Sinalização autenticada de chamadas via API móvel ORBILINK.
- Controlador local de qualidade/áudio (AEC, NS, AGC via WebRTC).
- Palco visual 3D experimental.

## Dependências
Executar `flutter pub get`. Requer Flutter/Dart compatíveis com `pubspec.yaml`, Android SDK e permissões CAMERA/RECORD_AUDIO/INTERNET/MODIFY_AUDIO_SETTINGS.

## Integração
A APP depende dos endpoints `/mobile/v1/calls*` implementados no backend desta entrega. Configurar a URL base da API no ecrã da aplicação.

## Limitações
O vídeo é WebRTC 2D. O palco 3D é uma representação visual experimental, não reconstrução volumétrica. O motor IA inicial aplica processamento nativo de áudio e regras adaptativas; não contém ainda um modelo neural de avatar 3D. Para chamadas através de redes com NAT restritivo, configurar TURN.

Ver `docs/FASE_4_VIDEOCHAMADAS_3D_IA.md` para arquitetura, limitações e passos de teste.


## Fase 5 — ORBILINK 3D AI ENGINE (v0.5)

A v0.5 prepara a integração de reconstrução espacial da própria pessoa, sem avatar fictício. Inclui ponte Flutter para o módulo Android, contrato de frames de malha 3D, validação geométrica e consentimento de captura. O plugin Android de captura, a transmissão de malhas e o renderizador 3D remoto ainda precisam de implementação nativa; até lá, a videochamada mantém o fallback WebRTC 2D. Consulte `docs/FASE_5_ORBILINK_3D_AI_ENGINE.md`.


## v0.5.3 — profundidade real e fusão volumétrica experimental

O Android nativo inclui agora uma captura de profundidade ARCore (Raw Depth 16-bit), reprojeção métrica com intrínsecos/pose e fusão temporal voxelizada. Ver `android_native/README_RECONSTRUCAO_VOLUMETRICA.md` para integração e limites. A malha atual é da cena não segmentada; não deve ser descrita como reconstrução humana completa/fotorrealista.


## v0.5.4 — DUAL VISION ENGINE (protótipo)

Inclui seleção 3D Screen/Visão AR durante a chamada. A Visão AR abre a câmara traseira como feed local e sobrepõe a geometria espacial recebida, quando disponível. A compatibilidade com câmaras simultâneas depende do dispositivo. Esta entrega não equivale a projeção física nem a ARCore world-locked; consultar `docs/DUAL_VISION_ENGINE_v0.5.4.md`.


## ORBILINK MOBILE 1.0.0

Esta versão prepara a experiência móvel de identidade e contactos por número ORBILINK:
- Registo com província obrigatória (códigos 01–21).
- Leitura do número atribuído pelo Core na resposta de registo, incluindo resposta com objeto `user` aninhado.
- Ecrã de contactos com pesquisa por número ORBILINK e ação para guardar contacto.
- Estado do Core apresentado sem declarar ligação quando o estado não foi confirmado.
- Mantém autenticação Bearer, cache/sincronização, mensagens, WebRTC e módulos espaciais experimentais existentes.

### Dependências obrigatórias do Core
O Mobile 1.0.0 necessita que o Core implemente os endpoints de registo com atribuição de número e `/mobile/v1/contacts/lookup`, `/mobile/v1/contacts` e `GET /mobile/v1/contacts`. O contrato completo está em `docs/CONTRATO_API_MOVEL_FASE_2.md`. Sem o Core atualizado, a interface pode ser preparada, mas registo com número e gestão de contactos não podem ser confirmados como funcionais.

### Validação antes de distribuir
Executar `flutter pub get`, `flutter analyze` e `flutter build apk --release` num ambiente com Flutter e Android SDK. Testar com dois telemóveis e duas contas: registo em províncias diferentes, números distintos, pesquisa/adição cruzada, login noutro dispositivo e mensagens. Não distribuir como produção antes desses testes e da implementação dos endpoints no Core.

\n## Ligação ao ORBILINK CENTRAL v0.7 (PC local)
- A API móvel do Central escuta por defeito na porta TCP `8100` e usa o prefixo `/mobile/v1`.
- No Android físico, configurar `http://IP_DO_PC_NA_REDE:8100` no ecrã de autenticação. Não usar `localhost` nem `127.0.0.1`, porque esses endereços apontam para o próprio telefone.
- O PC e o telefone devem estar na mesma rede Wi-Fi/LAN durante o teste local; permitir a porta TCP 8100 na firewall do Windows.
- Para definir um endereço inicial na compilação: `flutter build apk --release --dart-define=ORBILINK_API_URL=http://192.168.1.X:8100`. O endereço guardado pelo utilizador tem prioridade.
- Antes de registar ou iniciar sessão, a APP confirma `GET /mobile/v1/health`.
- Contactos por número usam `POST /mobile/v1/contacts/lookup`, `POST /mobile/v1/contacts` e `GET /mobile/v1/contacts`, agora implementados no Core v0.7.
- Mensagens, sincronização, presença, WebSocket e sinalização WebRTC usam a mesma API móvel autenticada. Para chamadas fora da LAN, configurar HTTPS e TURN no servidor.
- `localhost` é reservado para processos que correm no próprio PC; o Android deve usar o IP do PC ou o domínio público quando a Central migrar para nuvem.


## Gerar APK no GitHub Actions

Consultar `GUIA_GERAR_APK_GITHUB.md`. O workflow em `.github/workflows/apk.yml` gera o APK release e publica-o em Actions → Artifacts.
