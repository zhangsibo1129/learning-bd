# 实验 03：策略下发与版本

**目标**：从插件视角看 Ranger 下发的载荷，理解 `policyVersion` / `lastKnownVersion` 的增量机制，以及下载端点的认证限制。

## 1. 取一次完整下发

```bash
./scripts/rg.sh download equipment_hive \
  | python3 -c '
import json,sys
d=json.load(sys.stdin)
print("policyVersion:", d["policyVersion"])
for p in d["policies"]:
    print(p["id"], p["name"], "v"+str(p["version"]))
    for i in p.get("rowFilterPolicyItems", []):
        print("  rowfilter", i["groups"], i["rowFilterInfo"]["filterExpr"])
    for i in p.get("dataMaskPolicyItems", []):
        print("  mask", i["groups"], i["dataMaskInfo"]["dataMaskType"])
    for i in p.get("denyPolicyItems", []):
        print("  deny", i["groups"], [a["type"] for a in i["accesses"]])
    for i in p.get("policyItems", []):
        print("  allow", i.get("users"), i.get("groups"), [a["type"] for a in i["accesses"]])
'
```

预期（具体 id、`policyVersion` 随环境变化）：

```text
policyVersion: 23
50 equipment_table_access v1
  rowfilter ['equipment_maintainer'] factory_id = 'FT-001'
  rowfilter ['equipment_viewer'] factory_id = 'FT-002'
  deny ['equipment_contractor'] ['select']
  allow ['svc_etl'] None ['select', 'update']
51 equipment_viewer_mask_cost v1
  mask ['equipment_viewer'] MASK_HASH
52 equipment_viewer_mask_quote v1
  mask ['equipment_viewer'] MASK_NULL
```

这份载荷就是插件拿到的东西：策略、资源、访问类型、行过滤表达式和掩码类型都在里面。插件负责把它们翻译成 Hive/Spark 的执行计划。

## 2. 版本没变时返回 304

先取当前版本，再用它作为 `lastKnownVersion`：

```bash
V=$(./scripts/rg.sh download equipment_hive \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["policyVersion"])')
./scripts/rg.sh download equipment_hive "$V"
```

预期：

```text
HTTP 304：lastKnownVersion=23 已是最新，无策略下发
```

插件轮询时就是靠这个机制避免每次拉全量。

## 3. 修改策略，版本递增

```bash
PID=$(./scripts/rg.sh policies equipment_hive \
  | awk '$3=="equipment_table_access"{print $1}')
./scripts/rg.sh policy "$PID" \
  | python3 -c 'import json,sys
p=json.load(sys.stdin); p["description"]="设备表访问策略（实验 03 修改）"; print(json.dumps(p, ensure_ascii=False))' \
  > /tmp/policy-update.json
curl -sS --noproxy '*' -o /dev/null -w 'HTTP %{http_code}\n' \
  -u admin:'rangerR0cks!' -X PUT \
  "http://127.0.0.1:18080/service/public/v2/api/policy/$PID" \
  -H 'Content-Type: application/json' --data-binary @/tmp/policy-update.json
./scripts/rg.sh download equipment_hive \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print("policyVersion:", d["policyVersion"], "policies:", len(d["policies"]))'
```

预期先输出 `HTTP 200`，再输出版本比之前大 1：

```text
policyVersion: 24 policies: 3
```

注意：这次只是改描述，插件仍会收到三条策略；生产上应尽量只改有语义变化的字段，避免无意义的全量刷新。

## 破坏性实验：匿名下载被拒绝

插件默认调用匿名路径：

```bash
curl -sS --noproxy '*' -o - -w '\nHTTP %{http_code}\n' \
  'http://127.0.0.1:18080/service/plugins/policies/download/equipment_hive?lastKnownVersion=-1&pluginId=lab'
```

预期：

```text
{"statusCode":400,"msgDesc":"Unauthenticated access not allowed"}
HTTP 400
```

原因是该路径在 Spring 层是 `security=none`，不会建立用户会话；Ranger 业务层再检查时认为请求未认证。真实插件必须携带插件凭证（服务配置里的用户名/密码或 Kerberos），或者由管理员在开发环境开启：

```text
ranger.admin.allow.unauthenticated.download.access=true
```

本实验的 `rg.sh download` 改用 `/service/plugins/secure/policies/download/...`，走 Spring Basic Auth，因此可以用 `admin` 账号取到同一份载荷。生产环境应使用插件专属凭证，而不是管理员账号。

## 自检

1. 插件拿到的策略载荷包含哪些关键字段？
2. `lastKnownVersion` 与 `policyVersion` 如何配合？304 代表什么？
3. 为什么改一个描述也会让版本递增？这会带来什么代价？
4. 匿名下载为什么被拒绝？`secure` 端点为什么可以？
5. 生产环境应该用 admin 账号给插件下载策略吗？为什么？
6. Ranger 下发的行过滤表达式由谁执行？
