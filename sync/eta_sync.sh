#!/system/bin/sh
# Eta 同步 v3: 自动发现改版 Eta 包 + 选择性同步 skills / memory / terminal / models / chat
# 候选规则: 包名以 io.github.mangi.eta 开头且非主包, /data/user/0/<pkg>/databases/eta.db 存在
# 默认目标: 保持 v2 行为, 仅 .mod 与 .coexist (若存在); 用 pkg=all 或 pkg=<包名> 选择全部/指定包
# backup 原版支持: backup native / pkg=native / pkg=io.github.mangi.eta (只读 .backup, 不 force-stop 主包)
# backup modified = 全部改版 CAND (同不传 pkg= 时的行为); 允许 native 与改版包混选
if [ -x /data/adb/ksu/bin/busybox ]; then NS="/data/adb/ksu/bin/busybox nsenter -t 1 -m"; else NS="/data/adb/magisk/busybox nsenter -t 1 -m"; fi
SYNC_RC=0
SYNC_DONE=0
MODE=sync
sync_finish(){ [ "$SYNC_DONE" = 1 ] && return; SYNC_DONE=1
  case "$MODE" in
    backup)  if [ "$SYNC_RC" -eq 0 ]; then say "===== 备份完成 ====="; else say "===== 备份失败（rc=$SYNC_RC） ====="; fi;;
    restore) if [ "$SYNC_RC" -eq 0 ]; then say "===== 导入完成 ====="; else say "===== 导入失败（rc=$SYNC_RC） ====="; fi;;
    list|backups) say "=== 已列出 ===";;
    *) if [ "$SYNC_RC" -eq 0 ]; then say "===== 已同步完成 ====="; else say "===== 同步未完成（rc=$SYNC_RC） ====="; fi;;
  esac
}
trap 'SYNC_RC=$?; if [ "$SYNC_DONE" != 1 ]; then say "=== DONE (rc=$SYNC_RC) ==="; sync_finish; fi' EXIT
P=/data/user/0/io.github.mangi.eta
MAIN_PKG=io.github.mangi.eta
SRC_PKG="$MAIN_PKG"
LOG=/data/local/tmp/eta_sync.log
STAGE=/data/local/tmp/eta_sync_stage
SQLITE3=/data/local/tmp/eta_migrate_sqlite3
: > "$LOG"
say(){ echo "$@" | tee -a "$LOG"; }
warn(){ echo "$@" >&2; echo "$@" >> "$LOG"; }
M_PKG=io.github.mangi.eta.mod; M_UID=10568; M_CAT=56
C_PKG=io.github.mangi.eta.coexist; C_UID=10563; C_CAT=51
DO_SKILLS=0; DO_MEMORY=0; DO_TERMINAL=0; DO_MODELS=0; CHAT_IDS=""
PKG_REQ=""; DO_LIST=0; SRC_REQ=""; SRC_FILE=""; SRC_P=""; SRC_DB=""; SRC_LABEL=""
DO_BACKUP=0; DO_BACKUPS=0; DO_RESTORE=0
BACKUP_OUT=""; BACKUP_NODBS=0; RESTORE_FILE=""
BK_NATIVE=0; BK_MODIFIED=0
BK_ROOT=/sdcard/Download/EtaSyncBackup
BACKUP_PARTS=""
for a in "$@"; do case "$a" in
  skills) DO_SKILLS=1;; memory) DO_MEMORY=1;; terminal) DO_TERMINAL=1;;
  models) DO_MODELS=1;; chat=*) CHAT_IDS="${a#chat=}";;
  pkg=*) v="${a#pkg=}"; [ -z "$PKG_REQ" ] && PKG_REQ="$v" || PKG_REQ="$PKG_REQ $v";;
  src=*) SRC_REQ="${a#src=}"; case "$SRC_REQ" in backup:*) SRC_FILE="${SRC_REQ#backup:}";; esac;;
  srcfile=*) SRC_FILE="${a#srcfile=}";;
  native) BK_NATIVE=1;; modified) BK_MODIFIED=1;;
  list) DO_LIST=1; MODE=list;;
  backup) DO_BACKUP=1; MODE=backup;; backups) DO_BACKUPS=1; MODE=backups;; restore) DO_RESTORE=1; MODE=restore;;
  out=*) BACKUP_OUT="${a#out=}";; nodbs) BACKUP_NODBS=1;; file=*) RESTORE_FILE="${a#file=}";;
  parts=*) BACKUP_PARTS="${a#parts=}";;
  all) DO_SKILLS=1; DO_MEMORY=1; DO_TERMINAL=1; DO_MODELS=1;;
esac; done
# native/modified 仅作用于 backup 模式; 避免污染 sync/restore 的 PKG_REQ
if [ "$DO_BACKUP" = 1 ]; then
  SYNC_DONE=1
  [ "$BK_NATIVE" = 1 ] && PKG_REQ="${PKG_REQ:+$PKG_REQ }$MAIN_PKG"
  [ "$BK_MODIFIED" = 1 ] && PKG_REQ="${PKG_REQ:+$PKG_REQ }modified"
fi
say "=== ETA SYNC v3 $(date '+%F %T %z') args: $* ==="
# 解析 src= 源包: native / io.github.mangi.eta -> 主包; 改版包必须存在 eta.db
# ===== 备份作为源 (bkrsrc): srcfile=<tar.gz|已解包目录> 或 src=backup:<path> =====
# 解包到 /data/local/tmp/eta_sync_bk_src, 去掉顶层 eta_sync_* 一层, 布局映射:
#   dbs/<pkg>/eta.db                  -> $BK_SRC/databases/eta.db
#   files/skills/<pkg>/               -> $BK_SRC/files/skills/
#   files/memory/<pkg>/               -> $BK_SRC/files/memory/ (eta_append/eta_purge/eta_triggers 放 $BK_SRC/files/)
#   files/terminal/<pkg>/debian/terminal_rootfs.tar.gz -> 解包到 $BK_SRC/files/terminal/debian/rootfs
#   shared_prefs/<pkg>/*.xml          -> $BK_SRC/shared_prefs/
# 成功后 SRC_P="$BK_SRC" 为唯一路径根, SRC_PKG 保持 manifest 首个包的 pkg (原版 io.github.mangi.eta)
# 失败: say SRC_BACKUP_FAIL + rc=1, 调用方回落原版主包 (不破坏既有行为)
BK_SRC=/data/local/tmp/eta_sync_bk_src
# terminal rootfs 里 debian 有意保留绝对链接(/usr/bin/gawk, /usr/share/man/...)与 ../ 链接,
# busybox tar 默认拒绝这类链接("bad symlink" / "not under")导致 rc=1。
# /system/bin/tar (toybox 0.8.11) 按字面解出绝对链接且不报错(实测 terminal_rootfs 0 error), 优先用它。
BK_TERM_TAR=/system/bin/tar
[ -x "$BK_TERM_TAR" ] || BK_TERM_TAR="$NS tar"
bk_src_prepare(){
  _bf="$1"
  [ -n "$_bf" ] || { say "SRC_BACKUP_FAIL 空路径"; return 1; }
  _bwork=$($NS mktemp -d /data/local/tmp/eta_sync_bk_work.XXXXXX 2>/dev/null)
  if [ -z "$_bwork" ]; then _bwork=/data/local/tmp/eta_sync_bk_work_$$; $NS rm -rf "$_bwork"; $NS mkdir -p "$_bwork" || { say "SRC_BACKUP_FAIL mkdir $_bwork"; return 1; }; fi
  $NS rm -rf "$BK_SRC"; $NS mkdir -p "$BK_SRC" || { say "SRC_BACKUP_FAIL mkdir $BK_SRC"; return 1; }
  if $NS test -d "$_bf"; then
    _bsrc="$_bf"
  elif $NS test -f "$_bf"; then
    case "$_bf" in
      *.tar.gz|*.tgz)
        say "bk_src: tar -xzf $_bf -C $_bwork (解包 1.5G 级备份请稍候) …"
        _terr=$($NS tar -xzf "$_bf" -C "$_bwork" 2>&1 >/dev/null); _trc=$?
        if [ "$_trc" -ne 0 ]; then
          say "SRC_BACKUP_FAIL tar -xzf rc=$_trc file=$_bf err=$_terr"
          $NS rm -rf "$_bwork"; return 1
        fi;;
      *)
        say "SRC_BACKUP_FAIL 不支持的备份格式(仅 .tar.gz/.tgz/已解包目录): $_bf"; $NS rm -rf "$_bwork"; return 1;;
    esac
    _bsrc=""
    for _c in "$_bwork"/eta_sync_*; do [ -f "$_c/manifest.json" ] && { _bsrc="$_c"; break; }; done
    if [ -z "$_bsrc" ] && [ -f "$_bwork/manifest.json" ]; then _bsrc="$_bwork"; fi
    if [ -z "$_bsrc" ]; then
      say "SRC_BACKUP_FAIL 解包后未找到 manifest.json (work=$_bwork)"; $NS rm -rf "$_bwork"; return 1
    fi
  else
    say "SRC_BACKUP_FAIL 备份不存在: $_bf"; $NS rm -rf "$_bwork"; return 1
  fi
  # manifest.json: 首个 package 的 pkg / created_at / parts
  _man="$_bsrc/manifest.json"
  if [ ! -f "$_man" ]; then say "SRC_BACKUP_FAIL 缺少 manifest.json: $_man"; $NS rm -rf "$_bwork"; return 1; fi
  _mpkg=$(sed -n 's/.*"pkg":"\([^"]*\)".*/\1/p' "$_man" | head -n 1)
  _ca=$(sed -n 's/.*"created_at":"\([^"]*\)".*/\1/p' "$_man" | head -n 1)
  _parts=$(sed -n 's/.*"parts":\[\([^]]*\)\].*/\1/p' "$_man" | head -n 1 | tr -d '"' | tr ',' ' ')
  [ -n "$_parts" ] || _parts=$(sed -n 's/.*"parts":\[\([^]]*\)\].*/\1/p' "$_man" | head -n 1 | tr -cd 'A-Za-z_, ')
  if [ -z "$_mpkg" ]; then
    say "SRC_BACKUP_FAIL manifest 未解析到 pkg: $_man"; $NS rm -rf "$_bwork"; return 1
  fi
  _parts="${_parts//,/ }"
  # 布局映射
  _wdb="$_bsrc/dbs/$_mpkg/eta.db"
  if [ -f "$_wdb" ]; then
    $NS mkdir -p "$BK_SRC/databases" && $NS cp "$_wdb" "$BK_SRC/databases/eta.db" || { say "SRC_BACKUP_FAIL 复制 eta.db 失败"; $NS rm -rf "$_bwork"; return 1; }
  else
    say "SRC_BACKUP_FAIL 备份内无 dbs/$_mpkg/eta.db"; $NS rm -rf "$_bwork"; return 1
  fi
  for _k in skills memory; do
    if [ -d "$_bsrc/files/$_k/$_mpkg" ]; then
      $NS mkdir -p "$BK_SRC/files/$_k" && $NS cp -a "$_bsrc/files/$_k/$_mpkg" "$BK_SRC/files/$_k/" || say "WARN bk_src 复制 $_k 失败"
    fi
  done
  for _k in eta_append eta_purge eta_triggers; do
    if [ -f "$_bsrc/files/memory/$_mpkg/$_k" ]; then
      $NS mkdir -p "$BK_SRC/files" && $NS cp "$_bsrc/files/memory/$_mpkg/$_k" "$BK_SRC/files/$_k"
    fi
  done
  _troot="$_bsrc/files/terminal/$_mpkg/debian/terminal_rootfs.tar.gz"
  _trfs="$BK_SRC/files/terminal/debian/rootfs"
  if [ -f "$_troot" ]; then
    # 清干净旧残留后重解; terminal rootfs 只是附带, 失败/告警不拖垮 eta.db 源
    $NS rm -rf "$_trfs"; $NS mkdir -p "$_trfs"
    say "bk_src: 解包 terminal_rootfs.tar.gz -> $_trfs (约 2.8G, tar=$BK_TERM_TAR) …"
    _twarn="$BK_SRC/.term_warn.$$"
    $BK_TERM_TAR -xzf "$_troot" -C "$_trfs" 2>"$_twarn" >/dev/null; _trc2=$?
    _twarn_n=$($NS grep -c . "$_twarn" 2>/dev/null)
    _warn_n=$($NS grep -cE 'bad symlink|not under|link .* cross-device' "$_twarn" 2>/dev/null)
    _hdr="$BK_SRC/.term_warn_hdr.$$"; $NS head -n 3 "$_twarn" > "$_hdr" 2>/dev/null
    _hdr_s=$($NS tr '\n' ' ' < "$_hdr" 2>/dev/null)
    $NS rm -f "$_twarn" "$_hdr"
    if [ "$_trc2" -ne 0 ] || [ "${_warn_n:-0}" -gt 0 ]; then
      say "WARN terminal_rootfs 解包告警(rc=$_trc2, stderr=${_twarn_n:-0} 行, 符号链接类 ${_warn_n:-0} 条, 例: $_hdr_s), 继续以备份源工作"
    fi
    # 保留已解出的内容; 仅当真正解空时才打 WARN
    if [ -z "$($NS ls -A "$_trfs" 2>/dev/null | head -n 1)" ]; then
      say "WARN terminal_rootfs 解包为空: $_trfs (不影响 eta.db 源)"
    fi
    # rootfs 内常见单层 debian/ 或 rootfs/ 目录: 拍平
    for _tf in debian rootfs; do
      if [ -d "$_trfs/$_tf" ] && [ ! -d "$_trfs/etc" ]; then
        _tmp_r="$BK_SRC/files/terminal/debian/.rootfs_flat_$$"
        mv "$_trfs/$_tf" "$_tmp_r" && rmdir "$_trfs" 2>/dev/null && mv "$_tmp_r" "$_trfs"
        break
      fi
    done
  elif [ -d "$_bsrc/files/terminal/$_mpkg/debian/rootfs" ]; then
    $NS rm -rf "$_trfs"; $NS mkdir -p "$BK_SRC/files/terminal/debian" && $NS cp -a "$_bsrc/files/terminal/$_mpkg/debian/rootfs" "$_trfs" || say "WARN terminal_rootfs 目录复制失败(不影响 eta.db 源)"
  fi
  if [ -d "$_bsrc/shared_prefs/$_mpkg" ]; then
    for _x in "$_bsrc/shared_prefs/$_mpkg"/*.xml; do
      [ -f "$_x" ] && { $NS mkdir -p "$BK_SRC/shared_prefs" && $NS cp "$_x" "$BK_SRC/shared_prefs/"; }
    done
  fi
  $NS rm -rf "$_bwork"
  # 源就绪门禁: eta.db 必须存在且字节数与 manifest 的 size_bytes 一致; 缺 skills/memory 仅 WARN
  _exp_sz=$(sed -n 's/.*"size_bytes":\([0-9][0-9]*\).*/\1/p' "$_man" | head -n 1)
  _got_sz=$($NS stat -c %s "$BK_SRC/databases/eta.db" 2>/dev/null)
  if [ -z "$_got_sz" ] || [ "${_got_sz:-0}" -le 0 ]; then
    say "SRC_BACKUP_FAIL eta.db 缺失或为空: $BK_SRC/databases/eta.db"
    return 1
  fi
  if [ -n "$_exp_sz" ] && [ "$_got_sz" != "$_exp_sz" ]; then
    say "SRC_BACKUP_FAIL eta.db 大小与 manifest 不符: got=$_got_sz manifest size_bytes=$_exp_sz"
    return 1
  fi
  [ -d "$BK_SRC/files/skills" ] || say "WARN bk_src 备份缺 skills 目录"
  [ -d "$BK_SRC/files/memory" ] || say "WARN bk_src 备份缺 memory 目录"
  SRC_PKG="$_mpkg"
  SRC_P="$BK_SRC"
  SRC_DB="$SRC_P/databases/eta.db"
  SRC_LABEL="备份源"
  say "SRC_BACKUP|path=$_bf|pkg=$SRC_PKG|created=$_ca|parts=$_parts|db_bytes=$($NS stat -c %s "$SRC_DB" 2>/dev/null)|manifest_db_bytes=${_exp_sz:-?}"
  return 0
}
# 备份源在前: srcfile= 优先, 其次 src=backup:<path>
if [ -n "$SRC_FILE" ]; then
  if ! bk_src_prepare "$SRC_FILE"; then
    say "WARN bk_src 失败, 回落原版主包"; SRC_FILE=""; SRC_REQ=""; SRC_PKG="$MAIN_PKG"
  fi
