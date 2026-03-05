#!/usr/bin/env bash
# ============================================================================
# safe-install.sh — 防禦性 OpenClaw 擴充功能安裝器
# Safe OpenClaw Skill/Plugin Installer with Auto-Rollback
# ============================================================================
# 用法 / Usage:
#   bash safe-install.sh <GITHUB_REPO_URL> [--port <PORT>] [--dry-run]
#
# 範例 / Examples:
#   bash safe-install.sh https://github.com/win4r/memory-lancedb-pro
#   bash safe-install.sh https://github.com/win4r/memory-lancedb-pro --port 56789
#   bash safe-install.sh https://github.com/win4r/memory-lancedb-pro --dry-run
# ============================================================================

set -euo pipefail

# ─── 常數 / Constants ────────────────────────────────────────────────────────
readonly SCRIPT_NAME="$(basename "$0")"
readonly TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
readonly OPENCLAW_HOME="${OPENCLAW_HOME:-$HOME/.openclaw}"
readonly OPENCLAW_BIN="${OPENCLAW_BIN:-$HOME/openclaw_222/node_modules/.bin/openclaw}"
readonly CONFIG_FILE="${OPENCLAW_HOME}/openclaw.json"
readonly BACKUP_DIR="${OPENCLAW_HOME}/.backups/${TIMESTAMP}"
readonly TMP_BUILD_DIR="${OPENCLAW_HOME}/.tmp_install_${TIMESTAMP}"
readonly MIN_DISK_MB=500
readonly MIN_MEM_MB=300
readonly HEALTH_CHECK_TIMEOUT=60
readonly LOG_FILE="${OPENCLAW_HOME}/.install_log_${TIMESTAMP}.txt"

# ─── 顏色 / Colors ──────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# ─── 全域變數 / Globals ─────────────────────────────────────────────────────
REPO_URL=""
PORT="${OPENCLAW_PORT:-56789}"
DRY_RUN=false
GATEWAY_WAS_RUNNING=false
ROLLBACK_NEEDED=false
PHASE=0

# ─── 日誌函數 / Logging ─────────────────────────────────────────────────────
log_info()  { echo -e "${GREEN}[✓ Phase ${PHASE}]${NC} $*" | tee -a "$LOG_FILE"; }
log_warn()  { echo -e "${YELLOW}[⚠ Phase ${PHASE}]${NC} $*" | tee -a "$LOG_FILE"; }
log_error() { echo -e "${RED}[✗ Phase ${PHASE}]${NC} $*" | tee -a "$LOG_FILE"; }
log_phase() { echo -e "\n${CYAN}═══════════════════════════════════════════════${NC}" | tee -a "$LOG_FILE"
              echo -e "${BLUE}  Phase ${PHASE}: $*${NC}" | tee -a "$LOG_FILE"
              echo -e "${CYAN}═══════════════════════════════════════════════${NC}\n" | tee -a "$LOG_FILE"; }

# ─── 參數解析 / Argument Parsing ─────────────────────────────────────────────
parse_args() {
    if [[ $# -lt 1 ]]; then
        echo "用法 / Usage: $SCRIPT_NAME <GITHUB_REPO_URL> [--port <PORT>] [--dry-run]"
        exit 1
    fi
    REPO_URL="$1"; shift
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --port)  PORT="$2"; shift 2 ;;
            --dry-run) DRY_RUN=true; shift ;;
            *) log_error "未知參數 / Unknown argument: $1"; exit 1 ;;
        esac
    done
    # 從 URL 擷取專案名稱 / Extract project name from URL
    REPO_NAME="$(basename "$REPO_URL" .git)"
}

