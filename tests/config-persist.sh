#!/usr/bin/env bash
# 配置持久化回归测试（离线、无第三方框架）
#
# 验证「卸载重装不丢参数」的四条核心规则：
#   1. 首次安装：向导值落盘到数据目录 TRIM_PKGVAR/xread.env（权威副本）
#   2. 重装/升级（不设 FORCE）：已有配置保留，不被向导默认值覆盖
#   3. 用户主动改配置（XREAD_ENV_FORCE=1）：强制覆盖权威副本
#   4. 老安装迁移：旧位置 TRIM_PKGETC/xread.env 存在、新位置不存在时迁移旧配置
#   5. main 读取：优先数据目录权威副本，缺失时回退旧位置
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WRITE_ENV="$ROOT/cmd/_write_env.sh"
MAIN="$ROOT/cmd/main"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0; FAIL=0
ok()  { echo "  [PASS] $*"; PASS=$((PASS+1)); }
bad() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

# 在隔离目录里 source _write_env.sh：只注入 TRIM_PKGVAR/TRIM_PKGETC 与向导值
# 用法: run_write_env <root> [force] [key=value ...]
run_write_env() {
    local base="$1" force="$2"; shift 2
    (
        export TRIM_PKGVAR="$base/var" TRIM_PKGETC="$base/etc"
        [ "$force" = "1" ] && export XREAD_ENV_FORCE=1 || unset XREAD_ENV_FORCE
        for kv in "$@"; do export "$kv"; done
        . "$WRITE_ENV"
    )
}

echo "=== 配置持久化测试 ==="

# --- 1. 首次安装：写入数据目录权威副本 ---
B="$TMP/t1"; mkdir -p "$B"
run_write_env "$B" 0 wizard_invite_code=FIRST wizard_user_limit=7 wizard_secure=false
if [ -f "$B/var/xread.env" ] && grep -q 'INVITE_CODE="FIRST"' "$B/var/xread.env" && grep -q 'USER_LIMIT="7"' "$B/var/xread.env"; then
    ok "首次安装：向导值写入 TRIM_PKGVAR/xread.env（含中文安全过滤的白名单值）"
else
    bad "首次安装未正确写入权威副本"
fi
if [ -f "$B/etc/xread.env" ] && grep -q 'INVITE_CODE="FIRST"' "$B/etc/xread.env"; then
    ok "首次安装：同步一份到旧位置供旧版脚本读取"
else
    bad "首次安装未同步旧位置"
fi

# --- 2. 重装（无 FORCE）：已有配置保留，不被默认值覆盖 ---
run_write_env "$B" 0 wizard_invite_code=DEFAULT wizard_user_limit=5 wizard_secure=true
if grep -q 'INVITE_CODE="FIRST"' "$B/var/xread.env" && grep -q 'USER_LIMIT="7"' "$B/var/xread.env"; then
    ok "重装保留：已有配置不被向导默认值覆盖（邀请码仍 FIRST、用户数仍 7）"
else
    bad "重装时配置被覆盖"
    echo "       $(cat "$B/var/xread.env" | tr '\n' ' ')"
fi

# --- 3. 用户主动改配置（FORCE=1）：强制覆盖 ---
run_write_env "$B" 1 wizard_invite_code=CHANGED wizard_user_limit=9 wizard_cache_concurrency=16
if grep -q 'INVITE_CODE="CHANGED"' "$B/var/xread.env" && grep -q 'USER_LIMIT="9"' "$B/var/xread.env" && grep -q 'CACHE_CONCURRENCY="16"' "$B/var/xread.env"; then
    ok "主动改配置：FORCE=1 强制覆盖权威副本"
else
    bad "主动改配置未生效"
fi
if grep -q 'INVITE_CODE="CHANGED"' "$B/etc/xread.env"; then
    ok "主动改配置：旧位置同步更新"
else
    bad "主动改配置未同步旧位置"
fi

# --- 4. 老安装迁移：仅旧位置有配置 ---
B2="$TMP/t2"; mkdir -p "$B2/etc"
printf 'LOG_LEVEL="debug"\nINVITE_CODE="OLDUSER"\nUSER_LIMIT="12"\n' > "$B2/etc/xread.env"
run_write_env "$B2" 0 wizard_invite_code=DEFAULT
if [ -f "$B2/var/xread.env" ] && grep -q 'INVITE_CODE="OLDUSER"' "$B2/var/xread.env" && grep -q 'LOG_LEVEL="debug"' "$B2/var/xread.env"; then
    ok "老安装迁移：旧位置配置迁移到权威副本，用户设置不丢"
else
    bad "老安装迁移失败"
fi

# --- 5. main 读取优先级：解析 main 里的 ENV_FILE 逻辑 ---
if grep -q 'ENV_FILE="${PKGVAR}/xread.env"' "$MAIN" && grep -q 'LEGACY_ENV_FILE="${PKGETC}/xread.env"' "$MAIN" && grep -q 'ENV_FILE="$LEGACY_ENV_FILE"' "$MAIN"; then
    ok "main 读取：优先数据目录权威副本，缺失回退旧位置"
else
    bad "main 配置读取优先级未正确设置"
fi

echo "结果: $PASS 通过 / $FAIL 失败"
[ "$FAIL" -eq 0 ] && exit 0 || exit 1
