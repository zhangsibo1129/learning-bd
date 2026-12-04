# 实验 02：用户、组、服务与策略

**目标**：创建组、用户、Hive 服务实例和三条策略，读懂行过滤、列掩码与显式拒绝。

## 1. 一次创建全部对象

```bash
./scripts/rg.sh bootstrap
```

全新环境预期（顺序固定）：

```text
group equipment_maintainer: HTTP 200
group equipment_viewer: HTTP 200
group equipment_contractor: HTTP 200
user alice: HTTP 200
user carol: HTTP 200
user vendor01: HTTP 200
user svc_etl: HTTP 200
service equipment_hive: HTTP 200
default policy all - global: DELETE HTTP 204
default policy all - database, table, column: DELETE HTTP 204
default policy all - database, table: DELETE HTTP 204
default policy all - database: DELETE HTTP 204
default policy all - hiveservice: DELETE HTTP 204
default policy all - database, udf: DELETE HTTP 204
default policy all - url: DELETE HTTP 204
default policy default database tables columns: DELETE HTTP 204
default policy Information_schema database tables columns: DELETE HTTP 204
policy equipment_table_access: HTTP 200
policy equipment_viewer_mask_cost: HTTP 200
policy equipment_viewer_mask_quote: HTTP 200
```

两个容易忽略的点：

1. 创建服务时 Ranger 会自动生成 9 条 `all - ...` 默认策略。它们是宽松的全量授权，`bootstrap` 会删除，避免和实验策略混淆。
2. 同一服务下，同一资源集只能存在一条策略。所以“维护组行过滤、只读组行过滤、承包商拒绝、ETL 写权限”必须合并进同一条 `equipment_table_access`，而不是拆成四条。

## 2. 看用户与组

```bash
./scripts/rg.sh groups
```

预期：

```text
1	public
2	equipment_maintainer
3	equipment_viewer
4	equipment_contractor
```

```bash
./scripts/rg.sh users | grep -E 'alice|carol|vendor01|svc_etl'
```

预期：

```text
15	alice	groups=equipment_maintainer
16	carol	groups=equipment_viewer
17	vendor01	groups=equipment_contractor
18	svc_etl	groups=
```

`public` 是 Ranger 内置组。用户和组在这里只是策略引用对象；真实身份仍由 Hive/Keycloak 等系统提供。

## 3. 看策略

```bash
./scripts/rg.sh policies equipment_hive
```

预期（id 会随环境变化）：

```text
50	equipment_hive	equipment_table_access	rows=2	masks=0	version=1
51	equipment_hive	equipment_viewer_mask_cost	rows=0	masks=1	version=1
52	equipment_hive	equipment_viewer_mask_quote	rows=0	masks=1	version=1
```

用策略名取 id，避免依赖固定数字：

```bash
PID=$(./scripts/rg.sh policies equipment_hive \
  | awk '$3=="equipment_table_access"{print $1}')
./scripts/rg.sh policy "$PID" | python3 -c '
import json,sys
p=json.load(sys.stdin)
print("resources:", {k:v["values"] for k,v in p["resources"].items()})
for i in p.get("policyItems",[]):
    print("allow:", i.get("users"), i.get("groups"), [a["type"] for a in i["accesses"]])
for i in p.get("denyPolicyItems",[]):
    print("deny:", i.get("groups"), [a["type"] for a in i["accesses"]])
for i in p.get("rowFilterPolicyItems",[]):
    print("rowfilter:", i["groups"], i["rowFilterInfo"]["filterExpr"])
'
```

预期：

```text
resources: {'database': ['equipment_platform'], 'table': ['equipment'], 'column': ['*']}
allow: ['svc_etl'] None ['select', 'update']
deny: ['equipment_contractor'] ['select']
rowfilter: ['equipment_maintainer'] factory_id = 'FT-001'
rowfilter: ['equipment_viewer'] factory_id = 'FT-002'
```

三条策略的语义：

| 策略 | 作用 |
| --- | --- |
| `equipment_table_access` | 维护组读 FT-001、只读组读 FT-002、承包商显式拒绝、ETL 账号可读写 |
| `equipment_viewer_mask_cost` | 只读组看 `purchase_cost` 时用 `MASK_HASH` |
| `equipment_viewer_mask_quote` | 只读组看 `supplier_quote` 时用 `MASK_NULL` |

注意：Ranger 只保存这些规则，行过滤和掩码要由 Hive/Spark 插件在查询时执行。

## 破坏性实验一：同一资源集重复建策略

```bash
python3 -c 'import json; p=json.load(open("data/policies.json"))[0]; p["name"]="dup_probe"; print(json.dumps(p))' \
  > /tmp/dup.json
curl -sS --noproxy '*' -u admin:'rangerR0cks!' -X POST \
  http://127.0.0.1:18080/service/public/v2/api/policy \
  -H 'Content-Type: application/json' --data-binary @/tmp/dup.json
```

预期 HTTP 400，响应包含：

```json
{
  "statusCode": 1,
  "msgDesc": "(0) Validation failure: error code[3010], reason[Another policy already exists for matching resource: policy-name=[equipment_table_access], service=[equipment_hive]], field[resources], subfield[null], type[semantically incorrect] "
}
```

资源签名由 `resources` 决定。想同时表达允许和拒绝，应把 `policyItems`、`denyPolicyItems`、`rowFilterPolicyItems` 放进同一条策略。

## 破坏性实验二：引用不存在的组

```bash
python3 -c 'import json; p=json.load(open("data/policies.json"))[1]; p["name"]="ghost_probe"; p["resources"]["column"]["values"]=["name"]; p["dataMaskPolicyItems"][0]["groups"]=["ghost_group"]; print(json.dumps(p))' \
  > /tmp/ghost.json
curl -sS --noproxy '*' -u admin:'rangerR0cks!' -X POST \
  http://127.0.0.1:18080/service/public/v2/api/policy \
  -H 'Content-Type: application/json' --data-binary @/tmp/ghost.json
```

预期：

```json
{
  "statusCode": 400,
  "msgDesc": "Operation denied. Group name: ghost_group specified in policy does not exist in ranger admin."
}
```

两次请求都返回 4xx，没有产生脏数据，不需要清理。

## 自检

1. 为什么创建服务会自动出现 `all - ...` 策略？它们有什么风险？
2. 为什么四组规则必须合并成一条策略？资源签名由什么决定？
3. `denyPolicyItems` 与 `allowExceptions` 有什么区别？
4. 行过滤表达式写在哪一层？Ranger 会执行它吗？
5. `MASK_HASH` 与 `MASK_NULL` 分别适合什么列？
6. 策略里的用户/组与 Keycloak 的用户/组是什么关系？
