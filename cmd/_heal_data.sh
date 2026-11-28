#!/bin/bash
# 数据自愈：应对飞牛 fnOS 在「安装异常中断 → 二次安装」时重建 PKGVAR 软链接、
# 导致应用数据目录指向新的空目录（书架/本地书"丢失"）的问题。
#
# 背景（飞牛论坛已证实）：飞牛在升级/重装卡住时，会把软链接的目标目录重命名为
#   /volX/@appdata/<appname>.bak.<时间戳> 之类的兄弟目录，再新建空目录给新安装用。
# 旧数据物理上仍在磁盘，只是 TRIM_PKGVAR 现在指向了空目录。
#
# 本脚本在 do_start 之前运行，做一件保守的事：
#   当且仅当当前 DATA_DIR 内没有有效的 reader.db 时，扫描真实持久卷父目录下的
#   "<appname>.bak.*" / "<appname>-bak-*" 等历史目录，找到含有效 data/reader.db
#   且最新的一个，把它的 data 复制回当前 DATA_DIR（复制，不移动，保留旧目录双保险）。
#
# 设计原则：
#   - 幂等：已有有效数据则立即返回，绝不覆盖。
#   - 保守：只认含非空 reader.db 的候选；宁可不恢复也不写坏数据。
#   - 无副作用：任何失败都只写日志，返回 0，绝不阻止应用启动。
#   - 被 cmd/main 以 `. "$0"` 或 `bash "$0"` 调用，日志写 $LOG_FILE。

set +e

APPNAME="${APPNAME:-xread}"
# 优先使用调用方（cmd/main）显式传入的 PKGVAR；否则回退 TRIM_PKGVAR；再回退默认值
PKG_BASE="${PKGVAR:-${TRIM_PKGVAR:-/var/apps/${APPNAME}/var}}"
DATA_DIR="${PKG_BASE}/data"
LOG_FILE="${LOG_FILE:-${PKG_BASE}/xread.log}"

_heal_log() {
    echo "[$(date '+%F %T')] [heal-data] $*" >> "$LOG_FILE" 2>/dev/null
}

# 有效数据判定：reader.db 存在且非空
_data_ok() {
    [ -s "$1/reader.db" ]
}

# 入口
_heal_main() {
    _heal_log "检查数据目录: $DATA_DIR"

    # 已有有效数据，无需自愈（绝大多数情况走这里，零开销）
    if _data_ok "$DATA_DIR"; then
        return 0
    fi

    # 解析 PKGVAR 的真实持久卷路径（跟随软链接）
    local real_var parent base
    real_var="$(readlink -f "$PKG_BASE" 2>/dev/null)"
    [ -n "$real_var" ] || real_var="$PKG_BASE"
    parent="$(dirname "$real_var")"
    base="$(basename "$real_var")"

    _heal_log "真实持久卷路径: $real_var (base=$base, parent=$parent)"

    # 第一优先：本应用维护的轻量数据库快照（PKGVAR 内、data 外）。
    # 应对"软链接目标未改名、但 data 内容被重置"的场景。
    local snap_db="${PKG_BASE}/.reader.db.snapshot"
    if [ -s "$snap_db" ]; then
        _heal_log "发现数据库快照: $snap_db，先恢复 reader.db"
        cp -f "$snap_db" "$DATA_DIR/reader.db" 2>/dev/null
        if _data_ok "$DATA_DIR"; then
            _heal_log "reader.db 已从快照恢复；继续尝试从历史目录补齐全量数据"
        fi
    fi

    # 第二优先：扫描兄弟目录里的历史备份，补齐本地书等全量数据。
    # base.bak.* / base-bak-* / base.bak / base-old*
    local best="" best_mtime=0 cand mtime db
    while IFS= read -r cand; do
        [ -d "$cand" ] || continue
        db="$cand/data/reader.db"
        [ -s "$db" ] || continue
        mtime="$(stat -c %Y "$db" 2>/dev/null || echo 0)"
        if [ "$mtime" -gt "$best_mtime" ]; then
            best_mtime="$mtime"
            best="$cand"
        fi
    done < <(find "$parent" -maxdepth 1 -type d \( \
        -name "${base}.bak.*" -o \
        -name "${base}-bak-*" -o \
        -name "${base}.bak" -o \
        -name "${base}-bak" -o \
        -name "${base}.old*" -o \
        -name "${base}-old*" \
        \) 2>/dev/null)

    if [ -z "$best" ]; then
        if _data_ok "$DATA_DIR"; then
            _heal_log "未发现可补齐全量数据的历史目录；reader.db 已由快照恢复，自愈完成"
        else
            _heal_log "未发现可恢复的历史数据目录，跳过自愈（将按空库启动）"
        fi
        return 0
    fi

    _heal_log "发现历史数据目录: $best (reader.db mtime=$best_mtime)，准备恢复"

    # 确保目标目录存在
    mkdir -p "$DATA_DIR/assets" 2>/dev/null

    # 逐项复制：优先 cp -a 保留权限/时间戳；整个 data 目录内容覆盖到当前 data
    # 用 cp -a 源/. 目标/ 的形式，避免把目录本身嵌进去
    if cp -a "$best/data/." "$DATA_DIR/" >> "$LOG_FILE" 2>&1; then
        if _data_ok "$DATA_DIR"; then
            _heal_log "恢复成功：已从 $best/data 恢复到 $DATA_DIR（书架/本地书已找回）"
        else
            _heal_log "警告：复制完成但 reader.db 仍无效，恢复可能不完整"
        fi
    else
        _heal_log "警告：复制历史数据失败，将按空库启动"
    fi

    return 0
}

_heal_main "$@"
exit 0
