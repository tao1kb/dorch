#!/bin/sh
echo "== 自检 $(date -Is) =="
echo "ui=$(pgrep -x qorch-ui | wc -l)  wizard=$(pgrep -f qorch-wizard | wc -l)  login=$(pgrep -f qorch-login | wc -l)"
echo "npm=$(command -v npm) node=$(command -v node)"
echo "status: $(head -2 /run/qorch/cli-status.txt 2>/dev/null | tr '\n' ' ')"
echo "qianwen: $(/run/qorch/engines/qianwen/node_modules/.bin/qianwen version 2>&1 | head -1)"
echo "prefix: $(ls /run/qorch/engines/qianwen/node_modules/@qianwenai 2>&1 | tr '\n' ' ')"
echo "qr.png: $(ls -l /tmp/qr.png 2>&1)"
echo "page: $(cat /run/qorch/ui-page 2>&1)"
echo "--- 日志尾 20 ---"
tail -20 /run/qorch/qr.log 2>&1
