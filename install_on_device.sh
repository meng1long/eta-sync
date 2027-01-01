#!/system/bin/sh
# ============================================================================
# Eta 同步 · 另一台手机的一键安装/自检脚本（install_on_device.sh）
# ----------------------------------------------------------------------------
# 【这个脚本干什么】
#   在一台已经 Root 的新手机上，一次性把「Eta 同步」跑起来需要的环境准备好：
#     1. 找到带 nsenter 的 busybox，并放到 App 约定的位置 /data/adb/ksu/bin/busybox
#        （App 里写死了这个路径，KernelSU / Magisk / 其它 root 都统一成它）；
#     2. 找到可用的 sqlite3，并放到 App 约定的位置 /data/local/tmp/eta_migrate_sqlite3；
#     3. 把 eta_sync.sh 装到 /data/local/tmp/eta_sync.sh；
#     4. 修掉已装脚本里写错的 Magisk busybox 兜底路径（/data/adb/magisk/bin/busybox
#        -> /data/adb/magisk/busybox），原文件先备份成 .bak.<时间戳>；
#     5. 跑一遍 `sh /data/local/tmp/eta_sync.sh list` 做只读自检，确认能列出 Eta 包。
#   它不会联网、不会下载任何东西，也不会改动你的 Eta 数据。
#
# 【怎么用 / 怎么把东西发给另一台手机】
#   需要发给新手机的文件一共 3 个（放在同一个文件夹里即可）：
#       eta-sync-v2.0.apk        —— 在 GitHub Releases 下载，手机点一下装好
#       install_on_device.sh     —— 本脚本
#       eta_sync.sh              —— 本仓库 sync/eta_sync.sh
#   例如用 QQ / 微信 / 数据线 / U 盘把这 3 个文件拷到新手机的 /sdcard/Download/eta_sync/
#   然后在新手机上：
#       1) 先安装 eta-sync-v2.0.apk，并至少打开一次 Eta（原版或改版）让它生成数据目录；
#       2) 打开一个终端（MT 管理器、Termux、adb shell 都行），执行：
#            su
#            cd /sdcard/Download/eta_sync
#            sh install_on_device.sh
#          也可以显式指定脚本路径：
#            sh install_on_device.sh /sdcard/Download/eta_sync/eta_sync.sh
#       3) 看到 3 行 OK 和 `=== DONE (list, 只读) ===` 就说明准备好了，打开「Eta 同步」App
#          授予 Root 即可使用。
#
#   注意：sqlite3 必须自己准备（静态可执行文件）。如果脚本提示缺少 sqlite3，
#   把它放到 /data/local/tmp/eta_migrate_sqlite3（或和本脚本同目录，名字叫
#   eta_migrate_sqlite3），然后重跑本脚本即可；脚本不会去网上下载来路不明的二进制。
# ============================================================================

set -u

# ---------- 固定路径（与 App 内的硬编码保持一致） ----------
BB_TARGET="/data/adb/ksu/bin/busybox"
SCRIPT_TARGET="/data/local/tmp/eta_sync.sh"
SQLITE_TARGET="/data/local/tmp/eta_migrate_sqlite3"
LOG_FILE="/data/local/tmp/eta_sync.log"
TS="$(date +%Y%m%d_%H%M%S 2>/dev/null || echo "$$")"

# ---------- 输出小工具 ----------
info() { echo "[install] $*"; }
fail() { echo "[install] 错误: $*" >&2; exit 1; }

# 检查某个 busybox 是否真的带 nsenter
bb_has_nsenter() {
    _bb="$1"
    [ -n "$_bb" ] && [ -x "$_bb" ] || return 1
    if "$_bb" nsenter --help >/dev/null 2>&1; then
        return 0
    fi
    if "$_bb" --list 2>/dev/null | grep -qx nsenter; then
        return 0
    fi
    return 1
}

# 检查某个 busybox 是否带 sqlite3 applet（多数 busybox 不带，仅作兜底候选）
bb_has_sqlite3() {
    _bb="$1"
    [ -n "$_bb" ] && [ -x "$_bb" ] || return 1
    "$_bb" --list 2>/dev/null | grep -qx sqlite3 && return 0
    "$_bb" sqlite3 --help >/dev/null 2>&1
}

