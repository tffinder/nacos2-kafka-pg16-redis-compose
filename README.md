# Nacos 2 + Kafka + PostgreSQL 16 + Redis 单机部署

[![双架构校验](https://github.com/tffinder/nacos2-kafka-pg16-redis-compose/actions/workflows/validate.yaml/badge.svg)](https://github.com/tffinder/nacos2-kafka-pg16-redis-compose/actions/workflows/validate.yaml)

提供 **ARM64（aarch64）** 和 **x86_64（AMD64）** 的 Docker Compose 快速部署文件，适合开发、测试和个人单机环境。四个服务均使用命名卷持久化、健康检查和 `unless-stopped` 重启策略。

## 组件

| 服务 | 镜像 | 部署方式 |
| --- | --- | --- |
| Nacos 2 | `nacos/nacos-server:v2.5.4` | 单机、内置 Derby、开启鉴权 |
| Kafka | `apache/kafka:3.9.2` | 单节点 KRaft，无需 ZooKeeper |
| PostgreSQL 16 | `postgres:16-alpine` | 应用数据库 |
| Redis | `redis:7.4-alpine` | 密码认证、AOF 持久化 |

Nacos 使用内置 Derby 保存自己的配置。这里的 PostgreSQL 是独立的应用数据库，**没有为 Nacos 配置 PostgreSQL 数据源插件**。

## 环境要求

- 64 位 Linux，或支持 Linux 容器的 Docker Desktop。
- Docker Engine 和 Docker Compose **v2.20 或更新版本**，可用 `docker compose version` 检查。
- Bash、OpenSSL；建议为 Docker 分配至少 4 GB 内存，6 GB 更充裕。
- ARM64 与 AMD64 请选对应文件，不依赖跨架构模拟运行。

## 快速启动

```bash
git clone https://github.com/tffinder/nacos2-kafka-pg16-redis-compose.git
cd nacos2-kafka-pg16-redis-compose
bash scripts/init-env.sh
```

初始化脚本会生成本机 `.env`，随机设置 PostgreSQL、Redis 密码和 Nacos 服务端鉴权参数；不会覆盖已有文件。该文件已加入 Git 忽略规则。Windows 可在 Git Bash / WSL 中执行脚本。

**ARM64 / aarch64：**

```bash
docker compose -f compose.yaml -f compose.arm64.yaml up -d --wait --wait-timeout 300
```

**x86_64 / AMD64：**

```bash
docker compose -f compose.yaml -f compose.amd64.yaml up -d --wait --wait-timeout 300
```

也可以直接运行 `docker compose up -d`，让 Docker 根据本机架构选择镜像。显式覆盖文件会强制使用选定架构，方便在不同服务器复用。

查看状态与日志（ARM64 时将下列 `amd64` 替换为 `arm64`）：

```bash
docker compose -f compose.yaml -f compose.amd64.yaml ps
docker compose -f compose.yaml -f compose.amd64.yaml logs -f nacos
```

## 离线镜像包（ARM64 / AMD64）

需要真正的 Docker 镜像文件时，请到 [Releases](https://github.com/tffinder/nacos2-kafka-pg16-redis-compose/releases) 下载对应架构的 `stack-linux-arm64-offline.tar.gz` 或 `stack-linux-amd64-offline.tar.gz`，以及同一发布中的 `SHA256SUMS-arm64.txt` / `SHA256SUMS-amd64.txt`。以发布页面实际提供的架构为准。

镜像包包含四个服务的 `docker save` 镜像文件、Compose 配置、导入脚本、镜像架构和 ID 元数据、校验文件；不包含密码、`.env` 或业务数据。**只有 Compose YAML 文件不等于已经下载了镜像。**

把下载的文件拷到已有 Docker 和 Compose 的 ARM64 主机，在同一目录执行：

```bash
sha256sum -c SHA256SUMS-arm64.txt
tar -xzf stack-linux-arm64-offline.tar.gz
cd stack-linux-arm64
bash scripts/load-images.sh
bash scripts/init-env.sh
docker compose -f compose.yaml -f compose.arm64.yaml up -d --pull never --wait --wait-timeout 300
```

`load-images.sh` 会先检查主机架构和文件 SHA-256，再导入四个镜像并核对镜像架构、ID。`--pull never` 保证启动时只用已经导入的本地镜像。x86_64 使用相同流程，把上述 `arm64` 换为 `amd64`。

镜像包里不包含 Docker Engine、Compose、Bash 或 OpenSSL；目标主机须先安装这些工具。Nacos 首次管理员初始化仍按下文说明操作。

需要自行重新导出时，在可联网、安装 Docker 的主机上执行：

```bash
bash scripts/export-images.sh arm64
# 或 bash scripts/export-images.sh amd64
```

输出在 `dist/`，脚本拒绝覆盖已有同名输出。导出不需要初始化 `.env`。也可在仓库 Actions 的 **Export offline images** 中选择架构手动运行：原生 runner 会导出镜像、从归档重新导入、验证离线启动和四个服务功能，通过后自动创建公开 Release。每次导出的确切镜像 ID 和 RepoDigests 保存在包内 `images.json` 中。

## Kafka 使用 host 网络（Linux）

单机 Linux 上可以让 Kafka 共享宿主机网络。需要 Docker Compose **v2.24.4 或更新版本**；将 `compose.kafka-host.yaml` 放在最后，ARM64 启动命令为：

```bash
docker compose -f compose.yaml -f compose.arm64.yaml -f compose.kafka-host.yaml \
  up -d --wait --wait-timeout 300
```

x86_64 将 `compose.arm64.yaml` 换成 `compose.amd64.yaml`。此选项适用于原生 Linux Docker Engine；其他三个服务继续使用 bridge 网络。所有后续 `ps`、`logs`、`down` 等命令也应带上这三个 `-f` 参数。

host 模式会清除 Kafka 原来的端口映射和 bridge 网络设置，监听端口就是宿主机真实端口：

| 用途 | 监听 / 连接地址 |
| --- | --- |
| 本机内部 broker | `127.0.0.1:9092` |
| 本机 KRaft controller | `127.0.0.1:9093` |
| 应用客户端 | `${KAFKA_EXTERNAL_HOST}:${KAFKA_EXTERNAL_PORT}`，默认 `127.0.0.1:9094` |

9092、9093 只监听宿主机回环地址。客户端端口直接监听 `${BIND_ADDRESS}:${KAFKA_EXTERNAL_PORT}`；改端口时不再经过 Docker NAT。请先确保这些端口未被其他程序占用。

局域网客户端示例：在已有 `.env` 中修改以下值，将示例 IP 换成服务器真实地址，再运行上面的启动命令：

```dotenv
BIND_ADDRESS=0.0.0.0
KAFKA_EXTERNAL_HOST=192.168.1.100
KAFKA_EXTERNAL_PORT=9094
```

`KAFKA_EXTERNAL_HOST` 是 Kafka 返回给客户端的地址，必须能从客户端访问，不能填 `0.0.0.0`。此时其他 bridge 容器也使用 `192.168.1.100:9094`，host 模式下不再提供 `kafka:9092` 这个容器 DNS 地址；容器自己的 `127.0.0.1` 也不指向宿主机。`BIND_ADDRESS` 还控制其他三个服务的端口绑定，请按需放行内网防火墙。

已有 ARM64 离线包中的四个镜像可以直接复用，无需重新下载。早期离线包未包含此覆盖文件时，单独下载 [compose.kafka-host.yaml](https://github.com/tffinder/nacos2-kafka-pg16-redis-compose/blob/main/compose.kafka-host.yaml) 到解压后的部署目录；先导入镜像，已有 `.env` 则保留，随后离线启动：

```bash
docker compose -f compose.yaml -f compose.arm64.yaml -f compose.kafka-host.yaml \
  up -d --pull never --wait --wait-timeout 300
```

从 bridge 切换到 host 时，Compose 会重建 Kafka 容器，保留原命名卷；切换期间 Kafka 会短暂中断。其他客户端同步改用上述可达的外部地址。

## Nacos 首次设置管理员

控制台地址：<http://127.0.0.1:8848/nacos>。

首次使用时，需要初始化 `nacos` 管理员密码，按控制台提示操作。也可在 Docker 所在主机上调用一次初始化接口，由 Nacos 生成随机密码：

```bash
curl -fsS -X POST http://127.0.0.1:8848/nacos/v1/auth/users/admin
```

返回结果含 `username` 和 `password`，请立即妥善保存，再用该账号登录。管理员已存在时，该接口不会重置密码。**不要假设初始密码是 `nacos`。** `.env` 中的 `NACOS_AUTH_TOKEN` 是服务端签名密钥，不是控制台登录密码。客户端访问也需要配置初始化后的用户名和密码。

## 连接地址

| 服务 | Docker 主机上的客户端 | 同一 Compose 网络内的容器 |
| --- | --- | --- |
| Nacos | `127.0.0.1:8848`，gRPC `127.0.0.1:9848` | `nacos:8848`，gRPC `nacos:9848` |
| Kafka | `127.0.0.1:9094` | `kafka:9092` |
| PostgreSQL | `127.0.0.1:5432`，库名/用户默认 `app` | `postgres:5432` |
| Redis | `127.0.0.1:6379` | `redis:6379` |

数据库与 Redis 的密码在本机 `.env` 中。表中地址使用默认端口；修改配置后以实际值为准。

默认只监听 `127.0.0.1`。需要局域网访问时，在 `.env` 中将 `BIND_ADDRESS` 改为 `0.0.0.0` 或主机的指定网卡地址，并把 `KAFKA_EXTERNAL_HOST` 改为客户端能访问的服务器 IP / 域名；随后执行同一条启动命令使配置生效，并按需开放防火墙。

Nacos 2 客户端需要同时访问 HTTP 和 gRPC 端口；若改了宿主机端口，应保持 **`NACOS_GRPC_PORT = NACOS_HTTP_PORT + 1000`**。9849 是 Nacos 服务端之间的通信端口，本单机模板不发布该端口。Kafka 的外部客户端应使用 9094，9092 用于 Compose 网络内的容器。

## 常用操作

```bash
# 先检查配置；-q 避免将含密码的完整配置打印到终端
docker compose -f compose.yaml -f compose.amd64.yaml config -q

# 重启
docker compose -f compose.yaml -f compose.amd64.yaml restart

# 停止并移除容器，保留数据卷
docker compose -f compose.yaml -f compose.amd64.yaml down

# 删除容器与全部数据卷（会永久删除数据库、Nacos 配置和 Kafka/Redis 数据）
docker compose -f compose.yaml -f compose.amd64.yaml down -v
```

ARM64 使用相同命令，只需替换覆盖文件名。数据保存在 Docker 命名卷中；升级或清理前先备份。PostgreSQL 的 `POSTGRES_*` 初始化参数仅在数据卷为空时生效，修改 `.env` 不会修改已有数据库密码或用户。

## 配置与适用范围

- `compose.yaml` 是公共配置，`compose.arm64.yaml` / `compose.amd64.yaml` 仅指定平台；`compose.kafka-host.yaml` 可追加启用 Kafka host 网络。
- `env.sample` 是无密码的配置样板，也可复制为 `.env` 后手动补齐；Nacos token 需由至少 32 字节随机数据进行 Base64 编码。
- `.env` 应保密并另行备份；初始化脚本在支持 Unix 权限的文件系统上设置权限为 `600`。
- Kafka 使用明文监听器与单副本。默认模板面向受信任的本机或内网，不能直接作为公网生产集群使用。
- Nacos 与 Kafka 固定到所列版本；PostgreSQL / Redis 镜像标签会跟随对应版本系列的更新。需要完全固定镜像时，可在验证后改用 digest。
- 本项目不包含高可用、TLS、备份调度或 Nacos PostgreSQL 插件；可在这些基础文件上继续扩展。

## 自动校验

GitHub Actions 在原生 AMD64 和 ARM64 Linux runner 上分别验证 bridge 和 Kafka host 两种模式，共四个任务。每个任务检查四项服务健康状态、PostgreSQL 查询、Redis 读写、Kafka 消息收发及 Nacos 管理员初始化和登录；host 任务额外从独立 bridge 容器连接宿主机 Kafka 外部监听器，验证返回的宣告地址和消息收发。测试生成的密码仅供临时 runner 使用。

本机也可在新建的测试实例上执行以下命令（已有管理员的 Nacos 不应重复执行首次初始化测试）：

```bash
bash scripts/smoke-test.sh amd64
# 或 bash scripts/smoke-test.sh arm64
# Kafka host 模式：bash scripts/smoke-test.sh arm64 host
```

测试脚本会启动服务并创建测试记录和测试 topic，不会自动删除数据卷。CI 仅在独立临时 runner 的收尾阶段清理其测试数据。

## 参考

- [Nacos 2.5.4 官方 Docker 配置](https://github.com/nacos-group/nacos-docker/tree/v2.5.4)
- [Nacos 2.5.4 管理员初始化接口实现](https://github.com/alibaba/nacos/blob/2.5.4/plugin-default-impl/nacos-default-auth-plugin/src/main/java/com/alibaba/nacos/plugin/auth/impl/controller/UserController.java)
- [Apache Kafka 官方 Docker 使用示例](https://github.com/apache/kafka/tree/3.9.2/docker/examples)

## 许可

[MIT](LICENSE)
