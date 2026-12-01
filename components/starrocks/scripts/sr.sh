#!/usr/bin/env bash
# StarRocks 实验包命令封装
# 用法：
#   ./scripts/sr.sh health
#   ./scripts/sr.sh sql "SELECT 1"
#   echo "SELECT 1" | ./scripts/sr.sh sql
#   ./scripts/sr.sh load
#   ./scripts/sr.sh refresh-mv
#   ./scripts/sr.sh reset
#   ./scripts/sr.sh clean
set -euo pipefail

cd "$(dirname "$0")/.."

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

sql() {
  local statement="${*:-}"
  if [ -z "$statement" ]; then
    statement="$(cat)"
  fi
  docker compose exec -T starrocks \
    mysql -h127.0.0.1 -P9030 -uroot --default-character-set=utf8mb4 -e "$statement"
}

load_csv() {
  local table="$1" file="$2" expected="$3"
  local label="${table}_$(date +%s)_$$_${RANDOM}"
  local normalized="$TMP_DIR/${table}.csv"
  local response

  # 样本是 CRLF；去掉行尾 \r，避免最后一列混入不可见字符。
  tr -d '\r' < "$file" > "$normalized"

  response="$(curl -sS --noproxy '*' -X PUT \
    "http://127.0.0.1:18040/api/lab/${table}/_stream_load" \
    -H "Authorization: Basic $(printf 'root:' | base64)" \
    -H "Expect: 100-continue" \
    -H "label: ${label}" \
    -H "format: CSV" \
    -H "column_separator: ," \
    -H "skip_header: 1" \
    -H "columns: ${COLUMNS}" \
    -H "strict_mode: true" \
    -H "max_filter_ratio: 0" \
    -T "$normalized")"

  python3 -c '
import json, sys
table, expected = sys.argv[1], int(sys.argv[2])
try:
    result = json.loads(sys.stdin.read())
except Exception:
    raise SystemExit(f"{table}: Stream Load 返回了非 JSON 响应")
if result.get("Status") != "Success":
    raise SystemExit(f"{table}: Stream Load 失败: {json.dumps(result, ensure_ascii=False)}")
rows = int(result.get("NumberLoadedRows", 0))
if rows != expected:
    raise SystemExit(f"{table}: 预期加载 {expected} 行，实际 {rows} 行")
print(f"{table}: loaded {rows} rows")
' "$table" "$expected" <<<"$response"
}

load_all() {
  cat <<'SQL' | sql
CREATE DATABASE IF NOT EXISTS lab;

DROP MATERIALIZED VIEW IF EXISTS lab.mv_equipment_status;

DROP TABLE IF EXISTS lab.factory;
CREATE TABLE lab.factory (
    factory_id   VARCHAR(32)  NOT NULL,
    factory_name VARCHAR(128) NOT NULL,
    city         VARCHAR(64)  NOT NULL
)
DUPLICATE KEY(factory_id)
DISTRIBUTED BY HASH(factory_id) BUCKETS 1
PROPERTIES ("replication_num" = "1");

DROP TABLE IF EXISTS lab.equipment;
CREATE TABLE lab.equipment (
    equipment_id VARCHAR(32)  NOT NULL,
    name         VARCHAR(128) NOT NULL,
    model        VARCHAR(64)  NOT NULL,
    factory_id   VARCHAR(32)  NOT NULL,
    status       VARCHAR(32)  NOT NULL
)
DUPLICATE KEY(equipment_id)
DISTRIBUTED BY HASH(equipment_id) BUCKETS 1
PROPERTIES ("replication_num" = "1");

DROP TABLE IF EXISTS lab.work_order;
CREATE TABLE lab.work_order (
    work_order_id VARCHAR(32)  NOT NULL,
    equipment_id  VARCHAR(32)  NOT NULL,
    status        VARCHAR(32)  NOT NULL,
    priority      VARCHAR(32)  NOT NULL
)
DUPLICATE KEY(work_order_id)
DISTRIBUTED BY HASH(work_order_id) BUCKETS 1
PROPERTIES ("replication_num" = "1");
SQL

  local factory_columns="factory_id,factory_name,city"
  local equipment_columns="equipment_id,name,model,factory_id,status"
  local work_order_columns="work_order_id,equipment_id,status,priority"

  # load_csv 通过环境变量读取列映射，避免把业务列顺序散落在请求参数中。
  COLUMNS="$factory_columns" load_csv factory ../../data/generated/factory.csv 5
  COLUMNS="$equipment_columns" load_csv equipment ../../data/generated/equipment.csv 1000
  COLUMNS="$work_order_columns" load_csv work_order ../../data/generated/work_order.csv 10000
}

refresh_mv() {
  sql "REFRESH MATERIALIZED VIEW lab.mv_equipment_status" >/dev/null
  local deadline=$((SECONDS + 60))
  local rows
  while true; do
    rows="$(docker compose exec -T starrocks \
      mysql -h127.0.0.1 -P9030 -uroot -Nse \
      "SELECT COUNT(*) FROM lab.mv_equipment_status")"
    if [ "$rows" = "20" ]; then
      sql "SELECT * FROM lab.mv_equipment_status ORDER BY factory_id, status"
      return
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "物化视图刷新超时，当前行数: ${rows:-unknown}" >&2
      return 1
    fi
    sleep 1
  done
}

case "${1:-}" in
  health)
    deadline=$((SECONDS + 120))
    until sql "SELECT 1" >/dev/null 2>&1; do
      if [ "$SECONDS" -ge "$deadline" ]; then
        echo "StarRocks FE 在 120 秒内未就绪" >&2
        docker compose logs --tail=80 starrocks >&2
        exit 1
      fi
      sleep 2
    done
    sql "SHOW FRONTENDS"
    sql "SHOW BACKENDS"
    ;;
  sql)
    shift
    sql "$@"
    ;;
  load)
    load_all
    ;;
  refresh-mv)
    refresh_mv
    ;;
  reset)
    sql "DROP DATABASE IF EXISTS lab"
    load_all
    ;;
  clean)
    docker compose down -v
    ;;
  *)
    echo "用法: $0 {health|sql [SQL]|load|refresh-mv|reset|clean}" >&2
    exit 1
    ;;
esac
