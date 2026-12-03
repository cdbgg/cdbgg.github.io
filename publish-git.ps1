<#
.SYNOPSIS
    发布博客（命令行版）：本地构建校验 → git add/commit → push。

    行为约定（给调用它的程序看）：
      - 成功：最后一行输出 "PUSHED <数量>"
      - 没有需要发布的改动：输出一行 "NOTHING"（正常结束）
      - 出错：抛异常，调用方决定怎么显示
#>
[CmdletBinding()]
param(
    [string]$Message = '',
    # 跳过本地构建校验（仅测试用；正常发布不要加）
    [switch]$SkipBuild
)

# 故意不设 $ErrorActionPreference='Stop'：
# PowerShell 5.1 会把 git 打在 stderr 上的无害警告（比如 LF 换行提示）
# 当成错误记录，设了 Stop 会直接中断脚本。
$site = $PSScriptRoot

$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) { throw '找不到 git。请确认 Git 已安装。' }

# git 不读 Windows 的系统代理，浏览器读。所以常见现象是：
# 浏览器能打开 GitHub，git 却一路超时连不上。这里把系统代理转给 git。
function Get-SystemProxy {
    try {
        $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
        $s = Get-ItemProperty -Path $k -ErrorAction Stop
        if ($s.ProxyEnable -ne 1 -or -not $s.ProxyServer) { return '' }
        $v = [string]$s.ProxyServer
        # 有些软件写成 "http=127.0.0.1:1234;https=127.0.0.1:1234" 这种形式
        if ($v -match '=') {
            foreach ($part in ($v -split ';')) {
                if ($part -match '^\s*https?\s*=\s*(.+?)\s*$') { $v = $Matches[1]; break }
            }
        }
        if ($v -notmatch '://') { $v = 'http://' + $v }
        return $v
    } catch { return '' }
}

Push-Location $site
try {
    # 1) 本地构建校验：把“写坏的格式”挡在推送之前
    if (-not $SkipBuild) {
        $hexoCmd = Join-Path $site 'node_modules\.bin\hexo.cmd'
        if (-not (Test-Path -LiteralPath $hexoCmd)) {
            throw "node_modules 不完整（找不到 node_modules\.bin\hexo.cmd）。`n在 myblog 目录里执行一次 npm install 后再发布。"
        }
        Write-Host '正在本地构建校验（hexo generate）……'
        # 必须先把整条命令拼成一个变量再交给 cmd：直接写 cmd /c '...' + $x + '...'
        # 会被 PowerShell 拆成多个参数，'+' 被当成命令去执行。
        $buildLine = '"' + $hexoCmd + '" generate 2>&1'
        $buildOut = cmd /c $buildLine
        if ($LASTEXITCODE -ne 0) {
            $tail = ($buildOut | Select-Object -Last 12) -join "`n"
            throw ('本地构建失败，已停止发布：' + "`n" + $tail)
        }
        Write-Host '构建通过。'
    }

    # 2) 收集改动并提交；没有新改动时提交会失败，没关系。
    #    stderr 一律丢弃，只信退出码（原因见文件头注释）。
    [void](& git add -A 2>$null)
    if ([string]::IsNullOrWhiteSpace($Message)) {
        $Message = 'post: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm')
    }
    [void](& git commit -m $Message 2>$null)

    # 3) 本地领先远端的提交数（不依赖有没有配置 upstream）
    $ahead = 0
    $out = & git rev-list --count HEAD --not --remotes 2>$null
    if ($LASTEXITCODE -eq 0) { [void][int]::TryParse(([string]$out).Trim(), [ref]$ahead) }

    if ($ahead -le 0) {
        Write-Output 'NOTHING'
        return
    }

    # 4) 推送。经 cmd 合并 stderr：既拿到错误细节，又不污染 PowerShell 的错误流
    Write-Host ("正在推送 $ahead 个提交……")
    $proxy = Get-SystemProxy
    if ($proxy) {
        Write-Host ("（走系统代理 " + $proxy + "）")
        $pushOut = cmd /c ('git -c http.proxy=' + $proxy + ' push 2>&1')
    } else {
        $pushOut = cmd /c 'git push 2>&1'
    }
    if ($LASTEXITCODE -ne 0) {
        $tail = ($pushOut | Select-Object -Last 8) -join "`n"
        $hint = "`n`n内容已经安全保存在本地，网络恢复后直接重新发布即可。"
        if ($proxy) {
            $hint += "`n如果报的是 connection timeout，先确认代理软件还开着（脚本读到的系统代理是 $proxy）。"
        } else {
            $hint += "`n如果报的是 connection timeout：浏览器可能正在用代理，而 git 不读系统代理。请先打开代理软件再点一次发布。"
        }
        throw ('推送失败：' + "`n" + $tail + $hint)
    }
    Write-Host ('已推送 ' + $ahead + ' 个提交')
    Write-Output ('PUSHED ' + $ahead)
} finally {
    Pop-Location
}
