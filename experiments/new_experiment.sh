#!/usr/bin/env bash
# 创建一个新的硬件/模型映射实验子目录（含标准骨架文件与同名 outputs 目录）
# 用法:
#   bash experiments/new_experiment.sh <YYYY-MM-DD> <phase> <topic>
#   bash experiments/new_experiment.sh --task <exp_name> <sub_name>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_DIR="${SCRIPT_DIR}/_template"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

MODE="top"
if [[ "${1:-}" == "--task" ]]; then
  MODE="task"
  shift
  if [[ $# -ne 2 ]]; then
    echo "用法: $0 --task <exp_name> <sub_name>" >&2; exit 1
  fi
  PARENT_NAME="$1"; SUB_NAME="$2"
fi

if [[ "$MODE" == "top" && $# -eq 3 ]]; then
  DATE="$1"; PHASE="$2"; TOPIC="$3"
elif [[ "$MODE" == "top" ]]; then
  read -r -p "实验启动日期 [YYYY-MM-DD，回车取今天]: " DATE
  DATE="${DATE:-$(date +%F)}"
  read -r -p "阶段标识 [如 phaseQ / pi05 / snapshot / timing]: " PHASE
  read -r -p "实验主题 [短横线小写英文，如 kv4-power-edap]: " TOPIC
fi

if [[ "$MODE" == "top" ]]; then
  [[ "$DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "日期格式应为 YYYY-MM-DD: $DATE" >&2; exit 1; }
  [[ -n "$PHASE" && "$PHASE" =~ ^[a-zA-Z0-9_-]+$ ]] || { echo "phase 非法: $PHASE" >&2; exit 1; }
  [[ -n "$TOPIC" && "$TOPIC" =~ ^[a-z0-9-]+$ ]] || { echo "topic 应为小写英文/数字/短横线: $TOPIC" >&2; exit 1; }
  EXP_NAME="${DATE}_${PHASE}_${TOPIC}"
  EXP_DIR="${SCRIPT_DIR}/${EXP_NAME}"
  OUT_DIR="${REPO_ROOT}/outputs/${EXP_NAME}"
  DOC_EXP_NAME="${EXP_NAME}"
else
  [[ -n "$PARENT_NAME" && -d "${SCRIPT_DIR}/${PARENT_NAME}" ]] || { echo "父实验不存在: ${SCRIPT_DIR}/${PARENT_NAME}" >&2; exit 1; }
  [[ -n "$SUB_NAME" && "$SUB_NAME" =~ ^[a-z0-9-]+$ ]] || { echo "sub_name 应为小写英文/数字/短横线: $SUB_NAME" >&2; exit 1; }
  mkdir -p "${SCRIPT_DIR}/${PARENT_NAME}/tasks"
  EXP_NAME="${PARENT_NAME}/tasks/${SUB_NAME}"
  EXP_DIR="${SCRIPT_DIR}/${EXP_NAME}"
  OUT_DIR="${REPO_ROOT}/outputs/${PARENT_NAME}/tasks/${SUB_NAME}"
  DOC_EXP_NAME="${PARENT_NAME} · 子实验 ${SUB_NAME}"
fi

if [[ -e "$EXP_DIR" ]]; then
  echo "已存在: $EXP_DIR" >&2; exit 1
fi

if [[ "$MODE" == "top" ]]; then
  mkdir -p "${EXP_DIR}/configs" "${EXP_DIR}/scripts" "${EXP_DIR}/docs/figures" "${EXP_DIR}/evidence" "${EXP_DIR}/tasks"
else
  mkdir -p "${EXP_DIR}/configs" "${EXP_DIR}/scripts" "${EXP_DIR}/docs/figures" "${EXP_DIR}/evidence"
fi
mkdir -p "$OUT_DIR"

DATE_NOW="$(date +%F)"
for doc in experiment_setup.md results.md logs.md; do
  sed -e "s/<exp_name>/${DOC_EXP_NAME}/g" \
      -e "s/YYYY-MM-DD/${DATE_NOW}/g" \
      "${TEMPLATE_DIR}/docs/${doc}" > "${EXP_DIR}/docs/${doc}"
done

echo "已创建实验目录: ${EXP_DIR}"
echo "已创建大产物输出目录: ${OUT_DIR#${REPO_ROOT}/}"
echo "下一步:"
echo "  1. 在 ${EXP_NAME}/configs/ 放入自包含硬件/实验配置"
echo "  2. 在 ${EXP_NAME}/scripts/ 编写启动与汇总脚本（单向调用 v2/ 底座）"
echo "  3. 开跑前填写 docs/experiment_setup.md"
echo "  4. 运行期间在 docs/logs.md 记录时间线与异常"
echo "  5. 完成后将小体积原始报告拷入 evidence/（逐字节 cmp 校验）并回填 docs/results.md"
