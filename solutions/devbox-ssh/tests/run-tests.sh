#!/usr/bin/env bash
# v21 镜像内测试入口：bats tests/
set -u; cd "$(dirname "$0")/.."
# GW-6 修复：bats 须从方案根调用（restore.bats 内相对路径 tools/v21/… 以调用目录解析）
exec bats tests/
