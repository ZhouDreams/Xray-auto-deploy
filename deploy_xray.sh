#!/usr/bin/env bash
set -euo pipefail

# Ubuntu 22.04/24.04 一键部署 Xray（VLESS + TLS + fallback）
# One-click Xray deployment for Ubuntu 22.04/24.04 (VLESS + TLS + fallback)

usage() {
  cat <<'EOF'
Usage:
  sudo bash deploy_xray.sh -d <domain> [-u <uuid>] [-m <xray_email>] [--cert-email <email>] [--no-cert-email]

Required:
  -d, --domain            Domain used to issue TLS certificate

Optional:
  -u, --uuid              VLESS client UUID (default: auto-generate)
  -m, --client-email      Email field in Xray client config (default: xray@<domain>)
      --cert-email        Email for certbot registration
      --no-cert-email     Register certbot without email (default)
  -h, --help              Show this help

Example:
  sudo bash deploy_xray.sh -d node.example.com -u 11111111-1111-1111-1111-111111111111 -m me@example.com --no-cert-email
EOF
}

need_cmd() {
  # 检查命令是否存在，缺失则退出
  # Ensure required command exists, otherwise exit
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

detect_xray_identity() {
  # 读取 xray 服务用户/组；若 Group 为空则回退到用户主组
  # Read xray service user/group; fall back to user's primary group when Group is empty
  local unit_user unit_group
  unit_user="$(systemctl show xray -p User --value 2>/dev/null || true)"
  unit_group="$(systemctl show xray -p Group --value 2>/dev/null || true)"

  if [[ -z "$unit_user" ]]; then
    unit_user="root"
  fi

  if [[ -z "$unit_group" ]]; then
    unit_group="$(id -gn "$unit_user" 2>/dev/null || true)"
  fi

  if [[ -z "$unit_group" ]]; then
    echo "Cannot determine xray runtime group." >&2
    exit 1
  fi

  XRAY_RUNTIME_USER="$unit_user"
  XRAY_RUNTIME_GROUP="$unit_group"
}

DOMAIN=""
UUID=""
CLIENT_EMAIL=""
CERT_EMAIL=""
NO_CERT_EMAIL=1
XRAY_RUNTIME_USER=""
XRAY_RUNTIME_GROUP=""

# 解析命令行参数
# Parse command-line arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--domain)
      DOMAIN="${2:-}"
      shift 2
      ;;
    -u|--uuid)
      UUID="${2:-}"
      shift 2
      ;;
    -m|--client-email)
      CLIENT_EMAIL="${2:-}"
      shift 2
      ;;
    --cert-email)
      CERT_EMAIL="${2:-}"
      NO_CERT_EMAIL=0
      shift 2
      ;;
    --no-cert-email)
      NO_CERT_EMAIL=1
      CERT_EMAIL=""
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ $EUID -ne 0 ]]; then
  echo "This script must run as root." >&2
  exit 1
fi

if [[ -z "$DOMAIN" ]]; then
  echo "--domain is required." >&2
  usage
  exit 1
fi

# 检查系统版本，仅允许 Ubuntu 22.04/24.04
# Validate OS version: only Ubuntu 22.04/24.04 is supported
if [[ -r /etc/os-release ]]; then
  . /etc/os-release
  if [[ "${ID:-}" != "ubuntu" ]]; then
    echo "Unsupported OS: ${ID:-unknown}. Only Ubuntu 22.04/24.04 is supported." >&2
    exit 1
  fi

  if [[ "${VERSION_ID:-}" != "22.04" && "${VERSION_ID:-}" != "24.04" ]]; then
    echo "Unsupported Ubuntu version: ${VERSION_ID:-unknown}. Use 22.04 or 24.04." >&2
    exit 1
  fi
else
  echo "Cannot detect OS version (/etc/os-release missing)." >&2
  exit 1
fi

need_cmd curl
need_cmd apt

# 未指定 UUID 时自动生成
# Auto-generate UUID if not provided
if [[ -z "$UUID" ]]; then
  if [[ -r /proc/sys/kernel/random/uuid ]]; then
    UUID="$(cat /proc/sys/kernel/random/uuid)"
  else
    need_cmd uuidgen
    UUID="$(uuidgen)"
  fi
fi

# 未指定客户端邮箱时使用默认值
# Use default client email when not provided
if [[ -z "$CLIENT_EMAIL" ]]; then
  CLIENT_EMAIL="xray@${DOMAIN}"
fi

echo "[1/9] Installing packages..."
# 安装 Nginx 和证书相关组件
# Install Nginx and certificate-related packages
apt update
apt install -y nginx certbot python3-certbot-nginx

