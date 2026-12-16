# Cámara Wi-Fi barata → celular, grabación y alertas a Telegram

Cómo convertí una cámara Wi-Fi china (de las que solo funcionan con su app lenta) en un sistema con:

- 📱 **Video en vivo con audio en el celular**, desde cualquier lugar, en un toque (botón fijado en Telegram).
- 🚶 **Aviso a Telegram con foto** cuando una **persona** pasa frente a la cámara (no por gatos, sombras ni coches).
- 💾 **Grabación continua de 2 días** y clips de personas por 7 días, con línea de tiempo.
- 🔒 **Nada expuesto a internet**: todo viaja por [Tailscale](https://tailscale.com).

Todo corre en una PC con Linux que ya tenía en casa (Debian 13, Intel i5 de 8.ª gen con gráfica integrada), con Docker. Costo de software: $0.

## Cómo funciona

```text
Cámara Wi-Fi (RTSP)
      │
      ▼
  ffmpeg ──► MediaMTX ──┬──► camara1        (1080p)  ──► Frigate: graba
                        ├──► camara1_sub    (360p)   ──► Frigate: detecta personas ──► frigate-notify ──► Telegram 📸
                        └──► camara1_movil  (1080p + audio Opus) ──► WebRTC ──► navegador del celular (vía Tailscale)
```

- **[MediaMTX](https://github.com/bluenviron/mediamtx)** recibe el video y lo reparte. La cámara solo atiende una conexión.
- **[Frigate](https://frigate.video)** detecta personas con la gráfica Intel (OpenVINO), graba y tiene línea de tiempo.
- **[frigate-notify](https://github.com/0x2142/frigate-notify)** manda la foto de cada detección a un bot de Telegram.
- **Tailscale** conecta el celular con la PC como si estuvieran en la misma red, sin abrir puertos en el módem.

## Requisitos

- PC con Linux siempre encendida, Docker y Docker Compose.
- Gráfica Intel integrada (para OpenVINO/VAAPI). Sin ella funciona, pero la detección usa más CPU.
- Una cámara que dé **RTSP**. ⚠️ Muchas cámaras de app Tuya/Smart Life **no** lo tienen. Las de app **AJCloud** (Wansview, Galayou) sí, en el puerto **10554**.
- Tailscale instalado en la PC y en el celular.
- Un bot de Telegram (gratis, con @BotFather).

## Paso a paso

### 1. Encontrar la cámara y confirmar que da RTSP

```bash
sudo apt install -y nmap ffmpeg
sudo nmap -p 554,8554,10554 --open 192.168.1.0/24
ffprobe -rtsp_transport tcp rtsp://IP_DE_TU_CAMARA:10554/live/ch0
```

Si `ffprobe` muestra `Video: h264 ... 1920x1080`, ya la tienes. `/live/ch1` suele ser el flujo chico (640x360).

### 2. MediaMTX

```bash
cd mediamtx
# edita mediamtx.yml y cambia IP_DE_TU_CAMARA
docker compose up -d
docker logs --tail 20 camaras-mediamtx
```

Debes ver `stream is available and online` para `camara1`, `camara1_sub` y `camara1_movil`.

Video en vivo desde el celular (con Tailscale encendido): `http://NOMBRE_DE_TU_PC:8889/camara1_movil`

### 3. Frigate + avisos a Telegram

```bash
cd frigate
cp notify/config.example.yml notify/config.yml
chmod 600 notify/config.yml
# llena chatid, token y public_url en notify/config.yml
docker compose up -d
docker logs frigate 2>&1 | grep -i password   # contraseña inicial del usuario admin
```

Interfaz web: `https://NOMBRE_DE_TU_PC:8971`

### 4. Botón "Ver en vivo" fijado en Telegram

Así el acceso directo vive en el chat del bot y no dependes de accesos directos del navegador. Los `read` piden los datos sin dejarlos en el historial:

```bash
read -rsp "Token del bot: " TG_TOKEN; echo
read -rp "Tu chat ID: " TG_CHAT
TS_IP=$(tailscale ip -4)
MSG_ID=$(curl -s "https://api.telegram.org/bot$TG_TOKEN/sendMessage" \
  --data-urlencode "chat_id=$TG_CHAT" \
  --data-urlencode "text=📹 Cámara de la entrada" \
  --data-urlencode "reply_markup={\"inline_keyboard\":[[{\"text\":\"▶️ Ver en vivo\",\"url\":\"http://$TS_IP:8889/camara1_movil\"}]]}" \
  | grep -o '"message_id":[0-9]*' | cut -d: -f2)
curl -s "https://api.telegram.org/bot$TG_TOKEN/pinChatMessage" \
  --data-urlencode "chat_id=$TG_CHAT" --data-urlencode "message_id=$MSG_ID"
```

### 5. Vigilante (aviso si la cámara se cae)

Después de un apagón, la cámara puede quedar trabada o con otra IP. El script de [`vigilante/`](vigilante/) revisa cada minuto: si la cámara cambió de IP la corrige sola, y si lleva 5 minutos sin video te avisa a Telegram (y otra vez cuando regresa). Instrucciones en [`vigilante/README.md`](vigilante/README.md).

## Problemas que encontré (y cómo se resolvieron)

| Síntoma | Causa | Solución |
|---|---|---|
| La app de la cámara tarda 2–3 min en conectar | Se conecta por la nube del fabricante | Leer el RTSP local: abre en segundos |
| HLS (puerto 8888) se traba cada 3 s y se corta | HLS es delicado con cámaras baratas y por Tailscale | Usar **WebRTC** (puerto 8889) |
| WebRTC se ve pero sin audio | La cámara manda AAC y WebRTC no lo acepta | ffmpeg convierte **solo el audio** a Opus (`camara1_movil`) |
| La cámara se reconecta cada ~30 s con `expected '$'` | La cámara responde mal a los keepalive de RTSP por TCP | Que **ffmpeg** jale la cámara (`runOnInit`), no el cliente de MediaMTX |
| `461 Unsupported transport` | La cámara no acepta RTSP por UDP | Quedarse en TCP |
| frigate-notify: `No alerting methods have been configured` | La sección se llama `alerts`, no `alert` | Corregir la palabra |
| Frigate en **"safe mode"**, sin avisos ni grabación | `record: retain: days:` ya no existe en Frigate 0.16+ | Usar `record: continuous: days:` |
| No había grabación de una hora sin detecciones | Por defecto la grabación continua está apagada (0 días) | `continuous: days: 2` |
| Tras un apagón la cámara sigue en el Wi-Fi pero no manda video (ffmpeg sale con código 183) | El RTSP de la cámara se traba al reiniciar | Abrirla en su app o reiniciarla; el **vigilante** te avisa |
| La cámara puede cambiar de IP y el módem no deja fijarla | DHCP del módem | El **vigilante** la busca por su MAC y corrige la IP |
| Video entrecortado, pings de hasta 3 s y la imagen 1080p no arranca (código 183), aunque la cámara sí responde | El módem tenía el canal Wi-Fi de 2.4 GHz en **Auto** y tras un apagón eligió uno saturado (el 5, que se encima con el 1 y el 6) | Fijar el canal en **1, 6 u 11** (el más libre) en la página del módem. Antes de comprar un repetidor, medir con `ping` y ver el RSSI de la cámara en el módem |
| Chrome dice "No seguro" en Frigate | Certificado autofirmado | Activar HTTPS en Tailscale y usar `tailscale serve` |

Con el Wi-Fi débil se notan más los cortes: si puedes, acerca el repetidor a la cámara o usa cámara con cable.

## Seguridad

- **No abras puertos en el módem.** Todo va por Tailscale.
- La cámara da RTSP **sin contraseña** dentro de tu red: protege tu Wi-Fi (WPA2/WPA3, contraseña larga, WPS apagado).
- `frigate/notify/config.yml` lleva el token del bot: está en `.gitignore`.
- Cuando `ffprobe` falla, imprime la URL completa **con la contraseña**. Revisa la salida antes de pegarla en un chat o un issue.

## Siguiente fase

Cámaras analógicas HDCVI con cable UTP y baluns a un DVR con RTSP, que se agregan a MediaMTX/Frigate igual que esta.

---

Hecho por Diego Alvarez ([@diegoalmu](https://github.com/diegoalmu)) con ayuda de Claude.
