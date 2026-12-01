# 实验 01：启动与资产建模

**目标**：理解 Service → Database → DatabaseSchema → Table 的层级关系，以及 FQN 如何构成。

## 1. 启动并等待就绪

```bash
docker compose up -d --wait
./scripts/om.sh health
```

预期：

```text
OpenMetadata 1.13.7 ready
```

首次启动会先执行数据库迁移，通常需要 1～3 分钟。若 `--wait` 超时：

```bash
docker compose logs --tail=150 metadata-server
```

## 2. 查看登录与版本

```bash
./scripts/om.sh token
./scripts/om.sh api GET /api/v1/system/version
```

`om.sh` 会自动用管理员账号登录并把 `accessToken` 放进请求头，不需要手工复制 token。

## 3. 创建数据源服务

```bash
./scripts/om.sh api POST /api/v1/services/databaseServices "$(cat data/01-service.json)" \
  | jq '{id, fullyQualifiedName, serviceType}'
```

预期：

```json
{
  "id": "…",
  "fullyQualifiedName": "equipment_platform_pg",
  "serviceType": "Postgres"
}
```

注意：这只是登记连接信息，OpenMetadata **不会**真的连到这个 PostgreSQL；本实验不部署采集器。

## 4. 逐层创建 Database、Schema、Table

```bash
./scripts/om.sh api POST /api/v1/databases "$(cat data/01-database.json)" \
  | jq '{fullyQualifiedName}'
./scripts/om.sh api POST /api/v1/databaseSchemas "$(cat data/01-schema.json)" \
  | jq '{fullyQualifiedName}'
./scripts/om.sh api POST /api/v1/tables "$(cat data/01-table-equipment.json)" \
  | jq '{fullyQualifiedName, columns: [.columns[].name]}'
```

预期 FQN 依次为：

```text
equipment_platform_pg
equipment_platform_pg.equipment
equipment_platform_pg.equipment.public
equipment_platform_pg.equipment.public.equipment
```

设备表应有 6 列：`equipment_id`、`name`、`model`、`factory_id`、`status`、`purchase_cost`。

> 如果返回 `{"code":409,"message":"Entity already exists"}`，说明该实体已经创建过（例如之前跑过本实验）。此时 `jq` 取不到 `fullyQualifiedName` 是正常的，不要重复 POST。直接执行第 5 步用 GET 校验；要完全重来用 `./scripts/om.sh clean`。

## 5. 按 FQN 读取实体

```bash
./scripts/om.sh api GET '/api/v1/tables/name/equipment_platform_pg.equipment.public.equipment?fields=columns' \
  | jq '{fqn: .fullyQualifiedName, columns: [.columns[].fullyQualifiedName]}'
```

预期列 FQN 形如 `equipment_platform_pg.equipment.public.equipment.purchase_cost`，后续列级血缘和标签都依赖这个格式。

## 破坏性实验：重复创建同名表

```bash
./scripts/om.sh api POST /api/v1/tables "$(cat data/01-table-equipment.json)" | jq '{code, message}'
```

预期 HTTP 409：

```json
{
  "code": 409,
  "message": "Entity already exists"
}
```

同一父级下 `name` 必须唯一。要重新创建，先删除实体或 `./scripts/om.sh clean` 重来。

## 自检

1. FQN 由哪几段组成？为什么血缘、标签都要求完整 FQN？
2. Service 里保存的是业务数据还是一条连接配置？
3. 没有采集器时，表实体是从哪里来的？
4. 重复创建为什么返回 409 而不是覆盖？
