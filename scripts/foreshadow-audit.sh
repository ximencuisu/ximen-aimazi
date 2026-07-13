#!/usr/bin/env bash
# 伏笔审计脚本

set -euo pipefail

usage() {
    cat << EOF
用法: $(basename "$0") [--workspace <path>] [--current-chapter <int>]

扫描伏笔追踪文件，报告未回收的伏笔条目。
读取: <workspace>/追踪/伏笔.md；旧项目缺少账本时回退读取 .learnings/PLOT_SUSPENSE.md
当前章节默认从 <workspace>/追踪/CHAPTERS.md 自动推断，可用 --current-chapter 指定。
退出码: 0 = 无超期/未回收伏笔；1 = 存在问题。
EOF
}

WORKSPACE="."
CURRENT_CHAPTER=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --workspace)
            shift
            [[ $# -eq 0 ]] && { echo "[错误] --workspace 需要一个路径" >&2; usage; exit 2; }
            WORKSPACE="$1"
            shift
            ;;
        --current-chapter)
            shift
            [[ $# -eq 0 ]] && { echo "[错误] --current-chapter 需要一个整数" >&2; usage; exit 2; }
            CURRENT_CHAPTER="$1"
            if [[ ! "$CURRENT_CHAPTER" =~ ^[1-9][0-9]*$ ]]; then
                echo "[错误] --current-chapter 必须是正整数" >&2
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

if [ ! -d "$WORKSPACE" ]; then
    echo "[错误] 工作区不存在: $WORKSPACE" >&2
    exit 2
fi

FORESHADOW_FILE="$WORKSPACE/追踪/伏笔.md"
PLOT_SUSPENSE_FILE="$WORKSPACE/.learnings/PLOT_SUSPENSE.md"
CHAPTERS_FILE="$WORKSPACE/追踪/CHAPTERS.md"

# Resolve current chapter from CHAPTERS.md if not specified.
if [ -z "$CURRENT_CHAPTER" ]; then
    if [ -f "$CHAPTERS_FILE" ]; then
        CURRENT_CHAPTER=$(grep -E '最新章节' "$CHAPTERS_FILE" 2>/dev/null \
            | grep -oE '[0-9]+' | head -1 || true)
        if [ -z "$CURRENT_CHAPTER" ]; then
            CURRENT_CHAPTER=$(grep -oE '第\s*[0-9]+\s*章' "$CHAPTERS_FILE" 2>/dev/null \
                | grep -oE '[0-9]+' | sort -n | tail -1 || true)
        fi
    fi
fi

echo "========================================"
echo "  伏笔审计 (Foreshadow Audit)"
echo "========================================"
echo "工作区: $WORKSPACE"
echo "伏笔文件: $FORESHADOW_FILE"
echo "悬念档案: $PLOT_SUSPENSE_FILE"
echo "章节索引: $CHAPTERS_FILE"
if [ -n "$CURRENT_CHAPTER" ]; then
    echo "当前章节: $CURRENT_CHAPTER"
else
    echo "当前章节: 未知 (用 --current-chapter 指定)"
fi
echo ""

TMP_F=$(mktemp)
TMP_S=$(mktemp)
TMP_ALL=$(mktemp)
TMP_UNRESOLVED=$(mktemp)
TMP_OVERDUE=$(mktemp)
trap 'rm -f "$TMP_F" "$TMP_S" "$TMP_ALL" "$TMP_UNRESOLVED" "$TMP_OVERDUE"' EXIT

# Parse 追踪/伏笔.md canonical table; accept the legacy section name for migration.
# Output TSV: source<TAB>id<TAB>status<TAB>planted_num<TAB>planned_num
parse_foreshadow_file() {
    local file="$1"
    [ -f "$file" ] || return 0
    awk -F'|' '
        /^\s*##\s*(活跃伏笔|伏笔状态表)/ { in_active = 1; next }
        /^\s*##\s/ { in_active = 0; next }
        !in_active { next }
        !/^\s*\|/ { next }
        /^\s*\|[\s\-:|]+\|\s*$/ { next }
        {
            if (NF < 8) next
            id = $2; planted = $4; planned = $5; status = (NF >= 9 ? $7 : $6)
            gsub(/^[ \t]+|[ \t]+$/, "", id)
            gsub(/^[ \t]+|[ \t]+$/, "", planted)
            gsub(/^[ \t]+|[ \t]+$/, "", planned)
            gsub(/^[ \t]+|[ \t]+$/, "", status)
            if (id == "" || id ~ /^(ID|伏笔内容|埋设章节)/) next
            planted_num = ""; if (planted ~ /[0-9]+/) { match(planted, /[0-9]+/); planted_num = substr(planted, RSTART, RLENGTH) }
            planned_num = ""; if (planned ~ /[0-9]+/) { match(planned, /[0-9]+/); planned_num = substr(planned, RSTART, RLENGTH) }
            printf "伏笔.md\t%s\t%s\t%s\t%s\n", id, status, planted_num, planned_num
        }
    ' "$file" > "$TMP_F"
}

# Require the canonical active section plus its seven-column header/separator.
# A damaged canonical ledger must not be treated as an intentionally empty one.
validate_foreshadow_schema() {
    local file="$1"
    [ -f "$file" ] || return 0
    awk -F'|' '
        /^[[:space:]]*##[[:space:]]*(活跃伏笔|伏笔状态表)[[:space:]]*$/ { in_active = 1; seen_section = 1; next }
        /^[[:space:]]*##[[:space:]]/ { in_active = 0; next }
        !in_active || !/^[[:space:]]*\|/ { next }
        /^[[:space:]]*\|[[:space:]\-:|]+\|[[:space:]]*$/ { if (seen_header) seen_separator = 1; next }
        {
            for (i = 2; i <= NF - 1; i++) { gsub(/^[ \t]+|[ \t]+$/, "", $i) }
            if (!seen_header) {
                if (NF >= 9 && $2 == "ID" && $3 == "伏笔内容" && $4 == "埋设章节" && $5 == "预计回收" && $6 == "相关角色" && $7 == "状态" && $8 == "备注") { columns = 7; seen_header = 1 }
                else if (NF == 8 && $2 == "ID" && $3 == "伏笔内容" && $4 == "埋设章节" && ($5 == "预计回收" || $5 == "预计回收章节") && $6 ~ /^状态(\{.*\})?$/ && ($7 == "备注" || $7 ~ /^重要度(\{.*\})?$/)) { columns = 6; seen_header = 1 }
                else bad = 1
                next
            }
            if (NF < columns + 2 || $2 == "") bad = 1
        }
        END { exit !(seen_section && seen_header && seen_separator && !bad) }
    ' "$file"
}

# Parse .learnings/PLOT_SUSPENSE.md blocks (### [ID] ...).
parse_plot_suspense_file() {
    local file="$1"
    [ -f "$file" ] || return 0
    if ! command -v perl >/dev/null 2>&1; then
        echo "[错误] 未找到 perl，无法解析 PLOT_SUSPENSE.md" >&2
        return 0
    fi
    perl -CSDA -0777 -ne '
        use utf8;
        s/<!--.*?-->//sg;
        while (/^###\s+\[([^\]]+)\][^\n]*\r?\n(.*?)(?=^###\s+\[|\z)/gms) {
            my $id = $1;
            my $body = $2;
            my ($planted, $status, $planned) = ("", "", "");
            if ($body =~ /\*\*埋设章节\*\*\s*[:：]\s*([^|\r\n]+)/) { $planted = $1; }
            if ($body =~ /\*\*状态\*\*\s*[:：]\s*([^|\r\n]+)/) { $status = $1; }
            if ($body =~ /\*\*预期回收\*\*\s*[:：]\s*([^\r\n]+)/) { $planned = $1; }
            $status =~ s/^\s+|\s+$//g;
            my $planted_num = ($planted =~ /(\d+)/) ? $1 : "";
            my $planned_num = ($planned =~ /(\d+)/) ? $1 : "";
            print "PLOT_SUSPENSE.md\t$id\t$status\t$planted_num\t$planned_num\n";
        }
    ' "$file" > "$TMP_S"
}

if [ -f "$FORESHADOW_FILE" ] && ! validate_foreshadow_schema "$FORESHADOW_FILE"; then
    echo "[错误] canonical 伏笔账本结构无法识别: $FORESHADOW_FILE" >&2
    exit 2
fi
parse_foreshadow_file "$FORESHADOW_FILE"
count_f=$(wc -l < "$TMP_F" | tr -d ' ')
if [ ! -f "$FORESHADOW_FILE" ]; then
    parse_plot_suspense_file "$PLOT_SUSPENSE_FILE"
fi
count_s=$(wc -l < "$TMP_S" | tr -d ' ')

echo "从 伏笔.md 解析:           $count_f 条"
echo "从旧版兼容入口解析:         $count_s 条"
echo ""

cat "$TMP_F" "$TMP_S" > "$TMP_ALL"

# Unresolved: status not matching resolved/未埋 patterns.
awk -F'\t' '
    {
        s = $3
        if (s == "") next
        if (s ~ /已回收|已完结|已废弃|已暂缓|已弃|废弃|暂缓|归档/) next
        if (s ~ /未埋|未设/) next
        print
    }
' "$TMP_ALL" > "$TMP_UNRESOLVED"

# Overdue: unresolved + planned chapter exists + current > planned.
if [ -n "$CURRENT_CHAPTER" ]; then
    awk -F'\t' -v cur="$CURRENT_CHAPTER" '
        { if ($5 != "" && cur + 0 > $5 + 0) print }
    ' "$TMP_UNRESOLVED" > "$TMP_OVERDUE"
fi

count_unresolved=$(wc -l < "$TMP_UNRESOLVED" | tr -d ' ')
count_overdue=$(wc -l < "$TMP_OVERDUE" | tr -d ' ')

echo "========================================"
echo "  未回收伏笔 (Unresolved)"
echo "========================================"
if [ "$count_unresolved" -eq 0 ]; then
    echo "  (无)"
else
    while IFS=$'\t' read -r src id status planted planned; do
        echo "  [$src] $id | status=$status | planted=${planted:-?} | planned=${planned:-?}"
    done < "$TMP_UNRESOLVED"
fi
echo ""

echo "========================================"
echo "  超期未回收 (Overdue)"
echo "========================================"
if [ "$count_overdue" -eq 0 ]; then
    echo "  (无)"
else
    while IFS=$'\t' read -r src id status planted planned; do
        echo "  [$src] $id | planned=$planned | current=$CURRENT_CHAPTER | status=$status"
    done < "$TMP_OVERDUE"
fi
echo ""

# Exit code: 1 if any overdue or unresolved items exist.
if [ "$count_overdue" -gt 0 ] || [ "$count_unresolved" -gt 0 ]; then
    echo "结果: $count_overdue 条超期, $count_unresolved 条未回收 -> exit 1"
    exit 1
fi
echo "结果: 无超期/未回收伏笔 -> exit 0"
exit 0
