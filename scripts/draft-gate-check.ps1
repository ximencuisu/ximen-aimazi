param(
    [int]$Chapter = 0,
    [string]$Workspace = "."
)

# 正文门控检查脚本（Phase 10 前置）— draft-gate-check.sh 的 PowerShell 实现，
# 指标、判定顺序与退出码与 bash 版本一致。
#
# 退出码：0 = 五项前置全部通过；1 = 有门控未通过；2 = 用法或工作区错误。

$ErrorActionPreference = "Stop"

function Show-Usage {
    Write-Host "Usage: draft-gate-check.ps1 -Chapter <int> [-Workspace <path>]" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Check the five preconditions required before generating a chapter draft."
    Write-Host "Reads: <workspace>/大纲/大纲.md, 大纲/细纲冻结清单.md, 大纲/细纲.md,"
    Write-Host "       大纲/批次细纲/, 设定/不可改动清单.md, SESSION.md"
    Write-Host "Exit code: 0 = ready to draft; 1 = gate failed; 2 = usage error."
}

function Resolve-WorkspacePath([string]$PathValue) {
    if ([string]::IsNullOrEmpty($PathValue)) { $PathValue = "." }
    if ([System.IO.Path]::IsPathRooted($PathValue)) {
        return [System.IO.Path]::GetFullPath($PathValue)
    }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location) $PathValue))
}

# 表格行 -> 去掉首尾竖线后的单元格数组（0 起索引）
function Get-TableCells([string]$Line) {
    $trimmed = $Line.Trim().Trim('|')
    return @($trimmed -split '\|' | ForEach-Object { $_.Trim() })
}

function Test-IsSeparatorRow([string]$Line) {
    return ($Line -match '^\s*\|[\s\-:|]+\|\s*$')
}

if ($Chapter -le 0) {
    Write-Host "[错误] 必须用 -Chapter 指定正整数章号" -ForegroundColor Red
    Show-Usage
    exit 2
}

$workspacePath = Resolve-WorkspacePath $Workspace
if (-not (Test-Path -LiteralPath $workspacePath -PathType Container)) {
    Write-Host "[错误] 工作区不存在: $workspacePath" -ForegroundColor Red
    exit 2
}

$outlineFile = Join-Path $workspacePath '大纲\大纲.md'
$masterFile  = Join-Path $workspacePath '大纲\细纲.md'
$freezeFile  = Join-Path $workspacePath '大纲\细纲冻结清单.md'
$batchDir    = Join-Path $workspacePath '大纲\批次细纲'
$canonFile   = Join-Path $workspacePath '设定\不可改动清单.md'
$dnaFile     = Join-Path $workspacePath '设定\作品DNA.md'
$sessionFile = Join-Path $workspacePath 'SESSION.md'

$script:failed = $false
$script:returnPhases = New-Object System.Collections.Generic.List[string]

function Add-Result([string]$Status, [string]$Name, [string]$Detail, [string]$Phase) {
    switch ($Status) {
        'pass' { Write-Host ("  [通过]   {0} — {1}" -f $Name, $Detail) -ForegroundColor Green }
        'skip' { Write-Host ("  [不适用] {0} — {1}" -f $Name, $Detail) -ForegroundColor DarkGray }
        'fail' {
            Write-Host ("  [未通过] {0} — {1}（返回 {2}）" -f $Name, $Detail, $Phase) -ForegroundColor Red
            $script:failed = $true
            if (-not $script:returnPhases.Contains($Phase)) { $script:returnPhases.Add($Phase) | Out-Null }
        }
    }
}

Write-Host "========================================"
Write-Host "  正文门控检查 (Draft Gate Check)"
Write-Host "========================================"
Write-Host "工作区: $workspacePath"
Write-Host "目标章节: 第${Chapter}章"
Write-Host ""

# ---------------------------------------------------------------------------
# 门控 1：大纲存在
# ---------------------------------------------------------------------------
if (Test-Path -LiteralPath $outlineFile) {
    $outlineLines = @(Get-Content -LiteralPath $outlineFile -Encoding UTF8 |
        Where-Object { $_.Trim() -ne '' }).Count
    if ($outlineLines -gt 1) {
        Add-Result 'pass' '1 大纲存在' "大纲/大纲.md（$outlineLines 行非空内容）" ''
    } else {
        Add-Result 'fail' '1 大纲存在' '大纲/大纲.md 为空文件' 'Phase 6'
    }
} else {
    Add-Result 'fail' '1 大纲存在' '缺少 大纲/大纲.md' 'Phase 6'
}

