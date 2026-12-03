<#
.SYNOPSIS
    在 Hexo 站点里新建一篇文章：自动生成文件名与 front-matter，按需建资源目录，
    最后用 VS Code 打开。兼容 Windows PowerShell 5.1 与 PowerShell 7+。

.DESCRIPTION
    站点根目录的判定：从本脚本所在目录逐级向上查找 _config.yml；也可以用 -SiteRoot 指定。
    文章放到 source/_posts（-Draft 时放 source/_drafts），正文留空，光标交给编辑器。

.EXAMPLE
    .\new.ps1 "聊聊 Hexo 的图片处理" -Tags hexo,markdown -Categories 折腾

.EXAMPLE
    .\new.ps1 "还没想好的题目" -Draft

.EXAMPLE
    .\new.ps1 "手动指定文件名" -Slug my-slug -NoOpen
#>
[CmdletBinding()]
param(
    # 文章标题；省略时读环境变量 HEXO_NEW_TITLE
    [Parameter(Position = 0)]
    [string]$Title,

    # 标签，支持 -Tags a,b 或 -Tags a b
    [string[]]$Tags = @(),

    # 分类，写法同上
    [string[]]$Categories = @(),

    # 手动指定文件名主体；默认由标题生成
    [string]$Slug,

    # 写进 source/_drafts
    [switch]$Draft,

    # 不要自动用 VS Code 打开
    [switch]$NoOpen,

    # 手动指定 Hexo 站点根目录
    [string]$SiteRoot
)

$ErrorActionPreference = 'Stop'

function Resolve-SiteRoot {
    param([string]$Hint)

    if (-not [string]::IsNullOrWhiteSpace($Hint)) {
        $dir = (Resolve-Path -LiteralPath $Hint).Path
        if (-not (Test-Path -LiteralPath (Join-Path $dir '_config.yml'))) {
            throw "Not a Hexo site (no _config.yml): $dir"
        }
        return $dir
    }

    $dir = $PSScriptRoot
    for ($i = 0; $i -lt 6 -and $dir; $i++) {
        if (Test-Path -LiteralPath (Join-Path $dir '_config.yml')) { return $dir }
        $parent = Split-Path -Parent $dir
        if (-not $parent -or $parent -eq $dir) { break }
        $dir = $parent
    }
    throw "Cannot find _config.yml above $PSScriptRoot. Put this script inside the Hexo site, or pass -SiteRoot."
}

function ConvertTo-Slug {
    param([string]$Text)

    $s = $Text.Trim()
    # 空白折叠成空格
    $s = $s -replace '\s+', ' '
    # 只保留字母与数字（含中日韩文字），其余全部折叠成连字符
    $s = [regex]::Replace($s, '[^\p{L}\p{Nd}]+', '-')
    $s = $s -replace '-{2,}', '-'
    $s = $s.Trim('-').ToLowerInvariant()
    if ($s.Length -gt 60) { $s = $s.Substring(0, 60).Trim('-') }
    if ([string]::IsNullOrEmpty($s)) { $s = 'post' }
    return $s
}

