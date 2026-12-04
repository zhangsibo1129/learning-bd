#!/usr/bin/env bash
# DataHub GMS 命令封装（本机地址绕过系统代理）
# 用法：
#   ./scripts/dh.sh health
#   ./scripts/dh.sh api GET /health
#   ./scripts/dh.sh ingest data/01-platform.json
#   ./scripts/dh.sh search equipment
#   ./scripts/dh.sh lineage 'urn:li:dataset:(...)' DOWNSTREAM
set -euo pipefail

cd "$(dirname "$0")/.."

BASE="${DATAHUB_GMS_URL:-http://127.0.0.1:19080}"

api() {
  local method="${1:?用法: dh.sh api <METHOD> <PATH> [JSON_BODY]}"
  local path="${2:?用法: dh.sh api <METHOD> <PATH> [JSON_BODY]}"
  local body="${3-}"
  if [ -n "$body" ]; then
    curl -sS --noproxy '*' -X "$method" "$BASE$path" \
      -H 'Content-Type: application/json' -d "$body"
  else
    curl -sS --noproxy '*' -X "$method" "$BASE$path"
  fi
}

ingest() {
  local file="${1:?用法: dh.sh ingest <file.json>}"
  python3 - "$file" <<'PY'
import json, sys, time, urllib.parse, urllib.request

base = "http://127.0.0.1:19080"
data = json.load(open(sys.argv[1]))
items = data if isinstance(data, list) else [data]
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

ok = fail = skipped = 0
for item in items:
    entity_type = item["entityType"]
    urn = item["entityUrn"]
    aspect = item["aspectName"]
    value = item["value"]
    # datasetProperties 有专用端点，要求 {"value": ...} 包装；其余 aspect 直接提交
    body = {"value": value} if aspect == "datasetProperties" else value
    item_url = (f"{base}/openapi/v2/entity/{entity_type}"
                f"/{urllib.parse.quote(urn, safe='')}/{aspect.lower()}?async=false")

    req = urllib.request.Request(
        item_url, data=json.dumps(body, ensure_ascii=False).encode(),
        headers={"Content-Type": "application/json"}, method="POST")
    try:
        with opener.open(req) as resp:
            ok += 1
    except Exception as exc:
        raw = ""
        if hasattr(exc, "read"):
            try:
                raw = exc.read().decode()
            except Exception:
                pass
        # OpenAPI POST 是 CREATE 语义：已存在时直接跳过，避免 DELETE 造成级联清理
        if "already exists" in raw:
            skipped += 1
            continue
        fail += 1
        print(f"FAIL {entity_type}/{aspect}: {exc} {raw[:400]}")
print(f"ingested {ok} aspect(s), {skipped} skipped (already exists), {fail} failed")
PY
}

gql() {
  local query="${1:?用法: dh.sh gql <GraphQL 查询>}"
  local payload
  payload="$(python3 -c 'import json,sys;print(json.dumps({"query":sys.argv[1]}))' "$query")"
  api POST /api/graphql "$payload"
}

wait_ready() {
  local deadline=$((SECONDS + 420))
  until curl -fsS --noproxy '*' "$BASE/health" >/dev/null 2>&1; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "DataHub GMS 在 420 秒内未就绪" >&2
      docker compose logs --tail=120 datahub-gms >&2
      return 1
    fi
    sleep 5
  done
  curl -sS --noproxy '*' "$BASE/config"
}

case "${1:-}" in
  health)
    wait_ready
    ;;
  api)
    shift
    api "$@"
    ;;
  ingest)
    shift
    ingest "$@"
    ;;
  gql)
    shift
    gql "$@"
    ;;
  tag)
    tag_urn="${2:?用法: dh.sh tag <tagUrn> <resourceUrn>}"
    resource="${3:?用法: dh.sh tag <tagUrn> <resourceUrn>}"
    gql "mutation { addTag(input: {tagUrn: \"$tag_urn\", resourceUrn: \"$resource\"}) }"
    ;;
  term)
    term_urn="${2:?用法: dh.sh term <termUrn> <resourceUrn>}"
    resource="${3:?用法: dh.sh term <termUrn> <resourceUrn>}"
    gql "mutation { addTerm(input: {termUrn: \"$term_urn\", resourceUrn: \"$resource\"}) }"
    ;;
  domain)
    domain_urn="${2:?用法: dh.sh domain <domainUrn> <entityUrn>}"
    entity="${3:?用法: dh.sh domain <domainUrn> <entityUrn>}"
    gql "mutation { setDomain(entityUrn: \"$entity\", domainUrn: \"$domain_urn\") }"
    ;;
  search)
    q="${2:?用法: dh.sh search <keyword>}"
    gql "query { searchAcrossEntities(input: {types: [DATASET], query: $(python3 -c 'import json,sys;print(json.dumps(sys.argv[1]))' "$q"), start: 0, count: 20}) { total searchResults { entity { urn ... on Dataset { name } } } } }"
    ;;
  lineage)
    urn="${2:?用法: dh.sh lineage <urn> [UPSTREAM|DOWNSTREAM]}"
    direction="${3:-DOWNSTREAM}"
    gql "query { dataset(urn: \"$urn\") { lineage(input: {direction: $direction, start: 0, count: 50}) { total relationships { type degree entity { urn ... on Dataset { name } } } } } }"
    ;;
  clean)
    docker compose down -v
    ;;
  *)
    echo "用法: $0 {health|api <METHOD> <PATH> [BODY]|ingest <file>|gql <query>|search <q>|lineage <urn> [DIR]|tag|term|domain|clean}" >&2
    exit 1
    ;;
esac
