#!/usr/bin/env bash
# macOS：用微信开发者工具打开本项目（小程序前端本身在开发者工具中运行/编译）。
# 用法：在 Meeting-Room-Booking-System 目录执行 ./start-miniprogram-mac.sh
set -euo pipefail
cd "$(dirname "$0")"

CLI="/Applications/wechatwebdevtools.app/Contents/MacOS/cli"
if [ -x "$CLI" ]; then
  echo "通过微信开发者工具 CLI 打开项目…"
  "$CLI" open --project "$PWD" || {
    echo "CLI 打开失败（首次使用需在开发者工具里开启「服务端口」），请手工导入目录：$PWD"
    exit 1
  }
else
  echo "未找到微信开发者工具 CLI："
  echo "  1) 打开微信开发者工具 → 导入项目；"
  echo "  2) 项目目录选：$PWD"
  echo "  3) project.config.json 已配置 appid 与 miniprogramRoot，直接导入即可。"
fi
echo
echo "提示：运行前确认 miniprogram/config.js 的 baseUrl："
echo "  - 模拟器/本机预览：http://127.0.0.1:3000"
echo "  - 手机真机调试：http://<当前 Mac 局域网 IP>:3000"
