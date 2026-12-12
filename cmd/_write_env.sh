#!/bin/bash
# 被 install_callback / config_callback / upgrade_callback source 调用。
#
# 配置权威副本落在 $TRIM_PKGVAR/xread.env —— 与书架/账号数据库同在数据目录，
# 飞牛卸载默认保留数据目录，因此卸载重装后参数不会丢。
# 旧位置 $TRIM_PKGETC/xread.env 仍兼容：老安装升级时把旧配置迁移过来，
# 每次写入也同步一份到旧位置，供仍从旧位置读取的旧版启动脚本使用。
#
# 策略「存在则保留」：除非 XREAD_ENV_FORCE=1（用户在「配置」向导主动提交），
# 否则已有配置绝不覆盖。这样重装/升级不会用向导默认值冲掉用户设置。

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

PKGVAR="${TRIM_PKGVAR:-/var/apps/xread/var}"
PKGETC="${TRIM_PKGETC:-/var/apps/xread/etc}"
PERSIST_ENV="${PKGVAR}/xread.env"
LEGACY_ENV="${PKGETC}/xread.env"
FORCE="${XREAD_ENV_FORCE:-0}"

clean() { printf '%s' "$1" | tr -cd 'A-Za-z0-9_.:/=+\-'; }
bool()  { case "$1" in true|false) printf '%s' "$1";; *) printf '%s' "$2";; esac; }
num()   { case "$1" in ''|*[!0-9]*) printf '%s' "$2";; *) printf '%s' "$1";; esac; }
level() { case "$1" in info|debug|warn|error) printf '%s' "$1";; *) printf '%s' info;; esac; }
# 批量缓存并发数限制在 1-32，非法值回退 4
concurrency() {
    local v
    v=$(num "$1" 4)
    if [ "$v" -lt 1 ] || [ "$v" -gt 32 ]; then v=4; fi
    printf '%s' "$v"
}
# 书源测试单请求超时（秒）限制在 1-120，非法值回退 120
test_source_timeout() {
    local v
    v=$(num "$1" 120)
    if [ "$v" -lt 1 ] || [ "$v" -gt 120 ]; then v=120; fi
    printf '%s' "$v"
}
# 本地备份目录：仅允许绝对路径（以 / 开头）。保留中文等非 ASCII 字符（飞牛共享文件夹常见中文名），
# 但剔除 shell 元字符与控制字符，并禁止 .. 段穿越。留空表示使用默认（应用数据目录内的 local-backups）。
backup_dir() {
    local v="${1}"
    v="$(printf '%s' "$v" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [ -z "$v" ] && { printf '%s' ""; return; }
    case "$v" in
        /*) ;;
        *) printf '%s' ""; return ;;
    esac
    case "/$v/" in
        *"/../"*) printf '%s' ""; return ;;
    esac
    printf '%s' "$v" | tr -d '\000-\037;|&$`"'"'"'<>(){}[]!*?~\n\r'
}

write_env() {
    mkdir -p "$PKGVAR" 2>/dev/null || return 1

    # 老安装升级上来：旧位置有配置、权威副本还没有 -> 迁移旧配置，保留用户已设置的值
    if [ ! -f "$PERSIST_ENV" ] && [ -f "$LEGACY_ENV" ]; then
        cp "$LEGACY_ENV" "$PERSIST_ENV" 2>/dev/null && return 0
    fi

    # 已有权威副本且非强制覆盖 -> 保留（卸载重装、升级都不丢参数）
    if [ -f "$PERSIST_ENV" ] && [ "$FORCE" != "1" ]; then
        return 0
    fi

    # 首次安装，或用户主动改配置：用向导值（缺省回落默认值）生成配置
    local LOG_LEVEL_V SECURE_V PUBLIC_READ_V INVITE_CODE_V USER_LIMIT_V
    local TIMEOUT_V CACHE_CONCURRENCY_V TEST_SOURCE_TIMEOUT_V BACKUP_DIR_V
    LOG_LEVEL_V=$(clean "$(level "${wizard_log_level:-info}")")
    SECURE_V=$(clean "$(bool "${wizard_secure:-true}" true)")
    PUBLIC_READ_V=$(clean "$(bool "${wizard_public_read:-false}" false)")
    INVITE_CODE_V=$(clean "${wizard_invite_code:-}")
    USER_LIMIT_V=$(clean "$(num "${wizard_user_limit:-5}" 5)")
    TIMEOUT_V=$(clean "$(num "${wizard_timeout:-30}" 30)")
    CACHE_CONCURRENCY_V=$(concurrency "${wizard_cache_concurrency:-4}")
    TEST_SOURCE_TIMEOUT_V=$(test_source_timeout "${wizard_test_source_timeout:-120}")
    BACKUP_DIR_V=$(backup_dir "${wizard_backup_dir:-}")

    {
        echo "LOG_LEVEL=\"${LOG_LEVEL_V}\""
        echo "SECURE=\"${SECURE_V}\""
        echo "PUBLIC_READ=\"${PUBLIC_READ_V}\""
        echo "INVITE_CODE=\"${INVITE_CODE_V}\""
        echo "USER_LIMIT=\"${USER_LIMIT_V}\""
        echo "REQUEST_TIMEOUT_SECS=\"${TIMEOUT_V}\""
        echo "CACHE_CONCURRENCY=\"${CACHE_CONCURRENCY_V}\""
        echo "TEST_SOURCE_TIMEOUT_SECS=\"${TEST_SOURCE_TIMEOUT_V}\""
        echo "BACKUP_DIR=\"${BACKUP_DIR_V}\""
    } > "$PERSIST_ENV" || return 1

    # 同步一份到旧位置，兼容仍从 PKGETC 读取的旧版启动脚本
    mkdir -p "$PKGETC" 2>/dev/null && cp "$PERSIST_ENV" "$LEGACY_ENV" 2>/dev/null
    return 0
}

write_env
