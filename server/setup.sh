#!/bin/bash
# 某处 一键安装：和服务器上原有网站共存
#   原来的网站：http://IP/ 不变，另外多一个 https://IP/
#   某处：https://IP/mouchu/   APK：https://IP/mouchu/apk/mouchu.apk
IP=47.114.57.248
W=/srv/www
if ! grep -q "default.d" /etc/nginx/nginx.conf; then echo "!! nginx.conf 被改过，先停下，把这段输出发给 Claude"; exit 1; fi
dnf install -y nginx git cronie curl >/dev/null && echo "[1/6] 软件装好"
systemctl enable --now crond >/dev/null 2>&1
systemctl is-active -q firewalld && firewall-cmd -q --permanent --add-service=https && firewall-cmd -q --reload
mkdir -p $W /srv/acme
[ -d $W/mouchu ] || git clone -q --depth 1 https://github.com/guiyuzheshang/mouchu.git $W/mouchu
mkdir -p $W/mouchu/apk
[ -f $W/mouchu/index.html ] && echo "[2/6] 网页文件下载好" || { echo "!! 网页下载失败（GitHub 连不上），把这段输出发给 Claude"; exit 1; }
command -v chcon >/dev/null && chcon -R -t httpd_sys_content_t /srv 2>/dev/null
# 只在原网站里加一个“证书验证”入口，其他不动
cat > /etc/nginx/default.d/mouchu-acme.conf <<'EOF'
location /.well-known/acme-challenge/ { root /srv/acme; }
location /mouchu/ { return 301 https://$host$request_uri; }
EOF
nginx -t -q && systemctl reload nginx && echo "[3/6] nginx 设置好"
[ -d ~/.acme.sh ] || (git clone -q --depth 1 https://gitee.com/neilpang/acme.sh.git /tmp/acme && cd /tmp/acme && ./acme.sh --install --nocron >/dev/null)
~/.acme.sh/acme.sh --issue --server letsencrypt -d $IP --certificate-profile shortlived -w /srv/acme --days 3 >/tmp/acme.log 2>&1
~/.acme.sh/acme.sh --install-cert -d $IP --key-file /etc/nginx/mouchu.key --fullchain-file /etc/nginx/mouchu.crt --reloadcmd "systemctl reload nginx" >/dev/null 2>&1
[ -f /etc/nginx/mouchu.crt ] && echo "[4/6] 证书拿到" || { tail -20 /tmp/acme.log; echo "!! 证书失败，把这段输出发给 Claude（原网站不受影响）"; exit 1; }
cat > /etc/nginx/conf.d/mouchu-https.conf <<EOF
server {
  listen 443 ssl http2;
  server_name $IP _;
  ssl_certificate /etc/nginx/mouchu.crt;
  ssl_certificate_key /etc/nginx/mouchu.key;
  root $W;
  location ~ /\.git { deny all; }
  location /mouchu/ { }
  location ~ ^/mouchu/.*sw\.js\$ { add_header Cache-Control no-cache; }
  location / { proxy_pass http://127.0.0.1; proxy_set_header Host \$host; }
}
EOF
nginx -t -q && systemctl reload nginx && echo "[5/6] HTTPS 配好"
APK="curl -sfL --retry 3 -o $W/mouchu/apk/new.apk https://github.com/guiyuzheshang/mouchu/releases/download/latest/mouchu.apk && mv $W/mouchu/apk/new.apk $W/mouchu/apk/mouchu.apk"
( crontab -l 2>/dev/null | grep -v mouchu
  echo "*/10 * * * * cd $W/mouchu && git pull -q --ff-only # mouchu"
  echo "0 */3 * * * $APK # mouchu"
  echo "0 4 * * * ~/.acme.sh/acme.sh --cron >/dev/null 2>&1 # mouchu" ) | crontab -
bash -c "$APK" && echo "[6/6] APK 已放到服务器" || echo "!! APK 下载失败（不影响网页）"
curl -s -o /dev/null -w "检查某处：%{http_code}\n" https://$IP/mouchu/
curl -s -o /dev/null -w "检查原网站：%{http_code}\n" http://127.0.0.1/
echo "完成。"