# ─── 自動回滾陷阱 / Auto-Rollback Trap ─────────────────────────────────────
cleanup_on_failure() {
    local exit_code=$?
    if [[ "$ROLLBACK_NEEDED" == true && $exit_code -ne 0 ]]; then
        echo ""
        log_error "═══ 偵測到失敗！啟動自動回滾... ═══"
        log_error "═══ Failure detected! Initiating auto-rollback... ═══"

        # 回復設定檔 / Restore config
        if [[ -f "${BACKUP_DIR}/openclaw.json" ]]; then
            cp "${BACKUP_DIR}/openclaw.json" "$CONFIG_FILE" 2>/dev/null || true
            log_warn "已回復設定檔 / Config restored from backup"
        fi

        # 清理暫存目錄 / Clean up temp directory
        if [[ -d "$TMP_BUILD_DIR" ]]; then
            rm -rf "$TMP_BUILD_DIR" 2>/dev/null || true
            log_warn "已清理暫存目錄 / Temp build directory cleaned"
        fi

        # 重啟 Gateway（如果先前有在運行） / Restart Gateway if it was running
        if [[ "$GATEWAY_WAS_RUNNING" == true ]]; then
            log_warn "嘗試重啟 Gateway... / Attempting Gateway restart..."
            export OPENCLAW_PORT="$PORT"
            nohup "$OPENCLAW_BIN" gateway --allow-unconfigured --port "$PORT" > /dev/null 2>&1 &
            sleep 3
            if ss -tulnp 2>/dev/null | grep -q ":${PORT}"; then
                log_info "Gateway 已恢復運行 / Gateway restored successfully"
            else
                log_error "Gateway 恢復失敗，請手動啟動 / Gateway restore failed, manual restart required"
            fi
        fi

        log_error "回滾完成。安裝日誌: ${LOG_FILE}"
        log_error "Rollback complete. Install log: ${LOG_FILE}"
    fi

    # 清理暫存（成功時也要） / Clean temp on success too
    if [[ -d "$TMP_BUILD_DIR" && $exit_code -eq 0 ]]; then
        rm -rf "$TMP_BUILD_DIR" 2>/dev/null || true
    fi
}
trap cleanup_on_failure EXIT

# ============================================================================
# Phase 0: 環境預檢 / Pre-flight Checks
# ============================================================================
phase_0_preflight() {
    PHASE=0
    log_phase "環境預檢 / Pre-flight Checks"

    # 檢查磁碟空間 / Check disk space
    local avail_mb
    avail_mb=$(df -m "$HOME" | awk 'NR==2{print $4}')
    if [[ "$avail_mb" -lt "$MIN_DISK_MB" ]]; then
        log_error "磁碟空間不足: ${avail_mb}MB < ${MIN_DISK_MB}MB"
        log_error "Insufficient disk space: ${avail_mb}MB < ${MIN_DISK_MB}MB"
        return 1
    fi
    log_info "磁碟空間: ${avail_mb}MB ✓"

    # 檢查記憶體 / Check memory
    local avail_mem_mb
    avail_mem_mb=$(free -m 2>/dev/null | awk '/^Mem:/{print $7}' || echo "0")
    if [[ "$avail_mem_mb" -gt 0 && "$avail_mem_mb" -lt "$MIN_MEM_MB" ]]; then
        log_warn "可用記憶體偏低: ${avail_mem_mb}MB (建議 > ${MIN_MEM_MB}MB)"
        log_warn "Low available memory: ${avail_mem_mb}MB (recommended > ${MIN_MEM_MB}MB)"
    else
        log_info "可用記憶體: ${avail_mem_mb}MB ✓"
    fi

    # 檢查必要工具 / Check required tools
    local tools=("git" "node" "npm")
    for tool in "${tools[@]}"; do
        if ! command -v "$tool" &>/dev/null; then
            log_error "缺少必要工具: $tool"
            log_error "Missing required tool: $tool"
            return 1
        fi
    done
    log_info "必要工具已就緒 (git, node, npm) ✓"

    # 檢查編譯工具（選擇性） / Check build tools (optional)
    if command -v gcc &>/dev/null && command -v make &>/dev/null; then
        log_info "編譯工具已就緒 (gcc, make) ✓"
    else
        log_warn "編譯工具不全，含原生模組的套件可能安裝失敗"
        log_warn "Build tools incomplete, native modules may fail to install"
    fi

    # 檢查 OpenClaw 安裝 / Check OpenClaw installation
    if [[ ! -d "$OPENCLAW_HOME" ]]; then
        log_error "找不到 OpenClaw 目錄: $OPENCLAW_HOME"
        log_error "OpenClaw directory not found: $OPENCLAW_HOME"
        return 1
    fi
    log_info "OpenClaw 目錄: ${OPENCLAW_HOME} ✓"

    # 檢查網路連線（帶超時） / Check network (with timeout)
    if ! timeout 15 git ls-remote "$REPO_URL" HEAD &>/dev/null; then
        log_error "無法在 15 秒內連線至遠端儲存庫: $REPO_URL"
        log_error "Cannot reach remote repository within 15s: $REPO_URL"
        return 1
    fi
    log_info "網路連線正常，儲存庫可存取 ✓"

    log_info "環境預檢完成 / Pre-flight checks passed ✓"
}

