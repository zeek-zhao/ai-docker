#!/usr/bin/env bash
# v21 镜像内测试入口：bats tests/
set -u; cd "$(dirname "$0")"
exec bats .
