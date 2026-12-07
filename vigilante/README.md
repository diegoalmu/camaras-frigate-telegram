# Vigilante de la cámara

Las cámaras Wi-Fi baratas a veces se **traban después de un apagón**: siguen conectadas al Wi-Fi, pero dejan de mandar video. O el módem les da **otra IP** y MediaMTX la sigue buscando en la vieja. Sin esto, te enteras hasta que abres Frigate.

Este script corre **cada minuto** como servicio del sistema (funciona con la sesión cerrada y arranca solo con la PC):

| Tiempo sin video | Qué hace |
|---|---|
| 3 minutos | Busca la cámara por su **MAC**. Si cambió de IP, corrige `mediamtx.yml`, reinicia MediaMTX y te avisa 🔄 |
| 5 minutos | Te manda a Telegram **⚠️ "sin señal"** (una sola vez) |
| Regresa el video | Te manda **✅ "regresó"** |

Usa el mismo bot de Telegram que `frigate-notify`: lee `token` y `chatid` de `frigate/notify/config.yml`, así que no guardas el token en otro lado.

## Instalar

1. Edita `vigilante-camara.sh` y pon la **MAC** de tu cámara en `CAM_MAC` (la ves con `sudo nmap -sn 192.168.1.0/24`) y tu red en `RED`.
2. Edita `vigilante-camara.service` y cambia `/RUTA/A/` por la carpeta donde clonaste el repo.
3. Instala y activa:

```bash
chmod +x vigilante/vigilante-camara.sh
sudo cp vigilante/vigilante-camara.service vigilante/vigilante-camara.timer /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now vigilante-camara.timer
```

4. Comprueba (debe salir `0` si hay video):

```bash
sudo systemctl start vigilante-camara.service && sudo cat /var/lib/vigilante-camara/fallos
```

Requiere en la PC: `ffprobe` (paquete `ffmpeg`), `nmap`, `curl` y `docker`.

## Lo que no resuelve

Si la cámara se traba, el script **te avisa pero no la puede reiniciar**. Para eso hace falta un enchufe inteligente controlable por red local, que la PC apague y prenda sola.
