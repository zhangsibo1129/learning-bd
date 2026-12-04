#!/usr/bin/env bash
# Apache Ranger 实验包命令封装
# 用法：
#   ./scripts/rg.sh health
#   ./scripts/rg.sh bootstrap
#   ./scripts/rg.sh services
#   ./scripts/rg.sh groups
#   ./scripts/rg.sh users
#   ./scripts/rg.sh policies [service]
#   ./scripts/rg.sh policy <id>
#   ./scripts/rg.sh download equipment_hive [lastKnownVersion]
#   ./scripts/rg.sh audit
#   ./scripts/rg.sh solr
#   ./scripts/rg.sh api GET /service/public/v2/api/servicedef
#   ./scripts/rg.sh clean
set -euo pipefail

cd "$(dirname "$0")/.."

BASE="${RANGER_URL:-http://127.0.0.1:18080}"
SOLR="${SOLR_URL:-http://127.0.0.1:18983}"
USER="${RANGER_USER:-admin}"
PASSWORD="${RANGER_PASSWORD:-rangerR0cks!}"

# 让 bootstrap 里的 Python 子进程复用同一组连接参数
export RANGER_URL="$BASE" RANGER_USER="$USER" RANGER_PASSWORD="$PASSWORD"

pretty() {
  python3 -c 'import json,sys
raw = sys.stdin.read().strip()
if not raw:
    print("{}")
    raise SystemExit
try:
    print(json.dumps(json.loads(raw), ensure_ascii=False, indent=2))
except Exception:
    print(raw)'
}

api() {
  local method="$1" path="$2" body="${3-}"
  if [ -n "$body" ]; then
    curl -sS --noproxy '*' -u "$USER:$PASSWORD" -X "$method" "$BASE$path" \
      -H 'Content-Type: application/json' --data-binary "$body"
  else
    curl -sS --noproxy '*' -u "$USER:$PASSWORD" -X "$method" "$BASE$path"
  fi
}

status() {
  local method="$1" path="$2" body="${3-}"
  if [ -n "$body" ]; then
    curl -sS --noproxy '*' -o /dev/null -w '%{http_code}' -u "$USER:$PASSWORD" \
      -X "$method" "$BASE$path" -H 'Content-Type: application/json' --data-binary "$body"
  else
    curl -sS --noproxy '*' -o /dev/null -w '%{http_code}' -u "$USER:$PASSWORD" \
      -X "$method" "$BASE$path"
  fi
}

health() {
  local deadline=$((SECONDS + 240))
  until [ "$(status GET /service/public/v2/api/servicedef || true)" = "200" ]; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Ranger Admin 在 240 秒内未就绪" >&2
      docker compose logs --tail=100 ranger-admin >&2
      exit 1
    fi
    sleep 5
  done
  echo "admin: $BASE (login: $USER)"
  echo "solr:  $SOLR"
}

service_exists() {
  [ "$(status GET "/service/public/v2/api/service/name/$1" || true)" = "200" ]
}

create_service() {
  local file="$1" name
  name="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "$file")"
  if service_exists "$name"; then
    echo "service $name: already exists"
    return
  fi
  local code
  code="$(status POST /service/public/v2/api/service "$(cat "$file")")"
  echo "service $name: HTTP $code"
  [ "$code" = "200" ] || [ "$code" = "201" ] || exit 1
}

create_policy() {
  local file="$1" name
  name="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "$file")"
  local code
  code="$(status POST /service/public/v2/api/policy "$(cat "$file")")"
  echo "policy $name: HTTP $code"
  [ "$code" = "200" ] || [ "$code" = "201" ] || exit 1
}

