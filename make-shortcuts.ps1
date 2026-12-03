# 重新生成桌面上的图标。图标被误删、或者博客文件夹搬家之后，
# 双击同目录的「重建桌面图标.cmd」即可。

$site = $PSScriptRoot
$desktop = [Environment]::GetFolderPath('Desktop')

$targets = @(
    @{ Name = '新建博客文章.lnk'; Script = 'new-post.ps1'; Icon = "$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe"; Desc = '写一篇新的博客文章' },
    @{ Name = '发布博客.lnk'; Cmd = '发布博客.cmd'; Icon = 'C:\Program Files\Git\mingw64\share\git\git-for-windows.ico'; Desc = '构建校验后提交并推送到 GitHub' },
    @{ Name = '查看构建状态.lnk'; Url = 'https://github.com/cdbgg/cdbgg.github.io/actions'; Desc = '打开 GitHub Actions 看构建结果' }
)

$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$ws = New-Object -ComObject WScript.Shell

foreach ($t in $targets) {
    $path = Join-Path $desktop $t.Name
    $lnk = $ws.CreateShortcut($path)

    if ($t.Script) {
        # PowerShell 脚本：隐藏终端窗口，自己弹界面
        $target = Join-Path $site $t.Script
        if (-not (Test-Path $target)) {
            Write-Host ("跳过 " + $t.Name + "：找不到 " + $t.Script)
            continue
        }
        $lnk.TargetPath = $psExe
        $lnk.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $target + '"'
        $lnk.WorkingDirectory = $site
    }
    elseif ($t.Cmd) {
        # 批处理：直接运行，会开一个显示输出的命令窗口
        $target = Join-Path $site $t.Cmd
        if (-not (Test-Path $target)) {
            Write-Host ("跳过 " + $t.Name + "：找不到 " + $t.Cmd)
            continue
        }
        $lnk.TargetPath = $target
        $lnk.WorkingDirectory = $site
    }
    else {
        # 纯网址：用默认浏览器打开
        $lnk.TargetPath = $t.Url
    }

    if ($t.Icon -and (Test-Path $t.Icon)) { $lnk.IconLocation = $t.Icon + ',0' }
    $lnk.Description = $t.Desc
    $lnk.Save()
    Write-Host ("已创建 " + $path)
}

Write-Host ''
Write-Host '完成。桌面上应该有「新建博客文章」「发布博客」「查看构建状态」三个图标。'
