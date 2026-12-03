# 双击桌面图标后弹出的“新建文章”窗口。
# 只负责问三件事，真正建档的活交给同目录的 new.ps1。
param(
    [switch]$SelfTest
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$here = $PSScriptRoot
$newPs1 = Join-Path $here 'new.ps1'
if (-not (Test-Path -LiteralPath $newPs1)) {
    [void][System.Windows.Forms.MessageBox]::Show("找不到 new.ps1，它应该和本文件放在同一个文件夹里。`n`n$here", '配置不对', 'OK', 'Error')
    exit 1
}

$form = New-Object System.Windows.Forms.Form
$form.Text = '新建文章'
$form.ClientSize = New-Object System.Drawing.Size(470, 300)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.TopMost = $true
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

function New-Label {
    param([string]$Text, [int]$X, [int]$Y, [int]$W = 430)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.Location = New-Object System.Drawing.Point($X, $Y)
    $l.Size = New-Object System.Drawing.Size($W, 20)
    $form.Controls.Add($l)
    return $l
}

function New-Box {
    param([int]$X, [int]$Y, [int]$W = 430)
    $t = New-Object System.Windows.Forms.TextBox
    $t.Location = New-Object System.Drawing.Point($X, $Y)
    $t.Size = New-Object System.Drawing.Size($W, 25)
    $form.Controls.Add($t)
    return $t
}

[void](New-Label '标题（必填）' 20 18)
$tbTitle = New-Box 20 40

[void](New-Label '标签（逗号分隔，可留空）' 20 76)
$tbTags = New-Box 20 98

[void](New-Label '分类（可留空）' 20 134)
$tbCats = New-Box 20 156

$chkDraft = New-Object System.Windows.Forms.CheckBox
$chkDraft.Text = '先存成草稿（不会发布到线上）'
$chkDraft.Location = New-Object System.Drawing.Point(20, 192)
$chkDraft.Size = New-Object System.Drawing.Size(300, 24)
$form.Controls.Add($chkDraft)

$hint = New-Object System.Windows.Forms.Label
$hint.Text = '回车 = 确定，Esc = 取消'
$hint.ForeColor = [System.Drawing.Color]::Gray
$hint.Location = New-Object System.Drawing.Point(20, 264)
$hint.Size = New-Object System.Drawing.Size(220, 20)
$form.Controls.Add($hint)

$btnOk = New-Object System.Windows.Forms.Button
$btnOk.Text = '确定'
$btnOk.Location = New-Object System.Drawing.Point(258, 244)
$btnOk.Size = New-Object System.Drawing.Size(90, 32)
$form.Controls.Add($btnOk)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = '取消'
$btnCancel.Location = New-Object System.Drawing.Point(360, 244)
$btnCancel.Size = New-Object System.Drawing.Size(90, 32)
$btnCancel.DialogResult = 'Cancel'
$form.Controls.Add($btnCancel)

$form.AcceptButton = $btnOk
$form.CancelButton = $btnCancel
$form.ActiveControl = $tbTitle

$btnOk.Add_Click({
    $t = $tbTitle.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($t)) {
        [void][System.Windows.Forms.MessageBox]::Show('标题不能为空。', '提示', 'OK', 'Warning')
        $tbTitle.Focus()
        return
    }
    $btnOk.Enabled = $false
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        $created = @(& $newPs1 -Title $t -Tags $tbTags.Text -Categories $tbCats.Text -Draft:$chkDraft.Checked) |
            Where-Object { $_ -is [string] -and $_ -like '*.md' } | Select-Object -Last 1
        $form.Close()

        # 建好了用气泡提示一声，不需要点掉；失败就静默，VS Code 打开本身就是反馈
        $name = Split-Path -Leaf ([string]$created)
        if (-not $name) { $name = $t }
        try {
            $notify = New-Object System.Windows.Forms.NotifyIcon
            $notify.Icon = [System.Drawing.SystemIcons]::Information
            $notify.Visible = $true
            $notify.BalloonTipTitle = '文章已创建'
            $notify.BalloonTipText = $name
            $notify.BalloonTipIcon = 'Info'
            $notify.ShowBalloonTip(4000)
            Start-Sleep -Seconds 4
            $notify.Dispose()
        } catch { }
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, '建档失败', 'OK', 'Error')
        $btnOk.Enabled = $true
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
}.GetNewClosure())

if ($SelfTest) {
    # 只检查窗口能不能搭起来，不真的显示
    "ok: controls=" + $form.Controls.Count + " title=" + $form.Text
    $form.Dispose()
    exit 0
}

[void]$form.ShowDialog()
$form.Dispose()
