#!/usr/bin/env bash
# 流星 App 服务端一键部署（阿里云 ECS 实测环境专用）
# 注意：已完成首次部署的环境不要重复跑本脚本，改用 README 的升级步骤。
# 用法： bash server/deploy.sh
# 覆盖： STARVEN_NGINX_CONF=/宿主/conf绝对路径 bash server/deploy.sh
#
# 实测环境（2026-11-29 由 nginx -T / docker inspect / ss 确认）：
#   nginx 在容器里(name=nginx, nginx:alpine)，宿主没有 nginx 命令
#   宿主 /root/nginx/conf/conf.d  ->  容器 /etc/nginx/conf.d
#   生效配置 = 宿主 /root/nginx/conf/conf.d/m.starven.cn.conf
#   /opt/starven/nginx-m.starven.cn.conf 是副本，不挂载，绝不改
#   网关 10.255.0.1；宿主 8080 已被一个 uvicorn 占用，不能 kill
#
# 原则：只认挂载映射命中的那一份；已有 /api/ 一律不碰，只补缺的 /ws；
#       备份 + 容器内 nginx -t 通过才 reload + 失败回滚；找不到就停。
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO/server"
NGX_CT="${STARVEN_NGINX_CT:-nginx}"

echo "==> [0/4] 环境检查"
[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行：先执行 sudo -i"; exit 1; }
command -v docker >/dev/null || { echo "缺 Docker"; exit 1; }
command -v python3 >/dev/null || { echo "缺 python3（注入逻辑要用）"; exit 1; }
if docker compose version >/dev/null 2>&1; then DC="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then DC="docker-compose"
else echo "缺 docker compose 插件"; exit 1; fi
docker ps --format '{{.Names}}' | grep -qx "$NGX_CT" || {
  echo "!! 没找到名为 $NGX_CT 的 nginx 容器，停。当前容器："
  docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}'
  exit 1
}
echo "    compose = $DC | nginx 容器 = $NGX_CT"

# 网关（nginx 容器访问宿主用这个 IP，不是 127.0.0.1）
GW="$(docker inspect -f '{{.NetworkSettings.Gateway}}' "$NGX_CT" 2>/dev/null || true)"
[ -n "$GW" ] || { echo "!! 取不到网桥网关，停"; exit 1; }

# 8080 被占则顺延，绝不 kill 未知进程
PORT=""
for p in 8080 8081 8082 8083 8088; do
  if ! ss -tlnp 2>/dev/null | grep -qE ":${p}[[:space:]]"; then PORT="$p"; break; fi
done
[ -n "$PORT" ] || { echo "!! 8080/8081/8082/8083/8088 全被占，停（不瞎挑端口）"; exit 1; }
API_BIND="$GW:$PORT"
echo "    网关 = $GW | api 绑定 = $API_BIND（8080 原服务保持不动）"

echo "==> [1/4] 生成 .env（JWT 随机 + API_BIND 写死，不开编辑器）"
if [ ! -f .env ]; then cp .env.example .env; fi
S="$(openssl rand -hex 32 2>/dev/null || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')"
if grep -q '^JWT_SECRET=CHANGE_ME' .env; then
  sed -i "s|^JWT_SECRET=.*|JWT_SECRET=$S|" .env
fi
if grep -q '^API_BIND=' .env; then
  sed -i "s|^API_BIND=.*|API_BIND=$API_BIND|" .env
else
  printf '\n# 由 deploy.sh 自动探测：nginx 容器经网关访问宿主 api\nAPI_BIND=%s\n' "$API_BIND" >> .env
fi
echo "    ok  .env 就绪（JWT_SECRET / API_BIND 已设，.env 不会进 git）"

echo "==> [2/4] 启动容器并等健康检查"
$DC up -d --build
OK=0
for _ in $(seq 1 40); do
  if curl -fsS --max-time 2 "http://$GW:$PORT/api/health" >/dev/null 2>&1; then OK=1; break; fi
  sleep 2
done
if [ "$OK" -ne 1 ]; then
  echo "    !! API 未起来，日志： $DC logs -f api"; exit 1
fi
curl -fsS "http://$GW:$PORT/api/health"; echo
echo "    ok  api 通"

