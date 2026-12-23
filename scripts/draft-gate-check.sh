#!/usr/bin/env bash
# 正文门控检查脚本（Phase 10 前置）
#
# 把 SKILL.md 第 5 节「正文生成必须同时满足」的 5 项前置变成可判定的退出码：
#   1 大纲存在                  -> 大纲/大纲.md
#   2 当前章所在批次已冻结      -> 大纲/细纲冻结清单.md
#   3 Phase 9 硬逻辑已关闭      -> 大纲/细纲.md「冻结检查」表第 1 行
#   4 当前章细纲存在            -> 大纲/批次细纲/ 中覆盖该章且写到该章的文件
#   5 续写项目 Frozen_Canon 非空 -> 设定/不可改动清单.md
#
# 脚本只做机械判定，不替代 Phase 9 的人工裁决。
#
# 用法：
#   scripts/draft-gate-check.sh --chapter <int> [--workspace <path>]
#
# 退出码：0 = 五项全部通过，可写正文；1 = 有门控未通过；2 = 用法或工作区错误。
set -euo pipefail

usage() {
    cat << EOF
用法: $(basename "$0") --chapter <int> [--workspace <path>]

检查指定章节是否满足正文生成的 5 项前置门控。
读取: <workspace>/大纲/大纲.md、大纲/细纲冻结清单.md、大纲/细纲.md、
      大纲/批次细纲/、设定/不可改动清单.md、SESSION.md
退出码: 0 = 可写正文；1 = 有门控未通过；2 = 用法或工作区错误。
EOF
}

WORKSPACE="."
CHAPTER=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --workspace)
            shift
            [[ $# -eq 0 ]] && { echo "[错误] --workspace 需要一个路径" >&2; usage; exit 2; }
            WORKSPACE="$1"
            shift
            ;;
        --chapter)
            shift
            [[ $# -eq 0 ]] && { echo "[错误] --chapter 需要一个整数" >&2; usage; exit 2; }
            CHAPTER="$1"
            CHAPTER="${CHAPTER#"${CHAPTER%%[!0]*}"}"
            if [[ ! "$CHAPTER" =~ ^[1-9][0-9]*$ || "${#CHAPTER}" -gt 10 || "$CHAPTER" -gt 2147483647 ]]; then
                echo "[错误] --chapter 必须是正整数" >&2
                exit 2
            fi
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*) echo "[错误] 未知参数: $1" >&2; exit 2 ;;
        *)
            WORKSPACE="$1"
            shift
            ;;
    esac
done

if [[ -z "$CHAPTER" ]]; then
    echo "[错误] 必须用 --chapter 指定章号" >&2
    usage
    exit 2
fi

if [[ ! -d "$WORKSPACE" ]]; then
    echo "[错误] 工作区不存在: $WORKSPACE" >&2
    exit 2
fi

OUTLINE_FILE="$WORKSPACE/大纲/大纲.md"
MASTER_FILE="$WORKSPACE/大纲/细纲.md"
FREEZE_FILE="$WORKSPACE/大纲/细纲冻结清单.md"
BATCH_DIR="$WORKSPACE/大纲/批次细纲"
CANON_FILE="$WORKSPACE/设定/不可改动清单.md"
DNA_FILE="$WORKSPACE/设定/作品DNA.md"
SESSION_FILE="$WORKSPACE/SESSION.md"

FAILED=0
declare -a RETURN_PHASES=()

# 统一输出：pass / fail / skip + 门控名 + 证据或缺失原因 + 应返回的 Phase
report() {
    local status="$1" name="$2" detail="$3" phase="${4:-}"
    case "$status" in
        pass) printf '  [通过]   %s — %s\n' "$name" "$detail" ;;
        pending) printf '  [待复核] %s — %s\n' "$name" "$detail" ;;
        skip) printf '  [不适用] %s — %s\n' "$name" "$detail" ;;
        fail)
            printf '  [未通过] %s — %s（返回 %s）\n' "$name" "$detail" "$phase"
            FAILED=1
            RETURN_PHASES+=("$phase")
            ;;
    esac
}

echo "========================================"
echo "  正文门控检查 (Draft Gate Check)"
echo "========================================"
echo "工作区: $WORKSPACE"
echo "目标章节: 第${CHAPTER}章"
echo ""

