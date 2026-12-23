param(
    [string]$Chapter = '',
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
    # Preserve empty cells when stripping the outer delimiters.
    $trimmed = $Line.Trim() -replace '^\||\|$', ''
    return @($trimmed -split '\|' | ForEach-Object { $_.Trim() })
}

function Test-IsSeparatorRow([string]$Line) {
    return ($Line -match '^\s*\|[\s\-:|]+\|\s*$')
}

$chapterNumber = 0
if ($Chapter -notmatch '^[0-9]+$' -or -not [int]::TryParse($Chapter, [ref]$chapterNumber) -or $chapterNumber -le 0) {
    Write-Host "[错误] 必须用 -Chapter 指定正整数章号" -ForegroundColor Red
    Show-Usage
    exit 2
}

$Chapter = [string]$chapterNumber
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
        'pending' { Write-Host ("  [待复核] {0} — {1}" -f $Name, $Detail) -ForegroundColor Yellow }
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
    $outline = @(Get-Content -LiteralPath $outlineFile -Encoding UTF8 | Where-Object { $_.Trim() })
    if ($outline.Count -gt 1 -and ($outline -notmatch '^\s*[#>]') -and -not ($outline -match '第001-000章')) {
        Add-Result 'pass' '1 大纲存在' "大纲/大纲.md（$($outline.Count) 行非空内容）" ''
    } else {
        Add-Result 'fail' '1 大纲存在' '大纲/大纲.md 为空或仍是初始化模板' 'Phase 6'
    }
} else {
    Add-Result 'fail' '1 大纲存在' '缺少 大纲/大纲.md' 'Phase 6'
}

# ---------------------------------------------------------------------------
# 门控 2：当前章所在批次已冻结（真相源 = 大纲/细纲冻结清单.md）
# ---------------------------------------------------------------------------
function Get-FreezeVerdict([string]$Path, [int]$Ch) {
    $columns = @{}
    $hit = $null
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ($line -notmatch '^\s*\|' -or (Test-IsSeparatorRow $line)) { continue }
        $cells = @(Get-TableCells $line)
        if ($cells -contains '状态') {
            $columns = @{}
            for ($i = 0; $i -lt $cells.Count; $i++) { $columns[$cells[$i]] = $i }
            continue
        }
        $cell = ''
        foreach ($name in @('章节范围', '范围', '批次')) {
            if ($columns.ContainsKey($name)) { $cell = $cells[$columns[$name]]; break }
        }
        if ($cell -notmatch '^第?\s*(\d+)(?:\s*[-–—~至]\s*(\d+))?\s*章?$') { continue }
        $lo = [int]$Matches[1]
        $hi = if ($Matches[2]) { [int]$Matches[2] } else { $lo }
        if ($Ch -lt $lo -or $Ch -gt $hi) { continue }
        if ($hit) { return @{ Code = 'CONFLICT' } }
        $st = $cells[$columns['状态']]
        $hit = @{ Code = 'NOTFROZEN'; Cell = $cell; Status = $st }
        if ($st -ne '已冻结') { continue }
        if (-not $columns.ContainsKey('可否写正文') -or $cells[$columns['可否写正文']] -ne '是') {
            $hit.Code = 'BLOCKED'; continue
        }
        if (-not $columns.ContainsKey('当前版本') -or $cells[$columns['当前版本']] -notmatch '^V(\d+)$') {
            $hit.Code = 'NOVERSION'; continue
        }
        $hit.Code = 'FROZEN'
        $hit.Version = $Matches[1]
        $hit.Lo = $lo
        $hit.Hi = $hi
    }
    if ($hit) { return $hit }
    return @{ Code = 'NOROW' }
}

$fz = @{ Code = 'NOROW' }
if (Test-Path -LiteralPath $freezeFile) {
    $fz = Get-FreezeVerdict $freezeFile $Chapter
    switch ($fz.Code) {
        'FROZEN'    { Add-Result 'pass' '2 批次已冻结' "冻结清单命中 $($fz.Cell)（已冻结 V$($fz.Version)）" '' }
        'BLOCKED'   { Add-Result 'fail' '2 批次已冻结' "$($fz.Cell) 状态为已冻结但「可否写正文」未明确为是" 'Phase 9' }
        'CONFLICT' { Add-Result 'fail' '2 批次已冻结' '多条冻结记录覆盖本章，请核对范围和版本' 'Phase 9' }
        'NOVERSION' { Add-Result 'fail' '2 批次已冻结' '当前版本缺失或格式无效，应为 V 加数字' 'Phase 9' }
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
    $result = @{ Code = 'NOSECTION'; Cell = '' }
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ($line -match '^\s*#') {
            $inSection = ($line -match '冻结检查')
            continue
        }
        if (-not $inSection) { continue }
        if ($line -notmatch '^\s*\|') { continue }
        if (Test-IsSeparatorRow $line) { continue }
        $cells = @(Get-TableCells $line)
        # Old projects may only have the logic row. A recorded pending decision still blocks drafting.
        $index = [array]::IndexOf($cells, '无硬逻辑矛盾')
        $human = [array]::IndexOf($cells, '人工介入节点已完成')
        if ($index -lt 0 -and $human -lt 0) { continue }
        $verdict = $cells[[math]::Max($index, $human) + 1]
        $approved = $verdict -match '^(通过|(☑|✅|\[[xX]\]|√)\s*通过(\s*/\s*(☐|\[ \])\s*未通过)?)$'
        if ($human -ge 0) {
            if (-not $approved) { return @{ Code = 'PENDING' } }
            continue
        }
        if ($approved) { $result = @{ Code = 'PASSED'; Cell = $verdict }; continue }
        if ($verdict -match '(☑|☒|✅|\[[xX]\]|√)\s*未通过|^(未|不)通过$') { return @{ Code = 'FAILED' } }
        if ($verdict -match '☐|\[ \]') { return @{ Code = 'UNCHECKED' } }
        return @{ Code = 'UNKNOWN'; Cell = $verdict }
    }
    return $result
}

