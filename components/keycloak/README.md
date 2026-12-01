# Keycloak 组件实验包

独立学习用：Keycloak 26.0 + PostgreSQL 16。HTTP/Admin Console `18081`，健康检查/管理端口 `19000`。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 开源身份与访问管理（IAM）：OIDC/SAML 身份提供方、SSO、用户/组/角色、MFA |
| 解决什么 | 登录、令牌签发、单点登录、用户联邦、角色与组声明 |
| 不解决什么 | 不做业务数据授权、不存业务数据、不做行/列级策略 |
| 和相邻组件的边界 | Keycloak 负责“你是谁”；OpenFGA/OPA 根据 token/属性判断“你能做什么” |

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| Realm | 独立的租户/安全域 | `master` 是管理域，业务别放进去 |
| Client | 接入的应用或服务 | 前端用 public client，后端用 confidential client |
| User | 一个身份 | 密码只是 credential 的一种 |
| Role | 权限集合 | 分 realm role 和 client role |
| Group | 用户组 | 组可以继承角色，用户通过组拿角色 |
| Token | access / refresh / ID token | access token 用于调 API，ID token 用于证明登录 |
| Grant type | 获取 token 的方式 | 密码模式只适合实验/受信客户端 |
| Mapper | 把用户属性/组/角色写进 token | 默认 token 里不一定有 `groups` |
| JWKS | 公钥集 | 资源服务器用它验签，不需要每次问 Keycloak |

## 3. 快速开始

```bash
cd components/keycloak
docker compose up -d
docker compose ps

# 健康检查（管理端口 19000）
curl -sS --noproxy '*' http://localhost:19000/health/ready | jq

# Admin Console
open http://localhost:18081/admin/
```

登录账号：`admin` / `admin`。

> `start-dev` 是开发模式，admin 密码写在 compose 里，仅用于本地学习；生产要换数据库、TLS、真实 IdP 和密钥管理。

`scripts/kc.sh` 封装了容器内的 `kcadm.sh`，每次执行会先登录 master realm，看到 `Logging into ...` 是正常的。

## 4. 实验清单（按顺序做）

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-realm.md) | 启动、Realm、用户 | Realm/User 与 Admin Console |
| [02](labs/02-oidc-client.md) | OIDC Client 与 Token | 密码模式、JWT claims、JWKS、userinfo |
| [03](labs/03-roles-and-groups.md) | 角色、组、Token 声明 | 组继承角色、mapper、旧 token 仍有效 |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| `port is already allocated` | 18081/19000 被占用；改 compose 端口 |
| Admin Console 打不开 | `docker compose ps`；Keycloak 首次启动要等 20–40 秒 |
| `Connection refused` | 等 db healthy；`docker compose logs keycloak` |
| `Realm already exists` / `Conflict detected` | Realm 已存在；换名字或先删 `realms/demo` |
| 登录返回 `invalid_grant` | 用户名/密码错、用户被禁用、client 没开 direct access grants |
| token 里没有 `groups` | 没加 group membership mapper，或 mapper 没开 access token claim |
| 改了角色但旧 token 还有 | access token 是自包含的，签发后到过期前不会变 |
| 想清空重来 | `docker compose down -v` 后重新 `up -d` |

## 6. 完成标准

能不看文档回答：

- Realm、Client、User、Role、Group 分别是什么？
- 密码模式和授权码模式的区别？
- access token、ID token、refresh token 各自做什么？
- 为什么 Keycloak 不能替代 OpenFGA/OPA？
- 为什么用户被移除角色后，旧 token 仍然带着旧角色？