# ---------------------------------------------------------------------------
# 门控 1：大纲存在
# ---------------------------------------------------------------------------
if [[ -f "$OUTLINE_FILE" ]]; then
    outline_lines=$(grep -cvE '^[[:space:]]*$' "$OUTLINE_FILE" || true)
    if [[ "$outline_lines" -gt 1 ]] && grep -qE '^[[:space:]]*[^[:space:]#>]' "$OUTLINE_FILE" && ! grep -qF "第001-000章" "$OUTLINE_FILE"; then
        report pass "1 大纲存在" "大纲/大纲.md（${outline_lines} 行非空内容）"
    else
        report fail "1 大纲存在" "大纲/大纲.md 为空或仍是初始化模板" "Phase 6"
    fi
else
    report fail "1 大纲存在" "缺少 大纲/大纲.md" "Phase 6"
fi

# ---------------------------------------------------------------------------
# 门控 2：当前章所在批次已冻结（真相源 = 大纲/细纲冻结清单.md）
# ---------------------------------------------------------------------------
parse_freeze_list() {
    awk -F'|' -v ch="$CHAPTER" '
        function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
        /^[[:space:]]*\|[[:space:]\-:|]+\|[[:space:]]*$/ { next }
        !/^[[:space:]]*\|/ { next }
        {
            if ($0 ~ /\|[ \t]*状态[ \t]*\|/) {
                rc = sc = ac = vc = bc = 0
                for (i = 2; i <= NF; i++) {
                    c = trim($i)
                    if (c == "章节范围" || c == "范围") rc = i
                    if (c == "批次") bc = i
                    if (c == "状态") sc = i
                    if (c == "可否写正文") ac = i
                    if (c == "当前版本") vc = i
                }
                if (!rc) rc = bc
                next
            }
            if (!rc || !sc) next
            raw = trim($rc)
            range = raw
            gsub(/[ \t]/, "", range)
            sub(/^第/, "", range); sub(/章$/, "", range)
            gsub(/–|—|~|至/, "-", range)
            if (range !~ /^[0-9]+(-[0-9]+)?$/) next
            n = split(range, nums, "-")
            if (ch + 0 < nums[1] + 0 || ch + 0 > nums[n] + 0) next
            if (++hits > 1) { result = "CONFLICT"; exit }
            cell = raw; st = trim($sc); version = vc ? trim($vc) : ""
            lo = nums[1] + 0; hi = nums[n] + 0
            if (st != "已冻结") result = "NOTFROZEN"
            else if (!ac || trim($ac) != "是") result = "BLOCKED"
            else if (version !~ /^[vV][0-9]+$/) result = "NOVERSION"
            else result = "FROZEN"
        }
        END {
            if (!hits) print "NOROW"
            else printf "%s\t%s\t%s\t%d\t%d\t%s\n", result, cell, st, lo, hi, substr(version, 2)
        }
    ' "$1"
}

fz_code="NOROW"
if [[ -f "$FREEZE_FILE" ]]; then
    IFS=$'\t' read -r fz_code fz_cell fz_status fz_lo fz_hi fz_version < <(parse_freeze_list "$FREEZE_FILE")
    case "$fz_code" in
        FROZEN)    report pass "2 批次已冻结" "冻结清单命中 ${fz_cell}（已冻结 V${fz_version}）" ;;
        BLOCKED)   report fail "2 批次已冻结" "${fz_cell} 状态为已冻结但「可否写正文」未明确为是" "Phase 9" ;;
        CONFLICT)  report fail "2 批次已冻结" "多条冻结记录覆盖本章，请核对范围和版本" "Phase 9" ;;
        NOVERSION) report fail "2 批次已冻结" "当前版本缺失或格式无效，应为 V 加数字" "Phase 9" ;;
        NOTFROZEN) report fail "2 批次已冻结" "${fz_cell} 当前状态为「${fz_status:-未知}」" "Phase 9" ;;
        *)         report fail "2 批次已冻结" "冻结清单中没有覆盖第${CHAPTER}章的批次" "Phase 8" ;;
    esac
else
    report fail "2 批次已冻结" "缺少 大纲/细纲冻结清单.md" "Phase 7"
fi

