#!/usr/bin/env bash
# 打包冗余清理与校验 —— 防止开发态/临时文件被打进交付包
#
# 背景：build.sh / scripts/build-wsl2-package.sh 都用 cp -a "$KINDLE_SRC/." 复制
# Kindle 源目录。若源目录里残留 node_modules（含改名后的 node_modules.pkgtmp 等
# 变体）、.git、out 等开发态文件，会被一并复制进 STAGE，导致：
#   1) 交付包体积异常膨胀（node_modules 可达数十 MB，压缩后仍数 MB）；
#   2) 包内混入不该出现的源码依赖与中间产物。
#
# 本脚本在两处打包脚本复制完 Kindle 之后调用，做两件事：
#   1) 主动清理已知冗余（cp 之后就地删除，避免其进入 fnpack/tar）；
#   2) 复核：清理后若仍有冗余残留则报错退出（set -e 下中止出包）。
#
# 用法：
#   bash tools/check-redundancy.sh <目录> [目录 ...]
# 例：
#   bash tools/check-redundancy.sh "$STAGE/app/web/dist/xread"
#
# 退出码：0=干净；非 0=存在无法清理的冗余（应由调用方中止打包）。
set -euo pipefail

die() { echo "check-redundancy: $*" >&2; exit 1; }

[ "$#" -ge 1 ] || die "用法: $0 <目录> [目录 ...]"

# 需在交付包内彻底清除的冗余名称（目录或文件，名字精确匹配）。
# 按“前缀通配”再扫一遍是为了覆盖 node_modules.pkgtmp / node_modules.bak 这类
# 打包时临时改名的变体——正是 1.0.48.223 首次出包踩到的坑。
EXACT_NAMES=(
    node_modules
    .git
    .github
    out
    diagnose.html
)
PREFIX_NAMES=(
    node_modules.
)

total_removed=0

for root in "$@"; do
    [ -d "$root" ] || die "目录不存在: $root"

    # 1) 精确名称清理（find -depth：先子后父，删除目录树时不报错）
    for name in "${EXACT_NAMES[@]}"; do
        while IFS= read -r -d '' hit; do
            rm -rf -- "$hit"
            total_removed=$((total_removed + 1))
        done < <(find "$root" -depth -name "$name" -print0 2>/dev/null)
    done

    # 2) 前缀变体清理（node_modules.pkgtmp 等）
    for prefix in "${PREFIX_NAMES[@]}"; do
        while IFS= read -r -d '' hit; do
            rm -rf -- "$hit"
            total_removed=$((total_removed + 1))
        done < <(find "$root" -depth -name "${prefix}*" -print0 2>/dev/null)
    done
done

# 3) 复核：清理后不得再有任何冗余残留
leftover=0
for root in "$@"; do
    for name in "${EXACT_NAMES[@]}"; do
        if find "$root" -name "$name" -print -quit 2>/dev/null | grep -q .; then
            echo "check-redundancy: 冗余残留: $root 下仍有 $name" >&2
            leftover=$((leftover + 1))
        fi
    done
    for prefix in "${PREFIX_NAMES[@]}"; do
        if find "$root" -name "${prefix}*" -print -quit 2>/dev/null | grep -q .; then
            echo "check-redundancy: 冗余残留: $root 下仍有 ${prefix}*" >&2
            leftover=$((leftover + 1))
        fi
    done
done

if [ "$leftover" -gt 0 ]; then
    die "清理后仍有 $leftover 处冗余残留，已中止打包"
fi

echo ">> 冗余检查通过：清理 $total_removed 项，无 node_modules/.git/out 等残留"