# ============================================================================
# Phase 1: 備份 / Backup
# ============================================================================
phase_1_backup() {
    PHASE=1
    log_phase "備份 / Backup"

    mkdir -p "$BACKUP_DIR"

    # 備份設定檔 / Backup config
    if [[ -f "$CONFIG_FILE" ]]; then
        cp "$CONFIG_FILE" "${BACKUP_DIR}/openclaw.json"
        log_info "已備份設定檔 → ${BACKUP_DIR}/openclaw.json"
    else
        log_warn "設定檔不存在，跳過備份 / Config file not found, skipping"
    fi

    # 備份 package-lock.json / Backup lockfile
    local openclaw_pkg_dir
    openclaw_pkg_dir="$(dirname "$(dirname "$OPENCLAW_BIN")")"
    if [[ -f "${openclaw_pkg_dir}/package-lock.json" ]]; then
        cp "${openclaw_pkg_dir}/package-lock.json" "${BACKUP_DIR}/package-lock.json"
        log_info "已備份 package-lock.json"
    fi

    ROLLBACK_NEEDED=true
    log_info "備份完成，自動回滾已啟用 / Backup complete, auto-rollback enabled ✓"
}

# ============================================================================
# Phase 2: 停止 Gateway / Stop Gateway
# ============================================================================
phase_2_stop_gateway() {
    PHASE=2
    log_phase "停止 Gateway / Stop Gateway"

    if ss -tulnp 2>/dev/null | grep -q ":${PORT}"; then
        GATEWAY_WAS_RUNNING=true
        log_info "偵測到 Gateway 正在運行，準備停止..."
        log_info "Gateway detected running, stopping..."

        if [[ "$DRY_RUN" == true ]]; then
            log_warn "[DRY-RUN] 將會停止 Gateway / Would stop Gateway"
        else
            # 嘗試優雅停止 / Try graceful stop
            "$OPENCLAW_BIN" gateway stop 2>/dev/null || true
            sleep 2

            # 確認已停止 / Verify stopped
            if ss -tulnp 2>/dev/null | grep -q ":${PORT}"; then
                log_warn "優雅停止失敗，強制終止... / Graceful stop failed, force killing..."
                pkill -f "openclaw-gatewa" 2>/dev/null || true
                sleep 2
            fi
            log_info "Gateway 已停止 ✓"
        fi
    else
        log_info "Gateway 未在運行，跳過 / Gateway not running, skipping"
    fi
}

