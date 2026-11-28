# git_sync.ps1
# 功能：将当前目录下的 ip.txt 文件同步推送到 GitHub 仓库的指定分支
# 使用场景：配合 Cloudflare IP 优选工具，自动同步优选结果到远程仓库
#
# ⚠️ 安全提醒：使用前请将下方的 $github_token 替换为你自己的 GitHub Personal Access Token
#    切勿将真实令牌提交到公开仓库！

# ==================== GitHub 认证信息（请修改为你的信息） ====================
# 个人访问令牌（Personal Access Token），用于身份验证
$github_token = "your_github_personal_access_token_here"
# GitHub 用户名
$github_username = "your_github_username"
# 仓库名称
$repo_name = "your_repo_name"
# 目标分支
$branch = "your_branch"

# ==================== 切换到脚本所在目录 ====================
Set-Location $PSScriptRoot

function Run-Git {
    if ([Console]::IsOutputRedirected) {
        & git @args 2>$null
    } else {
        & git @args
    }
}

if (Test-Path .git\rebase-merge) {
    Run-Git rebase --abort
}

# ==================== 暂存并提交 ip.txt ====================
Run-Git add ip.txt
$commit_msg = "Update ip.txt on $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Run-Git commit -m $commit_msg

# ==================== 拉取远程最新更新（仅冲突时保留本地 ip.txt） ====================
Run-Git pull --rebase origin $branch
$rebaseAttempts = 0
while ($LASTEXITCODE -ne 0 -and $rebaseAttempts -lt 3) {
    $conflicts = Run-Git diff --name-only --diff-filter=U
    if (-not $conflicts) {
        break
    }
    Run-Git checkout --theirs ip.txt
    Run-Git add ip.txt
    Run-Git commit --no-edit
    Run-Git rebase --continue
    $rebaseAttempts++
}

# ==================== 推送到 GitHub ====================
Run-Git push origin $branch
if ($LASTEXITCODE -ne 0) {
    Write-Host "推送失败，请检查上面的错误信息"
    exit 1
}

Write-Host "ip.txt 已推送到 GitHub"