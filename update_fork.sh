#!/bin/bash
# ======================================================
# 一键同步 fork 并安全合并令牌（Linux 修复版）
# ======================================================
set -e

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
cd "$(dirname "$0")"

echo -e "${CYAN}========================================"
echo -e " Fork 仓库一键更新（令牌安全合并）"
echo -e "========================================${NC}"

# 检查 python3
if ! command -v python3 &> /dev/null; then
    echo -e "${RED}错误：未检测到 python3，请先安装 Python 3${NC}"
    exit 1
fi

BACKUP_DIR="$HOME/cfnb_token_backup_$(date +%Y%m%d_%H%M%S)"
echo -e "${YELLOW}[1/6] 备份当前令牌文件到 $BACKUP_DIR${NC}"
mkdir -p "$BACKUP_DIR"
for f in config.json git_sync.ps1 git_sync.sh ip.txt; do
    if [ -f "$f" ]; then
        cp -f "$f" "$BACKUP_DIR/$f"
        echo -e "${GREEN}  已备份 $f${NC}"
    fi
done

# 从备份的 git_sync.sh 中提取 GitHub 信息
if [ ! -f "$BACKUP_DIR/git_sync.sh" ]; then
    echo -e "${RED}错误：未找到 git_sync.sh，请先填写令牌${NC}"
    exit 1
fi

echo -e "${YELLOW}正在从 git_sync.sh 提取令牌...${NC}"
TMP_PY=$(mktemp /tmp/cfnb_extract.XXXX.py)
cat > "$TMP_PY" << 'PYEOF'
import re, sys
file_path = sys.argv[1]
with open(file_path, encoding='utf-8') as f:
    text = f.read()
token = re.search(r'github_token="(.+?)"', text)
user  = re.search(r'github_username="(.+?)"', text)
repo  = re.search(r'repo_name="(.+?)"', text)
branch= re.search(r'branch="(.+?)"', text)
print(token.group(1) if token else '')
print(user.group(1) if user else '')
print(repo.group(1) if repo else '')
print(branch.group(1) if branch else '')
PYEOF

mapfile -t INFO < <(python3 "$TMP_PY" "$BACKUP_DIR/git_sync.sh")
rm -f "$TMP_PY"
TOKEN="${INFO[0]:-}"
USERNAME="${INFO[1]:-}"
REPO="${INFO[2]:-}"
BRANCH="${INFO[3]:-}"

if [ -z "$TOKEN" ] || [ "$TOKEN" = "your_github_personal_access_token_here" ]; then
    echo -e "${RED}错误：git_sync.sh 中的 GitHub Token 仍是占位符，请先填写真实令牌${NC}"
    exit 1
fi

# 分支占位符自动探测
if [ -z "$BRANCH" ] || [ "$BRANCH" = "your_branch" ]; then
    echo -e "${YELLOW}分支名为占位符，尝试自动探测...${NC}"
    git remote set-url origin "https://${TOKEN}@github.com/${USERNAME}/${REPO}.git" 2>/dev/null || true
    BRANCH=$(git remote show origin | grep "HEAD branch" | cut -d " " -f5)
    if [ -z "$BRANCH" ]; then
        echo -e "${RED}无法自动探测，请手动在 git_sync.sh 中设置 branch=\"main\"${NC}"
        exit 1
    fi
    echo -e "${GREEN}已探测到默认分支：$BRANCH${NC}"
fi

echo -e "${YELLOW}[2/6] 设置免认证远程地址${NC}"
git remote set-url origin "https://${TOKEN}@github.com/${USERNAME}/${REPO}.git"

echo -e "${YELLOW}[3/6] 拉取远程并强制对齐${NC}"
git fetch origin "$BRANCH"
git reset --hard "origin/$BRANCH"

echo -e "${YELLOW}[4/6] 注入令牌到 config.json${NC}"
if [ -f "$BACKUP_DIR/config.json" ]; then
    TMP_MERGE=$(mktemp /tmp/cfnb_merge.XXXX.py)
    cat > "$TMP_MERGE" << 'PYEOF'
import json, sys
backup_file = sys.argv[1]
current_file = 'config.json'
with open(backup_file, 'r', encoding='utf-8') as f:
    backup = json.load(f)
with open(current_file, 'r', encoding='utf-8') as f:
    current = json.load(f)
token_fields = [
    "WXPUSHER_APP_TOKEN", "WXPUSHER_UIDS",
    "CF_API_TOKEN", "CF_ZONE_ID", "CF_DNS_RECORD_NAME"
]
for key in token_fields:
    if key in backup and key in current:
        current[key] = backup[key]
with open(current_file, 'w', encoding='utf-8') as f:
    json.dump(current, f, indent=4, ensure_ascii=False)
print("config.json 令牌注入完成")
PYEOF
    python3 "$TMP_MERGE" "$BACKUP_DIR/config.json"
    rm -f "$TMP_MERGE"
else
    echo -e "${YELLOW}未找到 config.json 备份，跳过${NC}"
fi

echo -e "${YELLOW}[5/6] 更新 git_sync.ps1 和 git_sync.sh${NC}"
TMP_SYNC=$(mktemp /tmp/cfnb_sync.XXXX.py)
cat > "$TMP_SYNC" << 'PYEOF'
import re, sys

token = sys.argv[1]
username = sys.argv[2]
repo = sys.argv[3]
branch = sys.argv[4]

def update_file(filename, pattern_map):
    try:
        with open(filename, encoding='utf-8') as f:
            text = f.read()
    except FileNotFoundError:
        return
    for pattern, replacement in pattern_map.items():
        text = re.sub(pattern, replacement, text)
    with open(filename, 'w', encoding='utf-8') as f:
        f.write(text)
    print(f'{filename} 已更新')

ps_patterns = {
    r'\$github_token\s*=\s*".*?"': f'$github_token = "{token}"',
    r'\$github_username\s*=\s*".*?"': f'$github_username = "{username}"',
    r'\$repo_name\s*=\s*".*?"': f'$repo_name = "{repo}"',
    r'\$branch\s*=\s*".*?"': f'$branch = "{branch}"',
}
update_file('git_sync.ps1', ps_patterns)

sh_patterns = {
    r'github_token=".*?"': f'github_token="{token}"',
    r'github_username=".*?"': f'github_username="{username}"',
    r'repo_name=".*?"': f'repo_name="{repo}"',
    r'branch=".*?"': f'branch="{branch}"',
}
update_file('git_sync.sh', sh_patterns)
PYEOF
python3 "$TMP_SYNC" "$TOKEN" "$USERNAME" "$REPO" "$BRANCH"
rm -f "$TMP_SYNC"

echo -e "${YELLOW}[6/6] 恢复 ip.txt${NC}"
if [ -f "$BACKUP_DIR/ip.txt" ]; then
    cp -f "$BACKUP_DIR/ip.txt" ip.txt
    echo -e "${GREEN}ip.txt 已恢复${NC}"
fi

echo -e "${CYAN}========================================"
echo -e "${GREEN} ✅ 一键更新完成！${NC}"
echo -e "${CYAN}========================================${NC}"
echo -e "备份保留在：$BACKUP_DIR"
echo -e "可运行 python3 main.py 测试"