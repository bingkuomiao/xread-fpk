#!/usr/bin/env bash
# xread-fpk —— 一键打出全部四个交付包
#
# 一次执行产出四个同源包（前端/后端完全一致，仅架构与部署形态不同）：
#   1. dist/xread-native-<版本>.fpk         飞牛 fnOS 双架构通用安装包（amd64+arm64）
#   2. dist/xread-native-<版本>-amd64.fpk   飞牛 fnOS X86 精简安装包
#   3. dist/xread-native-<版本>-arm64.fpk   飞牛 fnOS ARM 精简安装包
#   4. dist/xread-wsl2-<版本>.tar.gz        Win10 + WSL2 开箱即用部署包
#
# 用法：
#   ./build-all.sh                          # 用默认版本（跟随 xread 前端 package.json）
#   XREAD_VERSION=1.0.48.219 ./build-all.sh # 指定版本
#   XREAD_PORT=7778 ./build-all.sh          # 指定服务端口
#   SKIP_FE=1 ./build-all.sh                # 复用已编译前端产物（调试用）
#   ./build-all.sh --fetch-backend          # 打包前从 backend-latest Release 拉最新后端二进制
#
# 依赖：与 build.sh 相同（node/npm/python3/fnpack/后端二进制）。
# 说明：WSL2 包仅在 all 模式产出一次；单架构 FPK 各自独立出包。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

# 版本：显式 XREAD_VERSION 优先；否则跟随 xread 前端 package.json；再否则用 manifest。
VERSION="${XREAD_VERSION:-}"
if [ -z "$VERSION" ]; then
    XREAD_SRC="${XREAD_SRC:-$ROOT/../xread}"
    if [ -f "$XREAD_SRC/frontend/package.json" ]; then
        VERSION="$(python3 -c "import json;print(json.load(open('$XREAD_SRC/frontend/package.json'))['version'])")"
    else
        VERSION="$(awk -F= '/^version[[:space:]]*=/{gsub(/[[:space:]]/,"",$2);print $2;exit}' "$ROOT/manifest")"
    fi
fi
export XREAD_VERSION="$VERSION"
export XREAD_PORT="${XREAD_PORT:-7777}"

echo "============================================================"
echo " XRead 一键四包构建  v${VERSION}"
echo " 1/4 双架构通用 FPK + WSL2 包"
echo " 2/4 X86 精简 FPK"
echo " 3/4 ARM 精简 FPK"
echo " 4/4 汇总产物"
echo "============================================================"

PASSTHRU=()
for arg in "$@"; do PASSTHRU+=("$arg"); done

run_build() {
    local arch="$1" label="$2"
    echo
    echo "---------- $label ----------"
    XREAD_ARCH="$arch" bash "$ROOT/build.sh" "${PASSTHRU[@]}"
}

# all 模式：编前端 + 双架构通用 FPK + WSL2 包
run_build all   "1/4 通用 FPK (all) + WSL2"
# 单架构模式：复用已编译前端，避免重复 npm build
SKIP_FE=1 run_build amd64 "2/4 X86 精简 FPK"
SKIP_FE=1 run_build arm64 "3/4 ARM 精简 FPK"

echo
echo "============================================================"
echo " 构建完成：四个交付包"
echo "============================================================"
OUT_DIR="${XREAD_OUT:-$ROOT/dist}"
for f in \
    "xread-native-${VERSION}.fpk" \
    "xread-native-${VERSION}-amd64.fpk" \
    "xread-native-${VERSION}-arm64.fpk" \
    "xread-wsl2-${VERSION}.tar.gz"; do
    if [ -f "$OUT_DIR/$f" ]; then
        printf '  OK  %-40s %s\n' "$f" "$(du -h "$OUT_DIR/$f" | cut -f1)"
    else
        printf '  缺失 %s\n' "$f" >&2
    fi
done
