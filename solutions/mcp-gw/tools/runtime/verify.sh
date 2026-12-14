#!/usr/bin/env bash
# verify 薄壳：按配置内嵌 tests 逐项探测（容器内执行；测试跟着服务走）
exec python3 /opt/mcp-gw/tools/runtime/verify.py "$@"
