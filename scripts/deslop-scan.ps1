$ErrorActionPreference = "Stop"

# 去 AI 味表面层扫描（第 3 层可机械计数项）
# 词表与阈值见同目录 deslop-lexicon.txt；bash 版为 deslop-scan.sh + deslop-scan.pl。
# 只输出密度数据与原文证据，不输出 AI 概率，不做作者身份判定。

function Show-Usage {
    Write-Host "Usage: deslop-scan.ps1 [-Workspace <path>] [-File <path>] [-Chapter <num>]" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Scan one chapter for countable layer-3 deslop metrics."
    Write-Host "Report: <workspace>/output/去AI味扫描.md"
    Write-Host "Exit code: 0 = no threshold exceeded; 1 = findings; 2 = usage error."
}

# 分布类阈值（词表管词频，这里管形状；两处都是通用基线，题材预算优先）
$ParaCvMin    = 0.35
$SentCvMin    = 0.40
$LongPara     = 200
$ShortSent    = 8
$LongSent     = 30
$ShortRatio   = 0.80
$EnumThree    = 0.60
$TagFancyMin  = 3
$MinChars     = 500

$WorkspaceArg = "."
$FileArg = ""
$ChapterArg = ""

for ($i = 0; $i -lt $args.Count; $i++) {
    switch ($args[$i]) {
        { $_ -in @("-Workspace", "--workspace") } {
            $i++
            if ($i -ge $args.Count) { Write-Host "[error] -Workspace requires a path." -ForegroundColor Red; exit 2 }
            $WorkspaceArg = $args[$i]; continue
        }
        { $_ -in @("-File", "--file") } {
            $i++
            if ($i -ge $args.Count) { Write-Host "[error] -File requires a path." -ForegroundColor Red; exit 2 }
            $FileArg = $args[$i]; continue
        }
        { $_ -in @("-Chapter", "--chapter") } {
            $i++
            if ($i -ge $args.Count) { Write-Host "[error] -Chapter requires a number." -ForegroundColor Red; exit 2 }
            $ChapterArg = $args[$i]; continue
        }
        { $_ -in @("-h", "--help") } { Show-Usage; exit 0 }
        default { Write-Host "[error] Unexpected argument: $($args[$i])" -ForegroundColor Red; Show-Usage; exit 2 }
    }
}
function Resolve-InputPath([string]$PathValue) {
    if ([System.IO.Path]::IsPathRooted($PathValue)) { return [System.IO.Path]::GetFullPath($PathValue) }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location) $PathValue))
}

function Get-Excerpt([string]$Text, [int]$Start, [int]$Length) {
    $from = $Start - 10
    $lead = "…"
    if ($from -le 0) { $from = 0; $lead = "" }
    $len = $Length + 20
    if ($from + $len -gt $Text.Length) { $len = $Text.Length - $from }
    $snip = $Text.Substring($from, $len)
    $snip = [regex]::Replace($snip, '\s+', ' ')
    $snip = $snip -replace '\|', '／'
    return "$lead$snip…"
}

function Get-CjkCount([string]$Text) {
    if ([string]::IsNullOrEmpty($Text)) { return 0 }
    return [regex]::Matches($Text, "[㐀-鿿豈-﫿]").Count
}

function Get-Stats([int[]]$Values) {
    if (-not $Values -or $Values.Count -eq 0) {
        return [PSCustomObject]@{ Mean = 0; Cv = 0; Min = 0; Max = 0; Median = 0 }
    }
    $mean = ($Values | Measure-Object -Average).Average
    $var = 0.0
    foreach ($v in $Values) { $var += [math]::Pow($v - $mean, 2) }
    $var = $var / $Values.Count
    $sorted = @($Values | Sort-Object)
    $mid = [int][math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) { $median = $sorted[$mid] } else { $median = ($sorted[$mid - 1] + $sorted[$mid]) / 2 }
    $cv = if ($mean -gt 0) { [math]::Sqrt($var) / $mean } else { 0 }
    return [PSCustomObject]@{ Mean = $mean; Cv = $cv; Min = $sorted[0]; Max = $sorted[-1]; Median = $median }
}

