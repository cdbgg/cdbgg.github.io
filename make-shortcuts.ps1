# 重新生成桌面上的两个图标。
# 图标被误删、或者博客文件夹搬家之后，双击同目录的「重建桌面图标.cmd」即可。

$site = $PSScriptRoot
$desktop = [Environment]::GetFolderPath('Desktop')

$targets = @(
    @{ Name = '新建博客文章.lnk'; Script = 'new-post.ps1'; Icon = "$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe"; Desc = '写一篇新的博客文章' },
    @{ Name = '发布博客.lnk';     Script = 'publish.ps1';  Icon = 'C:\Program Files\Git\mingw64\share\git\git-for-windows.ico'; Desc = '提交并推送到 GitHub' }
)

$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$ws = New-Object -ComObject WScript.Shell

foreach ($t in $targets) {
    if (-not (Test-Path (Join-Path $site $t.Script))) {
        Write-Host ("跳过 " + $t.Name + "：找不到 " + $t.Script)
        continue
    }
    $path = Join-Path $desktop $t.Name
    $lnk = $ws.CreateShortcut($path)
    $lnk.TargetPath = $psExe
    $lnk.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $site $t.Script) + '"'
    $lnk.WorkingDirectory = $site
    $lnk.Description = $t.Desc
    if ($t.Icon -and (Test-Path $t.Icon)) { $lnk.IconLocation = $t.Icon + ',0' }
    $lnk.Save()
    Write-Host ("已创建 " + $path)
}

Write-Host ''
Write-Host '完成。桌面上应该能看到「新建博客文章」和「发布博客」两个图标。'
