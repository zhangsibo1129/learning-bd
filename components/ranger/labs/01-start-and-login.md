# 实验 01：启动与登录

**目标**：启动 Admin、数据库和 Solr，理解三者分工，确认默认服务与 Admin 认证。

## 1. 启动三个容器

```bash
cd components/ranger
docker compose up -d
./scripts/rg.sh health
```

首次启动会初始化 PostgreSQL 并执行 Ranger `setup.sh`，需要 1–3 分钟。等待期间 `health` 可能输出：

```text
curl: (52) Empty reply from server
```

这是 Web 应用还没起来，脚本会继续重试。就绪后预期：

```text
admin: http://127.0.0.1:18080 (login: admin)
solr:  http://127.0.0.1:18983
```

三个容器：

| 容器 | 作用 |
| --- | --- |
| `ranger-db` | Ranger 自己的元数据库：策略、用户、组、审计下发记录 |
| `ranger-solr` | 审计存储，启动时预建 `ranger_audits` core |
| `ranger-admin` | 策略管理 Web 应用与 REST API，端口 6080 → 18080 |

## 2. 看默认服务

```bash
./scripts/rg.sh services
```

首次启动预期 10 个示例服务（顺序可能不同）：

```text
dev_hdfs	hdfs	1
dev_tag	tag	2
dev_yarn	yarn	3
dev_hive	hive	4
dev_hbase	hbase	5
dev_kafka	kafka	6
dev_knox	knox	7
dev_kms	kms	8
dev_trino	trino	9
dev_ozone	ozone	10
```

这些服务由镜像里的 `create-ranger-services.py` 自动创建，只用于演示；完成实验 02 后还会多出 `equipment_hive` 和自动生成的 `equipment_tag`。

服务类型模板数量：

```bash
./scripts/rg.sh api GET /service/public/v2/api/servicedef \
  | python3 -c 'import json,sys; print(len(json.load(sys.stdin)), "service defs")'
```

预期：

```text
22 service defs
```

## 3. 登录与认证

UI：`http://127.0.0.1:18080/login.jsp`，账号 `admin`，密码 `rangerR0cks!`。

密码来自 [compose.yaml](../compose.yaml) 的 `RANGER_DB_PASSWORD`，不是 Ranger 的生产默认值。

```bash
curl -sS --noproxy '*' -o /dev/null -w '%{http_code}\n' http://127.0.0.1:18080/login.jsp
```

预期 `200`。

## 破坏性实验：没有认证就没有控制面

不带凭证访问 API：

```bash
curl -sS --noproxy '*' -o /dev/null -w '%{http_code}\n' \
  http://127.0.0.1:18080/service/public/v2/api/servicedef
```

预期 `401`。

错误密码：

```bash
curl -sS --noproxy '*' -o /dev/null -w '%{http_code}\n' \
  -u admin:wrong http://127.0.0.1:18080/service/public/v2/api/servicedef
```

预期 `401`。

正确密码：

```bash
curl -sS --noproxy '*' -o /dev/null -w '%{http_code}\n' \
  -u admin:'rangerR0cks!' http://127.0.0.1:18080/service/public/v2/api/servicedef
```

预期 `200`。Ranger 的“认证”只到这里为止；token 签发、SSO、MFA 属于 Keycloak，不在 Ranger 内。

## 自检

1. `ranger-db`、`ranger-solr`、`ranger-admin` 各自存什么？
2. 为什么首次 `health` 会看到 `Empty reply from server`？
3. Service Def 与 Service 的区别是什么？
4. 401 和 403 分别代表什么？Ranger 在本实验里返回的是哪一个？
5. 为什么 Ranger 的默认密码不应该直接用于生产？
