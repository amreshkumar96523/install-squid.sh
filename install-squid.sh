#!/bin/bash

API_URL="https://joy.services/ip-api/"

echo "=== Squid Proxy Auto Installer (IPv4 + Auto IPv6 from API - Optimized) ==="

# Fetch IPv6 details from API
RESPONSE=$(curl -s "$API_URL")
IPV6=$(echo "$RESPONSE" | grep -oP '"ipv6":"\K[^"]+')
GATEWAY_V6=$(echo "$RESPONSE" | grep -oP '"gateway":"\K[^"]+')
PREFIX_LEN=48

# Validate
if [[ -z "$IPV6" || -z "$GATEWAY_V6" ]]; then
    echo "❌ Failed to fetch IPv6 details from API"
    exit 1
fi

echo "Using IPv6: $IPV6/$PREFIX_LEN"
echo "Gateway: $GATEWAY_V6"

# Get proxy login details
read -p "Enter Proxy Username: " PROXY_USER
read -sp "Enter Proxy Password: " PROXY_PASS
echo
read -p "Enter Proxy Port (default 3128): " PROXY_PORT
PROXY_isko inPORT=${PROXY_PORT:-3128}

# Install squid and dependencies
apt update -y
apt install -y squid apache2-utils

# Backup old squid config
cp /etc/squid/squid.conf /etc/squid/squid.conf.bak

# Create password file
htpasswd -b -c /etc/squid/passwd $PROXY_USER $PROXY_PASS

# Detect default interface and IPv4
DEFAULT_IFACE=$(ip route | grep '^default' | awk '{print $5}')
IPV4=$(ip -4 addr show dev $DEFAULT_IFACE | grep inet | awk '{print $2}' | cut -d'/' -f1 | head -n 1)

# Add IPv6 if not already present
if ! ip -6 addr show dev $DEFAULT_IFACE | grep -q "$IPV6"; then
    ip -6 addr add $IPV6/$PREFIX_LEN dev $DEFAULT_IFACE
    ip -6 route add default via $GATEWAY_V6 dev $DEFAULT_IFACE
fi

# Optimized Squid config
cat > /etc/squid/squid.conf <<EOF
# Listen Ports
http_port $PROXY_PORT
http_port [${IPV6}]:$PROXY_PORT

# Authentication
auth_param basic program /usr/lib/squid/basic_ncsa_auth /etc/squid/passwd
auth_param basic realm Proxy
acl authenticated proxy_auth REQUIRED
http_access allow authenticated
http_access deny all

# Allow all IP ranges
acl allowed_ips src 0.0.0.0/0
acl allowed_ips6 src ::/0
http_access allow allowed_ips
http_access allow allowed_ips6

# DNS Optimization
dns_v4_first off
dns_nameservers 8.8.8.8 1.1.1.1 2001:4860:4860::8888 2606:4700:4700::1111

# Performance Tuning
max_filedescriptors 65535
pipeline_prefetch on
client_persistent_connections on
server_persistent_connections on

# Cache Settings
cache_mem 256 MB
maximum_object_size_in_memory 512 KB
maximum_object_size 128 MB
cache_dir ufs /var/spool/squid 1024 16 256

# Logs
access_log /var/log/squid/access.log
cache_log /var/log/squid/cache.log

# Privacy
via off
forwarded_for delete
request_header_access Allow allow all
request_header_access Authorization allow all
request_header_access WWW-Authenticate allow all
EOF

# Restart Squid
systemctl restart squid
systemctl enable squid

# Output
echo "========================================="
echo "✅ Squid Proxy Installed & Optimized Successfully!"
echo "IPv4 Proxy: $IPV4:$PROXY_PORT"
echo "IPv6 Proxy: [$IPV6]:$PROXY_PORT"
echo "Username: $PROXY_USER"
echo "Password: $PROXY_PASS"
echo "========================================="