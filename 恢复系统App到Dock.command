#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
echo '这会将 Dock 中的「启动台」换回系统「App」，两个应用都会保留。'
printf '按回车继续，按 Control-C 取消。'
read -r
/usr/bin/xcrun swift Dock.swift --restore
/usr/bin/killall -u "$(/usr/bin/id -un)" Dock
echo '已恢复系统「App」的 Dock 快捷方式。'