# ============================================================================
# Phase 3: 隔離克隆與安裝 / Isolated Clone & Install
# ============================================================================
phase_3_isolated_install() {
    PHASE=3
    log_phase "隔離克隆與安裝 / Isolated Clone & Install"

    mkdir -p "$TMP_BUILD_DIR"

    if [[ "$DRY_RUN" == true ]]; then
        log_warn "[DRY-RUN] 將會克隆 ${REPO_URL} → ${TMP_BUILD_DIR}/${REPO_NAME}"
        log_warn "[DRY-RUN] 將會執行 npm install"
        return 0
    fi

    # 克隆儲存庫 / Clone repository
    log_info "克隆儲存庫中... / Cloning repository..."
    if ! git clone --depth 1 "$REPO_URL" "${TMP_BUILD_DIR}/${REPO_NAME}" 2>&1 | tee -a "$LOG_FILE"; then
        log_error "克隆失敗 / Clone failed"
        return 1
    fi

    # 驗證克隆完整性 / Verify clone integrity
    if ! (cd "${TMP_BUILD_DIR}/${REPO_NAME}" && git fsck --no-full 2>/dev/null); then
        log_warn "Git 完整性檢查有警告 / Git integrity check has warnings"
    fi
    log_info "克隆完成 ✓"

    # 安裝依賴（如果有 package.json） / Install dependencies
    if [[ -f "${TMP_BUILD_DIR}/${REPO_NAME}/package.json" ]]; then
        log_info "安裝 npm 依賴中 (可能需要數分鐘)..."
        log_info "Installing npm dependencies (may take several minutes)..."
        if ! (cd "${TMP_BUILD_DIR}/${REPO_NAME}" && npm install --no-audit --no-fund 2>&1 | tee -a "$LOG_FILE"); then
            log_error "npm install 失敗 / npm install failed"
            return 1
        fi
        log_info "npm 依賴安裝完成 ✓"
    fi

    # 安裝 Python 依賴（如果有 pyproject.toml 或 requirements.txt） / Install Python deps
    if [[ -f "${TMP_BUILD_DIR}/${REPO_NAME}/pyproject.toml" ]]; then
        if command -v uv &>/dev/null; then
            log_info "安裝 Python 依賴中 (uv)..."
            (cd "${TMP_BUILD_DIR}/${REPO_NAME}" && uv sync 2>&1 | tee -a "$LOG_FILE") || true
        fi
    elif [[ -f "${TMP_BUILD_DIR}/${REPO_NAME}/requirements.txt" ]]; then
        if command -v uv &>/dev/null; then
            log_info "安裝 Python 依賴中 (uv pip)..."
            (cd "${TMP_BUILD_DIR}/${REPO_NAME}" && uv pip install -r requirements.txt 2>&1 | tee -a "$LOG_FILE") || true
        fi
    fi

    log_info "隔離安裝完成 ✓"
}

# ============================================================================
# Phase 4: 完整性驗證 / Integrity Validation
# ============================================================================
phase_4_validate() {
    PHASE=4
    log_phase "完整性驗證 / Integrity Validation"

    local target="${TMP_BUILD_DIR}/${REPO_NAME}"

    if [[ "$DRY_RUN" == true ]]; then
        log_warn "[DRY-RUN] 將會驗證 ${target} 的完整性"
        return 0
    fi

    # 檢查關鍵檔案存在性 / Check key files exist
    local key_files=("README.md" "SKILL.md" "package.json" "pyproject.toml")
    local found_any=false
    for f in "${key_files[@]}"; do
        if [[ -f "${target}/${f}" ]]; then
            log_info "發現 ${f} ✓"
            found_any=true
        fi
    done

    if [[ "$found_any" == false ]]; then
        log_error "未發現任何預期的專案檔案 / No expected project files found"
        return 1
    fi

    # 若有 node_modules，檢查其完整性 / Check node_modules integrity
    if [[ -d "${target}/node_modules" ]]; then
        if [[ -f "${target}/node_modules/.package-lock.json" ]]; then
            log_info "node_modules 完整性標記存在 ✓"
        else
            log_warn "node_modules 可能不完整 (缺少 .package-lock.json)"
            log_warn "node_modules might be incomplete (missing .package-lock.json)"
        fi
    fi

    log_info "完整性驗證通過 ✓"
}

