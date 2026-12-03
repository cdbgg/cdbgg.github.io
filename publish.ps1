# 双击桌面图标后弹出的“发布博客”窗口。
# 把当前所有改动提交并推送到 GitHub，剩下的事交给 GitHub Actions。
param(
    [switch]$SelfTest
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# 没有可见窗口时，如果 git 要求输入密码会永久卡住；直接让它报错
$env:GIT_TERMINAL_PROMPT = '0'

$site = $PSScriptRoot
$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) {
    [void][System.Windows.Forms.MessageBox]::Show('找不到 git。请确认 Git 已经安装。', '配置不对', 'OK', 'Error')
    exit 1
}

$form = New-Object System.Windows.Forms.Form
$form.Text = '发布博客'
$form.ClientSize = New-Object System.Drawing.Size(430, 210)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.TopMost = $true
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

$lbl = New-Object System.Windows.Forms.Label
$lbl.Text = '提交说明'
$lbl.Location = New-Object System.Drawing.Point(20, 18)
$lbl.Size = New-Object System.Drawing.Size(380, 20)
$form.Controls.Add($lbl)

$tbMsg = New-Object System.Windows.Forms.TextBox
$tbMsg.Location = New-Object System.Drawing.Point(20, 40)
$tbMsg.Size = New-Object System.Drawing.Size(390, 25)
$tbMsg.Text = 'post: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm')
$form.Controls.Add($tbMsg)

$tip = New-Object System.Windows.Forms.Label
$tip.Text = "会把所有改动提交并推送到 GitHub，约一分钟后线上更新。"
$tip.ForeColor = [System.Drawing.Color]::Gray
$tip.Location = New-Object System.Drawing.Point(20, 76)
$tip.Size = New-Object System.Drawing.Size(390, 20)
$form.Controls.Add($tip)

$btnOk = New-Object System.Windows.Forms.Button
$btnOk.Text = '发布'
$btnOk.Location = New-Object System.Drawing.Point(218, 154)
$btnOk.Size = New-Object System.Drawing.Size(90, 32)
$form.Controls.Add($btnOk)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = '取消'
$btnCancel.Location = New-Object System.Drawing.Point(320, 154)
$btnCancel.Size = New-Object System.Drawing.Size(90, 32)
$btnCancel.DialogResult = 'Cancel'
$form.Controls.Add($btnCancel)

$form.AcceptButton = $btnOk
$form.CancelButton = $btnCancel
$form.ActiveControl = $tbMsg

$btnOk.Add_Click({
    $msg = $tbMsg.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($msg)) { $msg = 'post: update' }

    $btnOk.Enabled = $false
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor

    Push-Location $site
    try {
        [void](& git add -A 2>&1)
        $commit = & git commit -m $msg 2>&1
        if ($LASTEXITCODE -ne 0) {
            [void][System.Windows.Forms.MessageBox]::Show("没有需要发布的改动。`n`n（如果刚写过文章，确认保存过了吗？）", '发布', 'OK', 'Information')
            $form.Close()
            return
        }
        $push = & git push 2>&1
        if ($LASTEXITCODE -ne 0) {
            $tail = ($push | Select-Object -Last 8) -join "`n"
            [void][System.Windows.Forms.MessageBox]::Show("推送失败：`n`n$tail", '发布失败', 'OK', 'Error')
            $btnOk.Enabled = $true
            $form.Cursor = [System.Windows.Forms.Cursors]::Default
            return
        }
        [void][System.Windows.Forms.MessageBox]::Show("已推送。大约一分钟后刷新 https://cdbgg.github.io 就能看到。`n`n（GitHub 那边构建失败的话，去仓库的 Actions 页面看日志）", '发布成功', 'OK', 'Information')
        $form.Close()
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, '发布失败', 'OK', 'Error')
        $btnOk.Enabled = $true
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    } finally {
        Pop-Location
    }
}.GetNewClosure())

if ($SelfTest) {
    "ok: controls=" + $form.Controls.Count + " title=" + $form.Text + " msg=" + $tbMsg.Text
    $form.Dispose()
    exit 0
}

[void]$form.ShowDialog()
$form.Dispose()