fi
if [ -n "$SRC_REQ" ]; then
  case "$SRC_REQ" in
    native|"$MAIN_PKG") SRC_PKG="$MAIN_PKG";;
    *)
      _src_db="/data/user/0/$SRC_REQ/databases/eta.db"
      if $NS test -f "$_src_db"; then SRC_PKG="$SRC_REQ";
      else warn "WARN src=$SRC_REQ 库不存在, 回退原版主包"; SRC_PKG="$MAIN_PKG"; fi;;
  esac
fi
if [ "$SRC_LABEL" != "备份源" ]; then
  SRC_P="/data/user/0/$SRC_PKG"
  SRC_DB="$SRC_P/databases/eta.db"
  if [ "$SRC_PKG" = "$MAIN_PKG" ]; then SRC_LABEL="原版主包"; else SRC_LABEL="改版包"; fi
fi
say "源: $SRC_PKG"
say "源库: $SRC_DB ($SRC_LABEL)"

# 从 SELinux label 中提取第一个 api cat (u:object_r:app_data_file:s0:c56,c258,... -> 56)
cat_of(){ echo "$1" | sed -n 's/.*:c\([0-9][0-9]*\).*/\1/p' | head -n 1; }
# 通用: 直接读取目标 App 自己的 SELinux context, 不再写死第二类 c257/c258
pkg_of_path(){ echo "$1" | sed -n 's#^/data/user/0/\([^/]*\).*#\1#p'; }
app_ctx(){ _ac_p="$1"; [ -n "$_ac_p" ] || return 1
  _ac_c=$($NS ls -ldZ "/data/user/0/$_ac_p" 2>/dev/null | sed -n 's/.*\(u:object_r:app_data_file:s0[^ ]*\).*/\1/p' | head -n 1)
  printf '%s' "$_ac_c"; }
# 取某包的 uid: cmd package list packages -U 优先, 回退 stat
uid_of_pkg(){
  $NS cmd package list packages -U --user 0 2>/dev/null | sed -n "s/^package:$1 uid:\([0-9][0-9]*\)$/\1/p" | head -n 1
}
# 取某包的 versionName (只读 dumpsys, 失败为空)
ver_of_pkg(){ $NS dumpsys package "$1" 2>/dev/null | sed -n 's/^[[:space:]]*versionName=\(.*\)$/\1/p' | head -n 1; }
# 打印/收集候选包: pkg|uid|cat|dbsize|versionName|user_version
# 包名固定前缀精确匹配 (<pkg>|), 纯 shell case 字面量匹配, 避免 '.' 当正则通配符
cand_line(){
  _cl_pat="$1|"
  _cl_out=$(printf '%s\n' "$CAND" | while IFS= read -r _cl_line; do
    case "$_cl_line" in "$_cl_pat"*) printf '%s\n' "$_cl_line"; break;; esac
  done)
  [ -n "$_cl_out" ] || return 1
  printf '%s\n' "$_cl_out"
}
# 原版主包单行元数据: pkg|uid|cat|dbsize|versionName|user_version (只读真实查询)
native_line(){
  _nl_db="/data/user/0/$MAIN_PKG/databases/eta.db"
  $NS test -f "$_nl_db" || return 1
  _nl_uid=$($NS stat -c '%u' "/data/user/0/$MAIN_PKG" 2>/dev/null)
  _nl_cat=$(cat_of "$($NS ls -ldZ "/data/user/0/$MAIN_PKG" 2>/dev/null)")
  [ -n "$_nl_uid" ] && [ -n "$_nl_cat" ] || return 1
  _nl_sz=$($NS stat -c '%s' "$_nl_db" 2>/dev/null)
  _nl_ver=$(ver_of_pkg "$MAIN_PKG")
  _nl_uv=$($NS "$SQLITE3" "file:$_nl_db?mode=ro" 'PRAGMA user_version;' 2>/dev/null | head -n 1)
  printf '%s|%s|%s|%s|%s|%s\n' "$MAIN_PKG" "$_nl_uid" "$_nl_cat" "${_nl_sz:-0}" "${_nl_ver:-unknown}" "${_nl_uv:-unknown}"
}
discover(){
  _pkglist=$($NS pm list packages -3 2>/dev/null | sed 's/^package://')
  _dirlist=$($NS ls /data/user/0/ 2>/dev/null)
  for _p in $(printf '%s\n%s\n' "$_pkglist" "$_dirlist" | grep "^${MAIN_PKG}\." | sort -u); do
    [ "$_p" = "$MAIN_PKG" ] && continue
    _db="/data/user/0/$_p/databases/eta.db"
    $NS test -f "$_db" || continue
    _uid=$(uid_of_pkg "$_p")
    [ -n "$_uid" ] || _uid=$($NS stat -c '%u' "/data/user/0/$_p" 2>/dev/null)
    [ -n "$_uid" ] || continue
    _cat=$(cat_of "$($NS ls -ldZ "/data/user/0/$_p" 2>/dev/null)")
    [ -z "$_cat" ] && _cat=$(cat_of "$($NS ls -lZ "$_db" 2>/dev/null)")
    [ -n "$_cat" ] || continue
    _sz=$($NS stat -c '%s' "$_db" 2>/dev/null)
    _ver=$(ver_of_pkg "$_p")
    _uv=$($NS "$SQLITE3" "$_db" 'PRAGMA user_version;' 2>/dev/null | head -n 1)
    printf '%s|%s|%s|%s|%s|%s\n' "$_p" "$_uid" "$_cat" "${_sz:-0}" "${_ver:-unknown}" "${_uv:-unknown}"
  done
}
CAND="$(discover)"
if [ "$DO_LIST" = 1 ]; then
  SYNC_DONE=1
  say "候选改版 Eta 包 (包名|uid|cat|eta.db字节|versionName|user_version):"
  if [ -z "$CAND" ]; then say "(none)"; else printf '%s\n' "$CAND" | while IFS='|' read -r _p _u _c _s _v _uv; do
    say "  $_p | uid=$_u | cat=$_c | eta.db=$_s | ver=$_v | user_version=$_uv"
  done; fi
  say "=== DONE (list, 只读) ==="
  SYNC_RC=0
  exit 0