bootstrap() {
  python3 - <<'PY'
import base64, json, os, urllib.error, urllib.request

base = os.environ["RANGER_URL"]
auth = "Basic " + base64.b64encode(
    f'{os.environ["RANGER_USER"]}:{os.environ["RANGER_PASSWORD"]}'.encode()).decode()
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

def call(method, path, body=None):
    data = json.dumps(body, ensure_ascii=False).encode() if body is not None else None
    req = urllib.request.Request(
        base + path, data=data, method=method,
        headers={"Content-Type": "application/json", "Authorization": auth})
    try:
        with opener.open(req, timeout=60) as resp:
            raw = resp.read().decode()
            return resp.status, (json.loads(raw) if raw.strip() else None)
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read().decode()

# 1. 用户组
code, listing = call("GET", "/service/xusers/groups?pageSize=200")
group_ids = {g["name"]: g["id"] for g in (listing or {}).get("vXGroups", [])}
for group in json.load(open("data/groups.json")):
    name = group["name"]
    if name in group_ids:
        print(f"group {name}: already exists")
        continue
    code, resp = call("POST", "/service/xusers/groups",
                      {"name": name, "description": group["description"], "groupSource": 0})
    print(f"group {name}: HTTP {code}")
    if code != 200:
        raise SystemExit(resp)
    group_ids[name] = resp["id"]

# 2. 用户
code, listing = call("GET", "/service/xusers/users?pageSize=200")
user_names = {u["name"] for u in (listing or {}).get("vXUsers", [])}
for user in json.load(open("data/users.json")):
    name = user["name"]
    if name in user_names:
        print(f"user {name}: already exists")
        continue
    code, resp = call("POST", "/service/xusers/secure/users", {
        "name": name,
        "firstName": user["firstName"],
        "lastName": user["lastName"],
        "password": user["password"],
        "userSource": 0,
        "userRoleList": ["ROLE_USER"],
        "groupIdList": [group_ids[g] for g in user["groups"]],
        "isVisible": 1,
        "status": 1,
    })
    print(f"user {name}: HTTP {code}")
    if code != 200:
        raise SystemExit(resp)

# 3. 服务实例
service = json.load(open("data/service.json"))
code, _ = call("GET", f'/service/public/v2/api/service/name/{service["name"]}')
if code == 200:
    print(f'service {service["name"]}: already exists')
else:
    code, resp = call("POST", "/service/public/v2/api/service", service)
    print(f'service {service["name"]}: HTTP {code}')
    if code != 200:
        raise SystemExit(resp)

# 4. 策略
# Ranger 在创建服务时会自动生成一组 “all - ...” 默认策略，
# 它们是宽松的全量授权；本实验删除，避免与演示策略混淆。
desired = {p["name"] for p in json.load(open("data/policies.json"))}
_, listing = call("GET", "/service/public/v2/api/policy?serviceName=" + service["name"])
for existing in listing or []:
    if existing["name"] not in desired:
        code, resp = call("DELETE", "/service/public/v2/api/policy/%s" % existing["id"])
        print(f'default policy {existing["name"]}: DELETE HTTP {code}')
        if code != 204:
            raise SystemExit(resp)

policy_names = {p["name"] for p in (listing or []) if p["name"] in desired}
for policy in json.load(open("data/policies.json")):
    name = policy["name"]
    if name in policy_names:
        print(f"policy {name}: already exists")
        continue
    code, resp = call("POST", "/service/public/v2/api/policy", policy)
    print(f"policy {name}: HTTP {code}")
    if code != 200:
        raise SystemExit(resp)
PY
}

list_services() {
  api GET /service/public/v2/api/service | python3 -c 'import json,sys
data=json.load(sys.stdin)
for s in data:
    print("%s\t%s\t%s" % (s.get("name"), s.get("type"), s.get("id")))'
}

list_groups() {
  api GET "/service/xusers/groups?pageSize=200" | python3 -c 'import json,sys
for g in json.load(sys.stdin).get("vXGroups", []):
    print("%s\t%s" % (g.get("id"), g.get("name")))'
}