function Scan-Text([string]$Text, [string]$Pattern) {
    $tally = @{}
    $ev = @{}
    $firstEv = @()
    $total = 0
    foreach ($m in [regex]::Matches($Text, $Pattern)) {
        if ($m.Length -eq 0) { continue }
        $v = $m.Value
        if ($tally.ContainsKey($v)) { $tally[$v] = $tally[$v] + 1 } else { $tally[$v] = 1 }
        $total++
        $item = [PSCustomObject]@{ Term = $v; Snip = (Get-Excerpt $Text $m.Index $m.Length) }
        if (-not $ev.ContainsKey($v)) { $ev[$v] = @() }
        if ($ev[$v].Count -lt 2) { $ev[$v] += $item }
        if ($firstEv.Count -lt 2 -and -not ($firstEv | Where-Object { $_.Term -eq $v })) { $firstEv += $item }
    }
    return [PSCustomObject]@{ Total = $total; Tally = $tally; Ev = $ev; FirstEv = $firstEv }
}
function Get-ScopeLabel([string]$Scope) {
    if ($Scope -eq "head") { return "首段" }
    if ($Scope -eq "tail") { return "末两段" }
    return "每章"
}

function Get-TopTerms([hashtable]$Tally) {
    $sorted = @($Tally.GetEnumerator() | Sort-Object -Property @{Expression = { $_.Value }; Descending = $true}, Name)
    $parts = @()
    foreach ($entry in $sorted) {
        if ($parts.Count -ge 3) { break }
        $parts += ("「" + $entry.Name + "」×" + $entry.Value)
    }
    if ($sorted.Count -gt 3) { $parts += "…" }
    return ($parts -join "、")
}

function New-Finding([string]$Label, $Hit, [string]$Value, [string]$Base, $Evidence) {
    return [PSCustomObject]@{ Label = $Label; Hit = $Hit; Value = $Value; Base = $Base; Evidence = @($Evidence) }
}

function Get-FindingsTable($Rows, [string]$EmptyText) {
    if (-not $Rows -or $Rows.Count -eq 0) { return @("_${EmptyText}_", "") }
    $lines = @("| 组 | 命中/说明 | 观察值 | 基线 |", "|---|---|---|---|")
    foreach ($f in $Rows) {
        $hit = if ($f.Hit) { $f.Hit } else { "—" }
        $lines += "| $($f.Label) | $hit | $($f.Value) | $($f.Base) |"
    }
    $lines += ""
    if (@($Rows | Where-Object { $_.Evidence -and $_.Evidence.Count -gt 0 }).Count -gt 0) {
        $lines += "证据："
        $lines += ""
        foreach ($f in $Rows) {
            if (-not $f.Evidence) { continue }
            foreach ($e in $f.Evidence) {
                $lines += "- $($f.Label) / $($e.Term)：$($e.Snip)"
            }
        }
        $lines += ""
    }
    return $lines
}

$WorkspaceDir = Resolve-InputPath $WorkspaceArg
$DraftDir = Join-Path $WorkspaceDir "正文"
$ReportDir = Join-Path $WorkspaceDir "output"
$ReportFile = Join-Path $ReportDir "去AI味扫描.md"
if (-not (Test-Path -LiteralPath $WorkspaceDir)) {
    Write-Host "[error] workspace not found: $WorkspaceDir" -ForegroundColor Red
    exit 2
}

$TargetFile = ""
if ($FileArg -ne "") {
    $TargetFile = Resolve-InputPath $FileArg
} else {
    if (-not (Test-Path -LiteralPath $DraftDir)) {
        Write-Host "[error] draft directory not found: $DraftDir (use -File to point at a file)" -ForegroundColor Red
        exit 2
    }
    if ($ChapterArg -ne "") {
        $number = 0
        if (-not [int]::TryParse($ChapterArg, [ref]$number)) {
            Write-Host "[error] -Chapter must be a number: $ChapterArg" -ForegroundColor Red
            exit 2
        }
        $padded = $number.ToString("000")
        # 变量名后紧跟汉字会被 PowerShell 当成同一个变量名，必须用 ${} 界定
        $found = @(Get-ChildItem -LiteralPath $DraftDir -Filter "第${padded}章*.md" -File -ErrorAction SilentlyContinue)
        if ($found.Count -eq 0) {
            $found = @(Get-ChildItem -LiteralPath $DraftDir -Filter "第${number}章*.md" -File -ErrorAction SilentlyContinue)
        }
        if ($found.Count -eq 0) {
            Write-Host "[error] chapter $ChapterArg not found in $DraftDir" -ForegroundColor Red
            exit 2
        }
        $TargetFile = $found[0].FullName
    } else {
        $found = @(Get-ChildItem -LiteralPath $DraftDir -Filter "第*.md" -File -ErrorAction SilentlyContinue | Sort-Object Name)
        if ($found.Count -eq 0) {
            Write-Host "[error] no 第*.md chapter files in $DraftDir" -ForegroundColor Red
            exit 2
        }
        $TargetFile = $found[-1].FullName
    }
}

