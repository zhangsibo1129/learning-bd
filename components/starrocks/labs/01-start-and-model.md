# 实验 01：启动、建表与加载

**目标**：理解 FE/BE 分工、DUPLICATE KEY 模型和 Stream Load，建立后续实验使用的三张表。

## 1. 启动并确认健康

```bash
docker compose up -d --wait
./scripts/sr.sh health
```

预期能看到：

- `SHOW FRONTENDS` 中 FE 的 `Alive=true`
- `SHOW BACKENDS` 中 BE 的 `Alive=true`

如果健康检查超时，查看：

```bash
docker compose logs --tail=100 starrocks
```

## 2. 加载样本

```bash
./scripts/sr.sh load
```

脚本会重建 `lab` 库中的三张表，并通过 BE HTTP Stream Load 导入 CSV。

预期：

```text
factory: loaded 5 rows
equipment: loaded 1000 rows
work_order: loaded 10000 rows
```

## 3. 查看表结构和数据

```bash
./scripts/sr.sh sql "SHOW CREATE TABLE lab.equipment\G"
./scripts/sr.sh sql "SELECT * FROM lab.factory ORDER BY factory_id"
./scripts/sr.sh sql "SELECT status, COUNT(*) AS cnt FROM lab.equipment GROUP BY status ORDER BY status"
```

状态分布应为：

| status | cnt |
| --- | ---: |
| FAULT | 47 |
| IDLE | 158 |
| MAINTENANCE | 101 |
| RUNNING | 694 |

## 4. 理解 DUPLICATE KEY

设备表使用：

```sql
DUPLICATE KEY(equipment_id)
DISTRIBUTED BY HASH(equipment_id) BUCKETS 1
```

含义：

- `equipment_id` 是排序键，不是唯一约束
- 相同 `equipment_id` 的多行可以同时存在
- 数据按 `equipment_id` 哈希到 1 个 bucket
- 单 BE 环境副本数必须为 1

## 破坏性实验：重复主键不会合并

```bash
./scripts/sr.sh sql "INSERT INTO lab.equipment VALUES ('EQ-00001', '重复设备', 'TEST', 'FT-001', 'FAULT')"
./scripts/sr.sh sql "SELECT COUNT(*) AS cnt FROM lab.equipment WHERE equipment_id = 'EQ-00001'"
```

预期 `cnt=2`。这就是 DUPLICATE KEY 与 PRIMARY KEY 的重要区别。

恢复：

```bash
./scripts/sr.sh load
```

## 自检

1. FE 和 BE 分别负责什么？
2. `DUPLICATE KEY` 为什么不保证唯一性？
3. 为什么单 BE 要设置 `replication_num=1`？
4. Stream Load 的 `skip_header` 和 `columns` 分别解决什么问题？
