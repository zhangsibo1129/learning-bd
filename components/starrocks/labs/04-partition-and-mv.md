# 实验 04：分区裁剪与物化视图

**目标**：理解分区如何减少扫描，以及物化视图如何把高频聚合从“每次重算”变成“读预计算结果”。

## 1. 查看分区

```bash
./scripts/sr.sh sql "SHOW PARTITIONS FROM lab.equipment_temperature"
```

应看到两个日分区：

| PartitionName | 大致范围 |
| --- | --- |
| p20241201 | 2024-12-01 00:00:00 ～ 2024-12-01 23:59:59 |
| p20241202 | 2024-12-02 00:00:00 ～ 2024-12-02 23:59:59 |

重点看 `PartitionName`、`Range`、`Buckets` 和 `ReplicationNum`。`RowCount` 是统计信息，可能显示为 0，不代表分区没有数据；实际行数用 `SELECT COUNT(*)` 验证。

## 2. 用 EXPLAIN 观察分区裁剪

```bash
./scripts/sr.sh sql "
EXPLAIN
SELECT COUNT(*), AVG(temperature)
FROM lab.equipment_temperature
WHERE event_time >= '2024-12-02 00:00:00'
  AND event_time <  '2024-12-03 00:00:00'
"
```

预期执行计划的 `OlapScanNode` 中显示 `partitions=1/2`，表示只扫描两个分区中的一个。StarRocks 3.3.3 的计划输出不一定直接打印分区名，应结合 `partitions=1/2` 和 `tabletList` 判断裁剪结果。

再看没有时间条件的计划：

```bash
./scripts/sr.sh sql "
EXPLAIN
SELECT COUNT(*), AVG(temperature)
FROM lab.equipment_temperature
"
```

此时两个分区都需要参与扫描。

> 分区裁剪依赖优化器能从过滤条件推导出分区范围。如果对 `event_time` 使用函数或发生隐式类型转换，可能导致裁剪失效。

## 3. 创建异步物化视图

按“工厂 + 设备状态”统计设备数是高频查询，可以预聚合。

```bash
./scripts/sr.sh sql "DROP MATERIALIZED VIEW IF EXISTS lab.mv_equipment_status"
./scripts/sr.sh sql "
CREATE MATERIALIZED VIEW lab.mv_equipment_status
DISTRIBUTED BY HASH(factory_id) BUCKETS 1
REFRESH ASYNC
AS
SELECT factory_id, status, COUNT(*) AS equipment_count
FROM lab.equipment
GROUP BY factory_id, status
"
./scripts/sr.sh refresh-mv
./scripts/sr.sh sql "
SELECT * FROM lab.mv_equipment_status
ORDER BY factory_id, status
"
```

预期得到 20 行：5 个工厂 × 4 种状态。

与原始明细聚合结果对比：

```bash
./scripts/sr.sh sql "
SELECT factory_id, status, COUNT(*) AS equipment_count
FROM lab.equipment
GROUP BY factory_id, status
ORDER BY factory_id, status
"
```

两条查询结果应一致。

## 4. 理解刷新语义

- `REFRESH ASYNC`：创建物化视图的刷新任务
- `REFRESH MATERIALIZED VIEW`：触发一次刷新，但返回时任务可能尚未完成
- `./scripts/sr.sh refresh-mv`：触发刷新并轮询，直到本实验的 20 行结果可读
- 数据变化后，视图不会自动立刻反映新数据
- 查询物化视图时读的是已物化的结果，不等同于事务视图

查看物化视图定义：

```bash
./scripts/sr.sh sql "SHOW CREATE MATERIALIZED VIEW lab.mv_equipment_status\G"
```

不同版本 StarRocks 对刷新任务状态的展示命令可能略有差异，以本机版本的 `HELP` 和返回结果为准。

## 破坏性实验：删除物化视图

```bash
./scripts/sr.sh sql "DROP MATERIALIZED VIEW lab.mv_equipment_status"
./scripts/sr.sh sql "
SELECT factory_id, status, COUNT(*) AS equipment_count
FROM lab.equipment
GROUP BY factory_id, status
ORDER BY factory_id, status
"
```

预期：

- 物化视图不存在后，再查询它会报错
- 直接查询基表仍然成功，因为物化视图只是派生结构，不是权威数据源

恢复：

```bash
./scripts/sr.sh sql "
CREATE MATERIALIZED VIEW lab.mv_equipment_status
DISTRIBUTED BY HASH(factory_id) BUCKETS 1
REFRESH ASYNC
AS
SELECT factory_id, status, COUNT(*) AS equipment_count
FROM lab.equipment
GROUP BY factory_id, status
"
./scripts/sr.sh refresh-mv
```

## 自检

1. 分区裁剪和分桶分别解决什么问题？
2. 为什么对时间字段使用函数可能导致分区裁剪失效？
3. 物化视图与普通视图有什么区别？
4. 为什么物化视图不能替代对象状态存储？
5. 什么查询适合物化视图，什么查询不适合？