# ---------------------------------------------------------------------------
# 门控 3：Phase 9 硬逻辑已关闭（大纲/细纲.md「冻结检查」表第 1 行）
# ---------------------------------------------------------------------------
parse_hard_logic() {
    awk -F'|' '
        function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
        /^[[:space:]]*#/ { insec = ($0 ~ /冻结检查/) ? 1 : 0; next }
        !insec { next }
        /^[[:space:]]*\|[[:space:]\-:|]+\|[[:space:]]*$/ { next }
        !/^[[:space:]]*\|/ { next }
        {
            for (i = 2; i < NF; i++) if (trim($i) ~ /^(无硬逻辑矛盾|人工介入节点已完成)$/) break
            if (i >= NF) next
            verdict = trim($(i+1))
            approved = (verdict ~ /^(通过|(☑|✅|\[[xX]\]|√)[[:space:]]*通过([[:space:]]*\/[[:space:]]*(☐|\[ \])[[:space:]]*未通过)?)$/)
            if (trim($i) == "人工介入节点已完成") {
                if (!approved) { result = "PENDING"; exit }
                next
            }
            if (approved) { result = "PASSED"; logic = verdict; next }
            logic = verdict
            if (verdict ~ /(☑|☒|✅|\[[xX]\]|√)[[:space:]]*未通过|^(未|不)通过$/) result = "FAILED"
            else if (verdict ~ /☐|\[ \]/) result = "UNCHECKED"
            else result = "UNKNOWN"
            exit
        }
        END { if (result) printf "%s\t%s\n", result, logic }
    ' "$1"
}

if [[ -f "$MASTER_FILE" ]]; then
    hl_out=$(parse_hard_logic "$MASTER_FILE" || true)
    IFS=$'\t' read -r hl_code hl_cell <<< "${hl_out:-NOSECTION}"
    case "${hl_code:-NOSECTION}" in
        PASSED)    report pass "3 硬逻辑已关闭" "冻结检查「无硬逻辑矛盾」= ${hl_cell}" ;;
        PENDING)   report fail "3 冻结检查" "人工介入节点尚未确认通过" "Phase 9" ;;
        FAILED)    report fail "3 硬逻辑已关闭" "冻结检查「无硬逻辑矛盾」判定为未通过" "Phase 9" ;;
        UNCHECKED) report fail "3 硬逻辑已关闭" "冻结检查表未勾选（仍是模板状态）" "Phase 9" ;;
        UNKNOWN)   report fail "3 硬逻辑已关闭" "冻结检查判定单元格无法识别：${hl_cell}" "Phase 9" ;;
        *)         report fail "3 硬逻辑已关闭" "大纲/细纲.md 中找不到「冻结检查」的硬逻辑行" "Phase 9" ;;
    esac
else
    report fail "3 硬逻辑已关闭" "缺少 大纲/细纲.md" "Phase 7"
fi

# ---------------------------------------------------------------------------
# 门控 4：当前章细纲存在（大纲/批次细纲/ 中覆盖该章且写到该章的文件）
# ---------------------------------------------------------------------------
has_chapter_entry() {
    awk -v ch="$CHAPTER" '
        NR == 1 { sub(/^\357\273\277/, "") }
        /^[[:space:]]*#+[[:space:]]*第[[:space:]]*[0-9]+[[:space:]]*章/ {
            match($0, /[0-9]+/)
            inside = (substr($0, RSTART, RLENGTH) + 0 == ch + 0)
            match($0, /#+/); level = RLENGTH
            next
        }
        inside && /^[[:space:]]*#/ {
            match($0, /#+/)
            if (RLENGTH <= level) inside = 0
            next
        }
        inside && !/^[[:space:]]*($|>|---|<!--|([-*][[:space:]]*)?(待填|待定|待补充)[[:space:]]*$)/ { found = 1; exit }
        END { exit !found }
    ' "$1"
}

if [[ "$fz_code" != FROZEN ]]; then
    report pending "4 当前章细纲存在" "待第 2 项确定冻结版本后复核"