# ---------------------------------------------------------------------------
# 门控 2：当前章所在批次已冻结（真相源 = 大纲/细纲冻结清单.md）
# ---------------------------------------------------------------------------
function Get-FreezeVerdict([string]$Path, [int]$Ch) {
    $rangeCol = -1; $statusCol = -1; $allowCol = -1
    $covered = $false; $lastCell = ''; $lastStatus = ''
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ($line -notmatch '^\s*\|') { continue }
        if (Test-IsSeparatorRow $line) { continue }
        $cells = Get-TableCells $line
        if (($line -match '状态') -and ($line -notmatch '\d')) {
            $rangeCol = -1; $statusCol = -1; $allowCol = -1
            for ($i = 0; $i -lt $cells.Count; $i++) {
                if ($rangeCol -lt 0 -and $cells[$i] -match '章节范围|范围|批次') { $rangeCol = $i }
                if ($statusCol -lt 0 -and $cells[$i] -match '状态') { $statusCol = $i }
                if ($allowCol -lt 0 -and $cells[$i] -match '可否写正文') { $allowCol = $i }
            }
            continue
        }
        $cell = ''
        if ($rangeCol -ge 0 -and $rangeCol -lt $cells.Count) { $cell = $cells[$rangeCol] }
        if ($cell -notmatch '\d') {
            $cell = ''
            foreach ($c in $cells) { if ($c -match '\d') { $cell = $c; break } }
        }
        if ($cell -notmatch '\d') { continue }
        $nums = @([regex]::Matches($cell, '\d+') | ForEach-Object { [int]$_.Value })
        $lo = $nums[0]
        if ($nums.Count -ge 2) { $hi = $nums[1] } else { $hi = $nums[0] }
        if ($lo -gt $hi) { $swap = $lo; $lo = $hi; $hi = $swap }
        if ($Ch -lt $lo -or $Ch -gt $hi) { continue }
        $covered = $true
        if ($statusCol -ge 0 -and $statusCol -lt $cells.Count) { $st = $cells[$statusCol] } else { $st = $line }
        $allow = ''
        if ($allowCol -ge 0 -and $allowCol -lt $cells.Count) { $allow = $cells[$allowCol] }
        if ($st -match '已冻结') {
            if ($allow -match '否') { return @{ Code = 'BLOCKED'; Cell = $cell; Status = $st } }
            return @{ Code = 'FROZEN'; Cell = $cell; Status = $st }
        }
        $lastCell = $cell; $lastStatus = $st
    }
    if ($covered) { return @{ Code = 'NOTFROZEN'; Cell = $lastCell; Status = $lastStatus } }
    return @{ Code = 'NOROW'; Cell = ''; Status = '' }
}

if (Test-Path -LiteralPath $freezeFile) {
    $fz = Get-FreezeVerdict $freezeFile $Chapter
    switch ($fz.Code) {
        'FROZEN'    { Add-Result 'pass' '2 批次已冻结' "冻结清单命中 $($fz.Cell)（已冻结）" '' }
        'BLOCKED'   { Add-Result 'fail' '2 批次已冻结' "$($fz.Cell) 状态为已冻结但「可否写正文」为否" 'Phase 9' }
        'NOTFROZEN' { Add-Result 'fail' '2 批次已冻结' "$($fz.Cell) 当前状态为「$($fz.Status)」" 'Phase 9' }
        default     { Add-Result 'fail' '2 批次已冻结' "冻结清单中没有覆盖第${Chapter}章的批次" 'Phase 8' }
    }
} else {
    Add-Result 'fail' '2 批次已冻结' '缺少 大纲/细纲冻结清单.md' 'Phase 7'
}

# ---------------------------------------------------------------------------
# 门控 3：Phase 9 硬逻辑已关闭（大纲/细纲.md「冻结检查」表）
# ---------------------------------------------------------------------------
function Get-HardLogicVerdict([string]$Path) {
    $inSection = $false
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ($line -match '^\s*#') {
            $inSection = ($line -match '冻结检查')
            continue
        }
        if (-not $inSection) { continue }
        if ($line -notmatch '^\s*\|') { continue }
        if (Test-IsSeparatorRow $line) { continue }
        $cells = Get-TableCells $line
        $hasCondition = $false
        foreach ($c in $cells) { if ($c -match '硬逻辑') { $hasCondition = $true } }
        if (-not $hasCondition) { continue }
        $verdict = ''
        foreach ($c in $cells) {
            if ($c -match '通过' -and $c -notmatch '硬逻辑') { $verdict = $c; break }
        }
        if ($verdict -match '(☑|☒|✅|\[[xX]\]|√)\s*未通过') { return @{ Code = 'FAILED'; Cell = $verdict } }
        if ($verdict -match '(☑|✅|\[[xX]\]|√)\s*通过')     { return @{ Code = 'PASSED'; Cell = $verdict } }
        if ($verdict -match '☐' -or $verdict -match '\[\s\]') { return @{ Code = 'UNCHECKED'; Cell = $verdict } }
        if ($verdict -match '未通过') { return @{ Code = 'FAILED'; Cell = $verdict } }
        if ($verdict -match '通过')   { return @{ Code = 'PASSED'; Cell = $verdict } }
        return @{ Code = 'UNKNOWN'; Cell = $verdict }
    }
    return @{ Code = 'NOSECTION'; Cell = '' }
}