fi
BK_PREFS_SRC=/data/user/0/io.github.etasync/shared_prefs/eta_sync_ui.xml
BK_WORK=/data/local/tmp/eta_sync_restore_work

# 参数校验: out= 绝对路径, file= 必填 (失败时不打成功/完成收尾行, 仅 ERR + rc=2)
# sync 模式交给 EXIT trap 输出收尾; backup/backups/restore 分支各自设 SYNC_DONE=1
if [ "$DO_BACKUP" = 1 ]; then
  case "$BACKUP_OUT" in
    ""|/*) ;;
    *) warn "ERR out= 必须是绝对路径: $BACKUP_OUT"; SYNC_RC=2; exit 2;;
  esac
fi
if [ "$DO_RESTORE" = 1 ] && [ -z "$RESTORE_FILE" ]; then
  warn "ERR restore 缺少 file=<备份目录或.zip/.tar.gz>"; SYNC_RC=2; exit 2
fi
# 过滤 CAND + 原版主包: 不传 pkg= 用全部改版 CAND, pkg=native / pkg=io.github.mangi.eta / native 选原版,
# modified 选全部改版 CAND; pkg=all 保持仅全部 CAND (不悄悄加入主包); 返回三元 pkg uid cat
bk_targets(){
  _bt_req="$1"; _bt_seen=" "
  {
    if [ -z "$_bt_req" ]; then
      printf '%s\n' "$CAND" | while IFS='|' read -r _p _u _c _s _v _uv; do
        [ -n "$_p" ] && printf '%s %s %s\n' "$_p" "$_u" "$_c"
      done
    else
      for _w in $_bt_req; do
        if [ "$_w" = all ] || [ "$_w" = modified ]; then
          printf '%s\n' "$CAND" | while IFS='|' read -r _p _u _c _s _v _uv; do
            [ -n "$_p" ] && printf '%s %s %s\n' "$_p" "$_u" "$_c"
          done
        elif [ "$_w" = native ] || [ "$_w" = "$MAIN_PKG" ]; then
          if _ln=$(native_line); then
            IFS='|' read -r _p _u _c _s _v _uv <<EOF
$_ln
EOF
            printf '%s %s %s\n' "$_p" "$_u" "$_c"
          else
            warn "WARN pkg=$_w 原版主包库不存在或无法读取 uid/cat, 跳过"
          fi
        elif _ln=$(cand_line "$_w"); then
          IFS='|' read -r _p _u _c _s _v _uv <<EOF
$_ln
EOF
          printf '%s %s %s\n' "$_p" "$_u" "$_c"
        else
          warn "WARN pkg=$_w 不在候选清单, 跳过"
        fi
      done
    fi
  } | while read -r _p _u _c; do
    [ -n "$_p" ] || continue
    case "$_bt_seen" in *" $_p "*) continue;; esac
    _bt_seen="$_bt_seen$_p "
    printf '%s %s %s\n' "$_p" "$_u" "$_c"
  done
}

# 输出目标库 PRAGMA user_version
db_uv(){ $NS "$SQLITE3" "$1" 'PRAGMA user_version;' 2>/dev/null | head -n 1; }
# json 字符串转义
json_esc(){ printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# 一致性备份单个 db: .backup -> integrity_check ok -> 返回 0
db_snapshot(){
  _ds_src="$1"; _ds_dst="$2"; _ds_pkg="$3"
  _ds_rc=1
  for _ds_try in 1 2; do
    [ "$_ds_try" = 2 ] && $NS am force-stop "$_ds_pkg" >/dev/null 2>&1
    $NS "$SQLITE3" "$_ds_src" ".backup '$_ds_dst'" >/dev/null 2>&1; _ds_rc=$?
    if [ "$_ds_rc" -eq 0 ]; then
      _ds_chk=$($NS "$SQLITE3" "$_ds_dst" 'PRAGMA integrity_check;' 2>&1 | head -n 1)
      [ "$_ds_chk" = ok ] && return 0
      say "db_snapshot $_ds_pkg integrity_check 异常: $_ds_chk (try=$_ds_try)"
      _ds_rc=1
    else
      say "db_snapshot $_ds_pkg .backup rc=$_ds_rc (try=$_ds_try), force-stop + retry"
      $NS am force-stop "$_ds_pkg" >/dev/null 2>&1
    fi
    rm -f "$_ds_dst"
  done
  return $_ds_rc
}

# 备份内容: 展开 parts= -> 有序去重列表 chat skills memory terminal models
bk_parts_resolve(){
  _bp_req="$1"; _bp_out=""; _bp_seen=" "
  for _bp_tok in $(printf '%s' "$_bp_req" | tr ',' ' '); do
    case "$_bp_tok" in
      chat|skills|memory|terminal|models)
        case "$_bp_seen" in *" $_bp_tok "*) ;; *) _bp_seen="$_bp_seen$_bp_tok "; _bp_out="$_bp_out $_bp_tok";; esac;;
      all) for _bp_t in chat skills memory terminal models; do
             case "$_bp_seen" in *" $_bp_t "*) ;; *) _bp_seen="$_bp_seen$_bp_t "; _bp_out="$_bp_out $_bp_t";; esac
           done;;
      *) warn "WARN parts=$_bp_req 含未知项 $_bp_tok, 忽略";;
    esac
  done
  printf '%s' "${_bp_out# }"
}
bk_parts_json(){
  _bj_out=""
  for _bj_p in $1; do
    [ -z "$_bj_out" ] || _bj_out="$_bj_out,"
    _bj_out="$_bj_out\"$_bj_p\""
  done
  printf '[%s]' "$_bj_out"
}
bk_has_part(){ case " $1 " in *" $2 "*) return 0;; *) return 1;; esac; }
# terminal rootfs 备份排除清单 (相对 rootfs 目录的 目录/* 形式, 保留父目录本身)
# 排除缓存 / 临时下载 / 设备节点 / 文档, 避免 cp -a 在 FUSE 上碰 /dev 字符设备失败, 并大幅缩小备份
BK_TERM_EXCLUDES="
  tmp/*
  var/cache/*
  var/lib/apt/lists/*
  var/log/*
  root/.cache/*
  root/.gradle/*
  root/.npm/*
  root/tmp/*
  usr/share/doc/*
  usr/share/man/*
  usr/share/locale/*
  */__pycache__/*
  dev/*
  proc/*
  sys/*
"
# 生成 tar --exclude 参数: $1=前缀(如 rootfs 或 <备份名>/files/terminal/<pkg>/debian/rootfs)
bk_tar_excludes(){
  _te_prefix="$1"; shift
  for _te_pat in $BK_TERM_EXCLUDES; do
    printf -- '--exclude=%s/%s ' "$_te_prefix" "$_te_pat"
  done
}
# 用 tar 管道复制 terminal rootfs (带排除), 避免 cp -a 复制 /dev 设备节点与缓存
# 关键: /sdcard 是 FUSE 不支持 symlink, 绝不在 $BACKUP_OUT 下直接解包 rootfs;
# 先在 /data/local/tmp (支持软链) 的 work 目录解包并打包成 terminal_rootfs.tar.gz,
# 校验通过后搬到 $BACKUP_OUT/files/terminal/<pkg>/debian/terminal_rootfs.tar.gz, 删除 work。
bk_copy_terminal(){
  _tt_src="$1"; _tt_dst="$2"; _tt_label="$3"
  $NS test -e "$_tt_src" || { say "backup $_tt_label 源不存在, 跳过: $_tt_src"; return 0; }
  _tt_src_parent=$(dirname "$_tt_src"); _tt_src_name=$(basename "$_tt_src")
  _tt_dst_parent=$(dirname "$_tt_dst")
  _tt_bytes=$($NS du -sk "$_tt_src" 2>/dev/null | awk '{print $1}')
  _tt_mb=$(( ${_tt_bytes:-0} / 1024 ))
  say "backup $_tt_label START $_tt_src (约 ${_tt_mb}M, tar 排除缓存\/设备节点), /data 临时区打包 -> $_tt_dst_parent/terminal_rootfs.tar.gz ..."
  _tt_work="/data/local/tmp/eta_sync_term_work/$(basename "$_tt_dst_parent")_$$"
  _tt_work_parent=$(dirname "$_tt_work")
  $NS mkdir -p "$_tt_work_parent" "$_tt_work"
  $NS mkdir -p "$_tt_dst_parent"
  _tt_args=$(bk_tar_excludes "$_tt_src_name")
  $NS sh -c "$NS tar -C '$_tt_src_parent' -cf - $_tt_args '$_tt_src_name' 2>>'$LOG' | $NS tar -C '$_tt_work' -xf - 2>>'$LOG'"
  _tt_rc=$?
  if [ "$_tt_rc" -ne 0 ]; then
    $NS rm -rf "$_tt_work"
    say "BACKUP_FAIL 复制 $_tt_label 失败 rc=$_tt_rc (errno 详见 $LOG)"
    return 1
  fi
  # 保证恢复后关键空目录存在, /tmp 权限 1777
  $NS mkdir -p "$_tt_work/$_tt_src_name/tmp" "$_tt_work/$_tt_src_name/var/cache" "$_tt_work/$_tt_src_name/dev"
  $NS chmod 1777 "$_tt_work/$_tt_src_name/tmp"
  _tt_tgz="$_tt_dst_parent/terminal_rootfs.tar.gz"
  _tt_tgz_tmp="${_tt_tgz}.tmp"
  $NS rm -f "$_tt_tgz" "$_tt_tgz_tmp"
  $NS tar -czf "$_tt_tgz_tmp" -C "$_tt_work" "$_tt_src_name" 2>>"$LOG"
  _tt_pack_rc=$?
  $NS rm -rf "$_tt_work"
  $NS rmdir "$_tt_work_parent" 2>/dev/null
  if [ "$_tt_pack_rc" -ne 0 ]; then
    $NS rm -f "$_tt_tgz_tmp"
    say "BACKUP_FAIL 打包 $_tt_label 失败 rc=$_tt_pack_rc (errno 详见 $LOG)"
    return 1
  fi
  if ! $NS tar -tzf "$_tt_tgz_tmp" >/dev/null 2>&1; then
    $NS rm -f "$_tt_tgz_tmp"
    say "BACKUP_FAIL $_tt_label terminal_rootfs.tar.gz 校验失败"
    return 1
  fi
  $NS mv -f "$_tt_tgz_tmp" "$_tt_tgz"
  _tt_after=$($NS stat -c '%s' "$_tt_tgz" 2>/dev/null)
  say "backup $_tt_label OK terminal_rootfs.tar.gz size=$_tt_after -> $_tt_tgz"
  return 0
}
# 备份目录文件树 -> 备份目录 (skills / memory / terminal/debian/rootfs)
bk_copy_tree(){
  _ct_src="$1"; _ct_dst="$2"; _ct_label="$3"
  $NS test -e "$_ct_src" || { say "backup $_ct_label 源不存在, 跳过: $_ct_src"; return 0; }
  _ct_bytes=$($NS du -sk "$_ct_src" 2>/dev/null | awk '{print $1}')
  _ct_mb=$(( ${_ct_bytes:-0} / 1024 ))
  say "backup $_ct_label START $_ct_src (约 ${_ct_mb}M), 复制到 $_ct_dst ..."
  $NS mkdir -p "$(dirname "$_ct_dst")"
  $NS rm -rf "$_ct_dst"
  $NS cp -a "$_ct_src" "$_ct_dst" 2>>"$LOG"; _ct_rc=$?
  if [ "$_ct_rc" -ne 0 ]; then
    say "BACKUP_FAIL 复制 $_ct_label 失败 rc=$_ct_rc (errno 详见 $LOG 上方 cp stderr)"
    return 1
  fi
  say "backup $_ct_label OK -> $_ct_dst"
  return 0
}

# 备份到 $BACKUP_OUT (默认 $BK_ROOT/eta_sync_<ts>)
# parts=chat,skills,memory,terminal,models 决定备份内容; 不传 parts= 时保持老行为(整库+prefs)
do_backup(){
  _bk_created=$(date '+%F %T %z')
  if [ -z "$BACKUP_OUT" ]; then
    mkdir -p "$BK_ROOT"; BACKUP_OUT="$BK_ROOT/eta_sync_$(date +%Y%m%d_%H%M%S)"
  fi
  mkdir -p "$BACKUP_OUT/prefs" || { say "BACKUP_FAIL mkdir $BACKUP_OUT"; return 1; }
  _bk_prefs="$BACKUP_OUT/prefs/eta_sync_ui.xml"
  if $NS test -f "$BK_PREFS_SRC"; then
    $NS cp "$BK_PREFS_SRC" "$_bk_prefs"; say "backup prefs: $_bk_prefs rc=$?"
  else
    : > "$_bk_prefs"; say "backup prefs: 源不存在, 写空文件 $_bk_prefs"
  fi
  _bk_prefs_bytes=$($NS stat -c '%s' "$_bk_prefs" 2>/dev/null)
  _bk_pkgs_json=""; _bk_pkg_names=""; _bk_uvs=""; _bk_total=$_bk_prefs_bytes; _bk_count=0
  _bk_list=$(bk_targets "$PKG_REQ")
  _bk_start=$(date +%s)
  _bk_parts=""; _bk_mode="full"
  if [ -n "$BACKUP_PARTS" ]; then
    _bk_parts=$(bk_parts_resolve "$BACKUP_PARTS")
    if [ -z "$_bk_parts" ]; then
      say "BACKUP_FAIL parts=$BACKUP_PARTS 无有效内容"
      return 1
    fi
    _bk_mode="parts"
  fi
  _bk_need_db=1
  if [ "$_bk_mode" = parts ]; then
    if bk_has_part "$_bk_parts" chat || bk_has_part "$_bk_parts" models; then
      _bk_need_db=1
    else
      _bk_need_db=0
    fi
  fi
  say "备份模式: $_bk_mode | parts=[$_bk_parts] | 导出eta.db=$_bk_need_db | 目标数: $(printf '%s\n' "$_bk_list" | grep -c '^[^ ]')"
  [ "$_bk_mode" = full ] && say "原版主包约 586M, 耗时较长且占用空间, 请耐心等"
  while read -r _p _u _c; do
    [ -n "$_p" ] || continue
    _bkdir="$BACKUP_OUT/dbs/$_p"
    _db="/data/user/0/$_p/databases/eta.db"
    _srcp="/data/user/0/$_p"
    _ver=$(ver_of_pkg "$_p")
    _uv=$(db_uv "$_db")
    _sz=0
    if [ "$_bk_need_db" = 1 ] && [ "$BACKUP_NODBS" = 0 ]; then
      if [ "$_p" = "$MAIN_PKG" ]; then
        say "backup db $_p 原版主包: 只读 .backup, 不 force-stop 主包, 失败不重试强杀"
      else
        $NS am force-stop "$_p" >/dev/null 2>&1
      fi
      mkdir -p "$_bkdir"
      _dst="$_bkdir/eta.db"
      if [ "$_p" = "$MAIN_PKG" ]; then
        rm -f "$_dst"
        $NS "$SQLITE3" "file:$_db?mode=ro" ".backup '$_dst'" >/dev/null 2>&1; _nat_rc=$?
        if [ "$_nat_rc" -eq 0 ]; then
          _sz=$($NS stat -c '%s' "$_dst" 2>/dev/null)
          _uv=$(db_uv "$_dst")
          _nat_chk=$($NS "$SQLITE3" "$_dst" 'PRAGMA integrity_check;' 2>&1 | head -n 1)
          [ "$_nat_chk" = ok ] || { say "BACKUP_FAIL $_p 原版备份库 integrity_check 异常: $_nat_chk"; rm -rf "$_bkdir"; return 1; }
          say "backup db $_p -> $_dst size=$_sz uv=$_uv ok"
        else
          say "BACKUP_FAIL $_p 原版 .backup rc=$_nat_rc (locked/busy 时不强杀主包)"
          rm -rf "$_bkdir"
          return 1
        fi
      elif db_snapshot "$_db" "$_dst" "$_p"; then
        _sz=$($NS stat -c '%s' "$_dst" 2>/dev/null)
        _uv=$(db_uv "$_dst")
        say "backup db $_p -> $_dst size=$_sz uv=$_uv ok"
      else
        say "BACKUP_FAIL 数据库快照失败: $_p"
        rm -rf "$_bkdir"
        return 1
      fi
    else
      _sz=$($NS stat -c '%s' "$_db" 2>/dev/null)
      say "backup db $_p (无需 eta.db) 仅记录元数据 size=$_sz uv=$_uv"
    fi
    _entry=$(printf '{"pkg":"%s","uid":"%s","cat":"%s","version":"%s","user_version":"%s","db_path":"dbs/%s/eta.db","size_bytes":%s}' \
      "$(json_esc "$_p")" "$_u" "$_c" "$(json_esc "${_ver:-unknown}")" "$(json_esc "${_uv:-unknown}")" "$_p" "${_sz:-0}")
    [ -z "$_bk_pkgs_json" ] || _bk_pkgs_json="$_bk_pkgs_json,"
    _bk_pkgs_json="$_bk_pkgs_json$_entry"
    [ -z "$_bk_pkg_names" ] || _bk_pkg_names="$_bk_pkg_names,"
    _bk_pkg_names="$_bk_pkg_names$_p"
    [ -z "$_bk_uvs" ] || _bk_uvs="$_bk_uvs,"
    _bk_uvs="$_bk_uvs$_p=$_uv"
    _bk_total=$((_bk_total + ${_sz:-0}))
    _bk_count=$((_bk_count + 1))
    if [ "$_bk_mode" = parts ]; then
      _bk_has_files=0
      if bk_has_part "$_bk_parts" skills; then
        bk_copy_tree "$_srcp/files/skills" "$BACKUP_OUT/files/skills/$_p" "skills $_p" || return 1
        _bk_has_files=1
      fi
      if bk_has_part "$_bk_parts" memory; then
        bk_copy_tree "$_srcp/files/memory" "$BACKUP_OUT/files/memory/$_p" "memory $_p" || return 1
        _bk_has_files=1
      fi
      if bk_has_part "$_bk_parts" terminal; then
        bk_copy_terminal "$_srcp/files/terminal/debian/rootfs" "$BACKUP_OUT/files/terminal/$_p/debian/rootfs" "terminal(rootfs, 排除缓存后约1.2G) $_p" || return 1
        _bk_has_files=1
      fi
      if bk_has_part "$_bk_parts" models; then
        _bk_mdest="$BACKUP_OUT/shared_prefs/$_p"
        $NS mkdir -p "$_bk_mdest"
        for _mf in eta_model_picker_prefs.xml eta_enhancement_ui_history.xml; do
          $NS test -f "$_srcp/shared_prefs/$_mf" || continue
          $NS cp -a "$_srcp/shared_prefs/$_mf" "$_bk_mdest/$_mf"
          say "backup model prefs $_p $_mf rc=$?"
        done
        _bk_has_files=1
      fi
      if [ "$_bk_has_files" = 1 ]; then
        _bk_tree_bytes=$($NS du -sk "$BACKUP_OUT/files" "$BACKUP_OUT/shared_prefs" 2>/dev/null | awk '{s+=$1} END{print s*1024}')
        _bk_dbs_bytes=$( $NS du -sk "$BACKUP_OUT/dbs" 2>/dev/null | awk '{print $1*1024}' )
        _bk_total=$(( ${_bk_tree_bytes:-0} + ${_bk_dbs_bytes:-0} ))
      fi
    fi
  done <<EOF
$_bk_list
EOF
  if [ "$_bk_mode" = parts ]; then
    _bk_parts_field=$(bk_parts_json "$_bk_parts")
    printf '{"format":"eta_sync_backup_v1","created_at":"%s","prefs":"prefs/eta_sync_ui.xml","parts":%s,"packages":[%s],"total_bytes":%s}\n' \
      "$_bk_created" "$_bk_parts_field" "$_bk_pkgs_json" "$_bk_total" > "$BACKUP_OUT/manifest.json"
  else
    printf '{"format":"eta_sync_backup_v1","created_at":"%s","prefs":"prefs/eta_sync_ui.xml","packages":[%s],"total_bytes":%s}\n' \
      "$_bk_created" "$_bk_pkgs_json" "$_bk_total" > "$BACKUP_OUT/manifest.json"
  fi
  say "backup manifest: $BACKUP_OUT/manifest.json parts=$_bk_parts_field packages=$_bk_count total_bytes=$_bk_total elapsed=$(( $(date +%s) - _bk_start ))s"
  # 打包: 设备无 zip 创建工具 (toybox/busybox/system 均只有 unzip/tar/gzip),
  # 故产出 .tar.gz; 打包 + 校验通过后再删原目录, 避免双倍占用与半截目录残留。
  _archive="${BACKUP_OUT}.tar.gz"
  _bk_name=$(basename "$BACKUP_OUT")
  _bk_parent=$(dirname "$BACKUP_OUT")
  # 关键: /sdcard 是 FUSE, 直接 tar -czf 流式写 1.5G 会卡死;
  # 先在 /data/local/tmp (ext4) 打包并校验, 再一次性搬到 $BACKUP_OUT
  _pack_work="/data/local/tmp/eta_sync_pack_work"
  $NS rm -rf "$_pack_work"
  $NS mkdir -p "$_pack_work" || { say "BACKUP_FAIL mkdir $_pack_work (原目录仍保留: $BACKUP_OUT)"; return 1; }
  _archive_tmp="$_pack_work/${_bk_name}.tar.gz"
  _bk_excl_args=$(bk_tar_excludes "$_bk_name\/files\/terminal\/*\/debian\/rootfs")
  # 打包阶段对 terminal 目录再套一层排除 (与复制阶段一致, 防止残留)
  if $NS tar -czf "$_archive_tmp" -C "$_bk_parent" $_bk_excl_args "$_bk_name" 2>>"$LOG"; then
    if $NS tar -tzf "$_archive_tmp" >/dev/null 2>&1 \
       && $NS tar -xOzf "$_archive_tmp" "$_bk_name/manifest.json" >/dev/null 2>&1; then
      $NS rm -f "$_archive"
      $NS cp "$_archive_tmp" "$_archive"; _cp_rc=$?
      if [ "$_cp_rc" -eq 0 ]; then
        _arc_bytes=$($NS stat -c '%s' "$_archive" 2>/dev/null)
        $NS rm -rf "$_pack_work"
        rm -rf "$BACKUP_OUT"
        say "backup archive: $_archive size=$_arc_bytes (tar.gz, 已删除临时目录 $_bk_name)"
        say "BACKUP_OK $_archive"
        return 0
      fi
      say "BACKUP_FAIL 归档搬运失败 rc=$_cp_rc: $_archive (原目录仍保留: $BACKUP_OUT)"
    fi
  fi
  $NS rm -rf "$_pack_work"
  say "BACKUP_FAIL 打包失败: $_archive (原目录仍保留: $BACKUP_OUT)"
  return 1
}

# 只读列出 $BK_ROOT/eta_sync_*
do_backups(){
  say "备份清单:"
  if [ ! -d "$BK_ROOT" ]; then say "(none)"; say "=== DONE (backups, 只读) ==="; return 0; fi
  _found=0
  for _d in "$BK_ROOT"/eta_sync_*; do
    _m=""
    if [ -f "$_d" ]; then
      case "$_d" in
        *.tar.gz)
          _zroot=$($NS tar -tzf "$_d" 2>/dev/null | sed -n 's/^\(eta_sync_[^\/]*\)\/manifest.json$/\1/p' | head -n 1)
          [ -n "$_zroot" ] && _m=$($NS tar -xOzf "$_d" "$_zroot/manifest.json" 2>/dev/null)
          ;;
        *.zip)
          _zroot=$($NS busybox unzip -Z1 "$_d" 2>/dev/null | sed -n 's/^\(eta_sync_[^\/]*\)\/manifest.json$/\1/p' | head -n 1)
          [ -n "$_zroot" ] && _m=$($NS busybox unzip -p "$_d" "$_zroot/manifest.json" 2>/dev/null)
          ;;
      esac
    elif [ -d "$_d" ] && [ -f "$_d/manifest.json" ]; then
      _m=$(cat "$_d/manifest.json" 2>/dev/null)
    fi
    [ -n "$_m" ] || continue
    _ca=$(printf '%s' "$_m" | sed -n 's/.*"created_at":"\([^"]*\)".*/\1/p' | head -n 1)
    _tb=$(printf '%s' "$_m" | sed -n 's/.*"total_bytes":\([0-9][0-9]*\).*/\1/p' | head -n 1)
    _cnt=$(printf '%s' "$_m" | grep -o '"pkg":' | wc -l)
    _names=$(printf '%s' "$_m" | sed 's/"pkg":"/\n"pkg":"/g' | sed -n 's/^"pkg":"\([^"]*\)".*/\1/p' | tr '\n' ',' | sed 's/,$//')
    _uvs=$(printf '%s' "$_m" | sed 's/"user_version":"/\n"user_version":"/g' | sed -n 's/^\"user_version\":\"\([^\"]*\)\".*/\1/p' | paste -sd ',' -)
    say "$_d|${_ca:-}|$_cnt|${_tb:-0}|$_names|uv=$_uvs"
    _found=1
  done
  [ "$_found" = 1 ] || say "(none)"
  say "=== DONE (backups, 只读) ==="
  return 0
}

