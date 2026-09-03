#!/usr/bin/env bash
# 去 AI 味表面层扫描脚本（第 3 层可量化指标）
#
# 用途：对单章正文做客观计数，为 Phase 12 的去 AI 味诊断提供证据。
#       只覆盖第 3 层（表面文字）中可机械计数的部分；
#       第 1 层（叙事架构）与第 2 层（话语流）需人工按 references/anti-ai-*.md 判断。
#
# 注意：本脚本输出的是**密度数据**，不是"AI 概率"。判定规则见
#       references/anti-ai-overview.md：单次命中不算证据，成簇才算；
#       阈值以 memory/project_style.md 的题材预算为准，本脚本只提供通用基线。

set -euo pipefail

usage() {
    cat << 'EOF'
用法: deslop-scan.sh [--workspace <path>] [--file <path>] [--chapter <num>]

扫描章节正文，输出表面层去 AI 味指标并写入 <workspace>/output/去AI味扫描.md。

参数:
  --workspace <path>   小说工作区路径（默认当前目录）
  --file <path>        直接指定要扫描的正文文件（优先于 --chapter）
  --chapter <num>      扫描 <workspace>/正文/ 下的指定章号；省略时取最新一章

退出码: 0 = 无超标项；1 = 存在超标项；2 = 用法错误。
EOF
}

WORKSPACE="."
TARGET_FILE=""
CHAPTER=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --workspace)
            shift
            [[ $# -eq 0 ]] && { echo "[错误] --workspace 需要一个路径" >&2; exit 2; }
            WORKSPACE="$1"; shift ;;
        --file)
            shift
            [[ $# -eq 0 ]] && { echo "[错误] --file 需要一个路径" >&2; exit 2; }
            TARGET_FILE="$1"; shift ;;
        --chapter)
            shift
            [[ $# -eq 0 ]] && { echo "[错误] --chapter 需要一个章号" >&2; exit 2; }
            CHAPTER="$1"
            if [[ ! "$CHAPTER" =~ ^[1-9][0-9]*$ ]]; then
                echo "[错误] --chapter 必须是正整数: $CHAPTER" >&2
                exit 2
            fi
            shift ;;
        -h|--help)
            usage; exit 0 ;;
        *)
            echo "[错误] 未知选项: $1" >&2; usage; exit 2 ;;
    esac
done

if ! command -v perl >/dev/null 2>&1; then
    echo "[错误] 未找到 perl，无法扫描中文正文。" >&2
    exit 2
fi

if [ ! -d "$WORKSPACE" ]; then
    echo "[错误] 工作区不存在: $WORKSPACE" >&2
    exit 2
fi

if [ -z "$TARGET_FILE" ]; then
    draft_dir="$WORKSPACE/正文"
    if [ ! -d "$draft_dir" ]; then
        echo "[错误] 正文目录不存在: $draft_dir（可用 --file 直接指定文件）" >&2
        exit 2
    fi
    if [ -n "$CHAPTER" ]; then
        padded=$(printf '%03d' "$((10#$CHAPTER))")
        TARGET_FILE=$(ls "$draft_dir"/第"$padded"章*.md 2>/dev/null | head -1 || true)
        [ -z "$TARGET_FILE" ] && TARGET_FILE=$(ls "$draft_dir"/第"$CHAPTER"章*.md 2>/dev/null | head -1 || true)
        if [ -z "$TARGET_FILE" ]; then
            echo "[错误] 未找到第 $CHAPTER 章正文文件" >&2
            exit 2
        fi
    else
        TARGET_FILE=$(ls "$draft_dir"/第*.md 2>/dev/null | sort | tail -1 || true)
        if [ -z "$TARGET_FILE" ]; then
            echo "[错误] $draft_dir 下没有 第*.md 正文文件" >&2
            exit 2
        fi
    fi
fi

if [ ! -f "$TARGET_FILE" ]; then
    echo "[错误] 正文文件不存在: $TARGET_FILE" >&2
    exit 2
fi

report_dir="$WORKSPACE/output"
mkdir -p "$report_dir"
report_file="$report_dir/去AI味扫描.md"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
engine="$script_dir/deslop-scan.pl"
if [ ! -f "$engine" ]; then
    echo "[错误] 缺少扫描引擎: $engine" >&2
    exit 2
fi
if [ ! -f "$script_dir/deslop-lexicon.txt" ]; then
    echo "[错误] 缺少词表: $script_dir/deslop-lexicon.txt" >&2
    exit 2
fi

set +e
perl "$engine" "$TARGET_FILE" "$report_file"
code=$?
set -e
exit "$code"
