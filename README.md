# Xray-auto-deploy

使用一个 Shell 脚本在 Ubuntu 22.04 或 24.04 上自动部署 Xray 节点。  
Automate Xray node deployment on Ubuntu 22.04 or 24.04 with one shell script.

使用 VLESS + TLS + TCP 模式。  
Mode: VLESS + TLS + TCP.

## 运行要求 | Requirements

### 中文

- 仅支持 Ubuntu `22.04` 或 `24.04`
- 需要 root 权限（`sudo` 或 root 登录）
- 域名 DNS 必须已解析到服务器公网 IP
- 防火墙/安全组必须放行 `80` 和 `443` 端口

### English

- Ubuntu `22.04` or `24.04` only
- Root privileges (`sudo` or root login)
- Domain DNS must already point to your server public IP
- Port `80` and `443` must be open in firewall/security group

## 快速开始 | Quick Start

### 中文

```bash
sudo bash deploy_xray.sh -d your-domain.example
```

### English

```bash
sudo bash deploy_xray.sh -d your-domain.example
```

## 参数说明 | Arguments

### 中文

- `-d, --domain`（必填）：用于申请证书的域名
- `-u, --uuid`（可选）：VLESS 客户端 UUID；不填则自动生成
- `-m, --client-email`（可选）：Xray 配置中的客户端邮箱字段；默认 `xray@<domain>`
- `--cert-email`（可选）：Certbot 注册邮箱
- `--no-cert-email`（可选，默认）：无邮箱申请证书
- `-h, --help`：显示帮助信息

示例：

```bash
sudo bash deploy_xray.sh \
  -d node.example.com \
  -u 11111111-1111-1111-1111-111111111111 \
  -m me@example.com \
  --no-cert-email
```

### English

- `-d, --domain` (required): domain used for TLS certificate
- `-u, --uuid` (optional): VLESS client UUID; auto-generated if omitted
- `-m, --client-email` (optional): email field in Xray config; defaults to `xray@<domain>`
- `--cert-email` (optional): email for Certbot registration
- `--no-cert-email` (optional, default): issue cert without email
- `-h, --help`: show usage help

Example:

```bash
sudo bash deploy_xray.sh \
  -d node.example.com \
  -u 11111111-1111-1111-1111-111111111111 \
  -m me@example.com \
  --no-cert-email
```

## 脚本功能 | What This Script Does

### 中文

`deploy_xray.sh` 会自动执行以下步骤：

1. 安装依赖包：`nginx`、`certbot`、`python3-certbot-nginx`
2. 通过官方 XTLS 安装脚本安装 Xray
3. 写入临时 Nginx 配置用于签发证书
4. 使用非交互模式 Certbot 申请 TLS 证书
5. 将 Nginx 默认站点改为仅监听 HTTP 80（给 Xray fallback 用）
6. 复制证书到 `/usr/local/etc/xray/`，确保 Xray 可读取
7. 生成 `/usr/local/etc/xray/config.json`（VLESS + TLS + fallback）
8. 设置 `nginx` 与 `xray` 开机启动并重启服务

### English

The script `deploy_xray.sh` automates these operations:

1. Install required packages: `nginx`, `certbot`, `python3-certbot-nginx`
2. Install Xray via the official XTLS install script
3. Write a temporary Nginx site for certificate issuance
4. Issue TLS certificate with non-interactive Certbot
5. Rewrite Nginx default site to keep only HTTP 80 (for Xray fallback)
6. Copy cert files into `/usr/local/etc/xray/` so Xray can read them
7. Generate `/usr/local/etc/xray/config.json` (VLESS + TLS + fallback)
8. Enable and restart `nginx` and `xray`

## Certbot 非交互行为 | Non-Interactive Certbot Behavior

### 中文

脚本使用以下方式申请证书：

- `certbot certonly --nginx --non-interactive --agree-tos -d <domain>`
- 使用 `--no-cert-email` 时会附加 `--register-unsafely-without-email`
- 使用 `--cert-email` 时会附加 `--email <email>`

这样可以避免部署过程中手动交互输入。

### English

The script uses:

- `certbot certonly --nginx --non-interactive --agree-tos -d <domain>`
- plus `--register-unsafely-without-email` when `--no-cert-email` is used
- or `--email <email>` when `--cert-email` is provided

This avoids manual Certbot prompts during deployment.

## 修改或生成的文件 | Files Written or Modified

### 中文

- `/etc/nginx/sites-available/default`
- `/usr/local/etc/xray/fullchain.pem`
- `/usr/local/etc/xray/privkey.pem`
- `/usr/local/etc/xray/config.json`

### English

- `/etc/nginx/sites-available/default`
- `/usr/local/etc/xray/fullchain.pem`
- `/usr/local/etc/xray/privkey.pem`
- `/usr/local/etc/xray/config.json`

## 服务检查命令 | Service Commands

### 中文

查看服务状态：

```bash
systemctl status nginx --no-pager
systemctl status xray --no-pager
```

查看 Xray 最近日志：

```bash
journalctl -u xray -n 100 --no-pager
```

重启服务：

```bash
sudo systemctl restart nginx
sudo systemctl restart xray
```

### English

Check status:

```bash
systemctl status nginx --no-pager
systemctl status xray --no-pager
```

View recent Xray logs:

```bash
journalctl -u xray -n 100 --no-pager
```

Restart both services:

```bash
sudo systemctl restart nginx
sudo systemctl restart xray
```

## 故障排查 | Troubleshooting

### 中文

- Certbot 失败：
  - 确认域名 A/AAAA 记录指向当前服务器。
  - 确认公网可访问端口 `80`。
  - 确认没有其他服务占用 Nginx 的 `80` 端口。
- Xray 启动失败：
  - 检查 `/usr/local/etc/xray/` 下证书文件路径是否存在。
  - 检查 `/usr/local/etc/xray/config.json` 的 JSON 语法。
  - 运行 `journalctl -u xray -n 100 --no-pager` 查看日志。
- Nginx 配置测试失败：
  - 运行 `nginx -t`，按报错行修复后再重启。

### English

- Certbot fails:
  - Verify domain DNS A/AAAA record points to this server.
  - Make sure port `80` is reachable from public internet.
  - Ensure no other service blocks Nginx from binding port `80`.
- Xray fails to start:
  - Check cert file paths under `/usr/local/etc/xray/`.
  - Check JSON syntax in `/usr/local/etc/xray/config.json`.
  - Run `journalctl -u xray -n 100 --no-pager`.
- Nginx config test fails:
  - Run `nginx -t` and fix the reported line before restart.

## 备注 | Notes

### 中文

- 本脚本更适合新服务器或可控环境。
- 会覆盖现有 `/etc/nginx/sites-available/default` 内容。
- 如果需要证书自动续期后同步到 Xray，可增加 Certbot deploy-hook。
- 本脚本开发使用 ChatGPT Codex。

### English

- This script is intended for fresh or controlled servers.
- Existing Nginx default-site customizations may be overwritten.
- If you need automatic certificate renewal copy-to-Xray logic, add a Certbot deploy-hook.
- This script was developed with ChatGPT Codex.