# 统一修复目标包目录自身 owner/mode/SELinux context (幂等)
fix_app_dir(){ _fd_p="$1"; _fd_u="$2"; _fd_c="$3"
  $NS test -d "$_fd_p" || return 0
  $NS chown "$_fd_u:$_fd_u" "$_fd_p"; _fdr1=$?
  $NS chmod 0700 "$_fd_p"; _fdr2=$?
  $NS chcon "$(app_ctx "$(pkg_of_path "$_fd_p")")" "$_fd_p"; _fdr3=$?
  if [ "$_fdr1" -ne 0 ] || [ "$_fdr2" -ne 0 ] || [ "$_fdr3" -ne 0 ]; then
    say "fix_app_dir FAIL $_fd_p uid=$_fd_u cat=$_fd_c chown=$_fdr1 chmod=$_fdr2 chcon=$_fdr3"; SYNC_RC=1
  fi
}

# 还原权限/SELinux label (db/-wal/-shm)
restore_perms(){ _rp_db="$1"; _rp_uid="$2"; _rp_cat="$3"
  for _suf in "" "-wal" "-shm"; do
    _f="${_rp_db}${_suf}"
  fix_app_dir "$(dirname "$_rp_db")" "$_rp_uid" "$_rp_cat"
    $NS test -e "$_f" || continue
    $NS chown "$_rp_uid:$_rp_uid" "$_f"
    $NS chcon "$(app_ctx "$(pkg_of_path "$_rp_db")")" "$_f"
  done
}

