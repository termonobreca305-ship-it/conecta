# ORBILINK Mobile v0.5 — ORBILINK 3D AI ENGINE

## Objetivo

Evoluir a videochamada da v0.4 para telepresença humana tridimensional. O alvo é reconstruir a própria pessoa capturada pela câmara — rosto, geometria, pose e expressões — e não substituir a pessoa por um avatar genérico.

## O que mudou nesta v0.5

- Versão Flutter atualizada para `0.5.0+5`.
- Removido o palco gráfico que desenhava uma pessoa fictícia. Enquanto não existe um fluxo 3D válido, a interface mostra o vídeo real ou um estado de espera, sem fingir que existe reconstrução.
- Criado `SpatialReconstructionEngine`, ponte Flutter para o módulo nativo Android.
- Definido contrato de eventos espaciais: vértices 3D, índices triangulares, matriz de pose e coeficientes de expressões (`blendShapes`).
- Validação dos frames recebidos: valores finitos, limites de geometria, índices dentro dos vértices e matriz de pose com 16 valores.
- Incluído pedido de consentimento explícito antes de iniciar a captura espacial e controlo para a desligar.
- Mantida a chamada de vídeo WebRTC da v0.4 como fallback, sem interromper a chamada se o motor espacial não estiver instalado.

## Estado real da implementação

**Implementado nesta entrega:** contrato Dart do motor espacial, ponte MethodChannel/EventChannel, validação dos dados geométricos, fluxo de consentimento e integração do estado do motor na interface de chamada. A representação falsa de avatar foi removida.

**Ainda não implementado/validado:** o plugin Android nativo que captura malha facial/corporal, a inferência neural de reconstrução volumétrica, a transmissão de malhas entre os dois participantes, o renderizador 3D remoto e a sincronização labial baseada em áudio. Portanto, esta versão é a fundação de integração do motor 3D, não uma chamada volumétrica concluída. Sem o módulo nativo, a chamada permanece vídeo WebRTC 2D.

## Contrato do módulo Android

O módulo Android deve registar:

- `MethodChannel("orbilink/spatial_capture")`
  - `isAvailable` → `bool`
  - `startCapture({consentGranted: true, profile: "telepresence"})` → `bool`
  - `stopCapture()` → `void`
- `EventChannel("orbilink/spatial_frames")`
  - emite mapas com a estrutura abaixo.

Exemplo conceptual do evento (dados de geometria, não dados de uma pessoa real):

```json
{
  "sequence": 12,
  "timestampUs": 123456789,
  "vertices": [0.0, 0.1, 0.2, 0.1, 0.2, 0.3],
  "triangleIndices": [0, 1, 2],
  "blendShapes": [0.0, 0.2],
  "poseMatrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
}
```

- `vertices`: sequência XYZ em metros no espaço local.
- `triangleIndices`: índices dos vértices que formam triângulos.
- `blendShapes`: coeficientes normalizados de expressões, com ordem documentada pelo módulo nativo.
- `poseMatrix`: matriz 4×4 opcional.
- `sequence` e `timestampUs`: ordenação e sincronização temporal.

O plugin nativo deve fornecer uma implementação real usando APIs de rastreamento/captura compatíveis com o dispositivo (por exemplo, ARCore/MediaPipe ou tecnologia equivalente). Rastreamento facial 2D sozinho não equivale a reconstrução volumétrica do corpo. Para telepresença de corpo inteiro, será necessário estimar geometria e profundidade; dispositivos sem sensor de profundidade terão limitações.

## Arquitetura de destino

1. **Face Tracking:** pontos faciais e orientação da cabeça em tempo real.
2. **Body/Depth Capture:** pose corporal e profundidade; usar sensor de profundidade quando disponível e estimativa monocular quando não.
3. **3D Reconstruction:** gerar malha temporal da pessoa, preservando a aparência real.
4. **Expression & Lip Sync:** animar a malha com coeficientes faciais e sincronização com áudio.
5. **Spatial Transport:** comprimir e transmitir geometria/atualizações por canal de dados WebRTC, com controlo de taxa e recuperação de perdas.
6. **Remote Renderer:** reconstruir a pessoa no dispositivo receptor, permitindo perspetiva e profundidade.

## Requisitos para a próxima etapa

- Criar o projeto Android nativo e implementar os dois canais acima.
- Selecionar modelo de face/body tracking e modelo de reconstrução, com licença compatível.
- Definir formato binário comprimido para malhas; não enviar JSON de vértices em produção.
- Integrar DataChannel WebRTC para geometria, mantendo áudio/vídeo de segurança.
- Criar renderizador 3D remoto e sincronização temporal.
- Testar em dois Android físicos, incluindo desempenho, aquecimento, consumo de dados e redes móveis.
- Configurar TURN para chamadas entre NATs/operadoras diferentes.