# 检查某个文件是否是可用的 sqlite3（能打印出版本）
sqlite_works() {
    _sq="$1"
    [ -n "$_sq" ] && [ -x "$_sq" ] || return 1
    _v=$("$_sq" -version 2>/dev/null | head -n 1)
    case "$_v" in
        3.*|3) return 0 ;;
    esac
    _v=$("$_sq" --version 2>/dev/null | head -n 1)
    case "$_v" in
        3.*|3) return 0 ;;
    esac
    return 1
}

# ---------- 0. 参数与源脚本定位 ----------
SCRIPT_SRC="${1:-}"
if [ -z "$SCRIPT_SRC" ]; then
    SELF_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)"
    for _c in \
        "$SELF_DIR/eta_sync.sh" \
        "$SELF_DIR/sync/eta_sync.sh" \
        "$SELF_DIR/../sync/eta_sync.sh" \
        "/data/local/tmp/eta_sync_github/sync/eta_sync.sh"
    do
        if [ -f "$_c" ]; then SCRIPT_SRC="$_c"; break; fi
    done
fi
if [ -z "$SCRIPT_SRC" ] || [ ! -f "$SCRIPT_SRC" ]; then
    echo "[install] 错误: 找不到 eta_sync.sh。" >&2
    echo "          请把 install_on_device.sh 和 eta_sync.sh 放在同一个文件夹后再执行本脚本，" >&2
    echo "          或者显式传入路径: sh install_on_device.sh /path/to/eta_sync.sh" >&2
    exit 1
fi
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$SCRIPT_SRC")" && pwd)"
info "源脚本: $SCRIPT_SRC"

# ---------- 1. Root 与 su 检查 ----------
UID_NOW="$(id -u 2>/dev/null || echo "?")"
if [ "$UID_NOW" != "0" ]; then
    fail "当前不是 root（id -u = $UID_NOW）。请先执行 su 进入 root shell，再执行: sh install_on_device.sh"
fi
info "root: id -u = 0"

SU_BIN=""
if command -v su >/dev/null 2>&1; then
    SU_BIN="$(command -v su)"
elif [ -x /system/bin/su ]; then
    SU_BIN="/system/bin/su"
fi
if [ -n "$SU_BIN" ]; then
    info "su: $SU_BIN"
else
    echo "[install] 警告: 未找到 su（command -v su 与 /system/bin/su 都没有）。" >&2
    echo "          Eta 同步 App 需要通过 su 调用脚本，没有 su 时 App 无法执行。" >&2
fi

# ---------- 2. 自动探测带 nsenter 的 busybox ----------
BB_FOUND=""
for c in \
    "$BB_TARGET" \
    "/data/adb/magisk/busybox" \
    "/data/adb/magisk/bin/busybox" \
    "/data/adb/modules/busybox-ndk/system/xbin/busybox" \
    "/system/xbin/busybox" \
    "/system/bin/busybox"
do
    if bb_has_nsenter "$c"; then BB_FOUND="$c"; break; fi
done
if [ -z "$BB_FOUND" ]; then
    _cb="$(command -v busybox 2>/dev/null || true)"
    if [ -n "$_cb" ] && bb_has_nsenter "$_cb"; then
        BB_FOUND="$_cb"
    fi
fi
if [ -z "$BB_FOUND" ]; then
    echo "[install] 错误: 没找到带 nsenter 的 busybox。" >&2
    echo "          已尝试: $BB_TARGET, /data/adb/magisk/busybox, /data/adb/magisk/bin/busybox," >&2
    echo "                  /data/adb/modules/busybox-ndk/system/xbin/busybox, /system/xbin/busybox," >&2
    echo "                  /system/bin/busybox, command -v busybox" >&2
    echo "          请确认设备已 Root（KernelSU / Magisk），或安装自带 nsenter 的 busybox 后重跑。" >&2
    exit 1
fi
info "找到 busybox: $BB_FOUND"
BB_RUN="$BB_FOUND"

# 2.1 把 busybox 放到 /data/adb/ksu/bin/busybox（App 硬编码路径）
mkdir -p /data/adb/ksu/bin 2>/dev/null || fail "无法创建 /data/adb/ksu/bin（请确认 root 与 /data/adb 可写）"
if [ "$BB_FOUND" = "$BB_TARGET" ]; then
    info "busybox 已在 $BB_TARGET，无需处理"