# 从备份导入: 校验 manifest -> 解压 zip(可选) -> preimport 快照 -> 逐包恢复 -> 失败回滚
do_restore(){
  _rf="$RESTORE_FILE"
  BK_WORK="$_rf"
  case "$_rf" in
    *.tar.gz)
      rm -rf /data/local/tmp/eta_sync_restore_work
      mkdir -p /data/local/tmp/eta_sync_restore_work || return 1
      BK_WORK=/data/local/tmp/eta_sync_restore_work
      $NS tar -xzf "$_rf" -C "$BK_WORK" >/dev/null 2>&1 || { say "RESTORE_FAIL tar.gz 解压失败: $_rf"; return 1; }
      if [ ! -f "$BK_WORK/manifest.json" ]; then
        _zroot=$($NS tar -tzf "$_rf" 2>/dev/null | sed -n 's/^\(eta_sync_[^\/]*\)\/manifest.json$/\1/p' | head -n 1)
        if [ -n "$_zroot" ] && [ -f "$BK_WORK/$_zroot/manifest.json" ]; then
          BK_WORK="$BK_WORK/$_zroot"
        else
          say "RESTORE_FAIL tar.gz 解压后未找到 manifest.json: $_rf"; return 1
        fi
      fi;;
    *.zip)
      rm -rf /data/local/tmp/eta_sync_restore_work
      mkdir -p /data/local/tmp/eta_sync_restore_work || return 1
      BK_WORK=/data/local/tmp/eta_sync_restore_work
      $NS busybox unzip -oq "$_rf" -d "$BK_WORK" >/dev/null 2>&1
      if [ ! -f "$BK_WORK/manifest.json" ]; then
        _zroot=$($NS busybox unzip -Z1 "$_rf" 2>/dev/null | sed -n 's/^\(eta_sync_[0-9_]*\)\/manifest.json$/\1/p' | head -n 1)
        if [ -n "$_zroot" ] && [ -f "$BK_WORK/$_zroot/manifest.json" ]; then
          BK_WORK="$BK_WORK/$_zroot"
        else
          say "RESTORE_FAIL zip 解压后未找到 manifest.json: $_rf"; return 1
        fi
      fi;;
  esac
  if [ ! -f "$BK_WORK/manifest.json" ]; then say "RESTORE_FAIL 缺少 manifest.json: $BK_WORK"; return 1; fi
  _fmt=$(sed -n 's/.*"format":"\([^"]*\)".*/\1/p' "$BK_WORK/manifest.json" | head -n 1)
  if [ "$_fmt" != eta_sync_backup_v1 ]; then say "RESTORE_FAIL format 不匹配: $_fmt"; return 1; fi
  _rf_parts=$(sed -n 's/.*"parts":\([^]]*\)\].*/\1/p' "$BK_WORK/manifest.json" | head -n 1 | tr -cd 'A-Za-z_, ' | tr ',' ' ')
  if [ -z "$_rf_parts" ]; then _rf_parts="chat skills memory terminal models"; fi
  say "RESTORE parts=[$_rf_parts] (老备份无 parts 字段按整库+prefs 处理)"

  _pre=/data/local/tmp/eta_sync_preimport_$(date +%Y%m%d_%H%M%S)
  mkdir -p "$_pre" || return 1
  say "RESTORE preimport=$_pre"

  # prefs 恢复
  if [ -f "$BK_WORK/prefs/eta_sync_ui.xml" ]; then
    $NS mkdir -p /data/user/0/io.github.etasync/shared_prefs
    $NS cp "$BK_WORK/prefs/eta_sync_ui.xml" /data/user/0/io.github.etasync/shared_prefs/eta_sync_ui.xml; _prc=$?
    $NS chown 10739:10739 /data/user/0/io.github.etasync/shared_prefs/eta_sync_ui.xml
    say "RESTORE prefs -> /data/user/0/io.github.etasync/shared_prefs/eta_sync_ui.xml rc=$_prc"
  fi

  # 收集参与导入的包: pkg= 过滤; 未传则全部 manifest 包
  _m_pkgs=$(sed 's/"pkg":"/\n"pkg":"/g' "$BK_WORK/manifest.json" | sed -n 's/^"pkg":"\([^"]*\)".*/\1/p')
  _do_pkgs=""
  if [ -z "$PKG_REQ" ]; then
    _do_pkgs="$_m_pkgs"
  else
    for _w in $PKG_REQ; do
      printf '%s\n' "$_m_pkgs" | grep -Fx "$_w" && _do_pkgs="$_do_pkgs $_w"
    done
  fi

  _failed=""
  for _p in $_do_pkgs; do
    _meta=$(sed 's/{"pkg":"/\n{"pkg":"/g' "$BK_WORK/manifest.json" | grep -F "{\"pkg\":\"$_p\"" | head -n 1)
    _muid=$(printf '%s' "$_meta" | sed -n 's/.*"uid":"\([^"]*\)".*/\1/p')
    _mcat=$(printf '%s' "$_meta" | sed -n 's/.*"cat":"\([^"]*\)".*/\1/p')
    _muv=$(printf '%s' "$_meta" | sed -n 's/.*"user_version":"\([^"]*\)".*/\1/p')
    _src="$BK_WORK/dbs/$_p/eta.db"
    _dst="/data/user/0/$_p/databases/eta.db"
    [ -f "$_src" ] || { say "RESTORE_SKIP $_p 备份内无 eta.db"; continue; }
    $NS test -f "$_dst" || { say "RESTORE_SKIP $_p 目标库不存在"; continue; }
    _ln=$(cand_line "$_p") || { say "RESTORE_SKIP $_p 不在候选清单"; continue; }
    IFS='|' read -r _p _u _c _s _v _uv <<EOF
