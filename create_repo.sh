#!/bin/sh
# 一键在 GitHub 创建公开仓库 eta-sync 并推送本目录。
# 用法: GITHUB_USER=<user> GITHUB_TOKEN=<pat> sh create_repo.sh
# GITHUB_TOKEN 只需 repo 权限的 PAT；脚本不会把 token 打印到 stdout/stderr。
set -e

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_NAME="eta-sync"
REPO_DESC="Android 本地备份与同步工具 · Eta 数据同步"

if [ -z "$GITHUB_USER" ] || [ -z "$GITHUB_TOKEN" ]; then
    echo "用法: GITHUB_USER=<user> GITHUB_TOKEN=<pat> sh create_repo.sh" >&2
    exit 2
fi

TMP_JSON=$(mktemp /data/local/tmp/_eta_gh_repo.XXXXXX 2>/dev/null || mktemp "${TMPDIR:-/tmp}/_eta_gh_repo.XXXXXX")
TMP_ERR="${TMP_JSON}.err"
cleanup() { rm -f "$TMP_JSON" "$TMP_ERR"; }
trap cleanup EXIT INT TERM

PAYLOAD=$(REPO_NAME="$REPO_NAME" REPO_DESC="$REPO_DESC" python3 - <<'PY'
import json, os
print(json.dumps({
    "name": os.environ["REPO_NAME"],
    "description": os.environ["REPO_DESC"],
    "private": False,
    "auto_init": False,
}, ensure_ascii=False))
PY
)

HTTP_CODE=$(curl -sS -o "$TMP_JSON" -w '%{http_code}' -X POST \
    https://api.github.com/user/repos \
    -H "Authorization: token $GITHUB_TOKEN" \
    -H "Accept: application/vnd.github+json" \
    -d "$PAYLOAD" 2>"$TMP_ERR" || echo "000")
echo "GitHub API HTTP $HTTP_CODE"
sed "s|${GITHUB_TOKEN}|***|g" "$TMP_ERR" >&2 2>/dev/null || true

case "$HTTP_CODE" in
    2??) ;;
    *)
        echo "创建仓库失败，响应体:" >&2
        cat "$TMP_JSON" >&2 || true
        echo >&2
        exit 1
        ;;
esac

CLONE_URL=$(python3 - "$TMP_JSON" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
    d = json.load(f)
url = d.get("clone_url") or ""
if not url:
    sys.stderr.write("错误: 响应中没有 clone_url\n")
    sys.exit(1)
print(url)
PY
)
HTML_URL=$(python3 - "$TMP_JSON" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
    d = json.load(f)
url = d.get("html_url") or ""
if not url:
    sys.stderr.write("错误: 响应中没有 html_url\n")
    sys.exit(1)
print(url)
PY
)

echo "仓库已创建: $HTML_URL"

# 推送地址中带入 token，仅用于本次 push
PUSH_URL="https://${GITHUB_USER}:${GITHUB_TOKEN}@github.com/${GITHUB_USER}/${REPO_NAME}.git"

cd "$REPO_ROOT"
if [ ! -d .git ]; then
    git init -q
fi
git add -A
if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
    git -c user.name="$GITHUB_USER" -c user.email="${GITHUB_USER}@users.noreply.github.com" \
        commit -q -m "Initial release: Eta 同步 v2.0"
fi
git branch -M main
if git remote get-url origin >/dev/null 2>&1; then
    git remote set-url origin "$PUSH_URL"
else
    git remote add origin "$PUSH_URL"
fi

set +e
GIT_TERMINAL_PROMPT=0 git push -u origin main 2> "$TMP_ERR"
PUSH_RC=$?
set -e
if [ "$PUSH_RC" -ne 0 ]; then
    sed "s|${GITHUB_TOKEN}|***|g" "$TMP_ERR" >&2 || true
    git remote set-url origin "$HTML_URL" >/dev/null 2>&1 || true
    echo "错误: git push 失败 (rc=$PUSH_RC)" >&2
    exit "$PUSH_RC"
fi
sed "s|${GITHUB_TOKEN}|***|g" "$TMP_ERR" 2>/dev/null || true

# 清掉带 token 的远程 URL，恢复为普通 https 地址
git remote set-url origin "$HTML_URL"
git remote -v

echo "写入 REPO_URL 并重建 App..."
sh "$REPO_ROOT/tools/set_repo_url.sh" "$HTML_URL"

echo "完成: $HTML_URL"
