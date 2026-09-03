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
# 脚本只做机械判定，不替代 Phase 9 的人工裁决；成簇判断、方案取舍仍由人决定。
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
            if [[ ! "$CHAPTER" =~ ^[1-9][0-9]*$ ]]; then
                echo "[错误] --chapter 必须是正整数" >&2
                exit 2
            fi
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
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
    if [[ "${outline_lines:-0}" -gt 1 ]]; then
        report pass "1 大纲存在" "大纲/大纲.md（${outline_lines} 行非空内容）"
    else
        report fail "1 大纲存在" "大纲/大纲.md 为空文件" "Phase 6"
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
            # 表头行：定位「章节范围/批次」「状态」「可否写正文」三列
            if ($0 ~ /状态/ && $0 !~ /[0-9]/) {
                rangecol = 0; statuscol = 0; allowcol = 0
                for (i = 2; i < NF; i++) {
                    c = trim($i)
                    if (rangecol == 0 && c ~ /章节范围|范围|批次/) rangecol = i
                    if (statuscol == 0 && c ~ /状态/) statuscol = i
                    if (allowcol == 0 && c ~ /可否写正文/) allowcol = i
                }
                next
            }
            cell = ""
            if (rangecol > 0 && rangecol < NF) cell = trim($rangecol)
            if (cell !~ /[0-9]/) {
                cell = ""
                for (i = 2; i < NF; i++) { c = trim($i); if (c ~ /[0-9]/) { cell = c; break } }
            }
            if (cell !~ /[0-9]/) next
            n = 0; tmp = cell
            while (match(tmp, /[0-9]+/)) {
                n++
                num[n] = substr(tmp, RSTART, RLENGTH) + 0
                tmp = substr(tmp, RSTART + RLENGTH)
            }
            lo = num[1]; hi = (n >= 2 ? num[2] : num[1])
            if (lo > hi) { t = lo; lo = hi; hi = t }
            if (ch + 0 < lo || ch + 0 > hi) next
            covered = 1
            st = (statuscol > 0 && statuscol < NF) ? trim($statuscol) : $0
            allow = (allowcol > 0 && allowcol < NF) ? trim($allowcol) : ""
            if (st ~ /已冻结/) {
                if (allow ~ /否/) { printf "BLOCKED\t%s\n", cell; found = 1; exit }
                printf "FROZEN\t%s\n", cell; found = 1; exit
            }
            lastcell = cell; laststatus = st
        }
        END {
            if (found) exit 0
            if (covered) printf "NOTFROZEN\t%s\t%s\n", lastcell, laststatus
            else printf "NOROW\t-\n"
        }
    ' "$1"
}

if [[ -f "$FREEZE_FILE" ]]; then
    fz_code=""; fz_cell=""; fz_status=""
    IFS=$'\t' read -r fz_code fz_cell fz_status < <(parse_freeze_list "$FREEZE_FILE") || true
    case "${fz_code:-NOROW}" in
        FROZEN)    report pass "2 批次已冻结" "冻结清单命中 ${fz_cell}（已冻结）" ;;
        BLOCKED)   report fail "2 批次已冻结" "${fz_cell} 状态为已冻结但「可否写正文」为否" "Phase 9" ;;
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
            cond = ""
            for (i = 2; i < NF; i++) { if (trim($i) ~ /硬逻辑/) cond = trim($i) }
            if (cond == "") next
            verdict = ""
            for (i = 2; i < NF; i++) {
                c = trim($i)
                if (c ~ /通过/ && c !~ /硬逻辑/) { verdict = c; break }
            }
            if (verdict ~ /(☑|☒|✅|\[[xX]\]|√)[[:space:]]*未通过/) { printf "FAILED\t%s\n", verdict; exit }
            if (verdict ~ /(☑|✅|\[[xX]\]|√)[[:space:]]*通过/)     { printf "PASSED\t%s\n", verdict; exit }
            if (verdict ~ /☐/ || verdict ~ /\[[[:space:]]\]/)       { printf "UNCHECKED\t%s\n", verdict; exit }
            if (verdict ~ /未通过/)                                  { printf "FAILED\t%s\n", verdict; exit }
            if (verdict ~ /通过/)                                    { printf "PASSED\t%s\n", verdict; exit }
            printf "UNKNOWN\t%s\n", verdict
            exit
        }
    ' "$1"
}

