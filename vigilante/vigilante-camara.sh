#!/bin/bash
# Vigilante de la cámara de la entrada.
# Corre cada minuto (systemd timer). Si no hay video:
#   - a los 3 min busca la cámara por su MAC y, si cambió de IP, corrige MediaMTX
#   - a los 5 min avisa a Telegram; cuando regresa el video, avisa que regresó.
# Usa el mismo bot que frigate-notify (lee token y chatid de su config).

CARPETA="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"   # raíz del repo
CONF="$CARPETA/mediamtx/mediamtx.yml"
NOTIFY="$CARPETA/frigate/notify/config.yml"
CAM_MAC="aa:bb:cc:dd:ee:ff"   # MAC de tu cámara (sale en: sudo nmap -sn 192.168.1.0/24)
RED="192.168.1.0/24"         # tu red local
ESTADO="/var/lib/vigilante-camara"
mkdir -p "$ESTADO"

avisar() {
  local token chat
  token=$(awk '/^[[:space:]]*token:/{print $2}' "$NOTIFY")
  chat=$(awk '/^[[:space:]]*chatid:/{print $2}' "$NOTIFY")
  [ -z "$token" ] || [ -z "$chat" ] && return
  curl -s --max-time 15 "https://api.telegram.org/bot$token/sendMessage" \
    --data-urlencode "chat_id=$chat" --data-urlencode "text=$1" >/dev/null
}

hay_video() {
  timeout 20 ffprobe -v error -rtsp_transport tcp \
    -show_entries stream=codec_type -of csv=p=0 \
    rtsp://127.0.0.1:8554/camara1 2>/dev/null | grep -q video
}

FALLOS=$(cat "$ESTADO/fallos" 2>/dev/null || echo 0)

if hay_video; then
  if [ -f "$ESTADO/avisado" ]; then
    avisar "✅ La cámara de la entrada regresó."
    rm -f "$ESTADO/avisado"
  fi
  echo 0 > "$ESTADO/fallos"
  exit 0
fi

FALLOS=$((FALLOS + 1))
echo "$FALLOS" > "$ESTADO/fallos"

# A los 3 minutos sin video: ¿cambió de IP?
if [ "$FALLOS" -eq 3 ]; then
  ACTUAL=$(grep -oE 'rtsp://[0-9.]+:10554' "$CONF" | head -1 | cut -d/ -f3 | cut -d: -f1)
  nmap -sn -n "$RED" >/dev/null 2>&1
  NUEVA=$(ip neigh | grep -i "$CAM_MAC" | awk '{print $1}' | head -1)
  if [ -n "$NUEVA" ] && [ -n "$ACTUAL" ] && [ "$NUEVA" != "$ACTUAL" ]; then
    sed -i "s/$ACTUAL:10554/$NUEVA:10554/g" "$CONF"
    docker restart camaras-mediamtx >/dev/null
    avisar "🔄 La cámara de la entrada cambió de IP ($ACTUAL → $NUEVA). Ya lo corregí."
  fi
fi

# A los 5 minutos sin video: avisar una sola vez
if [ "$FALLOS" -ge 5 ] && [ ! -f "$ESTADO/avisado" ]; then
  avisar "⚠️ La cámara de la entrada lleva 5 minutos sin señal. Ábrela en la app AJCloud o reiníciala (desconectar 10 segundos)."
  touch "$ESTADO/avisado"
fi
