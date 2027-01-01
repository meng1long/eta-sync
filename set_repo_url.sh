#!/bin/sh
# 用法: sh tools/set_repo_url.sh <repo_url>
# 把 repo_url 写入 MainActivity.java 的 REPO_URL 常量，同步回本地源工程并重建 App。
set -e

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

if [ $# -lt 1 ] || [ -z "$1" ]; then
    echo "用法: sh tools/set_repo_url.sh <repo_url>" >&2
    echo "示例: sh tools/set_repo_url.sh https://github.com/<GITHUB_USER>/eta-sync" >&2
    exit 2
fi

URL="$1"
case "$URL" in
    https://github.com/*) ;;
    *)
        echo "错误: URL 必须以 https://github.com/ 开头: $URL" >&2
        exit 2
        ;;
esac
case "$URL" in
    *" "*|*"'"*|*'"'*|*'\'*|*'&'*)
        echo "错误: URL 中包含非法字符（空格/引号/反斜杠/&）: $URL" >&2
        exit 2
        ;;
esac

PKG_REL="app/src/io/github/etasync/MainActivity.java"
REPO_JAVA="$REPO_ROOT/$PKG_REL"
WORK_JAVA="/workspace/eta_sync_app/src/io/github/etasync/MainActivity.java"
BUILD_SH="/workspace/build_eta_sync.sh"

[ -f "$REPO_JAVA" ] || { echo "错误: 找不到 $REPO_JAVA" >&2; exit 1; }

patch_java() {
    _file="$1"
    python3 - "$_file" "$URL" <<'PY'
import re, sys
path, url = sys.argv[1], sys.argv[2]
with open(path, 'r', encoding='utf-8') as f:
    src = f.read()
pat = re.compile(r'^([ \t]*private[ \t]+static[ \t]+final[ \t]+String[ \t]+REPO_URL[ \t]*=[ \t]*)"[^"]*"([ \t]*;)', re.M)
if not pat.search(src):
    sys.stderr.write("错误: 未在 %s 中找到 `private static final String REPO_URL = \"\";` 行\n" % path)
    sys.exit(1)
new_src, n = pat.subn(lambda m: '%s"%s"%s' % (m.group(1), url, m.group(2)), src, count=1)
if n != 1:
    sys.stderr.write("错误: 替换失败\n")
    sys.exit(1)
with open(path, 'w', encoding='utf-8') as f:
    f.write(new_src)
print("已更新 REPO_URL -> %s (%s)" % (url, path))
PY
}

patch_java "$REPO_JAVA"

if [ -f "$WORK_JAVA" ] && [ "$WORK_JAVA" != "$REPO_JAVA" ]; then
    patch_java "$WORK_JAVA"
else
    echo "提示: 未找到本地源工程 $WORK_JAVA，跳过同步"
fi

grep -n 'REPO_URL = ' "$REPO_JAVA"

if [ -f "$BUILD_SH" ]; then
    echo "重建 App: sh $BUILD_SH"
    sh "$BUILD_SH"
else
    echo "提示: 未找到构建脚本 $BUILD_SH，跳过重建（请手动执行 sh build_eta_sync.sh）"
fi
