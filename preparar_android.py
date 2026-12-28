"""Gera o projeto Android e aplica as configurações. Correr nesta pasta (precisa do Flutter)."""
import hashlib
import re
import shutil
import subprocess
import urllib.request
from pathlib import Path

RAIZ = Path(__file__).resolve().parent
PERMISSOES = ("INTERNET", "CAMERA", "RECORD_AUDIO", "MODIFY_AUDIO_SETTINGS", "ACCESS_NETWORK_STATE", "POST_NOTIFICATIONS")


def manifesto(texto):
    novas = "".join(f'    <uses-permission android:name="android.permission.{p}"/>\n'
                    for p in PERMISSOES if f"android.permission.{p}\"" not in texto)
    texto = texto.replace("<application", novas + "    <application", 1)
    if "usesCleartextTraffic" not in texto:     # só para testes em rede local
        texto = texto.replace("<application", '<application android:usesCleartextTraffic="true"', 1)
    if "com.google.ar.core" not in texto:
        texto = texto.replace("</application>",
                              '    <meta-data android:name="com.google.ar.core" android:value="optional"/>\n    </application>')
    return texto


def gradle(texto):
    texto = re.sub(r"(minSdk(Version)?\s*=?\s*)flutter\.minSdkVersion", r"\g<1>24", texto)
    if "com.google.ar:core" not in texto:
        deps = ["androidx.camera:camera-camera2:1.3.4", "androidx.camera:camera-lifecycle:1.3.4",
                "androidx.camera:camera-view:1.3.4", "com.google.mediapipe:tasks-vision:0.10.14",
                "com.google.ar:core:1.49.0"]
        texto += "\ndependencies {\n" + "".join(f'    implementation("{d}")\n' for d in deps) + "}\n"
    return texto


MODELO_URL = ("https://storage.googleapis.com/mediapipe-models/face_landmarker/"
              "face_landmarker/float16/1/face_landmarker.task")


def descarregar_modelo(app):
    destino = app / "src/main/assets/face_landmarker.task"
    if destino.exists():
        return
    destino.parent.mkdir(parents=True, exist_ok=True)
    print("A descarregar o modelo do rosto 3D...")
    parcial = destino.with_suffix(".parcial")
    urllib.request.urlretrieve(MODELO_URL, parcial)
    print("SHA-256:", hashlib.sha256(parcial.read_bytes()).hexdigest())
    parcial.replace(destino)


def aplicar(caminho, funcao):
    caminho.write_text(funcao(caminho.read_text(encoding="utf-8")), encoding="utf-8")


if __name__ == "__main__":
    flutter = shutil.which("flutter")
    if not flutter:
        raise SystemExit("Flutter não encontrado no PATH.")
    teste = RAIZ / "test" / "widget_test.dart"
    havia = teste.exists()
    subprocess.run([flutter, "create", "--platforms=android", "--org", "com.orbilink",
                    "--project-name", "mobile", "."], cwd=RAIZ, check=True)
    if not havia:
        teste.unlink(missing_ok=True)
    app = RAIZ / "android" / "app"
    destino = app / "src/main/kotlin/com/orbilink/mobile"
    destino.mkdir(parents=True, exist_ok=True)
    for f in (RAIZ / "android_native/app/src/main/kotlin/com/orbilink/mobile").glob("*.kt"):
        shutil.copy(f, destino / f.name)
    descarregar_modelo(app)
    aplicar(app / "src/main/AndroidManifest.xml", manifesto)
    aplicar(next(app.glob("build.gradle*")), gradle)
    subprocess.run([flutter, "pub", "get"], cwd=RAIZ, check=True)
    print("Pronto. Agora: flutter build apk")

# Nome visível no telefone
import re as _re
from pathlib import Path as _Path
_m = _Path(__file__).resolve().parent / 'android/app/src/main/AndroidManifest.xml'
_m.write_text(_re.sub(r'android:label="[^"]*"', 'android:label="Orbilink Mobile"', _m.read_text(encoding='utf-8')), encoding='utf-8')