elif bb_has_nsenter "$BB_TARGET"; then
    info "目标 $BB_TARGET 已存在且可用，保持不动"
else
    if [ -e "$BB_TARGET" ] || [ -L "$BB_TARGET" ]; then
        _bk="$BB_TARGET.bak.$TS"
        mv -f "$BB_TARGET" "$_bk" 2>/dev/null || fail "无法备份旧 $BB_TARGET 到 $_bk"
        info "旧 $BB_TARGET 不可用，已备份为 $_bk"
    fi
    if ln -sf "$BB_FOUND" "$BB_TARGET" 2>/dev/null && bb_has_nsenter "$BB_TARGET"; then
        info "已软链 $BB_TARGET -> $BB_FOUND"
    else
        rm -f "$BB_TARGET" 2>/dev/null
        cp -f "$BB_FOUND" "$BB_TARGET" 2>/dev/null || fail "无法复制 busybox 到 $BB_TARGET"
        chmod 755 "$BB_TARGET" 2>/dev/null
        info "已复制 busybox 到 $BB_TARGET"
    fi
fi
bb_has_nsenter "$BB_TARGET" || fail "$BB_TARGET 校验失败（不带 nsenter）"
BB_RUN="$BB_TARGET"

# ---------- 3. 自动准备 sqlite3 ----------
SQLITE_CAND=""
if sqlite_works "$SQLITE_TARGET"; then
    SQLITE_CAND="$SQLITE_TARGET"
fi
if [ -z "$SQLITE_CAND" ]; then
    for _d in "$SCRIPT_DIR" "$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)"; do
        if [ -n "$_d" ] && sqlite_works "$_d/eta_migrate_sqlite3"; then
            SQLITE_CAND="$_d/eta_migrate_sqlite3"; break
        fi
    done
fi
if [ -z "$SQLITE_CAND" ]; then
    for _s in /system/bin/sqlite3 /system/xbin/sqlite3; do
        if sqlite_works "$_s"; then SQLITE_CAND="$_s"; break; fi
    done
fi
if [ -z "$SQLITE_CAND" ]; then
    _sq="$(command -v sqlite3 2>/dev/null || true)"
    if [ -n "$_sq" ] && sqlite_works "$_sq"; then SQLITE_CAND="$_sq"; fi
fi
if [ -z "$SQLITE_CAND" ]; then
    for _bb in /data/adb/magisk/busybox "$BB_TARGET" "$BB_FOUND"; do
        if bb_has_sqlite3 "$_bb"; then
            _wrap="$SQLITE_TARGET"
            {
                echo '#!/system/bin/sh'
                echo "exec $_bb sqlite3 \"\$@\""
            } > "$_wrap" 2>/dev/null && chmod 755 "$_wrap" 2>/dev/null
            if sqlite_works "$_wrap"; then
                SQLITE_CAND="$_wrap"
                info "使用 busybox($_bb) 自带的 sqlite3 applet 生成包装脚本"
            else
                rm -f "$_wrap" 2>/dev/null
            fi
            break
        fi
    done
fi

if [ -z "$SQLITE_CAND" ]; then
    echo "[install] 错误: 缺少 sqlite3：请把静态 sqlite3 可执行文件放到 $SQLITE_TARGET" >&2
    echo "          （也可以放在本脚本同目录，文件名 eta_migrate_sqlite3，再重跑本脚本）" >&2
    echo "          已尝试: $SQLITE_TARGET, $SCRIPT_DIR/eta_migrate_sqlite3," >&2
    echo "                  /system/bin/sqlite3, /system/xbin/sqlite3, busybox sqlite3 applet, command -v sqlite3" >&2
    exit 1
fi

if [ "$SQLITE_CAND" != "$SQLITE_TARGET" ]; then
    cp -f "$SQLITE_CAND" "$SQLITE_TARGET" 2>/dev/null || fail "无法复制 sqlite3 到 $SQLITE_TARGET"
    chmod 755 "$SQLITE_TARGET" 2>/dev/null
    info "已准备 sqlite3: $SQLITE_CAND -> $SQLITE_TARGET"
else
    chmod 755 "$SQLITE_TARGET" 2>/dev/null
    info "sqlite3 已就位: $SQLITE_TARGET"
fi
sqlite_works "$SQLITE_TARGET" || fail "$SQLITE_TARGET 校验失败（无法运行 -version）"

