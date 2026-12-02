#!/bin/bash
# 智子探索(某处) 服务器安装：和原有网站共存；网页由 GitHub 推送过来（服务器连不上 GitHub）
IP=47.114.57.248; W=/srv/www
grep -q "default.d" /etc/nginx/nginx.conf || { echo "!! nginx.conf 被改过，先停下，把这段输出发给 Claude"; exit 1; }
dnf install -y nginx rsync cronie curl git >/dev/null 2>&1 && echo "[1/5] 软件装好"
systemctl enable --now crond >/dev/null 2>&1
systemctl is-active -q firewalld && firewall-cmd -q --permanent --add-service=https && firewall-cmd -q --reload
id deploy >/dev/null 2>&1 || useradd -m deploy
mkdir -p $W/mouchu /srv/acme && chown -R deploy:deploy $W/mouchu
[ -f /root/deploy-key ] || ssh-keygen -q -t ed25519 -N "" -C github-deploy -f /root/deploy-key
mkdir -p ~deploy/.ssh && cp /root/deploy-key.pub ~deploy/.ssh/authorized_keys && chown -R deploy:deploy ~deploy/.ssh && chmod 700 ~deploy/.ssh && chmod 600 ~deploy/.ssh/authorized_keys
echo "[2/5] 接收账号建好"
command -v chcon >/dev/null && chcon -R -t httpd_sys_content_t /srv 2>/dev/null
cat > /etc/nginx/default.d/mouchu-acme.conf <<'EOF'
location /.well-known/acme-challenge/ { root /srv/acme; }
location /mouchu/ { return 301 https://$host$request_uri; }
EOF
nginx -t -q && systemctl reload nginx && echo "[3/5] nginx 设置好"
[ -d ~/.acme.sh ] || (rm -rf /tmp/acme && git clone -q --depth 1 https://gitee.com/neilpang/acme.sh.git /tmp/acme && cd /tmp/acme && ./acme.sh --install --nocron >/dev/null 2>&1)
~/.acme.sh/acme.sh --issue --server letsencrypt -d $IP --certificate-profile shortlived -w /srv/acme --days 3 >/tmp/acme.log 2>&1
~/.acme.sh/acme.sh --install-cert -d $IP --key-file /etc/nginx/mouchu.key --fullchain-file /etc/nginx/mouchu.crt --reloadcmd "systemctl reload nginx" >/dev/null 2>&1
[ -f /etc/nginx/mouchu.crt ] && echo "[4/5] 证书拿到" || { tail -20 /tmp/acme.log; echo "!! 证书失败，把这段输出发给 Claude（原网站不受影响）"; exit 1; }
cat > /etc/nginx/conf.d/mouchu-https.conf <<EOF
server {
  listen 443 ssl http2;
  server_name $IP _;
  ssl_certificate /etc/nginx/mouchu.crt;
  ssl_certificate_key /etc/nginx/mouchu.key;
  root $W;
  location /mouchu/ { }
  location ~ ^/mouchu/.*sw\.js\$ { add_header Cache-Control no-cache; }
  location / { proxy_pass http://127.0.0.1; proxy_set_header Host \$host; }
}
EOF
( crontab -l 2>/dev/null | grep -v acme.sh; echo "0 4 * * * ~/.acme.sh/acme.sh --cron >/dev/null 2>&1" ) | crontab -
nginx -t -q && systemctl reload nginx && echo "[5/5] HTTPS 配好"
echo; echo "===== 下面这段（含 BEGIN 和 END 两行）复制到 GitHub ====="
cat /root/deploy-key
echo "===== 复制到这里为止 ====="
