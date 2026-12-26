# ORBILINK Mobile — Fase 3: teste entre dois Android

## Incluído nesta versão
- API móvel real no backend FastAPI: ORB-ID, login Bearer, dispositivos, presença e mensagens.
- Presença atualizada a cada 20 segundos; utilizadores ativos nos últimos 60 segundos aparecem como online.
- Descoberta de outros ORB-IDs, adicionar contacto, enviar/receber mensagens e estados enviada/em fila/entregue.
- A APP consulta as conversas a cada 3 segundos durante o teste.

## Preparar o servidor
1. Faça cópia de segurança do ORBILINK atual. Substitua a pasta `ORBILINK` pela pasta do pacote ou aplique os ficheiros novos `mobile/` e `main.py`.
2. Na pasta ORBILINK execute `pip install -r requirements.txt`.
3. No `.env`, defina `ORBILINK_HOST=0.0.0.0` para permitir acesso LAN (não exponha diretamente à Internet).
4. Inicie o servidor pelo método habitual. Permita a porta 8000 apenas na rede privada de testes.
5. Descubra o IP LAN do computador servidor. No telemóvel use `http://IP_DO_SERVIDOR:8000`, nunca `127.0.0.1`.

## Preparar os Android
1. Na pasta ORBILINK_MOBILE execute `flutter pub get`.
2. Se a pasta android ainda não existir, execute `flutter create --platforms=android .`.
3. Para testes HTTP em LAN, confirme que o Android permite cleartext traffic no manifesto de desenvolvimento. Em produção use HTTPS.
4. Compile e instale nos dois Android (`flutter run` ou APK de release).
5. Ligue ambos à mesma Wi-Fi do servidor e configure o mesmo URL da API.
6. Crie duas contas diferentes; guarde os ORB-IDs.
7. Aguarde que cada telemóvel apareça no separador Conversas do outro.
8. No A, toque em **Adicionar** no B; abra a conversa e envie uma mensagem.
9. No B, abra a conversa de A. O servidor marca a mensagem como entregue quando B consulta a conversa; o A verá o estado atualizado no próximo ciclo de consulta.

## Limite importante: Mesh
O teste de mensagens nesta fase usa retransmissão autenticada e armazenamento temporário no servidor (store-and-forward). O estado/rotas do motor Mesh do servidor ficam disponíveis para diagnóstico, mas os Android ainda não são nós diretos do protocolo P2P Mesh. Portanto, esta entrega **não comprova comunicação móvel multi-salto**. Para isso falta implementar no Android o protocolo P2P, handshake, criptografia, descoberta e encaminhamento Mesh.

## Segurança e significado dos estados
- Use apenas numa LAN de confiança. O tráfego de teste usa HTTP e as mensagens ficam armazenadas no SQLite do servidor; não são ainda cifradas ponta a ponta entre os dois telemóveis. Não envie dados sensíveis.
- Antes de produção: HTTPS, limitação de tentativas, gestão/revogação de dispositivos, recuperação de conta, auditoria e cifragem E2E com chaves dos clientes.
- `Entregue` significa que o dispositivo destinatário consultou a conversa; não significa que a pessoa leu a mensagem.
- Não foi possível testar fisicamente dois Android neste ambiente. O pacote fornece o backend, o cliente e o roteiro para a validação nos dispositivos reais.