if (-not (Test-Path -LiteralPath $TargetFile)) {
    Write-Host "[error] chapter file not found: $TargetFile" -ForegroundColor Red
    exit 2
}

$LexPath = Join-Path $PSScriptRoot "deslop-lexicon.txt"
if (-not (Test-Path -LiteralPath $LexPath)) {
    Write-Host "[error] lexicon not found: $LexPath" -ForegroundColor Red
    exit 2
}
$Groups = @()
$LineNo = 0
foreach ($line in (Get-Content -LiteralPath $LexPath -Encoding UTF8)) {
    $LineNo++
    $line = $line -replace "`r+$", ""   # 词表可能以 CRLF 检出，残留的 \r 会毁掉每组最后一个词
    if ($line -match '^\s*(#|$)') { continue }
    $fields = $line -split "`t"
    if ($fields.Count -ne 7) {
        Write-Host "[error] lexicon line ${LineNo}: expected 7 tab-separated fields, found $($fields.Count)" -ForegroundColor Red
        exit 2
    }
    $Groups += [PSCustomObject]@{
        Id = $fields[0]; Label = $fields[1]; Severity = $fields[2]
        Mode = $fields[3]; Limit = [double]$fields[4]; Scope = $fields[5]; Terms = $fields[6]
    }
}
if ($Groups.Count -eq 0) {
    Write-Host "[error] lexicon has no usable entries: $LexPath" -ForegroundColor Red
    exit 2
}

$Raw = Get-Content -LiteralPath $TargetFile -Raw -Encoding UTF8
if ($null -eq $Raw) { $Raw = "" }
$Body = $Raw -replace "`r", ""
$Body = [regex]::Replace($Body, '(?s)\A\s*---\s*\n.*?\n---\s*\n', '')
$Body = [regex]::Replace($Body, '(?s)<!--.*?-->', '')
$Body = [regex]::Replace($Body, '(?m)^\s{0,3}#{1,6}\s+.*$', '')
$Body = [regex]::Replace($Body, '(?m)^\s*>.*$', '')

