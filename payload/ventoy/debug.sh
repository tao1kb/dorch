#!/bin/sh
echo "== 自检 $(date -Is) =="
echo "ui=$(pgrep -x dorch-ui | wc -l)  wizard=$(pgrep -f dorch-wizard | wc -l)  login=$(pgrep -f dorch-login | wc -l)"
echo "npm=$(command -v npm) node=$(command -v node)"
echo "status: $(head -2 /run/dorch/cli-status.txt 2>/dev/null | tr '\n' ' ')"
echo "runtime: $(ls -d /run/doubao/.local/share/doubao_cli/app/current 2>&1)"
echo "prefix: $(ls /run/doubao/lib/node_modules/@bytedance 2>&1 | tr '\n' ' ')"
echo "qr.png: $(ls -l /tmp/qr.png 2>&1)"
echo "page: $(cat /run/dorch/ui-page 2>&1)"
echo "--- 日志尾 20 ---"
tail -20 /run/dorch/qr.log 2>&1
