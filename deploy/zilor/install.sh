#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[ "$(id -u)" -eq 0 ] || { echo "Execute com sudo."; exit 1; }
APP=/opt/zilor-ai-tutor
BKP="/root/zilor-school-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BKP"
echo "=== ZILOR EDU ==="
apt-get update -qq
apt-get install -y git curl ca-certificates dnsutils python3 python3-pil nginx certbot python3-certbot-nginx
docker compose version >/dev/null
dig +short A zilor.tech @1.1.1.1 | grep -Fxq 187.77.54.26 || { echo "DNS zilor.tech incorreto"; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "Arquitetura nao suportada"; exit 1; }
df -BG /opt | awk 'NR==2{gsub("G","",$4);if($4<20)exit 1}' || { echo "Espaco insuficiente"; exit 1; }
docker inspect professoria-ollama-1 >/dev/null
docker start professoria-ollama-1 >/dev/null
docker network inspect zilor-ai >/dev/null 2>&1 || docker network create zilor-ai >/dev/null
docker network connect --alias ollama zilor-ai professoria-ollama-1 2>/dev/null || true
docker exec professoria-ollama-1 ollama list | grep -F 'qwen2.5:3b' >/dev/null || { echo "Modelo Ollama ausente"; exit 1; }
if [ ! -e "$APP" ]; then
 git clone --depth 1 -b zilor-edu-v1 https://github.com/tandicell/ai-tutor.git "$APP"
else
 [ -d "$APP/.git" ] || { echo "Destino nao e repositorio Git"; exit 1; }
 git -C "$APP" diff --quiet || { echo "Alteracoes locais detectadas"; exit 1; }
 git -C "$APP" fetch --depth 1 origin zilor-edu-v1
 git -C "$APP" checkout zilor-edu-v1
 git -C "$APP" reset --hard FETCH_HEAD
fi
cd "$APP"
git rev-parse HEAD > "$BKP/commit.txt"
python3 - <<'PY'
from pathlib import Path
from PIL import Image,ImageDraw
p=Path("static/pwa")
for sz,name in [(192,"icon-192.png"),(512,"icon-512.png"),(180,"apple-touch-icon.png")]:
 im=Image.new("RGB",(sz,sz),"#152d38")
 d=ImageDraw.Draw(im)
 coords=[(.30,.29),(.72,.29),(.72,.38),(.44,.63),(.72,.63),(.72,.72),(.28,.72),(.28,.63),(.56,.38),(.30,.38)]
 d.polygon([(int(x*sz),int(y*sz)) for x,y in coords],fill="white")
 d.ellipse((int(.73*sz),int(.73*sz),int(.80*sz),int(.80*sz)),fill="#efbc79")
 im.save(p/name)
PY