# ============================================================================
# Phase 5: 冒煙測試 / Smoke Test
# ============================================================================
phase_5_smoke_test() {
    PHASE=5
    log_phase "冒煙測試 / Smoke Test"

    local target="${TMP_BUILD_DIR}/${REPO_NAME}"

    if [[ "$DRY_RUN" == true ]]; then
        log_warn "[DRY-RUN] 將會執行冒煙測試"
        return 0
    fi

    # 嘗試載入主模組 / Try loading main module
    if [[ -f "${target}/package.json" ]]; then
        local main_file
        main_file=$(node -e "try{const p=require('${target}/package.json');console.log(p.main||'index.js')}catch(e){console.log('index.js')}" 2>/dev/null)
        if [[ -f "${target}/${main_file}" ]]; then
            log_info "嘗試載入主模組: ${main_file}..."
            if node -e "try{require('${target}/${main_file}');console.log('OK')}catch(e){console.log('WARN: '+e.message)}" 2>&1 | tee -a "$LOG_FILE"; then
                log_info "主模組載入測試完成 ✓"
            fi
        else
            log_warn "找不到主模組 ${main_file}，跳過載入測試"
        fi
    fi

    log_info "冒煙測試完成 ✓"
}

# ============================================================================
# Phase 6: 權限校正 / Permission Fix
# ============================================================================
phase_6_fix_permissions() {
    PHASE=6
    log_phase "權限校正 / Permission Fix"

    local target="${TMP_BUILD_DIR}/${REPO_NAME}"

    if [[ "$DRY_RUN" == true ]]; then
        log_warn "[DRY-RUN] 將會校正 ${target} 的檔案權限"
        return 0
    fi

    chown -R "$(id -u):$(id -g)" "$target" 2>/dev/null || true
    log_info "檔案擁有權已校正為 $(whoami) ✓"
}

# ============================================================================
# Phase 7: 移入正式目錄 / Deploy to Production
# ============================================================================
phase_7_deploy() {
    PHASE=7
    log_phase "部署至正式目錄 / Deploy to Production"

    local source="${TMP_BUILD_DIR}/${REPO_NAME}"
    local dest="${OPENCLAW_HOME}/skills/${REPO_NAME}"

    if [[ "$DRY_RUN" == true ]]; then
        log_warn "[DRY-RUN] 將會移動 ${source} → ${dest}"
        return 0
    fi

    # 建立技能目錄 / Create skills directory
    mkdir -p "${OPENCLAW_HOME}/skills"

    # 如果已存在，先移至備份 / If exists, move to backup first
    if [[ -d "$dest" ]]; then
        mv "$dest" "${BACKUP_DIR}/${REPO_NAME}_old"
        log_warn "已將舊版移至備份 / Old version backed up"
    fi

    # 原子化移動 / Atomic move
    mv "$source" "$dest"
    log_info "已部署至 ${dest} ✓"
}

# ============================================================================
# Phase 8: 重啟 Gateway + 健康檢查 / Restart & Health Check
# ============================================================================
phase_8_restart_and_check() {
    PHASE=8
    log_phase "重啟 Gateway + 健康檢查 / Restart & Health Check"

    if [[ "$GATEWAY_WAS_RUNNING" == false ]]; then
        log_info "Gateway 先前未在運行，跳過重啟 / Gateway was not running, skipping"
        return 0
    fi

    if [[ "$DRY_RUN" == true ]]; then
        log_warn "[DRY-RUN] 將會重啟 Gateway 並等待 ${HEALTH_CHECK_TIMEOUT} 秒健康檢查"
        return 0
    fi

    log_info "啟動 Gateway (port: ${PORT})..."
    export OPENCLAW_PORT="$PORT"
    nohup "$OPENCLAW_BIN" gateway --allow-unconfigured --port "$PORT" > /dev/null 2>&1 &
    local gw_pid=$!

    # 健康檢查倒數 / Health check countdown
    local elapsed=0
    while [[ $elapsed -lt $HEALTH_CHECK_TIMEOUT ]]; do
        if ss -tulnp 2>/dev/null | grep -q ":${PORT}"; then
            log_info "Gateway 在 ${elapsed} 秒後啟動成功 ✓"

            # 額外驗證 HTTP 回應 / Extra HTTP response check
            if command -v curl &>/dev/null; then
                local http_code
                http_code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${PORT}" 2>/dev/null || echo "000")
                if [[ "$http_code" == "200" || "$http_code" == "401" || "$http_code" == "302" ]]; then
                    log_info "HTTP 回應碼: ${http_code} ✓"
                else
                    log_warn "HTTP 回應碼異常: ${http_code}"
                fi
            fi

            ROLLBACK_NEEDED=false
            return 0
        fi
        sleep 2
        elapsed=$((elapsed + 2))
        echo -ne "  等待中... ${elapsed}/${HEALTH_CHECK_TIMEOUT}s\r"
    done

    log_error "Gateway 在 ${HEALTH_CHECK_TIMEOUT} 秒內未能啟動"
    log_error "Gateway failed to start within ${HEALTH_CHECK_TIMEOUT}s"
    return 1
}

