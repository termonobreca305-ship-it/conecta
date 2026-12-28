# Gerar o APK ORBILINK Mobile pelo GitHub Actions

## Estrutura obrigatória no repositório

O conteúdo desta pasta `ORBILINK_MOBILE` deve ficar na raiz do repositório GitHub. A raiz precisa conter diretamente:

- `.github/workflows/apk.yml`
- `pubspec.yaml`
- `lib/`
- `preparar_android.py`
- `android_native/`

Não deixe estes elementos dentro de uma segunda pasta `ORBILINK_MOBILE/`, pois o workflow executa os comandos na raiz do repositório.

## Gerar o APK

1. Abra o repositório ORBILINK Mobile no GitHub.
2. Envie/actualize os ficheiros mantendo a estrutura acima.
3. Abra **Actions**.
4. Escolha **ORBILINK Mobile - Gerar APK**.
5. Clique em **Run workflow** para iniciar manualmente. Também inicia automaticamente quando houver um `push`.
6. Aguarde o job **Compilar APK Android** terminar com sucesso.
7. Abra a execução concluída e descarregue o artefacto `ORBILINK-MOBILE-APK-...`.
8. Extraia o ZIP do artefacto. O ficheiro instalável é `app-release.apk`; `SHA256SUMS.txt` contém a soma de verificação.

## Configurar o endereço do Central

O APK não deve usar `localhost` para chegar ao PC. No Android, `localhost` representa o próprio telefone. Depois de instalar, configure no ecrã de ligação o endereço do PC, por exemplo `http://192.168.1.10:8100`, substituindo pelo IP real do PC. Permita a porta TCP 8100 na firewall do Windows.

Para acesso fora da rede local, é necessário um endereço público/ VPN e transporte protegido por HTTPS; chamadas WebRTC através de redes com NAT restritivo também precisam de TURN acessível.

## O que o workflow faz

- instala Flutter estável e Java 17;
- executa `preparar_android.py` para gerar a estrutura Android e integrar os ficheiros nativos existentes;
- resolve dependências;
- executa análise Dart (a análise é informativa e não bloqueia a compilação nesta primeira configuração);
- executa testes Flutter caso existam;
- compila `app-release.apk`;
- publica o APK e o SHA-256 como artefactos durante 30 dias.

**Importante:** a conclusão da compilação comprova que o APK foi gerado, não comprova por si só chamadas entre dois Android, SMS reais, acesso a hardware de rádio/satélite ou operação de todos os motores do Central. Esses recursos precisam de testes próprios no ambiente real.