echo "[2/9] Installing xray..."
# 使用官方安装脚本安装 Xray
# Install Xray via official installer script
bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install

echo "[3/9] Preparing temporary nginx config for certbot..."
# 临时写入 80 站点用于域名验证
# Write temporary HTTP site for domain validation
cat >/etc/nginx/sites-available/default <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    root /var/www/html;
    server_name ${DOMAIN};

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF

nginx -t
systemctl enable nginx
systemctl restart nginx

echo "[4/9] Issuing TLS certificate via certbot (non-interactive)..."
# 以非交互方式申请证书，支持有/无邮箱
# Request certificate in non-interactive mode with/without email
CERTBOT_ARGS=(certonly --nginx --non-interactive --agree-tos -d "$DOMAIN")
if [[ $NO_CERT_EMAIL -eq 1 ]]; then
  CERTBOT_ARGS+=(--register-unsafely-without-email)
else
  CERTBOT_ARGS+=(--email "$CERT_EMAIL")
fi
certbot "${CERTBOT_ARGS[@]}"

echo "[5/9] Writing final nginx default site (80 only for xray fallback)..."
# 写入最终 Nginx 配置，仅保留 80，交由 Xray 在 443 提供 TLS
# Write final Nginx config: keep only port 80 and let Xray serve TLS on 443
cat >/etc/nginx/sites-available/default <<'EOF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    root /var/www/html;

    server_name _;

    location / {
        try_files $uri $uri/ =404;
    }
}
EOF

nginx -t
systemctl restart nginx

echo "[6/9] Copying certificate files for xray..."
# 复制证书到 Xray 配置目录并设置权限
# Copy certificates to Xray config directory with proper permissions
detect_xray_identity
mkdir -p /usr/local/etc/xray
install -m 644 "/etc/letsencrypt/live/${DOMAIN}/fullchain.pem" /usr/local/etc/xray/fullchain.pem
install -m 640 "/etc/letsencrypt/live/${DOMAIN}/privkey.pem" /usr/local/etc/xray/privkey.pem

if [[ "$XRAY_RUNTIME_USER" == "root" ]]; then
  # root 运行时保持最小权限 600
  # Keep strict 600 when xray runs as root
  chown root:root /usr/local/etc/xray/privkey.pem
  chmod 600 /usr/local/etc/xray/privkey.pem
else
  # 非 root 运行时授予运行组只读权限
  # Grant read access to runtime group when running as non-root
  chown root:"${XRAY_RUNTIME_GROUP}" /usr/local/etc/xray/privkey.pem
  chmod 640 /usr/local/etc/xray/privkey.pem
fi

echo "[7/9] Writing xray config..."
# 生成 Xray 配置（VLESS + TLS + fallback 到 80）
# Generate Xray config (VLESS + TLS + fallback to port 80)
cat >/usr/local/etc/xray/config.json <<EOF
{
    "log": {
        "loglevel": "warning"
    },
    "inbounds": [
        {
            "port": 443,
            "protocol": "vless",
            "settings": {
                "clients": [
                    {
                        "id": "${UUID}",
                        "level": 0,
                        "email": "${CLIENT_EMAIL}"
                    }
                ],
                "decryption": "none",
                "fallbacks": [
                    {
                        "dest": 80
                    }
                ]
            },
            "streamSettings": {
                "network": "tcp",
                "security": "tls",
                "tlsSettings": {
                    "alpn": [
                        "http/1.1"
                    ],
                    "certificates": [
                        {
                            "certificateFile": "/usr/local/etc/xray/fullchain.pem",
                            "keyFile": "/usr/local/etc/xray/privkey.pem"
                        }
                    ]
                }
            }
        }
    ],
    "outbounds": [
        {
            "protocol": "freedom"
        }
    ]
}
EOF

echo "[8/9] Enabling and restarting xray..."
# 启用并重启 Xray 服务
# Enable and restart Xray service
systemctl enable xray
systemctl restart xray

echo "[9/9] Deployment complete."
echo "Domain      : ${DOMAIN}"
echo "UUID        : ${UUID}"
echo "Client email: ${CLIENT_EMAIL}"
if [[ $NO_CERT_EMAIL -eq 1 ]]; then
  echo "Cert email  : (none)"
else
  echo "Cert email  : ${CERT_EMAIL}"
fi

echo "Useful checks:"
echo "  systemctl status nginx --no-pager"
echo "  systemctl status xray --no-pager"
echo "  journalctl -u xray -n 100 --no-pager"
