# 实验 02：行过滤与列掩码

**目标**：用两个独立决策输出“能看哪些行”和“哪些列要掩码”，理解 PEP 如何消费它们。

## 1. 行过滤决策

```bash
for u in alice bob carol mallory; do
  echo "== $u =="
  ./scripts/opa.sh query equipment/rowfilter/filter "{\"user\":\"$u\"}"
done
```

预期：

| 用户 | 结果 |
| --- | --- |
| alice | `{"result": {"factory_id": "FT-001"}}` |
| bob | `{"result": {"all": true}}` |
| carol | `{"result": {"factory_id": "FT-002"}}` |
| mallory | `{"result": {"match_none": true}}` |

契约（由 PEP 解释，OPA 只返回对象）：

| 决策 | 查询引擎动作 |
| --- | --- |
| `{"all": true}` | 不加 WHERE |
| `{"factory_id": "FT-001"}` | `WHERE factory_id = 'FT-001'`（参数化） |
| `{"match_none": true}` | `WHERE 1 = 0` |
| `{}` / 无结果 | **必须当作拒绝**，不能当作无过滤 |

## 2. 列掩码决策

```bash
for u in alice bob carol dave mallory; do
  echo "== $u =="
  ./scripts/opa.sh query equipment/masking/masked_columns "{\"user\":\"$u\"}"
done
```

预期：

| 用户 | 角色 | 结果 |
| --- | --- | --- |
| alice | maintainer | `["supplier_quote", "profit_margin"]` |
| bob | admin | `[]` |
| carol | viewer | `["purchase_cost", "supplier_quote", "profit_margin"]` |
| dave | finance | `[]` |
| mallory | 未知 | `["purchase_cost", "supplier_quote", "profit_margin"]` |

PEP 在 SELECT 里把对应列替换为 NULL 或掩码函数，而不是把原值发到前端再遮挡。

掩码配置来自 `data/masking.json`，按角色查表；未知角色走 `default`，失败关闭。

## 3. 为什么拆成两个包

行过滤和列掩码的输入相同，但消费者和失败模式不同：前者影响 WHERE，后者影响 SELECT 列表。拆开后可以独立测试、独立授权、独立热更新，也便于不同 PEP 只订阅自己需要的决策。

## 破坏性实验：没有 default 的过滤器

把下面内容保存为 `/tmp/opa-nofallback.rego`：

```rego
package equipment.rowfilter_nofallback

import rego.v1

user := data.users[input.user]

# 错误示范：没有 default 兜底。
filter := {"all": true} if {
	user.role == "admin"
}

filter := {"factory_id": user.factory_id} if {
	user.role != "admin"
}
```

上传并查询未知用户：

```bash
./scripts/opa.sh put-policy nofallback /tmp/opa-nofallback.rego
./scripts/opa.sh query equipment/rowfilter_nofallback/filter '{"user":"mallory"}'
```

预期 `{}`：没有 `default`，未知用户让两条规则都不成立，结果未定义。

如果 PEP 把 `{}` 当作“无过滤”，未知用户会看到整张表，这就是 fail-open。正确做法是过滤器始终有 `match_none` 兜底，同时 PEP 把空决策视为拒绝。

清理：

```bash
./scripts/opa.sh delete-policy nofallback
```

## 自检

1. 三种行过滤决策分别对应什么 SQL 条件？
2. 为什么列掩码不能只在前端做？
3. 为什么 `filter` 需要 `default`？没有它会怎样？
4. PEP 收到 `{}` 时应该放行还是拒绝？为什么？
5. 如果业务需要“同厂维护员看本厂、财务看所有厂但只能看汇总列”，策略应该改哪几个文件？
