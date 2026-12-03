<#
.SYNOPSIS
    发布博客：本地构建校验 → git add/commit → push。

    一般由「发布博客.cmd」双击调用，或在 VS Code 里跑「发布」任务。
    出错时用红字说明并以退出码 1 结束，不再抛异常（避免一屏堆栈信息盖住真正的原因）。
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

Write-Host ''
Write-Host '=== 发布博客 ===' -ForegroundColor Cyan
Write-Host ''

$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) {
    Write-Host '找不到 git。请确认 Git 已安装。' -ForegroundColor Red
    exit 1
}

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
            Write-Host 'node_modules 不完整（找不到 node_modules\.bin\hexo.cmd）。' -ForegroundColor Red
            Write-Host '在 myblog 目录里执行一次 npm install 后再发布。' -ForegroundColor Red
            exit 1
        }
        Write-Host '1/3  正在本地构建校验（hexo generate）……'
        # 必须先把整条命令拼成一个变量再交给 cmd：直接写 cmd /c '...' + $x + '...'
        # 会被 PowerShell 拆成多个参数，'+' 被当成命令去执行。
        $buildLine = '"' + $hexoCmd + '" generate 2>&1'
        $buildOut = cmd /c $buildLine
        if ($LASTEXITCODE -ne 0) {
            Write-Host ''
            Write-Host '本地构建失败，已停止发布。报错如下：' -ForegroundColor Red
            ($buildOut | Select-Object -Last 12) | ForEach-Object { Write-Host ('  ' + $_) -ForegroundColor Red }
            exit 1
        }
        Write-Host '     构建通过。' -ForegroundColor DarkGray
    }

    # 2) 收集改动并提交；没有新改动时提交会失败，没关系。
    #    stderr 一律丢弃，只信退出码（原因见文件头注释）。
    Write-Host '2/3  正在提交本地改动……'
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
        Write-Host ''
        Write-Host '没有需要发布的改动：本地内容和 GitHub 上完全一致。' -ForegroundColor Yellow
        exit 0
    }

    # 4) 推送：依次尝试「系统代理(HTTP) → 系统代理(SOCKS5) → 直连」。
    #    国内常见的三种坑：git 不读系统代理；代理端口其实是 SOCKS；
    #    代理软件根本没在跑（但系统代理设置还留着）。
    Write-Host ("3/3  正在推送 $ahead 个提交……")
    $env:GIT_TERMINAL_PROMPT = '0'   # 需要输密码时直接报错，不要静默卡住
    $proxy = Get-SystemProxy
    $routes = @()
    if ($proxy) {
        $hostPort = ($proxy -replace '^[a-zA-Z0-9]+://', '')
        $alive = $false
        try {
            $hp = $hostPort.Split(':')
            if ($hp.Count -eq 2) {
                $alive = [bool](Test-NetConnection -ComputerName $hp[0] -Port ([int]$hp[1]) -InformationLevel Quiet -WarningAction SilentlyContinue)
            }
        } catch { }
        if ($alive) {
            $routes += [pscustomobject]@{ Name = ('系统代理（HTTP ' + $hostPort + '）'); Arg = $proxy }
            $routes += [pscustomobject]@{ Name = ('系统代理（SOCKS5 ' + $hostPort + '）'); Arg = ('socks5h://' + $hostPort) }
        } else {
            Write-Host ("     系统代理 " + $proxy + " 现在没有程序在监听，跳过") -ForegroundColor DarkGray
        }
    }
    $routes += [pscustomobject]@{ Name = '直连'; Arg = '' }

    $log = @()
    $pushed = $false
    $used = ''
    $authFailed = $false
    foreach ($r in $routes) {
        Write-Host ('     尝试：' + $r.Name) -ForegroundColor DarkGray
        # http.version=HTTP/1.1：代理转发 HTTP/2 时经常直接掐断连接，
        #   典型报错就是 "Recv failure: Connection was reset"。
        # http.postBuffer：老问题的保险，避免大包被中断。
        $opts = '-c http.version=HTTP/1.1 -c http.postBuffer=524288000 -c http.lowSpeedLimit=1 -c http.lowSpeedTime=20'
        if ($r.Arg) { $opts = '-c http.proxy=' + $r.Arg + ' ' + $opts }
        $pushLine = 'git ' + $opts + ' push 2>&1'

        $pushOut = cmd /c $pushLine
        if ($LASTEXITCODE -eq 0) { $pushed = $true; $used = $r.Name; break }

        $text = (($pushOut | Where-Object { $_ }) -join "`n")

        # 远端有本地没有的提交（non-fast-forward）：先同步再推一次。
        # 这种情况说明网络是通的，只是两边的历史不一致。
        if ($text -match 'non-fast-forward|\[rejected\]|fetch first') {
            Write-Host '     远端有本地没有的提交，先同步再推送……' -ForegroundColor Yellow
            $pullOut = cmd /c ('git ' + $opts + ' pull --rebase 2>&1')
            if ($LASTEXITCODE -ne 0) {
                Write-Host ''
                Write-Host '远端有更新的内容，自动同步失败（可能是文件冲突）。报错如下：' -ForegroundColor Red
                ($pullOut | Where-Object { $_ } | Select-Object -Last 6) | ForEach-Object { Write-Host ('  ' + $_) -ForegroundColor Red }
                Write-Host '本地内容完好，把上面这段发给作者处理。' -ForegroundColor Red
                exit 1
            }
            $pushOut = cmd /c $pushLine
            if ($LASTEXITCODE -eq 0) {
                $pushed = $true
                $used = $r.Name + '，已先同步远端'
                break
            }
            $text = (($pushOut | Where-Object { $_ }) -join "`n")
        }

        if ($text -match 'Authentication failed|could not read Username|Permission denied|\b403\b') {
            $authFailed = $true
        }

        $snippet = (($pushOut | Where-Object { $_ }) | Select-Object -Last 2) -join ' '
        $log += ('  · ' + $r.Name + ' 失败：' + $snippet)
    }

    if (-not $pushed) {
        Write-Host ''
        Write-Host '推送失败，下面几种方式都试过了：' -ForegroundColor Red
        $log | ForEach-Object { Write-Host $_ -ForegroundColor Red }
        Write-Host ''
        Write-Host '内容已经安全保存在本地，不会丢。' -ForegroundColor Yellow
        if ($authFailed) {
            Write-Host '其中一次提示认证失败：GitHub 早已不接受账号密码，' -ForegroundColor Yellow
            Write-Host '需要在「控制面板 → 凭据管理器 → Windows 凭据」里更新 git:https://github.com 的令牌。' -ForegroundColor Yellow
        } else {
            Write-Host '若报的是 connection timeout / reset：确认代理软件开着，浏览器能打开 https://github.com 再试。' -ForegroundColor Yellow
        }
        exit 1
    }

    Write-Host ''
    Write-Host ('发布完成（通道：' + $used + '）') -ForegroundColor Green
    Write-Host '约一分钟后刷新 https://cdbgg.github.io 查看。' -ForegroundColor Green
    exit 0
} finally {
    Pop-Location
}
