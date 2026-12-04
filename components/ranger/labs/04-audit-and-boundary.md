# 实验 04：审计与 PEP 边界

**目标**：区分“策略下发审计”和“访问审计”，验证审计存储故障不影响控制面，并明确 Ranger 与 PEP 的边界。

## 1. 查 Solr 访问审计

```bash
./scripts/rg.sh audit
```

预期：

```json
{
  "numFound": 0,
  "docs": []
}
```

没有插件，就没有真实数据访问，也就没有访问审计。Solr 的 `ranger_audits` core 只接收插件或 PDP 产生的访问事件。

## 2. 查数据库里的下发审计

Ranger Admin 自己会记录策略下载：

```bash
docker exec ranger-db psql -U rangeradmin -d ranger \
  -c "select id, repository_name, agent_id, http_ret_code from x_policy_export_audit order by id;"
```

执行过几次 `rg.sh download` 后预期类似：

```text
 id | repository_name |   agent_id    | http_ret_code
----+-----------------+---------------+---------------
  1 | equipment_hive  | equipment-lab |           200
  2 | equipment_hive  | equipment-lab |           200
```

再看访问审计表：

```bash
docker exec ranger-db psql -U rangeradmin -d ranger \
  -tAc "select count(*) from xa_access_audit;"
```

预期 `0`。

对比：

| 表 / 存储 | 记录什么 | 谁写入 |
| --- | --- | --- |
| `x_policy_export_audit`（DB） | 哪个插件在什么时候下载了哪版策略 | Ranger Admin |
| `xa_access_audit`（DB） | 真实访问的允许/拒绝记录 | 插件 |
| Solr `ranger_audits` | 插件访问审计的检索副本 | 插件 / PDP |

## 3. 审计存储故障时控制面仍可用

```bash
docker compose stop ranger-solr
./scripts/rg.sh policies equipment_hive | head -3
curl -sS --noproxy '*' -o /dev/null -w 'download -> %{http_code}\n' \
  -u admin:'rangerR0cks!' \
  'http://127.0.0.1:18080/service/plugins/secure/policies/download/equipment_hive?lastKnownVersion=-1&pluginId=equipment-lab'
```

预期策略列表正常，下载仍返回 `200`。

```bash
docker compose start ranger-solr
sleep 5
./scripts/rg.sh solr
```

预期 core `ranger_audits` 存在且 ping 正常。

这说明审计是旁路：Solr 挂掉不会阻断策略管理，但会丢失访问审计。生产上需要监控审计队列和 Solr 可用性，否则“拒绝记录”会静默消失。

## 破坏性实验：删除策略后插件拿不到

```bash
PID=$(./scripts/rg.sh policies equipment_hive \
  | awk '$3=="equipment_viewer_mask_quote"{print $1}')
./scripts/rg.sh delete-policy "$PID"
./scripts/rg.sh download equipment_hive \
  | python3 -c 'import json,sys; print([p["name"] for p in json.load(sys.stdin)["policies"]])'
```

预期只剩两条：

```text
['equipment_table_access', 'equipment_viewer_mask_cost']
```

恢复：

```bash
./scripts/rg.sh bootstrap
./scripts/rg.sh policies equipment_hive
```

`bootstrap` 会按名字补回缺失策略，但 id 会变化、`policyVersion` 会继续递增。策略是数据，不是代码；生产上应通过版本化导出、审计和审批流程管理变更，而不是手工删改。

## 4. 边界：Ranger 不做什么

| 职责 | 由谁负责 | Ranger 的行为 |
| --- | --- | --- |
| 认证、签发 token | Keycloak | 不参与；Admin 自己的登录只是管理面认证 |
| 对象级关系（这张表/设备归谁） | OpenFGA | 不参与 |
| 行/列/动作判定 | OPA（通用）或 Ranger 插件（数据湖） | 保存规则；插件执行 |
| 真正裁剪行、掩码列、拒绝请求 | 查询引擎 / 插件（PEP） | 不执行 |
| 访问审计 | 插件 / PDP | Admin 只接收和展示 |
| 策略下发 | Ranger Admin | 记录下发审计 |

没有 Hive/Spark 插件或 PDP 时，本实验验证的是控制面和下发契约，不是真实 SQL 裁剪。需要可直接执行的判定时，用 [OPA 实验包](../../opa/README.md)。

## 自检

1. Solr 的 `ranger_audits` 为什么是空的？怎样才会产生记录？
2. `x_policy_export_audit` 与 `xa_access_audit` 分别记录什么？
3. 停掉 Solr 后为什么策略下载仍成功？这会带来什么风险？
4. 删除策略后插件会怎样？`bootstrap` 恢复后 id 和版本有什么变化？
5. Ranger、OPA、OpenFGA、Keycloak 的边界分别在哪？
6. 如果要把 Ranger 的策略应用到 StarRocks 查询，还缺哪一环？