# ══════════════════════════════════════════════════════════════
echo "==> [3/4] 定位生效的 nginx 配置（只读，找不到/多个都停）"
INC="$(mktemp)"; trap 'rm -f "$INC"' EXIT
grep -vE '^[[:space:]]*(#|$)' "$REPO/server/nginx/starven-locations.conf" \
  | sed "s#127\.0\.0\.1:8080#$API_BIND#g" > "$INC"

CONF=""
if [ -n "${STARVEN_NGINX_CONF:-}" ]; then
  CONF="$STARVEN_NGINX_CONF"
  echo "    使用指定路径: $CONF"
else
  # ① 容器内 nginx -T：拿到真实加载的、含 m.starven.cn 的配置路径
  IN_CONFS="$(docker exec "$NGX_CT" nginx -T 2>/dev/null | awk '
    /^# configuration file / { f=$0; sub(/^# configuration file /,"",f); sub(/:$/,"",f); next }
    /^[[:space:]]*server_name/ && /m\.starven\.cn/ && f!="" { print f }
  ' | sort -u)"
  N="$(printf '%s\n' "$IN_CONFS" | sed '/^$/d' | wc -l)"
  if [ "$N" -ne 1 ]; then
    echo "    !! 容器内命中 $N 个含 m.starven.cn 的配置，不瞎选，停："
    printf '       %s\n' $IN_CONFS
    echo "       确认后重跑： STARVEN_NGINX_CONF=/宿主绝对路径 bash $0"
    exit 1
  fi
  IN_CONF="$(printf '%s\n' "$IN_CONFS" | sed '/^$/d')"
  BASE="$(basename "$IN_CONF")"

  # ② 用 docker inspect 把容器内目录映射回宿主，只改这一份
  HOST_DIR="$(docker inspect -f \
    '{{range .Mounts}}{{if eq .Destination "/etc/nginx/conf.d"}}{{.Source}}{{end}}{{end}}' \
    "$NGX_CT" 2>/dev/null || true)"
  if [ -z "$HOST_DIR" ]; then
    echo "    !! 没找到挂载到 /etc/nginx/conf.d 的宿主目录，停（不猜路径）"
    echo "       手动指定： STARVEN_NGINX_CONF=/宿主绝对路径 bash $0"
    exit 1
  fi
  CONF="$HOST_DIR/$BASE"
  echo "    容器内: $IN_CONF"
  echo "    映射后: $CONF"
fi

[ -f "$CONF" ] || { echo "    !! $CONF 不存在，停（没改任何文件）"; exit 1; }
echo "    ssl_certificate 行数 = $(grep -c 'ssl_certificate' "$CONF" || true)（原样保留）"
echo "    现有 proxy_pass："
grep -nE 'proxy_pass|location /' "$CONF" | sed 's/^/       /'

# ③ 幂等注入：已有 /api/ 一律不碰，只补 /ws；定位 443+ssl 块，失败即停
if python3 - "$CONF" "$INC" "$API_BIND" <<'PY'
import sys, re, shutil, time, os
conf, inc, bind = sys.argv[1:4]
text = open(conf, encoding='utf-8').read()
frag = open(inc, encoding='utf-8').read()
fix_api = os.environ.get('STARVEN_FIX_API', '') == '1'

def grab(name):
    m = re.search(r'^location\s+' + re.escape(name) + r'\s*\{.*?^\}', frag, re.S | re.M)
    return m.group(0) if m else None

api_b, ws_b = grab('/api/'), grab('/ws')
if not api_b or not ws_b:
    sys.exit('!! 片段解析失败，停（没改任何文件）')

has_api = re.search(r'^\s*location\s+/api/', text, re.M) is not None
has_ws  = re.search(r'^\s*location\s+/ws\b', text, re.M) is not None
todo = []
if not has_api: todo.append(api_b)
if not has_ws:  todo.append(ws_b)

