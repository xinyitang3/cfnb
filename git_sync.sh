#!/bin/bash
# git_sync.sh
# 功能：将当前目录下的 ip.txt 文件同步推送到 GitHub 仓库的指定分支
# 使用场景：配合 Cloudflare IP 优选工具，自动同步优选结果到远程仓库
#
# ⚠️ 安全提醒：使用前请将下方的 github_token 替换为你自己的 GitHub Personal Access Token
#    切勿将真实令牌提交到公开仓库！

# ==================== GitHub 认证信息（请修改为你的信息） ====================
# 个人访问令牌（Personal Access Token），用于身份验证
github_token="your_github_personal_access_token_here"
# GitHub 用户名
github_username="your_github_username"
# 仓库名称
repo_name="your_repo_name"
# 目标分支
branch="your_branch"

# ==================== 切换到脚本所在目录 ====================
cd "$(dirname "$0")" || exit 1

if [ -t 1 ]; then
    git_q() { git "$@"; }
else
    git_q() { git "$@" 2>/dev/null; }
fi

if [ -d .git/rebase-merge ]; then
    git_q rebase --abort
fi

# ==================== 暂存并提交 ip.txt ====================
git_q add ip.txt
commit_msg="Update ip.txt on $(date '+%Y-%m-%d %H:%M:%S')"
git_q commit -m "$commit_msg"

# ==================== 拉取远程最新更新（仅冲突时保留本地 ip.txt） ====================
git_q pull --rebase origin "$branch"
rebase_attempts=0
while [ "$rebase_attempts" -lt 3 ]; do
    conflicts=$(git_q diff --name-only --diff-filter=U)
    if [ -z "$conflicts" ]; then
        break
    fi
    git_q checkout --theirs ip.txt
    git_q add ip.txt
    GIT_EDITOR=true git_q rebase --continue
    rebase_attempts=$((rebase_attempts + 1))
done

# ==================== 推送到 GitHub ====================
git_q push origin "$branch"
if [ $? -ne 0 ]; then
    echo "推送失败，请检查上面的错误信息"
    exit 1
fi

echo "ip.txt 已推送到 GitHub"