# ---------- 4. 安装 eta_sync.sh 到 /data/local/tmp/eta_sync.sh ----------
SRC_MD5="$(md5sum "$SCRIPT_SRC" 2>/dev/null | awk '{print $1}')"
DST_MD5=""
[ -f "$SCRIPT_TARGET" ] && DST_MD5="$(md5sum "$SCRIPT_TARGET" 2>/dev/null | awk '{print $1}')"
if [ -n "$SRC_MD5" ] && [ "$SRC_MD5" = "$DST_MD5" ]; then
    info "已安装的 $SCRIPT_TARGET 与源脚本一致，保持不动"
    chmod 755 "$SCRIPT_TARGET" 2>/dev/null
else
    if [ -f "$SCRIPT_TARGET" ]; then
        _bk="$SCRIPT_TARGET.bak.$TS"
        cp -f "$SCRIPT_TARGET" "$_bk" 2>/dev/null && info "旧脚本已备份为 $_bk"
    fi
    cp -f "$SCRIPT_SRC" "$SCRIPT_TARGET" 2>/dev/null || fail "无法复制脚本到 $SCRIPT_TARGET"
    chmod 755 "$SCRIPT_TARGET" 2>/dev/null
    info "已安装 $SCRIPT_SRC -> $SCRIPT_TARGET"
fi

# 4.1 修正已安装脚本里写错的 Magisk busybox 兜底路径
if grep -q '/data/adb/magisk/bin/busybox' "$SCRIPT_TARGET" 2>/dev/null; then
    _bk="$SCRIPT_TARGET.bak.$TS"
    [ -f "$_bk" ] || cp -f "$SCRIPT_TARGET" "$_bk" 2>/dev/null
    sed 's#/data/adb/magisk/bin/busybox#/data/adb/magisk/busybox#g' "$_bk" > "$SCRIPT_TARGET.new" 2>/dev/null \
        && mv -f "$SCRIPT_TARGET.new" "$SCRIPT_TARGET" 2>/dev/null
    chmod 755 "$SCRIPT_TARGET" 2>/dev/null
    info "已修正脚本内 Magisk busybox 兜底路径为 /data/adb/magisk/busybox（备份: $_bk）"
else
    info "脚本内 Magisk busybox 兜底路径无需修正"
fi

# 4.2 语法检查
if sh -n "$SCRIPT_TARGET" 2>/dev/null; then
    SHN="pass"
else
    fail "sh -n $SCRIPT_TARGET 语法检查失败"
fi

# ---------- 5. 清理旧日志 ----------
rm -f "$LOG_FILE" 2>/dev/null
info "已清理旧日志 $LOG_FILE"

# ---------- 6. 自检并打印结果 ----------
SCRIPT_SIZE="$(wc -c < "$SCRIPT_TARGET" 2>/dev/null | tr -d ' ')"
echo "OK busybox=$BB_RUN nsenter=yes"
echo "OK script=$SCRIPT_TARGET size=$SCRIPT_SIZE sh-n=$SHN"
echo "OK sqlite3=$SQLITE_TARGET"

# 6.1 只读 list 自检（超时 60 秒，只输出 rc 与前 10 行）
info "跑一次只读自检: sh $SCRIPT_TARGET list（最多 60 秒）..."
LIST_OUT="/data/local/tmp/eta_sync_install_list.out"
if command -v timeout >/dev/null 2>&1; then
    timeout 60 sh "$SCRIPT_TARGET" list > "$LIST_OUT" 2>&1
    LIST_RC=$?
elif "$BB_RUN" --list 2>/dev/null | grep -qx timeout; then
    "$BB_RUN" timeout 60 sh "$SCRIPT_TARGET" list > "$LIST_OUT" 2>&1
    LIST_RC=$?
else
    sh "$SCRIPT_TARGET" list > "$LIST_OUT" 2>&1
    LIST_RC=$?
fi
echo "--- list 输出前 10 行 (rc=$LIST_RC) ---"
head -n 10 "$LIST_OUT" 2>/dev/null
echo "--- list 结束 ---"
if grep -q '=== DONE (list, 只读) ===' "$LIST_OUT" 2>/dev/null; then
    echo "OK list=pass"
else
    echo "WARN list 未看到 '=== DONE (list, 只读) ==='，请检查上面的输出"
fi
rm -f "$LIST_OUT" 2>/dev/null
exit 0