elif [[ -d "$BATCH_DIR" ]]; then
    hit_file=""
    for f in "$BATCH_DIR"/*.md; do
        base=${f##*/}
        [[ "$base" =~ ^第([0-9]+)((-|–|—)([0-9]+))?章_[vV]([0-9]+)\.md$ ]] || continue
        # Chapter numbers in filenames are padded decimals, including 008 and 009.
        lo=$((10#${BASH_REMATCH[1]}))
        hi=$((10#${BASH_REMATCH[4]:-$lo}))
        [[ "$lo" == "$fz_lo" && "$hi" == "$fz_hi" && "${BASH_REMATCH[5]}" == "$fz_version" ]] || continue
        if has_chapter_entry "$f"; then hit_file="$base"; break; fi
    done
    if [[ -n "$hit_file" ]]; then
        report pass "4 当前章细纲存在" "大纲/批次细纲/$hit_file"
    else
        report fail "4 当前章细纲存在" "找不到 $fz_cell V$fz_version 对应文件或第${CHAPTER}章的独立标题及内容" "Phase 8"
    fi
else
    report fail "4 当前章细纲存在" "缺少 大纲/批次细纲/ 目录" "Phase 8"
fi

# ---------------------------------------------------------------------------
# 门控 5：续写项目 Frozen_Canon 非空（新书项目不适用）
# ---------------------------------------------------------------------------
IS_CONTINUATION=0
MODE_FILE="$WORKSPACE/.novel-mode"
[[ -f "$DNA_FILE" || -f "$CANON_FILE" ]] && IS_CONTINUATION=1
if [[ -f "$MODE_FILE" ]] && grep -qi 'continuation' "$MODE_FILE"; then IS_CONTINUATION=1; fi
if [[ -f "$SESSION_FILE" ]] && grep -qiE 'Continuation_Mode[^[:alnum:]_]*(开启|启用|是|true|active|paused)' "$SESSION_FILE"; then
    IS_CONTINUATION=1
fi

count_canon_rows() {
    awk -F'|' '
        function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
        /^[[:space:]]*#/ { inside = (tolower($0) ~ /frozen_canon/); content = 0; next }
        !inside || !/^[[:space:]]*\|/ || /^[[:space:]]*\|[[:space:]\-:|]+\|[[:space:]]*$/ { next }
        {
            first = trim($2)
            if (first ~ /编号|序号|^[iI][dD]$/) {
                content = 0
                for (i = 3; i <= NF; i++) if (trim($i) == "内容") content = i
                next
            }
            if (!content || content > NF || first ~ /^((-|—|–)+|待填)?$/) next
            if (trim($content) ~ /^((-|—|–)+|待填|待定|待确认)?$/) next
            n++
        }
        END { printf "%d\n", n + 0 }
    ' "$1"
}

if [[ "$IS_CONTINUATION" -eq 0 ]]; then
    report skip "5 Frozen_Canon 非空" "新书项目，无续写不可改动清单"
elif [[ ! -f "$CANON_FILE" ]]; then
    report fail "5 Frozen_Canon 非空" "续写项目缺少 设定/不可改动清单.md" "CP3"
else
    canon_rows=$(count_canon_rows "$CANON_FILE")
    if [[ -f "$SESSION_FILE" ]] && grep -qiE 'Frozen_Canon_Confirmed[^[:alnum:]_]*(false|否)' "$SESSION_FILE"; then
        report fail "5 Frozen_Canon 非空" "会话记录显示不可改动清单尚未确认" "CP3"
    elif [[ "${canon_rows:-0}" -gt 0 ]]; then
        report pass "5 Frozen_Canon 非空" "不可改动清单 ${canon_rows} 条"
    else
        report fail "5 Frozen_Canon 非空" "不可改动清单为空（CP3 未完成）" "CP3"
    fi
fi

echo ""
echo "========================================"
if [[ "$FAILED" -eq 0 ]]; then
    echo "结果: 5 项文件检查通过，核实人工裁决后第${CHAPTER}章可进入正文 -> exit 0"
    exit 0
fi

# 去重后按出现顺序列出应返回的 Phase
phases=""
for p in "${RETURN_PHASES[@]}"; do
    case " $phases " in
        *" $p "*) ;;
        *) phases="${phases:+$phases }$p" ;;
    esac
done
echo "结果: 门控未通过，不得生成第${CHAPTER}章正文 -> exit 1"
echo "应返回: $phases"
echo "提示: 不要用占位正文绕过门控，先补齐上面标为未通过的项。"
exit 1