if [[ -f "$MASTER_FILE" ]]; then
    hl_out=$(parse_hard_logic "$MASTER_FILE" || true)
    IFS=$'\t' read -r hl_code hl_cell <<< "${hl_out:-NOSECTION}"
    case "${hl_code:-NOSECTION}" in
        PASSED)    report pass "3 硬逻辑已关闭" "冻结检查「无硬逻辑矛盾」= ${hl_cell}" ;;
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
if [[ -d "$BATCH_DIR" ]]; then
    hit_file=""
    covering_file=""
    shopt -s nullglob
    for f in "$BATCH_DIR"/*.md; do
        base=$(basename "$f")
        range=$(printf '%s' "$base" | grep -oE '第[[:space:]]*[0-9]+([-–—][0-9]+)?[[:space:]]*章' | head -1 || true)
        [[ -z "$range" ]] && continue
        lo=$(printf '%s' "$range" | grep -oE '[0-9]+' | head -1)
        hi=$(printf '%s' "$range" | grep -oE '[0-9]+' | tail -1)
        [[ -z "$lo" ]] && continue
        (( lo > hi )) && { t="$lo"; lo="$hi"; hi="$t"; }
        if (( CHAPTER >= lo && CHAPTER <= hi )); then
            covering_file="$base"
            if grep -qE "第[[:space:]]*0*${CHAPTER}[[:space:]]*章" "$f"; then
                hit_file="$base"
                break
            fi
        fi
    done
    shopt -u nullglob

    if [[ -n "$hit_file" ]]; then
        report pass "4 当前章细纲存在" "大纲/批次细纲/${hit_file}"
    elif [[ -n "$covering_file" ]]; then
        report fail "4 当前章细纲存在" "${covering_file} 覆盖本章但正文里没有第${CHAPTER}章条目" "Phase 8"
    else
        report fail "4 当前章细纲存在" "大纲/批次细纲/ 下没有覆盖第${CHAPTER}章的细纲文件" "Phase 8"
    fi
else
    report fail "4 当前章细纲存在" "缺少 大纲/批次细纲/ 目录" "Phase 8"
fi

# ---------------------------------------------------------------------------
# 门控 5：续写项目 Frozen_Canon 非空（新书项目不适用）
# ---------------------------------------------------------------------------
IS_CONTINUATION=0
[[ -f "$DNA_FILE" ]] && IS_CONTINUATION=1
[[ -f "$CANON_FILE" ]] && IS_CONTINUATION=1
if [[ -f "$SESSION_FILE" ]] && grep -qE 'Continuation_Mode[^[:alnum:]]*(开启|启用|是|true|True|TRUE)' "$SESSION_FILE"; then
    IS_CONTINUATION=1
fi

count_canon_rows() {
    awk -F'|' '
        function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
        /^[[:space:]]*\|[[:space:]\-:|]+\|[[:space:]]*$/ { next }
        !/^[[:space:]]*\|/ { next }
        {
            first = trim($2)
            if (first == "") next
            if (first ~ /条目编号|编号|类型|序号/) next
            if (first ~ /^[-—–]+$/) next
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
    if [[ "${canon_rows:-0}" -gt 0 ]]; then
        report pass "5 Frozen_Canon 非空" "不可改动清单 ${canon_rows} 条"
    else
        report fail "5 Frozen_Canon 非空" "不可改动清单为空（CP3 未完成）" "CP3"
    fi
fi

echo ""
echo "========================================"
if [[ "$FAILED" -eq 0 ]]; then
    echo "结果: 5 项前置全部满足，第${CHAPTER}章可进入正文 -> exit 0"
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