list_users() {
  api GET "/service/xusers/users?pageSize=200" | python3 -c 'import json,sys
for u in json.load(sys.stdin).get("vXUsers", []):
    print("%s\t%s\tgroups=%s" % (u.get("id"), u.get("name"), ",".join(u.get("groupNameList") or [])))'
}

list_policies() {
  local service="${1-}"
  local path="/service/public/v2/api/policy"
  [ -n "$service" ] && path="$path?serviceName=$service"
  api GET "$path" | python3 -c 'import json,sys
data=json.load(sys.stdin)
for p in data:
    masks=len(p.get("dataMaskPolicyItems") or [])
    rows=len(p.get("rowFilterPolicyItems") or [])
    print("%s\t%s\t%s\trows=%d\tmasks=%d\tversion=%s" % (
        p.get("id"), p.get("service"), p.get("name"), rows, masks, p.get("version")))'
}

show_policy() {
  api GET "/service/public/v2/api/policy/$1" | pretty
}

download() {
  local service="$1" version="${2:--1}" raw code body
  # 插件默认走 /service/plugins/policies/download，该路径在 Spring 层是匿名的，
  # 需要插件凭证或开启匿名下载；这里用 secure 端点 + admin Basic Auth 取同一份载荷。
  raw="$(curl -sS --noproxy '*' -w $'\n%{http_code}' -u "$USER:$PASSWORD" \
    "$BASE/service/plugins/secure/policies/download/$service?lastKnownVersion=$version&pluginId=equipment-lab")"
  code="${raw##*$'\n'}"
  body="${raw%$'\n'*}"
  if [ "$code" = "304" ]; then
    echo "HTTP 304：lastKnownVersion=$version 已是最新，无策略下发"
    return
  fi
  printf '%s' "$body" | pretty
}

delete_policy() {
  local code
  code="$(status DELETE "/service/public/v2/api/policy/$1")"
  echo "DELETE policy $1 -> HTTP $code"
}

audit() {
  local q="${1:-*:*}"
  curl -sS --noproxy '*' -G "$SOLR/solr/ranger_audits/select" \
    --data-urlencode "q=$q" --data "rows=5&wt=json" \
    | python3 -c 'import json,sys
d=json.load(sys.stdin)["response"]
print(json.dumps({"numFound": d["numFound"], "docs": d["docs"]}, ensure_ascii=False, indent=2))'
}

solr() {
  # 镜像内是 standalone Solr，没有 collections API；直接看 core 状态和 ping
  echo "cores:"
  curl -sS --noproxy '*' "$SOLR/solr/admin/cores?action=STATUS&wt=json" \
    | python3 -c 'import json,sys
data=json.load(sys.stdin)["status"]
for name in data:
    print("  " + name)'
  echo "ping:"
  curl -sS --noproxy '*' "$SOLR/solr/ranger_audits/admin/ping?wt=json" | pretty
}

case "${1:-}" in
  health)
    health
    ;;
  bootstrap)
    bootstrap
    ;;
  services)
    list_services
    ;;
  groups)
    list_groups
    ;;
  users)
    list_users
    ;;
  policies)
    shift
    list_policies "${1-}"
    ;;
  policy)
    show_policy "$2"
    ;;
  download)
    download "$2" "${3:--1}"
    ;;
  audit)
    shift
    audit "${1-}"
    ;;
  solr)
    solr
    ;;
  delete-policy)
    delete_policy "$2"
    ;;
  create-service)
    create_service "$2"
    ;;
  create-policy)
    create_policy "$2"
    ;;
  api)
    shift
    api "$@"
    ;;
  logs)
    docker compose logs --tail=80 ranger-admin
    ;;
  clean)
    docker compose down -v
    ;;
  *)
    echo "用法: $0 {health|bootstrap|services|groups|users|policies [service]|policy <id>|download <service> [lastKnownVersion]|audit [q]|solr|delete-policy <id>|create-service <file>|create-policy <file>|api <METHOD> <PATH> [BODY]|logs|clean}" >&2
    exit 1
    ;;
esac
