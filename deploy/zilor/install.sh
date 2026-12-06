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
echo "=== SEGREDOS LOCAIS ==="
if [ ! -f .env ]; then
python3 - <<'PY'
from pathlib import Path
import secrets
pw=secrets.token_hex(24)
env={
 "POSTGRES_PASSWORD":pw,
 "DATABASE_URL":"postgresql://zilor:"+pw+"@postgres:5432/zilor",
 "SECRET_KEY":secrets.token_urlsafe(64),
 "DEBUG":"False",
 "ALLOWED_HOSTS":"zilor.tech,localhost,127.0.0.1",
 "CSRF_TRUSTED_ORIGINS":"https://zilor.tech",
 "EMBEDDING_BACKEND":"local",
 "ZILOR_MODEL":"qwen2.5:3b",
 "ZILOR_OLLAMA_URL":"http://ollama:11434",
 "DJANGO_SUPERUSER_USERNAME":"ziloradmin",
 "DJANGO_SUPERUSER_EMAIL":"admin@zilor.tech",
 "DJANGO_SUPERUSER_PASSWORD":secrets.token_urlsafe(24),
 "CONTENT_JUDGE_IMAGE_PROMPT_ENABLED":"0",
 "CONTENT_JUDGE_FIGURE_ALIGNMENT_ENABLED":"0",
 "TUTOR_SELF_RETRY_ENABLED":"0",
}
p=Path(".env")
with p.open("x") as f:
 for k,v in env.items(): f.write(k+"="+v+"\n")
p.chmod(0o600)
print("Segredos criados, nunca publicados.")
PY
fi
chmod 600 .env
cp -p .env "$BKP/env.backup"
cat > compose.zilor.yml <<'YAML'
services:
  postgres:
    image: pgvector/pgvector:pg16
    restart: unless-stopped
    mem_limit: 1g
    shm_size: 256mb
    environment:
      POSTGRES_USER: zilor
      POSTGRES_DB: zilor
      POSTGRES_PASSWORD: $POSTGRES_PASSWORD
    volumes:
      - postgres-data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL","pg_isready -U zilor -d zilor"]
      interval: 10s
      timeout: 5s
      retries: 15
  web:
    image: zilor-ai-tutor:local
    build:
      context: .
      dockerfile: Dockerfile
    restart: unless-stopped
    mem_limit: 3g
    env_file: .env
    volumes:
      - school-media:/app/media
    ports:
      - "127.0.0.1:18082:8000"
    command: ["gunicorn","config.wsgi:application","--bind","0.0.0.0:8000","--workers","1","--threads","4","--timeout","300"]
    depends_on:
      postgres:
        condition: service_healthy
    networks:
      - default
      - zilor-ai
volumes:
  postgres-data:
  school-media:
networks:
  zilor-ai:
    external: true
YAML
dc(){ docker compose -p zilor-school -f compose.zilor.yml "$@"; }
dc config --quiet
echo "=== CONSTRUIND A IMAGEM DO AI TUTOR ==="
dc build web
echo "=== POSTGRES COM PGVECTOR ==="
dc up -d postgres
dc exec -T postgres psql -v ON_ERROR_STOP=1 -U zilor -d zilor -c "CREATE EXTENSION IF NOT EXISTS vector;"
dc run --rm web python manage.py migrate --noinput
dc up -d --no-build web
echo "=== CONTA E IDENTIDADE ZILOR EDU ==="
if ! dc exec -T web python manage.py shell -c \
 "from django.contrib.auth import get_user_model; import sys;sys.exit(0 if get_user_model().objects.filter(username='ziloradmin').exists() else 1)"; then
 dc exec -T web python manage.py createsuperuser --noinput
fi
dc exec -T web python manage.py shell -c \
 'exec(open("/app/deploy/zilor/bootstrap.py",encoding="utf8").read())'