$_ln
EOF
    $NS am force-stop "$_p" >/dev/null 2>&1
    _tuv=$(db_uv "$_dst")
    if [ "$_muv" != "$_tuv" ]; then
      say "RESTORE_SKIP $_p user_version 不一致 备份=$_muv 目标=$_tuv, 不改"
      continue
    fi
    # 导入前保留当前库快照
    if ! db_snapshot "$_dst" "$_pre/$_p.db" "$_p"; then
      say "RESTORE_FAIL $_p preimport 快照失败"; _failed="$_failed $_p"; continue
    fi
    _tmp="$BK_WORK/.restore_tmp_$_p.db"
    rm -f "$_tmp"
    if ! db_snapshot "$_src" "$_tmp" "$_p"; then
      say "RESTORE_FAIL $_p 备份库校验失败"; _failed="$_failed $_p"; continue
    fi
    for _suf in "" "-wal" "-shm"; do rm -f "${_dst}${_suf}"; done
    $NS cp "$_tmp" "$_dst"; _rc=$?
    restore_perms "$_dst" "$_u" "$_c"
    _check=$(db_uv "$_dst")
    _ic=$($NS "$SQLITE3" "$_dst" 'PRAGMA integrity_check;' 2>&1 | head -n 1)
      fix_app_dir "$(dirname "$_dst")" "$_u" "$_c"
    say "RESTORE $_p rc=$_rc uv=$_check integrity=$_ic uid=$_u cat=$_c"
    rm -f "$_tmp"
    if [ "$_rc" -ne 0 ] || [ "$_check" != "$_muv" ] || [ "$_ic" != ok ]; then
      say "RESTORE_FAIL $_p 导入后校验失败, 从 preimport 回滚"
      for _suf in "" "-wal" "-shm"; do rm -f "${_dst}${_suf}"; done
      $NS cp "$_pre/$_p.db" "$_dst"; _rbrc=$?
      restore_perms "$_dst" "$_u" "$_c"
      say "RESTORE_ROLLBACK $_p rc=$_rbrc"
      _failed="$_failed $_p"
      fix_app_dir "$(dirname "$_dst")" "$_u" "$_c"
    fi
  done
  # 按 parts 恢复文件目录与模型 prefs
  _dstp="/data/user/0/$_p"
  for _p in $_do_pkgs; do
    if bk_has_part "$_rf_parts" skills; then
      _s="$BK_WORK/files/skills/$_p"; _d="/data/user/0/$_p/files/skills"
      if $NS test -e "$_s"; then
        $NS rm -rf "$_d"; $NS mkdir -p "$(dirname "$_d")"
        $NS cp -a "$_s" "$_d"
        _du=$(uid_of_pkg "$_p"); _dc=$(cat_of "$($NS ls -ldZ "/data/user/0/$_p" 2>/dev/null)")
        [ -n "$_du" ] && $NS chown -R "$_du:$_du" "$_d"
        [ -n "$_dc" ] && $NS chcon -R "$(app_ctx "$_p")" "$_d"
        say "RESTORE skills $_p rc=$?"
      fi
    fi
    if bk_has_part "$_rf_parts" memory; then
      _s="$BK_WORK/files/memory/$_p"; _d="/data/user/0/$_p/files/memory"
      if $NS test -e "$_s"; then
        $NS rm -rf "$_d"; $NS mkdir -p "$(dirname "$_d")"
        $NS cp -a "$_s" "$_d"
        _du=$(uid_of_pkg "$_p"); _dc=$(cat_of "$($NS ls -ldZ "/data/user/0/$_p" 2>/dev/null)")
        [ -n "$_du" ] && $NS chown -R "$_du:$_du" "$_d"
        [ -n "$_dc" ] && $NS chcon -R "$(app_ctx "$_p")" "$_d"
        say "RESTORE memory $_p rc=$?"
      fi
    fi
    if bk_has_part "$_rf_parts" terminal; then
      _s="$BK_WORK/files/terminal/$_p/debian/rootfs"; _d="/data/user/0/$_p/files/terminal/debian/rootfs"
      if $NS test -e "$_s"; then
        if grep -q " $_d " /proc/mounts; then say "RESTORE_SKIP terminal $_p 仍被挂载";
        else
          $NS rm -rf "$_d"; $NS mkdir -p "$(dirname "$_d")"
          say "RESTORE terminal(rootfs, 约4.9G) START $_p <- $_s"
          $NS cp -a "$_s" "$_d"; _trc=$?
          if [ "$_trc" -eq 0 ]; then
            _dc=$(cat_of "$($NS ls -ldZ "/data/user/0/$_p" 2>/dev/null)")
            $NS chown -R root:root "/data/user/0/$_p/files/terminal"
            [ -n "$_dc" ] && $NS find "/data/user/0/$_p/files/terminal" -path "$_d/dev" -prune -o \( -type f -o -type d \) -print0 | $NS xargs -0 -r chcon "$(app_ctx "$_p")"
            say "RESTORE terminal $_p OK"
          else
            say "RESTORE_FAIL terminal $_p rc=$_trc"; _failed="$_failed $_p"
          fi
        fi
      fi
    fi
    if bk_has_part "$_rf_parts" models; then
      _s="$BK_WORK/shared_prefs/$_p"; _d="/data/user/0/$_p/shared_prefs"
      if $NS test -d "$_s"; then
        $NS mkdir -p "$_d"
        _du=$(uid_of_pkg "$_p"); _dc=$(cat_of "$($NS ls -ldZ "/data/user/0/$_p" 2>/dev/null)")
        fix_app_dir "$_d" "$_du" "$_dc"
        for _mf in eta_model_picker_prefs.xml eta_enhancement_ui_history.xml; do
          $NS test -f "$_s/$_mf" || continue
          $NS cp -a "$_s/$_mf" "$_d/$_mf"
          [ -n "$_du" ] && $NS chown "$_du:$_du" "$_d/$_mf"
          [ -n "$_dc" ] && $NS chcon "$(app_ctx "$_p")" "$_d/$_mf"
          say "RESTORE model prefs $_p $_mf rc=$?"
        done
      fi
    fi
  done
  if [ -n "$_failed" ]; then say "RESTORE_FAIL packages=$_failed preimport=$_pre"; return 1; fi
  say "RESTORE_OK preimport=$_pre"
  return 0
}

if [ "$DO_BACKUP" = 1 ]; then
  SYNC_DONE=1
  do_backup
  SYNC_RC=$?
  [ "$SYNC_RC" -eq 0 ] && say "===== 备份完成 =====" || say "===== 备份失败（rc=$SYNC_RC） ====="
  exit "$SYNC_RC"
fi
if [ "$DO_BACKUPS" = 1 ]; then
  SYNC_DONE=1
  do_backups
  SYNC_RC=0
  say "=== 已列出 ==="
  exit 0
fi
if [ "$DO_RESTORE" = 1 ]; then
  SYNC_DONE=1
  do_restore
  SYNC_RC=$?
  [ "$SYNC_RC" -eq 0 ] && say "===== 导入完成 =====" || say "===== 导入失败（rc=$SYNC_RC） ====="
  exit "$SYNC_RC"
fi
# 选择目标: 默认=向后兼容 .mod + .coexist; pkg=all=全部候选; pkg=<包名> 可多次
TARGETS=""
if [ -z "$PKG_REQ" ]; then
  for _t in "$M_PKG $M_UID $M_CAT" "$C_PKG $C_UID $C_CAT"; do
    set -- $_t
    _p="$1"; _u="$2"; _c="$3"
    if _ln=$(cand_line "$_p"); then
      IFS='|' read -r _p _u _c _s _v _uv <<EOF
$_ln
EOF
      TARGETS="$TARGETS $_p $_u $_c"
    else
      warn "WARN 默认目标 $_p 不在候选清单中(数据目录/eta.db 缺失), 跳过"
    fi
  done
  say "目标选择: 默认模式 (向后兼容 .mod + .coexist; 用 pkg=all 同步全部候选)"
else
  for _w in $PKG_REQ; do
    if [ "$_w" = "all" ]; then
      if [ -z "$CAND" ]; then warn "WARN pkg=all 但没有发现候选包"; fi
      printf '%s\n' "$CAND" | while IFS='|' read -r _p _u _c _s _v _uv; do
        [ -n "$_p" ] && printf '%s %s %s\n' "$_p" "$_u" "$_c"
      done
    elif _ln=$(cand_line "$_w"); then
      IFS='|' read -r _p _u _c _s _v _uv <<EOF
$_ln
EOF
      printf '%s %s %s\n' "$_p" "$_u" "$_c"
    else
      warn "WARN pkg=$_w 不是可同步候选(需以 $MAIN_PKG. 开头且存在 databases/eta.db), 跳过"
    fi
  done > /data/local/tmp/eta_sync_targets.tmp
  # 去重, 保持顺序
  _seen=" "
  while read -r _p _u _c; do
    [ -n "$_p" ] || continue
    case "$_seen" in *" $_p "*) continue;; esac
    _seen="$_seen$_p "
    TARGETS="$TARGETS $_p $_u $_c"
  done < /data/local/tmp/eta_sync_targets.tmp
  rm -f /data/local/tmp/eta_sync_targets.tmp
  say "目标选择: pkg=$PKG_REQ"
fi