# 已有 /api/ 默认绝不碰；只有显式 STARVEN_FIX_API=1 才把它的 proxy_pass
# 主机部分换成新 api 地址（保留 /api/ 后缀，不动 80 块与证书行）。
new_text = text
if has_api:
    if fix_api:
        new_text, n = re.subn(
            r'(^\s*location\s+/api/.*?proxy_pass\s+http://)[^/;\s]+(/api/;)',
            lambda m: m.group(1) + bind + m.group(2),
            text, count=1, flags=re.S | re.M)
        if n:
            print('    [FIX] 已把 /api/ 的 proxy_pass 指向 ' + bind + '（只改主机，保留 /api/ 路径）')
        else:
            print('    [FIX] 没匹配到 /api/ 块内的 proxy_pass，未改动；请手动核对')
    else:
        print('    /api/ 已存在 → 不改动（请核对上面 proxy_pass 是否指向 ' + bind + '）')
        print('       若它仍指向旧 8080，重跑： STARVEN_FIX_API=1 bash server/deploy.sh')
if has_ws:
    print('    /ws 已存在 → 跳过')

if not todo and new_text == text:
    print('    ok  无需写入')
    sys.exit(0)

# 需要补块时，只在「443 / ssl_certificate + server_name m.starven.cn」
# 的 server 块内插入；仅修正 proxy_pass 时不需要定位插入点。
lines, at = new_text.splitlines(True), None
if todo:
    depth, in_srv, ssl, nm = 0, False, False, False
    for i, l in enumerate(lines):
        if re.match(r'^\s*server\s*\{', l):
            in_srv, depth, ssl, nm = True, 0, False, False
        if in_srv:
            depth += l.count('{') - l.count('}')
            if 'ssl_certificate' in l or re.search(r'listen[^;]*443', l): ssl = True
            if 'server_name' in l and 'm.starven.cn' in l: nm = True
            if at is None and ssl and nm and re.match(r'^\s*location\s', l): at = i
            if depth <= 0: in_srv = False

    if at is None:
        print('    !! 没定位到「443 + ssl_certificate + m.starven.cn」块内的 location')
        print('       停，没改任何文件。贴这条输出给我判断：')
        print('       docker exec nginx nginx -T 2>/dev/null | grep -nE "configuration file|server_name|listen 443|ssl_certificate|location /"')
        sys.exit(2)

bak = conf + '.bak.starven.' + str(int(time.time()))
shutil.copy2(conf, bak)
if todo:
    out = ''.join(lines[:at]) + '\n'.join(todo) + '\n' + ''.join(lines[at:])
else:
    out = new_text
open(conf, 'w', encoding='utf-8').write(out)
print('    备份:', bak)
if todo:
    print('    插入点: 第 %d 行之前（443 块内，80 跳转块与证书行未动）' % (at + 1))
    print('    新增块:', ', '.join([n for n in ('/api/' if not has_api else '', '/ws' if not has_ws else '') if n]))
PY
then
  RC=0
else
  RC=$?
fi
[ "$RC" -eq 0 ] || { echo "    !! 注入未执行或失败，未 reload，官网未受影响"; exit 1; }

echo "==> [3b] 容器内校验并 reload（不通过就回滚）"
if docker exec "$NGX_CT" nginx -t >/dev/null 2>&1; then
  docker exec "$NGX_CT" nginx -s reload 2>/dev/null || true
  echo "    ok  nginx -t 通过，已 reload"
else
  BAK="$(ls -t "$CONF".bak.starven.* 2>/dev/null | head -1 || true)"
  if [ -n "$BAK" ]; then cp -a "$BAK" "$CONF"; echo "    !! nginx -t 未通过，已回滚到 $BAK，线上未受影响"; fi
  docker exec "$NGX_CT" nginx -t
  exit 1
fi

echo "==> [4/4] 外域验证"
sleep 2
if curl -fsS --max-time 10 https://m.starven.cn/api/health; then
  echo "    ok  全链路通，App 现在可以注册登录了"
else
  echo "    !! 本机通、外域不通 → 看现有 /api/ 的 proxy_pass 是否还指向旧 8080"
  echo "       grep -n 'proxy_pass' $CONF"
  echo "       $DC logs --tail=50 api"
  echo "       curl -v https://m.starven.cn/api/health"
fi

echo
echo "常用： $DC ps | $DC logs -f api | $DC restart api"
echo "热改单文件上限： $DC exec redis redis-cli SET cfg:max_single_file_mb 100"