if (Test-Path -LiteralPath $masterFile) {
    $hl = Get-HardLogicVerdict $masterFile
    switch ($hl.Code) {
        'PASSED'    { Add-Result 'pass' '3 硬逻辑已关闭' "冻结检查「无硬逻辑矛盾」= $($hl.Cell)" '' }
        'FAILED'    { Add-Result 'fail' '3 硬逻辑已关闭' '冻结检查「无硬逻辑矛盾」判定为未通过' 'Phase 9' }
        'UNCHECKED' { Add-Result 'fail' '3 硬逻辑已关闭' '冻结检查表未勾选（仍是模板状态）' 'Phase 9' }
        'UNKNOWN'   { Add-Result 'fail' '3 硬逻辑已关闭' "冻结检查判定单元格无法识别：$($hl.Cell)" 'Phase 9' }
        default     { Add-Result 'fail' '3 硬逻辑已关闭' '大纲/细纲.md 中找不到「冻结检查」的硬逻辑行' 'Phase 9' }
    }
} else {
    Add-Result 'fail' '3 硬逻辑已关闭' '缺少 大纲/细纲.md' 'Phase 7'
}

# ---------------------------------------------------------------------------
# 门控 4：当前章细纲存在（大纲/批次细纲/ 中覆盖该章且写到该章的文件）
# ---------------------------------------------------------------------------
if (Test-Path -LiteralPath $batchDir -PathType Container) {
    $hitFile = ''
    $coveringFile = ''
    foreach ($file in (Get-ChildItem -LiteralPath $batchDir -File -Filter '*.md' | Sort-Object Name)) {
        $rangeMatch = [regex]::Match($file.Name, '第\s*(\d+)(?:[-–—](\d+))?\s*章')
        if (-not $rangeMatch.Success) { continue }
        $lo = [int]$rangeMatch.Groups[1].Value
        if ($rangeMatch.Groups[2].Success) { $hi = [int]$rangeMatch.Groups[2].Value } else { $hi = $lo }
        if ($lo -gt $hi) { $swap = $lo; $lo = $hi; $hi = $swap }
        if ($Chapter -lt $lo -or $Chapter -gt $hi) { continue }
        $coveringFile = $file.Name
        $body = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
        if ($body -match ('第\s*0*' + $Chapter + '\s*章')) {
            $hitFile = $file.Name
            break
        }
    }
    if ($hitFile -ne '') {
        Add-Result 'pass' '4 当前章细纲存在' "大纲/批次细纲/$hitFile" ''
    } elseif ($coveringFile -ne '') {
        Add-Result 'fail' '4 当前章细纲存在' "$coveringFile 覆盖本章但正文里没有第${Chapter}章条目" 'Phase 8'
    } else {
        Add-Result 'fail' '4 当前章细纲存在' "大纲/批次细纲/ 下没有覆盖第${Chapter}章的细纲文件" 'Phase 8'
    }
} else {
    Add-Result 'fail' '4 当前章细纲存在' '缺少 大纲/批次细纲/ 目录' 'Phase 8'
}

# ---------------------------------------------------------------------------
# 门控 5：续写项目 Frozen_Canon 非空（新书项目不适用）
# ---------------------------------------------------------------------------
$isContinuation = $false
if (Test-Path -LiteralPath $dnaFile) { $isContinuation = $true }
if (Test-Path -LiteralPath $canonFile) { $isContinuation = $true }
if (Test-Path -LiteralPath $sessionFile) {
    $sessionText = Get-Content -LiteralPath $sessionFile -Raw -Encoding UTF8
    if ($sessionText -match 'Continuation_Mode[^\w]*(开启|启用|是|true|True|TRUE)') { $isContinuation = $true }
}

function Get-CanonRowCount([string]$Path) {
    $count = 0
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ($line -notmatch '^\s*\|') { continue }
        if (Test-IsSeparatorRow $line) { continue }
        $cells = Get-TableCells $line
        if ($cells.Count -eq 0) { continue }
        $first = $cells[0]
        if ($first -eq '') { continue }
        if ($first -match '条目编号|编号|类型|序号') { continue }
        if ($first -match '^[-—–]+$') { continue }
        $count++
    }
    return $count
}

if (-not $isContinuation) {
    Add-Result 'skip' '5 Frozen_Canon 非空' '新书项目，无续写不可改动清单' ''
} elseif (-not (Test-Path -LiteralPath $canonFile)) {
    Add-Result 'fail' '5 Frozen_Canon 非空' '续写项目缺少 设定/不可改动清单.md' 'CP3'
} else {
    $canonRows = Get-CanonRowCount $canonFile
    if ($canonRows -gt 0) {
        Add-Result 'pass' '5 Frozen_Canon 非空' "不可改动清单 $canonRows 条" ''
    } else {
        Add-Result 'fail' '5 Frozen_Canon 非空' '不可改动清单为空（CP3 未完成）' 'CP3'
    }
}

Write-Host ""
Write-Host "========================================"
if (-not $script:failed) {
    Write-Host "结果: 5 项前置全部满足，第${Chapter}章可进入正文 -> exit 0" -ForegroundColor Green
    exit 0
}
Write-Host "结果: 门控未通过，不得生成第${Chapter}章正文 -> exit 1" -ForegroundColor Red
Write-Host ("应返回: " + ($script:returnPhases -join ' '))
Write-Host "提示: 不要用占位正文绕过门控，先补齐上面标为未通过的项。"
exit 1