echo "=== VALIDANDO OLLAMA E EMBEDDINGS ==="
dc exec -T web python - <<'PY'
import json,urllib.request
with urllib.request.urlopen("http://ollama:11434/api/tags",timeout=30) as r:
 data=json.load(r)
assert any(m.get("name","").startswith("qwen2.5:3b") for m in data.get("models",[]))
print("Ollama conectado.")
PY
dc exec -T web python manage.py shell -c \
 "from apps.curriculum.kb_storage import embed;v=embed(['Escola Zilor EDU e seus materiais.']);assert len(v[0])==384;print('RAG: embeddings de 384 dimensoes OK')"
echo "=== VALIDANDO A APLICACAO ANTES DA TROCA DO SITE ==="
READY=0
for n in $(seq 1 60); do
 if curl -fsS --max-time 5 http://127.0.0.1:18082/health/ >/dev/null 2>&1;then
   READY=1
   break
 fi
 sleep 3
done
if [ "$READY" -ne 1 ];then
 dc logs --tail=100 web
 echo "Falha de inicializacao. Nginx antigo preservado."
 exit 1
fi
curl -fsS http://127.0.0.1:18082/health/
curl -fsS http://127.0.0.1:18082/ | grep -F 'Zilor EDU' >/dev/null || {
 echo "Identidade visual nao detectada. Site antigo preservado."
 exit 1
}
dc exec -T web python manage.py check
echo "=== SALVANDO NGINX ATUAL ==="
cp -a /etc/nginx "$BKP/nginx"
rollback(){
 echo "Erro na publicacao: restaurando Nginx do backup..."
 rm -f /etc/nginx/sites-enabled/zilor-ai-tutor
 cp -a "$BKP/nginx/." /etc/nginx/
 nginx -t && systemctl reload nginx || true
}
trap rollback ERR
echo "=== CONFIGURANDO O DOMINIO PRINCIPAL ==="
for f in /etc/nginx/sites-enabled/*; do
 [ -f "$f" ] || continue
 if grep -Eq 'server_name[[:space:]]+zilor\.tech([[:space:];]|$)' "$f"; then
   [ -L "$f" ] || { echo "Configuracao Nginx nao e link simbolico: $f"; exit 1; }
   rm "$f"
 fi
done
cat > /etc/nginx/sites-available/zilor-ai-tutor <<'NGINX'
server {
    listen 80;
    server_name zilor.tech;
    client_max_body_size 100m;
    location / {
        proxy_pass http://127.0.0.1:18082;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-User-Email "";
        proxy_set_header X-User-Name "";
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 360s;
        proxy_send_timeout 360s;
        proxy_buffering off;
    }
}
NGINX
ln -sfn /etc/nginx/sites-available/zilor-ai-tutor \
 /etc/nginx/sites-enabled/zilor-ai-tutor
nginx -t
systemctl reload nginx
echo "=== ATIVANDO HTTPS ==="
certbot --nginx --non-interactive --agree-tos --redirect \
 --keep-until-expiring --cert-name zilor-ai-tutor \
 --email admin@zilor.tech -d zilor.tech
nginx -t
systemctl reload nginx
echo "=== VALIDANDO O SITE PUBLICO ==="
curl -fsSL --max-time 60 https://zilor.tech/ | grep -F 'Zilor EDU' >/dev/null
curl -fsSL --max-time 60 https://zilor.tech/health/
trap - ERR
echo
echo "============================================"
echo "       ZILOR EDU PUBLICADA"
echo "============================================"
echo "Site: https://zilor.tech"
echo "Cadastro: https://zilor.tech/accounts/student/register/"
echo "Painel: https://zilor.tech/dashboard/"
echo "Admin: https://zilor.tech/admin/"
echo "Login admin: ziloradmin"
echo "Senha administrativa: /opt/zilor-ai-tutor/.env"
echo "Backup: $BKP"
echo "LAMB antigo preservado para rollback."
dc ps
