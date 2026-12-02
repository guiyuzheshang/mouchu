#!/bin/bash
# 把“查地点中转”从云函数搬到这台服务器：https://47.114.57.248/mouchu-api/
echo "请到云函数控制台 → somewhere → 配置 → 环境变量，复制两个值粘贴到这里（粘贴后按回车）"
read -rp "AMAP_WS_KEY = " WS; read -rp "AMAP_JSCODE（没有就直接回车）= " JS
dnf install -y nodejs >/dev/null 2>&1; node -v >/dev/null 2>&1 && echo "[1/4] Node 装好 $(node -v)" || { echo "!! Node 安装失败，把这段发给 Claude"; exit 1; }
umask 077; cat > /etc/mouchu-proxy.env <<EOF
AMAP_WS_KEY=$WS
AMAP_JSCODE=$JS
ALLOW_ORIGIN=https://47.114.57.248,https://appassets.androidplatform.net,https://discovery.zhizi.js.cn,https://guiyuzheshang.github.io
PORT=9100
EOF
umask 022
cat > /etc/systemd/system/mouchu-proxy.service <<'EOF'
[Unit]
Description=mouchu search proxy
After=network-online.target
[Service]
EnvironmentFile=/etc/mouchu-proxy.env
ExecStart=/usr/bin/node /srv/www/mouchu/proxy/server.js
User=nobody
Restart=always
[Install]
WantedBy=multi-user.target
EOF
cat > /etc/systemd/system/mouchu-proxy-restart.service <<'EOF'
[Service]
Type=oneshot
ExecStart=/usr/bin/systemctl restart mouchu-proxy
EOF
cat > /etc/systemd/system/mouchu-proxy-restart.path <<'EOF'
[Path]
PathChanged=/srv/www/mouchu/proxy/server.js
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload && systemctl enable --now mouchu-proxy mouchu-proxy-restart.path >/dev/null 2>&1
sleep 2; curl -s http://127.0.0.1:9100/ | grep -q "proxy ok" && echo "[2/4] 中转程序运行中" || { journalctl -u mouchu-proxy -n 15 --no-pager; echo "!! 中转没起来（可能 GitHub 还没把 proxy 文件推过来），把这段发给 Claude"; exit 1; }
F=/etc/nginx/conf.d/mouchu-https.conf
grep -q mouchu-api $F || sed -i 's#  location /mouchu/ { }#  location /mouchu-api/ { proxy_pass http://127.0.0.1:9100/; }\n  location /mouchu/ { }#' $F
nginx -t -q && systemctl reload nginx && echo "[3/4] 网址接好"
curl -s https://47.114.57.248/mouchu-api/ | grep -q "proxy ok" && echo "[4/4] 完成，可以去 app 里试找地点了" || echo "!! 外部地址不通，把这段发给 Claude"
