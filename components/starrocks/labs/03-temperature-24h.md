# 实验 03：24 小时温度窗口

**目标**：在 StarRocks 中生成模拟时序数据，练习时间范围过滤、分区表和窗口聚合。

> 现有 CSV 没有温度字段。本实验用确定性公式生成 48 小时温度数据，只验证 SQL 和时间窗口口径，不代表真实设备温度。

## 1. 创建温度表

```bash
./scripts/sr.sh sql "
CREATE TABLE IF NOT EXISTS lab.equipment_temperature (
  equipment_id VARCHAR(32)  NOT NULL,
  event_time   DATETIME     NOT NULL,
  temperature  DOUBLE       NOT NULL
)
DUPLICATE KEY(equipment_id, event_time)
PARTITION BY RANGE(event_time) (
  PARTITION p20241201 VALUES [('2024-12-01 00:00:00'), ('2024-12-02 00:00:00')),
  PARTITION p20241202 VALUES [('2024-12-02 00:00:00'), ('2024-12-03 00:00:00'))
)
DISTRIBUTED BY HASH(equipment_id) BUCKETS 1
PROPERTIES (\"replication_num\" = \"1\")
"
```

`DUPLICATE KEY(equipment_id, event_time)` 表示按设备 ID 和时间排序，相同设备同一小时的多条记录仍然保留。

## 2. 生成 48 小时数据

```bash
./scripts/sr.sh sql "
TRUNCATE TABLE lab.equipment_temperature;
INSERT INTO lab.equipment_temperature
SELECT
  e.equipment_id,
  DATE_ADD('2024-12-01 00:00:00', INTERVAL n HOUR) AS event_time,
  50 + (CAST(SUBSTRING(e.equipment_id, 4) AS INT) % 20) + n * 0.1 AS temperature
FROM lab.equipment e
CROSS JOIN LATERAL generate_series(0, 47) t(n)
"
./scripts/sr.sh sql "
SELECT COUNT(*) AS rows_48h, MIN(event_time) AS min_time, MAX(event_time) AS max_time
FROM lab.equipment_temperature
"
```

预期：

```text
rows_48h = 48000
min_time = 2024-12-01 00:00:00
max_time = 2024-12-02 23:00:00
```

## 3. 计算固定 24 小时窗口

```bash
./scripts/sr.sh sql "
SELECT
  COUNT(*) AS sample_count,
  ROUND(AVG(temperature), 2) AS avg_temperature,
  ROUND(MIN(temperature), 2) AS min_temperature,
  ROUND(MAX(temperature), 2) AS max_temperature
FROM lab.equipment_temperature
WHERE event_time >= '2024-12-02 00:00:00'
  AND event_time <  '2024-12-03 00:00:00'
"
```

预期：

| sample_count | avg_temperature | min_temperature | max_temperature |
| ---: | ---: | ---: | ---: |
| 24000 | 63.05 | 52.40 | 73.70 |

口径说明：

- 左闭右开区间 `[start, end)` 可以避免边界小时重复统计
- `COUNT(*)` 是样本点数，不是设备数
- 设备数是 `1000`，24 小时内每台设备 24 条，所以样本点数是 `24000`
- 该窗口对应生成序列中的第 24～47 小时，因此温度比包含第 0～23 小时的口径更高

## 4. 查看单台设备的趋势

```bash
./scripts/sr.sh sql "
SELECT event_time, ROUND(temperature, 2) AS temperature
FROM lab.equipment_temperature
WHERE equipment_id = 'EQ-00001'
  AND event_time >= '2024-12-02 00:00:00'
  AND event_time <  '2024-12-03 00:00:00'
ORDER BY event_time
"
```

## 破坏性实验：忘记时间条件

```bash
./scripts/sr.sh sql "
SELECT COUNT(*) AS sample_count, ROUND(AVG(temperature), 2) AS avg_temperature
FROM lab.equipment_temperature
"
```

预期得到 48 小时口径：

```text
sample_count = 48000
avg_temperature = 61.85
```

这与 24 小时结果不同。分析 SQL 最常见的错误不是语法，而是**统计口径与实际需求不一致**。

## 自检

1. 为什么时间窗口通常写成左闭右开？
2. `COUNT(*)` 和 `COUNT(DISTINCT equipment_id)` 在本实验中分别代表什么？
3. 为什么说确定性生成的数据适合验证 SQL，但不适合验证业务结论？
4. 如果真实场景要计算“过去 24 小时”，应该如何替换固定时间条件？
