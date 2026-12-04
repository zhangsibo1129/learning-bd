# 实验 03：策略与数据热更新

**目标**：区分“策略文件重载”和“数据写入”，并观察错误重载时的实际行为。

## 1. 数据热更新

当前上限是 100：

```bash
./scripts/opa.sh query equipment/limits/allow '{"count":80}'
```

预期 `{"result": true}`。

把上限改成 50：

```bash
./scripts/opa.sh put-json limits/max_batch 50
./scripts/opa.sh query equipment/limits/allow '{"count":80}'
```

预期先输出 `PUT ... HTTP 204`，再输出 `{"result": false}`。数据写入立即生效，不需要重启。

恢复：

```bash
./scripts/opa.sh put-json limits/max_batch 100
```

这些数据是 OPA 内存文档；容器重启后丢失，需要重新执行 `./scripts/opa.sh bootstrap`。

## 2. 策略文件热重载

打开 [policies/04-limits.rego](../policies/04-limits.rego)，把：

```rego
allow if {
	input.count <= max_batch
}
```

改成：

```rego
allow if {
	input.count < max_batch
}
```

保存后等待 1-2 秒：

```bash
./scripts/opa.sh query equipment/limits/allow '{"count":100}'
```

预期 `{"result": false}`（修改前是 true）。查看日志：

```bash
docker compose logs --tail=20 opa | grep 'file watch'
```

预期出现 `Processed file watch event.`。

确认后把 `<=` 改回，再查一次应恢复 true。

## 3. 动态上传策略

```bash
cat >/tmp/opa-demo.rego <<'REGO'
package equipment.demo

import rego.v1

allow if input.tenant == "FT-001"
REGO

./scripts/opa.sh put-policy demo /tmp/opa-demo.rego
./scripts/opa.sh query equipment/demo/allow '{"tenant":"FT-001"}'
./scripts/opa.sh policies
./scripts/opa.sh delete-policy demo
```

预期：上传返回 `{}`，查询返回 `{"result": true}`，`policies` 多出 `demo`，删除返回 `HTTP 200`。

`put-policy` 上传的策略只存在内存，容器重启即消失；文件策略来自 `--watch /policies`。

## 破坏性实验：语法错误的热重载

在 `policies/04-limits.rego` 末尾追加一行：

```rego
this is not valid rego
```

保存并等待 2 秒，然后：

```bash
./scripts/opa.sh query equipment/limits/allow '{"count":100}'
```

预期仍为 `{"result": true}`：OPA 重载失败后继续提供上一版策略。

```bash
docker compose logs --tail=20 opa | grep rego_parse_error
```

预期看到类似：

```text
rego_parse_error: var cannot be used for rule name
```

风险：文件已经坏了，但服务不报警，调用方也毫无感知。生产上要在 CI 里执行 `opa check` / `opa build`，并监控 reload 错误日志。

删掉那行非法内容，watch 会再次成功重载；再查询应恢复。

## 自检

1. 数据写入和策略文件重载分别走什么通道？
2. 为什么 `--watch` 只对 `/policies` 生效？
3. 动态上传的策略重启后会怎样？生产应该用什么分发方式？
4. 语法错误时为什么请求仍成功？这个行为是好事还是风险？
5. 如何在 CI 中提前发现本次实验里的语法错误？
