# ORBILINK DUAL VISION ENGINE — integração v0.5.4

## O que foi acrescentado nesta entrega

- Seletor no ecrã de chamada: **3D Screen** e **Visão AR**.
- 3D Screen apresenta a geometria espacial recebida pelo DataChannel WebRTC; se não houver geometria, mantém o vídeo remoto como fallback.
- Visão AR tenta abrir a câmara traseira como feed local de ambiente e desenha a geometria 3D remota por cima.
- A captura da câmara traseira requer consentimento e é local; não é enviada ao outro participante.
- Ao terminar a chamada, o feed traseiro é libertado.

## Limitações importantes

1. **Câmaras simultâneas:** Android e hardware variam. Muitos aparelhos não permitem manter a câmara frontal WebRTC e abrir a traseira ao mesmo tempo. O app captura a falha, informa o utilizador e mantém a chamada; a compatibilidade deve ser medida em cada modelo.
2. **AR ainda não está ancorado ao mundo:** nesta versão, a malha remota é uma sobreposição no ecrã da câmara traseira. Ainda não existe transformação de coordenadas da malha remota para âncoras ARCore, deteção de planos, escala calibrada ou oclusão física.
3. **Reconstrução humana:** o Face Landmarker fornece landmarks faciais, não uma malha corporal fotorrealista. A fusão ARCore existente reconstrói superfícies da cena e não separa automaticamente a pessoa do fundo.
4. **Modelo MediaPipe:** o ficheiro `face_landmarker.task` continua a ter de ser fornecido e colocado em `android/app/src/main/assets/`, conforme o README de integração.
5. **Projeto Android:** o ZIP contém o código Flutter e a camada nativa em `android_native/`, mas não contém o projeto Android Flutter completo (`android/settings.gradle`, `android/app/build.gradle`, etc.). É necessário mesclar os ficheiros nativos/dependências no projeto Android de compilação.

## Testes obrigatórios

- `flutter pub get`
- `flutter analyze`
- `flutter test`
- `flutter build apk --debug`
- Testar câmara frontal + traseira simultâneas em cada modelo-alvo.
- Testar alternância Screen/AR, recusa de permissão, erro de câmara e encerramento da chamada.
- Testar DataChannel entre dois telefones e validar que a malha recebida é realmente do participante remoto.

## Nota de implementação

O modo AR desta versão é um protótipo de visualização sobre feed traseiro, não um projetor físico. O telefone não projeta luz pela lente da câmara. Para AR espacial real, a próxima etapa é integrar ARCore Session/Camera background, plane tracking, anchors, matriz de pose e conversão das coordenadas remotas para o referencial do dispositivo receptor.
