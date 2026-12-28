#!/usr/bin/env bash
# 在树莓派上安装 Joy-Con 网关为开机自启服务。
# 用法（在本机执行，需要输入一次树莓派密码）：
#   scp deploy/install_joycon.sh gateway/joycon_bridge.py jacobs@192.168.3.236:/tmp/
#   ssh -t jacobs@192.168.3.236 "bash /tmp/install_joycon.sh"
set -euo pipefail

DEST="$HOME/malcom"
SRC_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "==> 创建目录 $DEST"
mkdir -p "$DEST"
cp "$SRC_DIR/joycon_bridge.py" "$DEST/joycon_bridge.py"

echo "==> 确保 websockets 依赖"
python3 -c "import websockets" 2>/dev/null || \
	python3 -m pip install --user --break-system-packages -q websockets

echo "==> 清理手动启动的旧实例（避免占用 8767 端口）"
pkill -f 'joycon_bridge.py' 2>/dev/null || true
sleep 1

echo "==> 安装 systemd 单元"
sudo cp "$SRC_DIR/joycon-gateway.service" /etc/systemd/system/joycon-gateway.service
sudo systemctl daemon-reload
sudo systemctl enable joycon-gateway
sudo systemctl restart joycon-gateway
sleep 2

echo "==> 服务状态"
systemctl --no-pager status joycon-gateway | head -6 || true
journalctl -u joycon-gateway -n 5 --no-pager || true

echo
echo "完成。日志：journalctl -u joycon-gateway -f"
echo "注意：手柄重连后若权限丢失，执行 sudo systemctl restart joycon-gateway"
