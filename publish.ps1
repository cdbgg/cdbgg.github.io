# 双击桌面图标后弹出的“发布博客”窗口。
# 真正的发布逻辑在 publish-git.ps1 里（本地构建校验 → 提交 → 推送），
# 这个窗口只负责问提交说明、把结果用对话框告诉你。
param(
    [switch]$SelfTest
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# 没有可见窗口时，如果 git 要求输入密码会永久卡住；直接让它报错
$env:GIT_TERMINAL_PROMPT = '0'

$site = $PSScriptRoot
$pub = Join-Path $site 'publish-git.ps1'
if (-not (Test-Path -LiteralPath $pub)) {
    [void][System.Windows.Forms.MessageBox]::Show("找不到 publish-git.ps1，它应该和本文件放在同一个文件夹里。`n`n$site", '配置不对', 'OK', 'Error')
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
$tip.Text = '发布前会先本地构建检查一遍；通过后才提交并推送到 GitHub。'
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
    if ([string]::IsNullOrWhiteSpace($msg)) { $msg = 'post: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm') }

    $btnOk.Enabled = $false
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        # 和 publish-git.ps1 在同一个进程里跑，错误信息不会因为编码变成乱码
        $r = @(& $pub -Message $msg)

        if ($r -contains 'NOTHING') {
            [void][System.Windows.Forms.MessageBox]::Show('没有需要发布的改动：本地内容和 GitHub 上完全一致。', '发布', 'OK', 'Information')
            $form.Close()
            return
        }

        $n = '几个'
        $last = [string]($r | Select-Object -Last 1)
        if ($last -match '^PUSHED (\d+)$') { $n = $Matches[1] }
        [void][System.Windows.Forms.MessageBox]::Show("已推送 $n 个提交。大约一分钟后刷新 https://cdbgg.github.io 就能看到。`n`n想看 GitHub 那边构建得怎么样，双击桌面上的「查看构建状态」图标。", '发布成功', 'OK', 'Information')
        $form.Close()
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show("发布没成功：`n`n" + $_.Exception.Message + "`n`n（如果是网络问题，内容都已保存在本地，网络好了再点一次就行。）", '发布失败', 'OK', 'Error')
        $btnOk.Enabled = $true
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
}.GetNewClosure())

if ($SelfTest) {
    "ok: controls=" + $form.Controls.Count + " title=" + $form.Text + " msg=" + $tbMsg.Text
    $form.Dispose()
    exit 0
}

[void]$form.ShowDialog()
$form.Dispose()
