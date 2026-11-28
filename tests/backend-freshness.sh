#!/usr/bin/env bash
# 后端二进制新鲜度检测 —— 防止出包时误用「源码已更新、二进制还是旧的」
#
# 背景：飞牛包里的后端二进制是预编译产物（backend/xread-*），打包脚本不编译 Rust。
# 一旦源码新增了 API 路由却忘记重新编译/替换二进制，打出来的包装上去就会 404，
# 而且传统的「是 ELF / 可执行」检查完全发现不了。
#
# 原理：Axum 的路由路径是编译期字符串常量，会原样留在二进制里。本脚本从源码
#       router.rs 自动提取全部路由字面量，逐个检查目标二进制是否包含。源码每加
#       一个路由，旧二进制就少命中一个 —— 零维护、自动发现版本漂移。
#
# 用法：
#   bash tests/backend-freshness.sh
#   XREAD_SRC=/path/to/xread BACKEND_DIR=/path/to/backend bash tests/backend-freshness.sh
#   BACKEND_BIN="/path/to/xread-amd64" bash tests/backend-freshness.sh   # 只查单个二进制
#
# 退出码：0 全部路由命中（二进制与源码同步）；1 存在缺失（二进制过期）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XREAD_SRC="${XREAD_SRC:-$ROOT/../xread}"
BACKEND_DIR="${BACKEND_DIR:-$ROOT/backend}"
ROUTER_RS="$XREAD_SRC/src/api/router.rs"

if [ -n "${BACKEND_BIN:-}" ]; then
    # 单二进制模式（校验已打进包的产物）
    TARGETS=("$BACKEND_BIN")
else
    TARGETS=("$BACKEND_DIR/xread-amd64" "$BACKEND_DIR/xread-arm64")
fi

python3 - "$ROUTER_RS" "${TARGETS[@]}" <<'PY'
import re, sys, os

router = sys.argv[1]
targets = sys.argv[2:]

if not os.path.isfile(router):
    print("  [FAIL] 找不到路由源码: " + router)
    sys.exit(1)

src = open(router, encoding='utf-8').read()
# 同时覆盖单行 .route("/x", ...) 与多行 .route(\n  "/x", ...) 两种写法
routes = set(re.findall(r'\.route\(\s*"([^"]+)"', src))
# 防止正则失配导致空集合「假通过」
if len(routes) < 50:
    print("  [FAIL] 从 router.rs 仅提取到 %d 条路由，疑似解析失败（拒绝误判通过）" % len(routes))
    sys.exit(1)

print("  源码路由总数: %d" % len(routes))
any_stale = False
for path in targets:
    name = os.path.basename(path)
    if not os.path.isfile(path):
        print("  [FAIL] %s 不存在" % path)
        any_stale = True
        continue
    data = open(path, 'rb').read()
    missing = sorted(r for r in routes if r.encode('utf-8') not in data)
    if missing:
        any_stale = True
        print("  [FAIL] %s 与源码不同步：缺失 %d 条路由（后端二进制是旧版）" % (name, len(missing)))
        for r in missing:
            print("         缺: " + r)
        print("         处理：重新编译并替换 backend/%s 后再出包" % name)
    else:
        print("  [OK]   %s 命中全部 %d 条路由（二进制与源码同步）" % (name, len(routes)))

sys.exit(1 if any_stale else 0)
PY