## Privacidade e segurança

- A captura espacial começa apenas após consentimento explícito e pode ser desligada durante a chamada.
- Não guardar malhas faciais/corporais por defeito.
- Não confundir rastreamento de pontos faciais com identificação biométrica da identidade.
- Se futuramente houver reconhecimento de identidade, deve ser uma função separada, opcional, com finalidade clara e proteção reforçada.
- Usar transporte WebRTC protegido e autenticação da sessão ORBILINK.

## Testes e validação

A máquina de desenvolvimento desta entrega não tem Flutter/Dart SDK. Por isso, ainda não foi possível executar `flutter pub get`, `flutter analyze` ou gerar APK. O programador deve executar esses comandos no ambiente Flutter e implementar o bridge Android antes de testar captura espacial real. A ausência do plugin deve produzir fallback para vídeo normal, nunca uma pessoa 3D inventada.

## Atualização de implementação — integração de malha v0.5.1

Foi acrescentado no cliente Flutter:

- Canal de dados WebRTC `orbilink-spatial-v1` (não ordenado e sem retransmissões) para transportar atualizações espaciais com baixa latência.
- Serialização/validação do frame espacial recebido do motor nativo.
- Limite defensivo de tamanho e envio limitado a 10 frames por segundo para não saturar a chamada.
- Renderizador de malha por projeção em perspetiva no dispositivo recetor. O renderizador desenha os vértices e triângulos recebidos; não inventa geometria humana.
- O vídeo WebRTC continua como fallback até chegar uma malha espacial válida.

### O que continua a exigir integração nativa e validação

Este ZIP não contém um modelo de IA treinado nem um plugin Android funcional de captura. O `MethodChannel`/`EventChannel` continua a ser a fronteira de integração que o plugin Android deve implementar. Assim, a captura facial nativa e a reconstrução volumétrica real ainda não podem ser consideradas concluídas. Também não existe ainda sincronização de áudio com blendshapes nem codec binário de malha; a versão atual usa JSON sobre DataChannel apenas como protótipo de integração e impõe limites baixos de geometria.

Para ativar captura real, o programador Android precisa implementar `orbilink/spatial_capture` e `orbilink/spatial_frames` com rastreamento facial/corporal e profundidade compatíveis com o dispositivo, emitir `vertices`, `triangleIndices`, `blendShapes` e `poseMatrix`, e validar em dois Android. Para produção, substituir JSON por codec binário comprimido, acrescentar controlo de congestionamento, autenticação/criptografia ponta a ponta do canal de dados e sincronização temporal áudio-malha.

## Atualização v0.5.2 — Motor facial nativo
Foi acrescentado o plugin Android Kotlin `OrbilinkSpatialPlugin`, baseado em CameraX e MediaPipe Face Landmarker. O plugin captura a câmara frontal após consentimento, calcula landmarks faciais 3D relativos e blendshapes, e emite frames pelo EventChannel já consumido pelo Flutter e pelo canal de dados WebRTC.

**Limite:** landmarks faciais não equivalem a reconstrução volumétrica completa de uma pessoa. A implementação atual transmite uma nuvem de pontos da face. O eixo Z é relativo ao modelo. A reconstrução volumétrica da cabeça/corpo com escala real exige depth sensing (ARCore Depth ou sensor ToF compatível), calibração, fusão multi-frame e geração de superfície/textura. Não está declarada como concluída nesta versão.

Ver `android_native/README_INTEGRACAO.md` para dependências, modelo MediaPipe e passos de integração/compilação.


## Atualização v0.5.3 — ARCore Depth e fusão voxelizada

Foi adicionado `ArCoreVolumetricCapture.kt`, que verifica suporte real a `DepthMode.AUTOMATIC`, lê Raw Depth 16-bit e confidence, converte pixels para coordenadas métricas com intrínsecos e pose ARCore, acumula observações em voxels e extrai uma superfície triangular aproximada. O fluxo é acionado por `startVolumetricCapture` e desligado por `stopCapture`. A captura usa a câmara traseira; a faixa de vídeo frontal local é suspensa durante a digitalização e reaberta no final.

**Limite obrigatório:** esta é uma reconstrução métrica experimental da cena observada, ainda sem segmentação semântica da pessoa. O fundo pode entrar na malha. Não há ainda textura RGB, reconstrução de partes ocultas, TSDF/Marching Cubes de produção, nem codec binário. O código Android não foi compilado neste ambiente; é necessário Gradle/Flutter e teste físico em dispositivo ARCore Depth compatível.
