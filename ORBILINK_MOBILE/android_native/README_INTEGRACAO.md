# Integração nativa Android — ORBILINK 3D AI ENGINE

## O que esta camada entrega
- Captura nativa pela câmara frontal com CameraX.
- Inferência MediaPipe Face Landmarker no Android.
- Até 478 pontos faciais 3D relativos por frame, blendshapes e sequência temporal.
- Emissão pelo EventChannel `orbilink/spatial_frames` para a aplicação Flutter.
- Consentimento explícito antes de iniciar a captura.

## Limite técnico que não deve ser confundido
Esta implementação é captura facial 3D baseada em landmarks (nuvem de pontos da superfície facial). O eixo Z do Face Landmarker é relativo, não é profundidade métrica. Isto NÃO é ainda reconstrução volumétrica integral da cabeça/corpo nem digitalização volumétrica de uma pessoa. Para isso será necessário acrescentar sensor de profundidade/ARCore Depth ou captura multi-view, calibração métrica, reconstrução de superfície (por exemplo TSDF/mesh fusion), texturização e encoder espacial. Não inventar profundidade ou preencher corpo com um avatar.

## Passos de integração
1. Criar/usar o projeto Android Flutter com `flutter create .` dentro de ORBILINK_MOBILE (fazer cópia de segurança antes).
2. Copiar todos os ficheiros Kotlin de `app/src/main/kotlin/com/orbilink/mobile/` (incluindo `MainActivity.kt`, `OrbilinkSpatialPlugin.kt` e `ArCoreVolumetricCapture.kt`) para `android/app/src/main/kotlin/com/orbilink/mobile/`.
3. Se o package/namespace do app for diferente, ajustar a primeira linha `package` e o caminho.
4. Mesclar as permissões de `AndroidManifest.permissions.xml` no `android/app/src/main/AndroidManifest.xml`.
5. Mesclar as dependências de `app/build.gradle.dependencies.gradle` no bloco `dependencies` do `android/app/build.gradle`.
6. Criar `android/app/src/main/assets/` e colocar ali o modelo oficial `face_landmarker.task` do pacote MediaPipe Face Landmarker. O modelo não é redistribuído neste ZIP; obter o modelo oficial e respeitar a licença aplicável.
7. Garantir `minSdk` compatível com CameraX/MediaPipe (recomendado 24 ou superior).
8. Executar `flutter pub get`, `flutter analyze` e `flutter build apk --debug`.

## Protocolo Flutter
- Método `isAvailable`
- Método `startCapture` com `{ consentGranted: true }`
- Método `stopCapture`
- EventChannel emite mapas com `vertices`, `blendShapes`, `sequence`, `timestampUs`, `geometryType`.

## Teste físico
- Android com câmara frontal, boa iluminação e modelo instalado.
- Dar permissão à câmara e aceitar explicitamente a captura.
- Verificar que chegam frames e que a contagem de landmarks é consistente.
- Testar encerramento da captura e confirmar que a câmara é libertada.

## Segurança e privacidade
A captura só começa com consentimento. O plugin não grava vídeo nem guarda landmarks em disco. A aplicação deve mostrar indicador visível de captura e parar o motor quando a chamada termina. O envio dos dados espaciais ao outro participante deve continuar sujeito ao consentimento de partilha espacial.

## Reconstrução por profundidade real (v0.5.3)
Consultar `README_RECONSTRUCAO_VOLUMETRICA.md`. O módulo `ArCoreVolumetricCapture.kt` utiliza ARCore Depth API (câmara traseira), depth 16-bit, confiança, intrínsecos e pose para acumular uma superfície voxelizada em metros. A API é verificada em runtime e não existe em todos os telemóveis. A malha é da cena não segmentada; ainda não equivale a uma pessoa isolada/fotorrealista.