say "源: $SRC_PKG | 源库: $SRC_DB"
_tf=""; set -- $TARGETS
while [ $# -ge 3 ]; do
  if [ "$1" = "$SRC_PKG" ]; then say "skip 目标=源 $1"; shift 3; continue; fi
  _tf="$_tf $1 $2 $3"; shift 3
done
TARGETS="$_tf"

say "选中目标包列表 (pkg uid cat):"
if [ -z "$(echo $TARGETS)" ]; then say "  (none)"; else
  set -- $TARGETS
  while [ $# -ge 3 ]; do say "  $1 | uid=$2 | cat=$3"; shift 3; done
fi

put(){ SRC="$1"; DST="$2"; UID_NUM="$3"; CAT="$4"
  $NS mkdir -p "$(dirname "$DST")"
  fix_app_dir "$(dirname "$DST")" "$UID_NUM" "$CAT"
  $NS rm -rf "$DST"
  $NS cp -a "$SRC" "$DST"; R=$?
  $NS chown -R "$UID_NUM:$UID_NUM" "$DST"; R2=$?
  $NS chcon -R "$(app_ctx "$(pkg_of_path "$DST")")" "$DST"; R3=$?
  say "put $(basename "$DST") -> $DST cp=$R chown=$R2 chcon=$R3"
  if [ "$R" -ne 0 ] || [ "$R2" -ne 0 ] || [ "$R3" -ne 0 ]; then
    say "put FAIL $DST cp=$R chown=$R2 chcon=$R3"; SYNC_RC=1
  fi
}
# v4: 把主库已添加模型配置 (model_providers + provider_models) upsert 到选中目标库
# 只 upsert 不删目标独有行; 列按名字求交集自适应; 表不存在则跳过
ms_intersect(){
  _is_tgt="$2"; _is_out=""
  for _is_c in $1; do
    case "$_is_tgt" in *" $_is_c "*) _is_out="$_is_out,$_is_c";; esac
  done
  printf '%s' "${_is_out#,}"
}
sync_models(){
  M_SRC="$SRC_DB"
  MS_TS=$(date +%Y%m%d_%H%M%S)
  MS_SRC_P=$($NS "$SQLITE3" "$M_SRC" 'PRAGMA table_info(model_providers);' 2>/dev/null | cut -d'|' -f2 | tr '\n' ' ')
  MS_SRC_M=$($NS "$SQLITE3" "$M_SRC" 'PRAGMA table_info(provider_models);' 2>/dev/null | cut -d'|' -f2 | tr '\n' ' ')
  MS_SRC_P=" $MS_SRC_P"; MS_SRC_M=" $MS_SRC_M"
  if [ "$(echo $MS_SRC_P | wc -w)" -eq 0 ] || [ "$(echo $MS_SRC_M | wc -w)" -eq 0 ]; then
    say "models src columns empty (P=[$MS_SRC_P] M=[$MS_SRC_M]) -> skip"
    return 1
  fi
  set -- $TARGETS
  while [ $# -ge 3 ]; do
    MPKG="$1"; MUID="$2"; MCAT="$3"; shift 3
    M_DST="/data/user/0/$MPKG/databases/eta.db"
    $NS test -f "$M_DST" || { say "models $MPKG db missing -> skip"; continue; }
    fix_app_dir "$(dirname "$M_DST")" "$MUID" "$MCAT"
    MS_BAK="/data/local/tmp/eta_sync_models_bak_${MPKG}_${MS_TS}.db"
    $NS am force-stop "$MPKG" >/dev/null 2>&1
    $NS "$SQLITE3" "$M_DST" ".backup '$MS_BAK'" >/dev/null 2>&1
    say "models backup $MPKG -> $MS_BAK rc=$?"
    MS_TP=$($NS "$SQLITE3" "$M_DST" 'PRAGMA table_info(model_providers);' 2>/dev/null | cut -d'|' -f2 | tr '\n' ' ')
    MS_TM=$($NS "$SQLITE3" "$M_DST" 'PRAGMA table_info(provider_models);' 2>/dev/null | cut -d'|' -f2 | tr '\n' ' ')
    if [ "$(echo $MS_TP | wc -w)" -eq 0 ] || [ "$(echo $MS_TM | wc -w)" -eq 0 ]; then
      say "models $MPKG 表缺失 (model_providers=[$MS_TP] provider_models=[$MS_TM]) -> skip"
      continue
    fi
    MS_PCOLS=$(ms_intersect "$MS_SRC_P" " $MS_TP ")
    MS_MCOLS=$(ms_intersect "$MS_SRC_M" " $MS_TM ")
    if [ -z "$MS_PCOLS" ] || [ -z "$MS_MCOLS" ]; then
      say "models $MPKG 列交集为空 -> skip"
      continue
    fi
    MS_BEFORE=$($NS "$SQLITE3" "$M_DST" "select 'model_providers',count(*) from model_providers union all select 'provider_models',count(*) from provider_models;" 2>/dev/null | tr '\n' ' ')
    MS_ATT="$M_SRC"
    MS_SQL="ATTACH '$MS_ATT' AS src; PRAGMA foreign_keys=OFF; BEGIN; INSERT OR REPLACE INTO model_providers ($MS_PCOLS) SELECT $MS_PCOLS FROM src.model_providers; INSERT OR REPLACE INTO provider_models ($MS_MCOLS) SELECT $MS_MCOLS FROM src.provider_models; COMMIT;"
    MS_OUT=$($NS "$SQLITE3" "$M_DST" "$MS_SQL" 2>&1); MS_RC=$?
    if [ "$MS_RC" -ne 0 ]; then
      case "$MS_OUT" in
        *locked*|*busy*)
          say "models $MPKG sqlite locked/busy rc=$MS_RC, force-stop + retry once"
          $NS am force-stop "$MPKG" >/dev/null 2>&1
          MS_OUT=$($NS "$SQLITE3" "$M_DST" "$MS_SQL" 2>&1); MS_RC=$?;;
        *"unable to open"*|*ATTACH*)
          say "models $MPKG ATTACH failed rc=$MS_RC, fallback to db copy"
          $NS cp "$M_SRC" /data/local/tmp/eta_sync_src.db
          MS_ATT=/data/local/tmp/eta_sync_src.db
          MS_SQL="ATTACH '$MS_ATT' AS src; PRAGMA foreign_keys=OFF; BEGIN; INSERT OR REPLACE INTO model_providers ($MS_PCOLS) SELECT $MS_PCOLS FROM src.model_providers; INSERT OR REPLACE INTO provider_models ($MS_MCOLS) SELECT $MS_MCOLS FROM src.provider_models; COMMIT;"
          MS_OUT=$($NS "$SQLITE3" "$M_DST" "$MS_SQL" 2>&1); MS_RC=$?;;
      esac
    fi
    if [ "$MS_RC" -ne 0 ]; then
      say "models $MPKG sqlite rc=$MS_RC raw: $MS_OUT"
    fi
    for MSUF in "" "-wal" "-shm"; do
      MF="${M_DST}${MSUF}"; $NS test -e "$MF" || continue
      $NS chown "$MUID:$MUID" "$MF"; $NS chcon "$(app_ctx "$MPKG")" "$MF"
    done
    MS_AFTER=$($NS "$SQLITE3" "$M_DST" "select 'model_providers',count(*) from model_providers union all select 'provider_models',count(*) from provider_models;" 2>/dev/null | tr '\n' ' ')
    say "models $MPKG before: $MS_BEFORE | after: $MS_AFTER | cols P=$(echo $MS_PCOLS | tr ',' ' ' | wc -w) M=$(echo $MS_MCOLS | tr ',' ' ' | wc -w) | rc=$MS_RC"
  done
}
if [ "$DO_SKILLS" = 1 ]; then
  rm -rf "$STAGE"; mkdir -p "$STAGE"
  $NS cp -a "$SRC_P/files/skills" "$STAGE/skills"
  set -- $TARGETS
  while [ $# -ge 3 ]; do
    put "$STAGE/skills" "/data/user/0/$1/files/skills" "$2" "$3"
    shift 3
  done
fi
if [ "$DO_MEMORY" = 1 ]; then
  rm -rf "$STAGE/memory"; mkdir -p "$STAGE/memory"
  for f in MEMORY.md eta_append.md eta_purge.md eta_triggers.txt; do
    _mf="$SRC_P/files/memory/$f"
    [ "$f" != MEMORY.md ] && _mf="$SRC_P/files/$f"
    if $NS test -f "$_mf"; then
      $NS cp -a "$_mf" "$STAGE/memory/$f"
    else
      say "WARN memory 源缺失: $_mf"
    fi
  done
  set -- $TARGETS
  while [ $# -ge 3 ]; do
    put "$STAGE/memory" "/data/user/0/$1/files/memory" "$2" "$3"
    shift 3
  done
fi
if [ "$DO_TERMINAL" = 1 ]; then
  set -- $TARGETS
  while [ $# -ge 3 ]; do
    D="/data/user/0/$1/files/terminal"
    if grep -q " $D " /proc/mounts; then say "SKIP terminal $D 仍被挂载"; shift 3; continue; fi
    $NS rm -rf "$D"
    $NS mkdir -p "$D/debian"
    say "terminal cp START $1 <- $SRC_P/files/terminal/debian/rootfs"
    $NS cp -a "$SRC_P/files/terminal/debian/rootfs" "$D/debian/rootfs"
    R=$?
    if [ "$R" -ne 0 ]; then say "terminal cp FAIL $1 rc=$R"; shift 3; continue; fi
    say "terminal cp $1 rc=$R"
    $NS chown -R root:root "$D"
    say "dev/null label before: $(ls -lZ /dev/null 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i ~ /^u:object_r:/) print $i}')"
    $NS find "$D" -path "$D/debian/rootfs/dev" -prune -o \( -type f -o -type d \) -exec chcon "$(app_ctx "$1")" {} +; R3=$?
    say "terminal OK $D"
    shift 3
  done
fi
if [ "$DO_MODELS" = 1 ]; then
  set -- $TARGETS
  while [ $# -ge 3 ]; do
    D="/data/user/0/$1/shared_prefs"
    $NS mkdir -p "$D"
    fix_app_dir "$D" "$2" "$3"
    for f in eta_model_picker_prefs.xml eta_enhancement_ui_history.xml; do
      [ -f "$SRC_P/shared_prefs/$f" ] || continue
      $NS cp -a "$SRC_P/shared_prefs/$f" "$D/$f"; R=$?
      $NS chown "$2:$2" "$D/$f"
      $NS chcon "$(app_ctx "$1")" "$D/$f"
      say "model $f -> $1 rc=$R"
    done
    shift 3
  done
  say "NOTE: agent_commander_model_id 未自动合并; eta_image_gen_secrets.xml / preferences_pb 不复制"
  sync_models
fi
if [ -n "$CHAT_IDS" ]; then
  CHAT_CLEAN=$(printf '%s' "$CHAT_IDS" | tr -cd 'A-Za-z0-9_,-')
  if [ -z "$CHAT_CLEAN" ] || [ "$CHAT_CLEAN" != "$CHAT_IDS" ]; then
    say "chat ids invalid: $CHAT_IDS"
    SYNC_RC=1
  else
    CHAT_IN=$(printf '%s' "$CHAT_CLEAN" | sed "s/,/','/g")
    CHAT_IN="'$CHAT_IN'"

    # 通用列交集/补默认值: 读源和目标 PRAGMA table_info(<table>),
    # 目标多出的 NOT NULL 无默认列按类型补合理默认, 源多出的列跳过。
    # 输出全局变量: TI_COLS/TI_SEL/TI_EXTRA/TI_MISSING/TI_DEFAULTS
    chat_table_info(){
      _ti_tbl="$1"; _ti_src="$2"; _ti_dst="$3"; _ti_prefix="${4:-}"
      $NS "$SQLITE3" "file:$_ti_src?mode=ro" "PRAGMA table_info($_ti_tbl);" > /data/local/tmp/eta_sync_src_ti.tmp 2>/dev/null
      $NS "$SQLITE3" "file:$_ti_dst?mode=ro" "PRAGMA table_info($_ti_tbl);" > /data/local/tmp/eta_sync_dst_ti.tmp 2>/dev/null
      TI_COLS=""; TI_SEL=""; TI_EXTRA=""; TI_MISSING=""; TI_DEFAULTS=""
      while IFS='|' read -r _cid _cname _ctype _cnotnull _cdflt _cpk; do
        [ -n "$_cname" ] || continue
        if grep -q "^[^|]*|$_cname|" /data/local/tmp/eta_sync_src_ti.tmp; then
          [ -n "$TI_COLS" ] && TI_COLS="$TI_COLS,"
          [ -n "$TI_SEL" ] && TI_SEL="$TI_SEL,"
          TI_COLS="$TI_COLS$_cname"
          TI_SEL="$TI_SEL${_ti_prefix}$_cname"
        else
          [ -n "$TI_MISSING" ] && TI_MISSING="$TI_MISSING "
          TI_MISSING="$TI_MISSING$_cname"
          if [ "$_cnotnull" = 1 ] && [ -z "$_cdflt" ] && [ "$_cpk" != 1 ]; then
            case "$_ctype" in
              *INT*) _def=0;;
              *REAL*|*FLOA*|*DOUB*) _def=0;;
              *BLOB*) _def="X''";;
              *) _def="''";;
            esac
            [ -n "$TI_COLS" ] && TI_COLS="$TI_COLS,"
            [ -n "$TI_SEL" ] && TI_SEL="$TI_SEL,"
            TI_COLS="$TI_COLS$_cname"
            TI_SEL="$TI_SEL$_def"
            [ -n "$TI_DEFAULTS" ] && TI_DEFAULTS="$TI_DEFAULTS "
            TI_DEFAULTS="$TI_DEFAULTS$_cname=$_def"
          fi
        fi
      done < /data/local/tmp/eta_sync_dst_ti.tmp
      while IFS='|' read -r _cid _cname _ctype _cnotnull _cdflt _cpk; do
        [ -n "$_cname" ] || continue
        grep -q "^[^|]*|$_cname|" /data/local/tmp/eta_sync_dst_ti.tmp || {
          [ -n "$TI_EXTRA" ] && TI_EXTRA="$TI_EXTRA "
          TI_EXTRA="$TI_EXTRA$_cname"
        }
      done < /data/local/tmp/eta_sync_src_ti.tmp
      rm -f /data/local/tmp/eta_sync_src_ti.tmp /data/local/tmp/eta_sync_dst_ti.tmp
      [ -n "$TI_COLS" ]
    }

    SRC_C_CNT=$($NS "$SQLITE3" "file:$SRC_DB?mode=ro" 'PRAGMA table_info(conversations);' 2>/dev/null | grep -c '|')
    SRC_P_CNT=$($NS "$SQLITE3" "file:$SRC_DB?mode=ro" 'PRAGMA table_info(conversation_messages);' 2>/dev/null | grep -c '|')
    SRC_A_CNT=$($NS "$SQLITE3" "file:$SRC_DB?mode=ro" 'PRAGMA table_info(agent_text_chunks);' 2>/dev/null | grep -c '|')
    SRC_PJ_CNT=$($NS "$SQLITE3" "file:$SRC_DB?mode=ro" 'SELECT COUNT(*) FROM projects;' 2>/dev/null | head -n 1)

    chat_apply(){ CPKG="$1"; CUID="$2"; CCAT="$3"; CATT="$6"
      CDST="/data/user/0/$CPKG/databases/eta.db"
      fix_app_dir "$(dirname "$CDST")" "$CUID" "$CCAT"

      chat_table_info conversations "$CATT" "$CDST" || { warn "WARN chat $CPKG conversations 列交集为空"; SYNC_RC=1; return 1; }
      CV_COLS="$TI_COLS"; CV_SEL="$TI_SEL"
      say "chat $CPKG conversations cols: src=$SRC_C_CNT dst=$($NS "$SQLITE3" "file:$CDST?mode=ro" 'PRAGMA table_info(conversations);' 2>/dev/null | grep -c '|') common=$(printf '%s' "$CV_COLS" | tr ',' '\n' | grep -c .) missing_in_dst=${TI_EXTRA:-none} extra_in_dst=${TI_MISSING:-none}${TI_DEFAULTS:+ defaults=($TI_DEFAULTS)}"

      chat_table_info conversation_messages "$CATT" "$CDST" || { warn "WARN chat $CPKG conversation_messages 列交集为空"; SYNC_RC=1; return 1; }
      CM_COLS="$TI_COLS"; CM_SEL="$TI_SEL"
      say "chat $CPKG conversation_messages cols: src=$SRC_P_CNT dst=$($NS "$SQLITE3" "file:$CDST?mode=ro" 'PRAGMA table_info(conversation_messages);' 2>/dev/null | grep -c '|') common=$(printf '%s' "$CM_COLS" | tr ',' '\n' | grep -c .) missing_in_dst=${TI_EXTRA:-none} extra_in_dst=${TI_MISSING:-none}${TI_DEFAULTS:+ defaults=($TI_DEFAULTS)}"

      chat_table_info agent_text_chunks "$CATT" "$CDST" "c." || { warn "WARN chat $CPKG agent_text_chunks 列交集为空"; SYNC_RC=1; return 1; }
      AC_COLS="$TI_COLS"; AC_SEL="$TI_SEL"
      say "chat $CPKG agent_text_chunks cols: src=$SRC_A_CNT dst=$($NS "$SQLITE3" "file:$CDST?mode=ro" 'PRAGMA table_info(agent_text_chunks);' 2>/dev/null | grep -c '|') common=$(printf '%s' "$AC_COLS" | tr ',' '\n' | grep -c .) missing_in_dst=${TI_EXTRA:-none} extra_in_dst=${TI_MISSING:-none}${TI_DEFAULTS:+ defaults=($TI_DEFAULTS)}"

      chat_table_info projects "$CATT" "$CDST" || { warn "WARN chat $CPKG projects 列交集为空, 跳过项目同步"; SYNC_RC=1; return 1; }
      PJ_COLS="$TI_COLS"; PJ_SEL="$TI_SEL"
      say "chat $CPKG projects cols: src=$SRC_PJ_CNT dst=$($NS "$SQLITE3" "file:$CDST?mode=ro" 'PRAGMA table_info(projects);' 2>/dev/null | grep -c '|') common=$(printf '%s' "$PJ_COLS" | tr ',' '\n' | grep -c .) missing_in_dst=${TI_EXTRA:-none} extra_in_dst=${TI_MISSING:-none}${TI_DEFAULTS:+ defaults=($TI_DEFAULTS)}"
      PJ_UPDATE_SQL=""
      if printf '%s,\n' "$CV_COLS" | grep -qx 'project_id'; then
        PJ_UPDATE_SQL="UPDATE conversations SET project_id = (SELECT src.conversations.project_id FROM src.conversations WHERE src.conversations.id = conversations.id) WHERE id IN ($CHAT_IN);"
      fi

      CSQL="ATTACH '$CATT' AS src; BEGIN; INSERT OR REPLACE INTO conversations ($CV_COLS) SELECT $CV_SEL FROM src.conversations WHERE id IN ($CHAT_IN); INSERT OR REPLACE INTO conversation_messages ($CM_COLS) SELECT $CM_SEL FROM src.conversation_messages WHERE conversation_id IN ($CHAT_IN); INSERT OR REPLACE INTO agent_text_chunks ($AC_COLS) SELECT $AC_SEL FROM src.agent_text_chunks c JOIN src.conversation_messages m ON m.id=c.owner_id AND c.owner_table='conversation_messages' WHERE m.conversation_id IN ($CHAT_IN); INSERT OR REPLACE INTO projects ($PJ_COLS) SELECT $PJ_SEL FROM src.projects; $PJ_UPDATE_SQL COMMIT;"
      $NS am force-stop "$CPKG" >/dev/null 2>&1
      COUT=$($NS "$SQLITE3" "$CDST" "$CSQL" 2>&1); CR=$?
      if [ "$CR" -ne 0 ]; then
        case "$COUT" in
          *locked*|*busy*)
            say "chat $CPKG sqlite locked rc=$CR, force-stop + retry once"
            $NS am force-stop "$CPKG" >/dev/null 2>&1
            COUT=$($NS "$SQLITE3" "$CDST" "$CSQL" 2>&1); CR=$?;;
          *"unable to open"*|*ATTACH*)
            say "chat $CPKG ATTACH failed rc=$CR, fallback to db copy"
            $NS cp "$SRC_DB" /data/local/tmp/eta_sync_src.db
            CATT=/data/local/tmp/eta_sync_src.db
            CSQL="ATTACH '$CATT' AS src; BEGIN; INSERT OR REPLACE INTO conversations ($CV_COLS) SELECT $CV_SEL FROM src.conversations WHERE id IN ($CHAT_IN); INSERT OR REPLACE INTO conversation_messages ($CM_COLS) SELECT $CM_SEL FROM src.conversation_messages WHERE conversation_id IN ($CHAT_IN); INSERT OR REPLACE INTO agent_text_chunks ($AC_COLS) SELECT $AC_SEL FROM src.agent_text_chunks c JOIN src.conversation_messages m ON m.id=c.owner_id AND c.owner_table='conversation_messages' WHERE m.conversation_id IN ($CHAT_IN); INSERT OR REPLACE INTO projects ($PJ_COLS) SELECT $PJ_SEL FROM src.projects; $PJ_UPDATE_SQL COMMIT;"
            COUT=$($NS "$SQLITE3" "$CDST" "$CSQL" 2>&1); CR=$?;;
        esac
      fi
      if [ "$CR" -ne 0 ]; then
        say "chat $CPKG sqlite rc=$CR raw: $COUT"
        say "chat $CPKG FAILED rc=$CR"
        SYNC_RC=1
      else
        say "chat $CPKG sqlite ok"
        say "chat $CPKG done ($CHAT_IN)"
      fi
      for CSUF in "" "-wal" "-shm"; do
        CF="${CDST}${CSUF}"; $NS test -e "$CF" || continue
        COUT=$($NS chown "$CUID:$CUID" "$CF" 2>&1); CR2=$?
        COUT2=$($NS chcon "$(app_ctx "$CPKG")" "$CF" 2>&1); CR3=$?
        if [ "$CR2" -ne 0 ] || [ "$CR3" -ne 0 ]; then
          say "chat $CPKG perm chown=$CR2 chcon=$CR3 raw=$COUT|$COUT2 on $CF"
          SYNC_RC=1
        fi
      done
    }
    set -- $TARGETS
    while [ $# -ge 3 ]; do
      chat_apply "$1" "$2" "$3" "" "" "$SRC_DB"
      shift 3
    done
  fi
fi
exit ${SYNC_RC:-0}