# ============================================================================
# Phase 9: 完成報告 / Final Report
# ============================================================================
phase_9_report() {
    PHASE=9
    log_phase "完成報告 / Final Report"

    ROLLBACK_NEEDED=false

    echo "" | tee -a "$LOG_FILE"
    echo -e "${GREEN}╔══════════════════════════════════════════════════╗${NC}" | tee -a "$LOG_FILE"
    echo -e "${GREEN}║  🦞 OpenClaw 擴充功能安裝完成！                   ║${NC}" | tee -a "$LOG_FILE"
    echo -e "${GREEN}║  🦞 OpenClaw Skill Installation Complete!        ║${NC}" | tee -a "$LOG_FILE"
    echo -e "${GREEN}╠══════════════════════════════════════════════════╣${NC}" | tee -a "$LOG_FILE"
    echo -e "${GREEN}║${NC}  專案 / Project : ${REPO_NAME}" | tee -a "$LOG_FILE"
    echo -e "${GREEN}║${NC}  位置 / Path    : ${OPENCLAW_HOME}/skills/${REPO_NAME}" | tee -a "$LOG_FILE"
    echo -e "${GREEN}║${NC}  備份 / Backup  : ${BACKUP_DIR}" | tee -a "$LOG_FILE"
    echo -e "${GREEN}║${NC}  日誌 / Log     : ${LOG_FILE}" | tee -a "$LOG_FILE"
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${YELLOW}║${NC}  模式 / Mode    : DRY-RUN (未實際執行)" | tee -a "$LOG_FILE"
    fi
    echo -e "${GREEN}╚══════════════════════════════════════════════════╝${NC}" | tee -a "$LOG_FILE"
}

# ============================================================================
# 主程式 / Main
# ============================================================================
main() {
    mkdir -p "$(dirname "$LOG_FILE")"
    echo "=== Safe OpenClaw Installer — ${TIMESTAMP} ===" > "$LOG_FILE"
    echo "Repository: ${REPO_URL:-'(not yet parsed)'}" >> "$LOG_FILE"

    parse_args "$@"

    echo -e "${CYAN}"
    echo "  ╔═══════════════════════════════════════════════╗"
    echo "  ║  🛡️  Safe OpenClaw Installer v1.0             ║"
    echo "  ║  防禦性 OpenClaw 擴充功能安裝器                 ║"
    echo "  ╚═══════════════════════════════════════════════╝"
    echo -e "${NC}"
    echo "  目標 / Target : ${REPO_URL}"
    echo "  連線埠 / Port  : ${PORT}"
    echo "  模式 / Mode   : $(if $DRY_RUN; then echo 'DRY-RUN'; else echo 'LIVE'; fi)"
    echo ""

    phase_0_preflight
    phase_1_backup
    phase_2_stop_gateway
    phase_3_isolated_install
    phase_4_validate
    phase_5_smoke_test
    phase_6_fix_permissions
    phase_7_deploy
    phase_8_restart_and_check
    phase_9_report
}

main "$@"
