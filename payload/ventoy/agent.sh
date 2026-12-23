#!/bin/sh
# 9p 收件箱：宿主写 inbox.sh，这里执行，结果落 out.txt / out.done。
# 为什么要它：串口逐字符打字会丢字、还要人盯着；文件不丢、可重试、可并发。
P=${P:-/run/payload/DORCH}
mkdir -p "$P" 2>/dev/null
echo "agent up $(date -Is)" > "$P/agent.log"
while :; do
  if [ -f "$P/inbox.sh" ]; then
    mv "$P/inbox.sh" "$P/inbox.run" 2>/dev/null || { sleep 0.3; continue; }
    rm -f "$P/out.txt" "$P/out.done"
    sh "$P/inbox.run" > "$P/out.txt" 2>&1
    rm -f "$P/inbox.run"
    date -Is > "$P/out.done"
  fi
  sleep 0.4
done