if (Test-Path -LiteralPath $masterFile) {
    $hl = Get-HardLogicVerdict $masterFile
    switch ($hl.Code) {
        'PASSED'    { Add-Result 'pass' '3 硬逻辑已关闭' "冻结检查「无硬逻辑矛盾」= $($hl.Cell)" '' }
        'PENDING'   { Add-Result 'fail' '3 冻结检查' '人工介入节点尚未确认通过' 'Phase 9' }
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
function Test-ChapterEntry([string]$Path, [int]$Ch) {
    $level = 0
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ($line -match '^\s*(#+)\s*第\s*(\d+)\s*章') {
            $level = if ([int]$Matches[2] -eq $Ch) { $Matches[1].Length } else { 0 }
        } elseif ($level -gt 0) {
            if ($line -match '^\s*(#+)' -and $Matches[1].Length -le $level) { $level = 0 }
            if ($line -notmatch '^\s*(?:$|#|>|---|<!--|(?:[-*]\s*)?(待填|待定|待补充)\s*$)') { return $true }
        }
    }
    return $false
}

if ($fz.Code -ne 'FROZEN') {
    Add-Result 'pending' '4 当前章细纲存在' '待第 2 项确定冻结版本后复核' ''
} elseif (Test-Path -LiteralPath $batchDir -PathType Container) {
    $hitFile = ''
    foreach ($file in (Get-ChildItem -LiteralPath $batchDir -File -Filter '*.md')) {
        if ($file.Name -notmatch '^第(\d+)(?:[-–—](\d+))?章_v(\d+)\.md$') { continue }
        $lo = [int]$Matches[1]
        $hi = if ($Matches[2]) { [int]$Matches[2] } else { $lo }
        if ($lo -ne $fz.Lo -or $hi -ne $fz.Hi -or $Matches[3] -ne $fz.Version) { continue }
        if (Test-ChapterEntry $file.FullName $Chapter) { $hitFile = $file.Name; break }
    }
    if ($hitFile) {
        Add-Result 'pass' '4 当前章细纲存在' "大纲/批次细纲/$hitFile" ''
    } else {
        Add-Result 'fail' '4 当前章细纲存在' "找不到 $($fz.Cell) V$($fz.Version) 对应文件或第$($Chapter)章的独立标题及内容" 'Phase 8'
    }
} else {
    Add-Result 'fail' '4 当前章细纲存在' '缺少 大纲/批次细纲/ 目录' 'Phase 8'
}

# ---------------------------------------------------------------------------
# 门控 5：续写项目 Frozen_Canon 非空（新书项目不适用）
# ---------------------------------------------------------------------------
$modeFile = Join-Path $workspacePath '.novel-mode'
$mode = if (Test-Path -LiteralPath $modeFile) { Get-Content -LiteralPath $modeFile -Encoding UTF8 -TotalCount 1 }
$sessionText = if (Test-Path -LiteralPath $sessionFile) { Get-Content -LiteralPath $sessionFile -Raw -Encoding UTF8 }
$isContinuation = ($mode -eq 'continuation' -or (Test-Path -LiteralPath $dnaFile) -or
    (Test-Path -LiteralPath $canonFile) -or $sessionText -match 'Continuation_Mode[^\w]*(开启|启用|是|true|active|paused)')

function Get-CanonRowCount([string]$Path) {
    $count = 0
    $inside = $false
    $contentIndex = -1
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ($line -match '^\s*#') {
            $inside = $line -match 'Frozen_Canon'
            $contentIndex = -1
        }
        if (-not $inside -or $line -notmatch '^\s*\|' -or (Test-IsSeparatorRow $line)) { continue }
        $cells = @(Get-TableCells $line)
        if ($cells[0] -match '编号|序号|^ID$') {
            $contentIndex = [array]::IndexOf($cells, '内容')
            continue
        }
        if ($contentIndex -lt 0 -or $contentIndex -ge $cells.Count) { continue }
        if ($cells[0] -match '^(|[-—–]+|待填)$' -or $cells[$contentIndex] -match '^(|[-—–]+|待填|待定|待确认)$') { continue }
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
    if ($sessionText -match 'Frozen_Canon_Confirmed[^\w]*(false|否)') {
        Add-Result 'fail' '5 Frozen_Canon 非空' '会话记录显示不可改动清单尚未确认' 'CP3'
    } elseif ($canonRows -gt 0) {
        Add-Result 'pass' '5 Frozen_Canon 非空' "不可改动清单 $canonRows 条" ''
    } else {
        Add-Result 'fail' '5 Frozen_Canon 非空' '不可改动清单为空（CP3 未完成）' 'CP3'
    }
}

Write-Host ""
Write-Host "========================================"
if (-not $script:failed) {
    Write-Host "结果: 5 项文件检查通过，核实人工裁决后第${Chapter}章可进入正文 -> exit 0" -ForegroundColor Green
    exit 0
}
Write-Host "结果: 门控未通过，不得生成第${Chapter}章正文 -> exit 1" -ForegroundColor Red
Write-Host ("应返回: " + ($script:returnPhases -join ' '))
Write-Host "提示: 不要用占位正文绕过门控，先补齐上面标为未通过的项。"
exit 1
