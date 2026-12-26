# ORBILINK 3D AI ENGINE — Captura volumétrica por profundidade real

## O que esta etapa acrescenta

A v0.5.3 acrescenta um modo nativo Android baseado na ARCore Depth API:

- abre uma sessão ARCore e verifica `DepthMode.AUTOMATIC` no próprio dispositivo;
- obtém imagens `Raw Depth 16-bit` e respetiva imagem de confiança;
- converte pixels de profundidade em pontos métricos (metros), usando intrínsecos da câmara;
- transforma pontos do referencial da câmara para coordenadas do mundo usando a pose ARCore;
- integra observações de vários frames numa grelha voxel temporal;
- extrai uma superfície triangular voxelizada e emite `vertices` e `triangleIndices` pelo EventChannel já usado pelo Flutter;
- envia atualizações limitadas para não saturar a chamada WebRTC;
- encerra a captura e liberta a sessão/câmara quando o utilizador desliga.

O novo código está em `app/src/main/kotlin/com/orbilink/mobile/ArCoreVolumetricCapture.kt`.

## Limite importante: cena volumétrica não é ainda pessoa segmentada

Esta etapa mede profundidade real e reconstrói uma superfície 3D aproximada da cena observada. O payload marca explicitamente `semanticClass=unsegmented_scene`: ainda não existe uma máscara neural que separe exclusivamente a pessoa do fundo. Portanto, não se deve apresentar o resultado como digitalização humana completa nem como reconstrução fotorrealista/texturizada.

Para obter exclusivamente a pessoa, a próxima integração obrigatória é segmentação semântica de pessoa sincronizada com os frames de profundidade. Depois será necessário melhorar a fusão de superfície (TSDF ou método equivalente), preencher buracos de oclusão, capturar cor/textura e comprimir a malha num codec binário. A malha voxelizada desta versão é uma aproximação geométrica experimental.

## Compatibilidade e câmara

- Usa a câmara traseira do ARCore, não a câmara frontal CameraX.
- ARCore Depth API não está disponível em todos os Android. O motor verifica `session.isDepthModeSupported(Config.DepthMode.AUTOMATIC)` em runtime.
- O ARCore Depth API estima profundidade a partir do movimento da câmara e pode combinar sensores ToF quando existirem. O melhor desempenho é normalmente entre cerca de 0,5 m e 5 m; a pessoa deve permanecer relativamente imóvel enquanto o operador move lentamente o telemóvel à volta dela.
- Durante a digitalização, a faixa de vídeo frontal local é temporariamente suspensa para libertar a câmara; o áudio da chamada continua. Ao terminar, a aplicação tenta reabrir a câmara frontal.
- O modo atual é adequado para uma sessão de digitalização guiada, não para telepresença volumétrica contínua com a câmara frontal.

## Integração no projeto Android Flutter

1. Criar/usar o projeto Android Flutter (`flutter create .` apenas se ainda não existir a pasta `android/`, após cópia de segurança).
2. Copiar os fontes Kotlin de `android_native/app/src/main/kotlin/com/orbilink/mobile/` para `android/app/src/main/kotlin/com/orbilink/mobile/`.
3. Mesclar permissões, feature AR opcional e metadata de `AndroidManifest.permissions.xml` no manifesto real.
4. Mesclar `implementation "com.google.ar:core:1.49.0"` e dependências CameraX/MediaPipe no `android/app/build.gradle`.
5. Confirmar `minSdk` 24 ou superior e `compileSdk` compatível com as dependências.
6. Executar `flutter pub get`, `flutter analyze` e `flutter build apk --debug`.
7. Instalar Google Play Services for AR no dispositivo compatível.
8. Testar primeiro o botão **Digitalizar 3D** com consentimento; mover o telefone lentamente, sem movimentos bruscos.

## Teste e critérios de aceitação

- `isDepthModeSupported(AUTOMATIC)` tem de devolver true.
- Devem chegar frames com `depthMeters=true`, vértices finitos e índices triangulares válidos.
- `integratedVoxelCount` deve aumentar enquanto o telefone se move e observa novas superfícies.
- Ao terminar, a câmara ARCore deve ser libertada e a aplicação deve tentar restaurar a câmara frontal.
- Testar dois Android compatíveis, aquecimento, consumo de bateria/dados, perda de frames e chamada em redes móveis.

## Segurança e privacidade

- A digitalização exige consentimento explícito por chamada.
- Não grava imagens ou malhas em disco nesta implementação.
- O utilizador pode desligar a captura durante a chamada.
- A malha é enviada apenas pelo canal espacial WebRTC já negociado na chamada; não deve ser guardada no backend.

## Limitações conhecidas desta entrega

- Não há segmentação de pessoa: o fundo pode entrar na malha.
- A fusão é voxelização de superfície, não TSDF/Marching Cubes de qualidade de produção.
- Não há textura RGB, reconstrução de partes ocultas, nem escala corporal calibrada por referência externa.
- O envio continua a usar o protótipo JSON do DataChannel, não um codec binário otimizado.
- O código Android ainda precisa de compilação Gradle e teste físico; o ambiente de criação não tem SDK Flutter/Android configurado.
