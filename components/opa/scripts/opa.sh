#!/usr/bin/env bash
# OPA 实验包命令封装
# 用法：
#   ./scripts/opa.sh health
#   ./scripts/opa.sh bootstrap
#   ./scripts/opa.sh policies
#   ./scripts/opa.sh query equipment/authz/allow '{"user":"alice","action":"read","resource":{"factory_id":"FT-001"}}'
#   ./scripts/opa.sh put-data users data/users.json
#   ./scripts/opa.sh put-json limits/max_batch 50
#   ./scripts/opa.sh get-data users/alice
#   ./scripts/opa.sh put-policy demo /tmp/demo.rego
#   ./scripts/opa.sh clean
set -euo pipefail

cd "$(dirname "$0")/.."

BASE="${OPA_URL:-http://127.0.0.1:18181}"

pretty() {
  python3 -c 'import json,sys
raw = sys.stdin.read().strip()
print(json.dumps(json.loads(raw), ensure_ascii=False, indent=2) if raw else "{}")'
}

api() {
  local method="$1" path="$2" body="${3-}"
  if [ -n "$body" ]; then
    curl -sS --noproxy '*' -X "$method" "$BASE$path" \
      -H 'Content-Type: application/json' --data-binary "$body"
  else
    curl -sS --noproxy '*' -X "$method" "$BASE$path"
  fi
}

health() {
  local deadline=$((SECONDS + 60))
  until curl -sS --noproxy '*' "$BASE/health" >/dev/null 2>&1; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "OPA 在 60 秒内未就绪" >&2
      docker compose logs --tail=80 opa >&2
      exit 1
    fi
    sleep 1
  done
  echo "health: $(curl -sS --noproxy '*' "$BASE/health")"
}

policies() {
  api GET /v1/policies | python3 -c 'import json,sys
data = json.load(sys.stdin)
for item in data.get("result", []):
    print(item["id"])'
}

query() {
  local path="${1#/}"
  local input="${2-}"
  local payload='{}'
  if [ -n "$input" ]; then
    payload="$(python3 -c 'import json,sys; print(json.dumps({"input": json.loads(sys.argv[1])}, ensure_ascii=False))' "$input")"
  fi
  api POST "/v1/data/$path" "$payload" | pretty
}

put_data() {
  local path="${1#/}" file="$2"
  local code
  code="$(curl -sS --noproxy '*' -o /dev/null -w '%{http_code}' -X PUT \
    "$BASE/v1/data/$path" \
    -H 'Content-Type: application/json' --data-binary "@$file")"
  echo "PUT /v1/data/$path -> HTTP $code"
}

put_json() {
  local path="${1#/}" value="$2"
  python3 -c 'import json,sys; json.loads(sys.argv[1])' "$value"
  local code
  code="$(curl -sS --noproxy '*' -o /dev/null -w '%{http_code}' -X PUT \
    "$BASE/v1/data/$path" \
    -H 'Content-Type: application/json' --data-binary "$value")"
  echo "PUT /v1/data/$path <- $value -> HTTP $code"
}

get_data() {
  api GET "/v1/data/${1#/}" | pretty
}

put_policy() {
  local name="$1" file="$2"
  curl -sS --noproxy '*' -X PUT "$BASE/v1/policies/$name" \
    -H 'Content-Type: text/plain' --data-binary "@$file" | pretty
}

delete_policy() {
  local name="$1" code
  code="$(curl -sS --noproxy '*' -o /dev/null -w '%{http_code}' -X DELETE \
    "$BASE/v1/policies/$name")"
  echo "DELETE /v1/policies/$name -> HTTP $code"
}

bootstrap() {
  put_data users data/users.json
  put_data masking data/masking.json
  put_data limits data/limits.json
}

case "${1:-}" in
  health)
    health
    ;;
  bootstrap)
    bootstrap
    ;;
  policies)
    policies
    ;;
  query)
    shift
    query "$@"
    ;;
  put-data)
    put_data "$2" "$3"
    ;;
  put-json)
    put_json "$2" "$3"
    ;;
  get-data)
    get_data "$2"
    ;;
  put-policy)
    put_policy "$2" "$3"
    ;;
  delete-policy)
    delete_policy "$2"
    ;;
  logs)
    docker compose logs --tail=50 opa
    ;;
  clean)
    docker compose down -v
    ;;
  *)
    echo "用法: $0 {health|bootstrap|policies|query <path> [input-json]|put-data <path> <file>|put-json <path> <json>|get-data <path>|put-policy <name> <file>|delete-policy <name>|logs|clean}" >&2
    exit 1
    ;;
esac