function ConvertTo-YamlString {
    param([string]$Value)
    # 双引号字符串：转义反斜杠与双引号即可
    return '"' + $Value.Replace('\', '\\').Replace('"', '\"') + '"'
}

function Split-List {
    param($Items)
    $out = @()
    foreach ($item in $Items) {
        # 中英文逗号、顿号都当分隔符：中文输入法打出来的「，」很常见
        foreach ($part in ([string]$item -split '[,，、]')) {
            $t = $part.Trim()
            if ($t) { $out += $t }
        }
    }
    return , $out
}

$root = Resolve-SiteRoot -Hint $SiteRoot

# 标题也允许走环境变量：命令行参数里的引号、冒号很容易被中间层吃掉
if ([string]::IsNullOrWhiteSpace($Title)) { $Title = $env:HEXO_NEW_TITLE }
if ([string]::IsNullOrWhiteSpace($Title)) {
    throw "No title. Pass it as the first argument, or set HEXO_NEW_TITLE."
}

# 从任务里调用时，空的命令行参数会被 powershell -File 丢掉，
# 所以 tags / categories 优先通过环境变量传（空值也能安全传递）。
if ($Tags.Count -eq 0 -and $env:HEXO_NEW_TAGS) { $Tags = @($env:HEXO_NEW_TAGS) }
if ($Categories.Count -eq 0 -and $env:HEXO_NEW_CATEGORIES) { $Categories = @($env:HEXO_NEW_CATEGORIES) }

$Tags = Split-List $Tags
$Categories = Split-List $Categories

# 读一次站点配置：文件名要不要带日期前缀、要不要建资源目录
$configPath = Join-Path $root '_config.yml'
$configText = ''
if (Test-Path -LiteralPath $configPath) {
    $configText = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
}

# 跟随 new_post_name：只有它含 :year 时才给文件名加日期前缀。
# 否则会和 permalink: :year/:month/:day/:title/ 叠成 2026/12/03/2026-12-03-标题/
$datePrefixed = $false
if ($configText -match '(?m)^\s*new_post_name:\s*(\S.*)$') {
    if ($Matches[1] -match ':year') { $datePrefixed = $true }
}

$assetFolderOn = $false
if ($configText -match '(?m)^\s*post_asset_folder:\s*true') { $assetFolderOn = $true }

$subDir = 'source\_posts'
if ($Draft) { $subDir = 'source\_drafts' }
$targetDir = Join-Path $root $subDir
if (-not (Test-Path -LiteralPath $targetDir)) {
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
}

$now = Get-Date
$datePrefix = $now.ToString('yyyy-MM-dd')
$dateValue = $now.ToString('yyyy-MM-dd HH:mm:ss')

if ([string]::IsNullOrWhiteSpace($Slug)) {
    $base = ConvertTo-Slug $Title
} else {
    $base = ConvertTo-Slug $Slug
}

# 同名冲突就加序号，不覆盖已有文章
if ($datePrefixed) {
    $stem = "$datePrefix-$base"
} else {
    $stem = $base
}
$path = Join-Path $targetDir ($stem + '.md')
$n = 2
while (Test-Path -LiteralPath $path) {
    $path = Join-Path $targetDir ("$stem-$n.md")
    $n++
}

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('---')
$lines.Add('title: ' + (ConvertTo-YamlString $Title))
$lines.Add('date: ' + $dateValue)
if ($Categories.Count -gt 0) {
    $lines.Add('categories:')
    foreach ($c in $Categories) { $lines.Add('  - ' + (ConvertTo-YamlString $c)) }
}
if ($Tags.Count -gt 0) {
    $lines.Add('tags:')
    foreach ($t in $Tags) { $lines.Add('  - ' + (ConvertTo-YamlString $t)) }
}
$lines.Add('---')
$lines.Add('')
$content = ($lines -join "`r`n") + "`r`n"

# 必须无 BOM，否则部分工具会把 BOM 当成正文
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($path, $content, $utf8)

# 开启了 post_asset_folder 时，同步建同名资源目录
$assetDir = $null
if ($assetFolderOn) {
    $name = [System.IO.Path]::GetFileNameWithoutExtension($path)
    $assetDir = Join-Path $targetDir $name
    New-Item -ItemType Directory -Path $assetDir -Force | Out-Null
}

$rel = $path.Substring($root.Length).TrimStart('\')

Write-Host ''
Write-Host "  created   $rel"
if ($assetDir) {
    Write-Host ("  assets    " + $rel.Substring(0, $rel.Length - 3) + '\')
}
Write-Host "  full path $path"

# 顺手用 VS Code 打开，省一次手动找文件
# 注意要把站点根目录一起传过去：只开单个文件的话，VS Code 处于
# “无打开的文件夹”状态，工作区里的片段和任务全都不会加载。
if (-not $NoOpen) {
    $code = Get-Command code -ErrorAction SilentlyContinue
    if ($code) {
        try { & $code.Source $root $path } catch { }
    }
}
Write-Host ''

# 把最终路径返回给调用方（弹窗版靠它知道建了哪个文件；命令行下就是多打一行路径）
Write-Output $path
