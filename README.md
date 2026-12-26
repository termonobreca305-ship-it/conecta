# ORBILINK Mobile 0.4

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
