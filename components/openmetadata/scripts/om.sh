#!/usr/bin/env bash
# OpenMetadata 实验包命令封装
# 用法：
#   ./scripts/om.sh health
#   ./scripts/om.sh login
#   ./scripts/om.sh api GET /api/v1/system/version
#   ./scripts/om.sh api POST /api/v1/tables '{"name":"..."}'
#   ./scripts/om.sh clean
set -euo pipefail

cd "$(dirname "$0")/.."

BASE="${OPENMETADATA_URL:-http://127.0.0.1:18585}"
ADMIN_EMAIL="${OM_ADMIN_EMAIL:-admin@open-metadata.org}"
ADMIN_PASSWORD="${OM_ADMIN_PASSWORD:-admin}"

login() {
  # OpenMetadata 1.13 要求密码以 Base64 传输
  local encoded
  encoded="$(printf '%s' "${ADMIN_PASSWORD}" | base64)"
  curl -sS --noproxy '*' -X POST "$BASE/api/v1/users/login" \
    -H 'Content-Type: application/json' \
    -d "{\"email\":\"${ADMIN_EMAIL}\",\"password\":\"${encoded}\"}"
}

access_token() {
  login | python3 -c '
import json, sys
data = json.load(sys.stdin)
token = data.get("accessToken") or data.get("token") or ""
if not token:
    raise SystemExit(f"登录失败: {json.dumps(data, ensure_ascii=False)}")
print(token)
'
}

api() {
  local method="${1:?用法: om.sh api <METHOD> <PATH> [JSON_BODY]}"
  local path="${2:?用法: om.sh api <METHOD> <PATH> [JSON_BODY]}"
  local body="${3-}"
  local token
  local content_type='application/json'
  token="$(access_token)"

  # 实体打标签、关联术语使用 JSON Patch
  if [ "$method" = "PATCH" ]; then
    content_type='application/json-patch+json'
  fi

  if [ -n "$body" ]; then
    curl -sS --noproxy '*' -X "$method" "$BASE$path" \
      -H "Authorization: Bearer ${token}" \
      -H "Content-Type: ${content_type}" \
      -d "$body"
  else
    curl -sS --noproxy '*' -X "$method" "$BASE$path" \
      -H "Authorization: Bearer ${token}"
  fi
}

wait_ready() {
  local deadline=$((SECONDS + 300))
  until curl -fsS --noproxy '*' "$BASE/api/v1/system/version" >/dev/null 2>&1; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "OpenMetadata 在 300 秒内未就绪" >&2
      docker compose logs --tail=100 metadata-server >&2
      return 1
    fi
    sleep 3
  done
  api GET /api/v1/system/version | python3 -c '
import json, sys
data = json.load(sys.stdin)
print("OpenMetadata", data.get("version"), "ready")
'
}

case "${1:-}" in
  health)
    wait_ready
    ;;
  login)
    login | python3 -m json.tool
    ;;
  token)
    access_token
    ;;
  api)
    shift
    api "$@"
    ;;
  clean)
    docker compose down -v
    ;;
  *)
    echo "用法: $0 {health|login|token|api <METHOD> <PATH> [BODY]|clean}" >&2
    exit 1
    ;;
esac
