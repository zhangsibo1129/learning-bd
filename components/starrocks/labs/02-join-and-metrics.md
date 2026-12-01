# 实验 02：JOIN 与设备指标

**目标**：用设备、工厂、工单三张表完成典型 OLAP 查询，并识别 JOIN 放大问题。

## 1. 按工厂统计设备状态

```bash
./scripts/sr.sh sql "
SELECT
  f.factory_id,
  f.factory_name,
  COUNT(DISTINCT e.equipment_id) AS equipment_count,
  COUNT(DISTINCT CASE WHEN e.status = 'RUNNING' THEN e.equipment_id END) AS running_count,
  COUNT(DISTINCT CASE WHEN e.status = 'FAULT' THEN e.equipment_id END) AS fault_count,
  ROUND(
    COUNT(DISTINCT CASE WHEN e.status = 'FAULT' THEN e.equipment_id END) * 100.0
    / COUNT(DISTINCT e.equipment_id),
    2
  ) AS fault_rate
FROM lab.factory f
LEFT JOIN lab.equipment e ON e.factory_id = f.factory_id
GROUP BY f.factory_id, f.factory_name
ORDER BY f.factory_id
"
```

预期：

| factory_id | equipment_count | running_count | fault_count | fault_rate |
| --- | ---: | ---: | ---: | ---: |
| FT-001 | 200 | 144 | 8 | 4.00 |
| FT-002 | 194 | 126 | 7 | 3.61 |
| FT-003 | 185 | 122 | 8 | 4.32 |
| FT-004 | 226 | 160 | 15 | 6.64 |
| FT-005 | 195 | 142 | 9 | 4.62 |

这里使用 `COUNT(DISTINCT ...)`，是因为后面关联工单时，一台设备会对应多张工单。

## 2. 统计有未完工单的设备数

```bash
./scripts/sr.sh sql "
SELECT
  f.factory_id,
  COUNT(DISTINCT e.equipment_id) AS equipment_count,
  COUNT(DISTINCT CASE
    WHEN w.work_order_id IS NOT NULL AND w.status <> 'DONE'
    THEN e.equipment_id
  END) AS equipment_with_open_work
FROM lab.factory f
LEFT JOIN lab.equipment e ON e.factory_id = f.factory_id
LEFT JOIN lab.work_order w ON w.equipment_id = e.equipment_id
GROUP BY f.factory_id
ORDER BY f.factory_id
"
```

预期：

| factory_id | equipment_count | equipment_with_open_work |
| --- | ---: | ---: |
| FT-001 | 200 | 200 |
| FT-002 | 194 | 193 |
| FT-003 | 185 | 181 |
| FT-004 | 226 | 222 |
| FT-005 | 195 | 192 |

## 3. 观察 JOIN 放大

```bash
./scripts/sr.sh sql "SELECT COUNT(*) FROM lab.equipment"
./scripts/sr.sh sql "
SELECT COUNT(*) AS joined_rows
FROM lab.equipment e
JOIN lab.work_order w ON w.equipment_id = e.equipment_id
"
```

预期：

- 设备表：`1000` 行
- 设备与工单直接 JOIN：`10000` 行

原因：样本中每台设备恰好有 10 张工单。若在 JOIN 后直接 `COUNT(*)`，得到的不是设备数。

## 破坏性实验：把 JOIN 后的行数当设备数

```bash
./scripts/sr.sh sql "
SELECT COUNT(*) AS wrong_equipment_count
FROM lab.equipment e
JOIN lab.work_order w ON w.equipment_id = e.equipment_id
"
```

预期错误结果 `10000`，不是 `1000`。

正确做法：

```bash
./scripts/sr.sh sql "
SELECT COUNT(DISTINCT e.equipment_id) AS correct_equipment_count
FROM lab.equipment e
JOIN lab.work_order w ON w.equipment_id = e.equipment_id
"
```

## 自检

1. 为什么关联工单后必须使用 `COUNT(DISTINCT ...)`？
2. `LEFT JOIN` 与 `JOIN` 在本实验中的区别是什么？
3. 故障率计算时分子、分母分别是什么？
4. 如何提前发现一个 JOIN 是否造成行数放大？