$Paras = @($Body -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
$ChapterText = $Paras -join "`n"
$Cjk = Get-CjkCount $ChapterText
$Title = if ($Raw -match '(?m)^\s{0,3}#\s+(.+?)\s*$') { $Matches[1] } else { Split-Path -Path $TargetFile -Leaf }

$HeadText = if ($Paras.Count -gt 0) { $Paras[0] } else { "" }
$TailText = if ($Paras.Count -ge 2) { ($Paras[-2..-1] -join "`n") } elseif ($Paras.Count -eq 1) { $Paras[0] } else { "" }
$ScopeText = @{ chapter = $ChapterText; head = $HeadText; tail = $TailText }

$Hard = @()
$Hint = @()
$TagGroups = @{}
$GroupTotal = @{}

foreach ($g in $Groups) {
    if ($g.Mode -like "tag_*") { $TagGroups[$g.Mode] = $g; continue }
    $text = if ($ScopeText.ContainsKey($g.Scope)) { $ScopeText[$g.Scope] } else { "" }
    $hit = Scan-Text $text $g.Terms
    $GroupTotal[$g.Id] = $hit.Total
    $isHint = ($g.Severity -eq "hint")
    $findings = @()
    switch ($g.Mode) {
        "each" {
            $ordered = @($hit.Tally.GetEnumerator() | Sort-Object -Property @{Expression = { $_.Value }; Descending = $true}, Name)
            foreach ($entry in $ordered) {
                if ($entry.Value -le $g.Limit) { continue }
                $findings += New-Finding $g.Label $entry.Name "$($entry.Value) 次" ((Get-ScopeLabel $g.Scope) + " ≤$($g.Limit)") $hit.Ev[$entry.Name]
            }
        }
        "total" {
            if ($hit.Total -gt $g.Limit) {
                $base = if ($g.Limit -eq 0) { "出现即记" } else { (Get-ScopeLabel $g.Scope) + " ≤$($g.Limit)" }
                $findings += New-Finding $g.Label (Get-TopTerms $hit.Tally) "$($hit.Total) 次" $base $hit.FirstEv
            }
        }
        "density" {
            $rate = if ($Cjk -gt 0) { $hit.Total * 1000 / $Cjk } else { 0 }
            if ($rate -gt $g.Limit) {
                $value = ("{0:F1} 次/千字（{1} 次）" -f $rate, $hit.Total)
                $findings += New-Finding $g.Label (Get-TopTerms $hit.Tally) $value "每千字 ≤$($g.Limit)" $hit.FirstEv
            }
        }
        default {
            Write-Host "[error] unsupported mode in lexicon entry $($g.Id): $($g.Mode)" -ForegroundColor Red
            exit 2
        }
    }
    if ($isHint) { $Hint += $findings } else { $Hard += $findings }
}

$FancyCount = 0
$PlainCount = 0
if ($TagGroups.ContainsKey("tag_fancy") -and $TagGroups.ContainsKey("tag_plain")) {
    $fancyPattern = $TagGroups["tag_fancy"].Terms
    $plainPattern = $TagGroups["tag_plain"].Terms
    $fancyHit = Scan-Text $ChapterText $fancyPattern
    $FancyCount = $fancyHit.Total
    $masked = [regex]::Replace($ChapterText, $fancyPattern, [string][char]0x3000)
    $PlainCount = (Scan-Text $masked $plainPattern).Total
    if ($FancyCount -ge $TagFancyMin -and $FancyCount -gt $PlainCount) {
        $Hard += New-Finding "腔调轮换（对话标签）" (Get-TopTerms $fancyHit.Tally) `
            "修饰性 $FancyCount 处 / 朴素 $PlainCount 处" `
            "修饰性 <$TagFancyMin 处，或不多于朴素标签" $fancyHit.FirstEv
    }
}
$ParaLens = @($Paras | ForEach-Object { Get-CjkCount $_ })
$ParaStats = Get-Stats $ParaLens
$SinglePara = 0
foreach ($p in $Paras) {
    if ([regex]::Matches($p, '[。！？…]').Count -le 1) { $SinglePara++ }
}
$LongParaIndexes = @()
for ($i = 0; $i -lt $Paras.Count; $i++) {
    if ($ParaLens[$i] -gt $LongPara) { $LongParaIndexes += ($i + 1) }
}

$SentLens = @([regex]::Split($ChapterText, '[。！？…]+|\n') | ForEach-Object { Get-CjkCount $_ } | Where-Object { $_ -gt 0 })
$SentStats = Get-Stats $SentLens
$ShortCount = @($SentLens | Where-Object { $_ -le $ShortSent }).Count
$LongCount = @($SentLens | Where-Object { $_ -ge $LongSent }).Count
$ShortPct = if ($SentLens.Count -gt 0) { $ShortCount / $SentLens.Count } else { 0 }

$EnumCounts = @{ 2 = 0; 3 = 0; "4+" = 0 }
$EnumItem = '[^\s、，。！？；：“”‘’「」\n]{1,6}'
foreach ($m in [regex]::Matches($ChapterText, "(?:$EnumItem、)+$EnumItem")) {
    $items = 1 + @($m.Value.ToCharArray() | Where-Object { $_ -eq [char]0x3001 }).Count
    $key = if ($items -ge 4) { "4+" } else { $items }
    $EnumCounts[$key] = $EnumCounts[$key] + 1
}
$EnumTotal = 0
foreach ($v in $EnumCounts.Values) { $EnumTotal += $v }
$EnumThreeCount = $EnumCounts[3]

# 禁用词密度分档（anti-ai-writing.md「诊断与分级」的量化指标之一）
$BannedTotal = 0
foreach ($g in $Groups) {
    if ($g.Id -match '^(banned_|quota_|sensitive_)') {
        if ($GroupTotal.ContainsKey($g.Id)) { $BannedTotal += $GroupTotal[$g.Id] }
    }
}
$BannedRate = if ($Cjk -gt 0) { $BannedTotal * 1000 / $Cjk } else { 0 }
$BannedGrade = if ($BannedRate -le 5) { "轻度" } elseif ($BannedRate -le 15) { "中度" } else { "重度" }

if ($Paras.Count -ge 5 -and $ParaStats.Cv -lt $ParaCvMin) {
    $Hint += New-Finding "段长均匀（节拍器化）" "段长要参差，允许单句成段" ("变异系数 {0:F2}" -f $ParaStats.Cv) ("≥{0:F2}" -f $ParaCvMin) @()
}
if ($LongParaIndexes.Count -gt 0) {
    $shown = @($LongParaIndexes | Select-Object -First 3 | ForEach-Object { "第 $_ 段" })
    $Hint += New-Finding "超长段" "手机端阅读优先拆段" ($shown -join "、") "单段 ≤$LongPara 字" @()
}
if ($Paras.Count -ge 8 -and $SinglePara -eq 0) {
    $Hint += New-Finding "无单句成段" "单句成段是人味节奏的常用手段" "0 段" "≥1 段" @()
}
if ($SentLens.Count -ge 10 -and $SentStats.Cv -lt $SentCvMin) {
    $Hint += New-Finding "句长方差过小" "整章句长方差过小同样是指纹" ("变异系数 {0:F2}" -f $SentStats.Cv) ("≥{0:F2}" -f $SentCvMin) @()
}
if ($SentLens.Count -ge 10 -and $ShortPct -gt $ShortRatio) {
    $Hint += New-Finding "过度矫正：全篇短句" "按免检清单单列为提示，不再压句长" ("短句占比 {0:F0}%" -f ($ShortPct * 100)) ("≤{0:F0}%" -f ($ShortRatio * 100)) @()
}
if ($Cjk -ge $MinChars -and (-not $GroupTotal.ContainsKey("simile") -or $GroupTotal["simile"] -eq 0)) {
    $Hint += New-Finding "过度矫正：零比喻" "全章零比喻属于反方向极端，不必再删" "0 处" "≥1 处" @()
}
if ($EnumThreeCount -ge 3 -and $EnumTotal -gt 0 -and ($EnumThreeCount / $EnumTotal) -gt $EnumThree) {
    $value = ("三项列举 {0} 次（占 {1:F0}%）" -f $EnumThreeCount, ($EnumThreeCount * 100 / $EnumTotal))
    $Hint += New-Finding "三连排比癖" "列举换成二项或四项" $value ("≤{0:F0}%" -f ($EnumThree * 100)) @()
}
if ($Cjk -lt $MinChars) {
    $Hint += New-Finding "篇幅不足无法判定" "密度类指标在短文本上不稳定" "$Cjk 字" "≥$MinChars 字" @()
}
if (-not (Test-Path -LiteralPath $ReportDir)) {
    New-Item -ItemType Directory -Path $ReportDir -Force | Out-Null
}

$Lines = @(
    "# 去 AI 味表面层扫描 —— $Title",
    "",
    "> 范围：第 3 层（表面文字）中可机械计数的项。第 1 层（叙事架构）与第 2 层（话语流）由人按 ``references/anti-ai-architecture.md``、``references/anti-ai-discourse.md`` 判断，脚本不判。",
    "> 本报告只给密度数据与原文证据，**不输出 AI 概率，不做作者身份判定**。",
    "> 阈值是未配置题材预算时的通用基线；``memory/project_style.md`` 有预算时以预算为准。判定原则见 ``references/anti-ai-overview.md`` 第 5-7 节：单次命中不算证据，成簇才算。",
    "",
    "| 项 | 值 |",
    "|---|---|",
    "| 扫描文件 | ``$TargetFile`` |",
    "| 中文字数 | $Cjk |",
    "| 段落数 | $($Paras.Count) |",
    "| 句子数 | $($SentLens.Count) |",
    "| 超标项 | $($Hard.Count) |",
    "| 提示项 | $($Hint.Count) |",
    "",
    "## 超标项",
    ""
)
$Lines += Get-FindingsTable $Hard "无超标项。"
$Lines += @("## 提示项（记录，不一定改）", "")
$Lines += Get-FindingsTable $Hint "无提示项。"
$Lines += @(
    "## 分布数据",
    "",
    "### 禁用词密度分档",
    "",
    "| 指标 | 值 |",
    "|---|---|",
    "| 命中合计 | $BannedTotal 次 |",
    ("| 每千字 | {0:F1} |" -f $BannedRate),
    "| 第 3 层分档 | $BannedGrade（轻度 ≤5 / 中度 6-15 / 重度 >15） |",
    "",
    "> 分档只决定第 3 层过几个 Gate、跑几遍（见 ``anti-ai-writing.md``「诊断与分级」）；要不要动第 1、2 层按 ``anti-ai-overview.md`` 第 6 节判断。",
    "",
    "### 段长",
    "",
    "| 指标 | 值 |",
    "|---|---|",
    ("| 平均字数 | {0:F1} |" -f $ParaStats.Mean),
    "| 中位数 | $($ParaStats.Median) |",
    "| 最短 / 最长 | $($ParaStats.Min) / $($ParaStats.Max) |",
    ("| 变异系数 | {0:F2} |" -f $ParaStats.Cv),
    "| 单句成段 | $SinglePara 段 |",
    "| 超长段 | $($LongParaIndexes.Count) 段（>$LongPara 字） |",
    "",
    "### 句长",
    "",
    "| 指标 | 值 |",
    "|---|---|",
    ("| 平均字数 | {0:F1} |" -f $SentStats.Mean),
    "| 中位数 | $($SentStats.Median) |",
    "| 最短 / 最长 | $($SentStats.Min) / $($SentStats.Max) |",
    ("| 变异系数 | {0:F2} |" -f $SentStats.Cv),
    ("| 短句（≤{0} 字） | {1} 句（{2:F0}%） |" -f $ShortSent, $ShortCount, ($ShortPct * 100)),
    "| 长句（≥$LongSent 字） | $LongCount 句 |",
    ""
)
$Lines += @(
    "### 列举与对话标签",
    "",
    "| 指标 | 值 |",
    "|---|---|",
    "| 二项列举 | $($EnumCounts[2]) 次 |",
    "| 三项列举 | $EnumThreeCount 次 |",
    "| 四项及以上 | $($EnumCounts['4+']) 次 |",
    "| 修饰性对话标签 | $FancyCount 处 |",
    "| 朴素对话标签 | $PlainCount 处 |",
    "",
    "## 脚本不判的部分",
    "",
    "- 第 1 层：主题被旁白讲白、单线因果无缺口、结局三件套、配角全员围绕主角、爽点零阻力 → ``references/anti-ai-architecture.md``",
    "- 第 2 层：段首列成摘要、中段塌陷、转场同一公式、章末钩子类型重复、开场三件套 → ``references/anti-ai-discourse.md``",
    "- 成簇判定、免检清单、强度分级与规则优先级 → ``references/anti-ai-overview.md`` 第 5-8 节",
    "- 带证据的完整诊断报告格式 → ``references/anti-ai-rubric.md``",
    ""
)

Set-Content -LiteralPath $ReportFile -Value $Lines -Encoding utf8

Write-Host "========================================"
Write-Host "  Deslop Scan (surface layer)"
Write-Host "========================================"
Write-Host ("chapter file: {0}" -f $TargetFile)
Write-Host ("chinese chars: {0}" -f $Cjk)
Write-Host ("paragraphs: {0}  sentences: {1}" -f $Paras.Count, $SentLens.Count)
Write-Host ("banned-word density: {0:F1} per 1000 chars ({1} hits, layer-3 grade {2})" -f $BannedRate, $BannedTotal, $BannedGrade)
Write-Host ("findings: {0}" -f $Hard.Count)
foreach ($f in $Hard) {
    $hit = if ($f.Hit) { " / $($f.Hit)" } else { "" }
    Write-Host ("  [over] {0}{1} -> {2} (baseline {3})" -f $f.Label, $hit, $f.Value, $f.Base)
}
Write-Host ("hints: {0}" -f $Hint.Count)
foreach ($f in $Hint) {
    Write-Host ("  [hint] {0} -> {1}" -f $f.Label, $f.Value)
}
Write-Host ("report: {0}" -f $ReportFile)

if ($Hard.Count -gt 0) { exit 1 }
exit 0
