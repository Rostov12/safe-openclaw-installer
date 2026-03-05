# Known Failure Modes / 已知風險模式

This document catalogs all identified failure modes during OpenClaw skill installation, organized by layer.
本文件按層級分類記錄所有已識別的 OpenClaw 擴充功能安裝風險。

---

## 🔴 Agent Layer / 代理層風險

### A. Session Discontinuity / 會話斷裂

- **Risk / 風險**: Each `wsl bash -c` command runs in an isolated shell. Environment variables set in one command are invisible to the next.
- **風險描述**: 每一條 `wsl bash -c` 指令都在獨立的 shell 中執行。在某一指令中設定的環境變數，在下一條指令中不可見。
- **Impact / 影響**: Dependencies install to wrong paths; LanceDB writes to default location instead of configured one.
- **Mitigation / 對策**: Use a self-contained bash script that runs all phases in a single process. ✅ Implemented in `safe-install.sh`.

### B. Timeout Interruption / 超時中斷

- **Risk / 風險**: `npm install` with C++ compilation can take 3-10 minutes. Agent tools may have short synchronous timeouts.
- **風險描述**: 包含 C++ 編譯的 `npm install` 可能耗時 3-10 分鐘。代理工具的同步等待可能有較短的超時限制。
- **Impact / 影響**: Agent assumes install completed, proceeds to modify config while npm is still running. **This is the exact cause of the Zeabur deadlock.**
- **Mitigation / 對策**: Script runs as a single background process; agent monitors via log file polling. ✅ Implemented.

### C. Truncated Output Blindness / 輸出截斷盲區

- **Risk / 風險**: Terminal output is frequently truncated. Critical warnings (e.g., `optional dependency failed`) may be hidden.
- **風險描述**: 終端輸出經常被截斷。關鍵的警告訊息可能被隱藏。
- **Impact / 影響**: Agent reports success when installation is partially broken.
- **Mitigation / 對策**: Never rely on terminal output for success determination. ✅ Script verifies key files and runs smoke tests.

---

## 🟠 Application Layer / 應用層風險

### D. Hot-Reload Race Condition / 熱載入競態條件

- **Risk / 風險**: OpenClaw Gateway may use `fs.watch` to detect changes in `~/.openclaw`. Simply placing files triggers module loading.
- **風險描述**: OpenClaw Gateway 可能透過 `fs.watch` 偵測 `~/.openclaw` 的變動。單純放置檔案就會觸發模組載入。
- **Impact / 影響**: Gateway crashes before smoke test completes.
- **Mitigation / 對策**: ✅ Phase 2 stops Gateway before any file operations. Phase 8 restarts it only after all validation passes.

### E. Config Schema Mismatch / 設定檔 Schema 不匹配

- **Risk / 風險**: Plugin expects config fields that changed/renamed in newer OpenClaw versions.
- **風險描述**: 外掛預期的設定欄位在較新的 OpenClaw 版本中已被更改或重新命名。
- **Impact / 影響**: Gateway refuses to start due to schema validation failure.
- **Mitigation / 對策**: ✅ Phase 4 checks for version compatibility markers. Phase 8 auto-rollback restores working config.

### F. Dependency Hell / 依賴地獄

- **Risk / 風險**: Plugin requires a different version of a shared dependency (e.g., `@lancedb/lancedb@0.x` vs `@lancedb/lancedb@1.x`).
- **風險描述**: 外掛需要不同版本的共享依賴項。
- **Impact / 影響**: `npm install` silently upgrades a core OpenClaw dependency, breaking existing functionality.
- **Mitigation / 對策**: ✅ Phase 1 backs up `package-lock.json`. Phase 3 installs in isolation (separate directory). Phase 4 can diff lockfiles.

---

## 🟡 Infrastructure Layer / 基礎設施層風險

### G. Disk I/O Bottleneck / 磁碟 I/O 瓶頸

- **Risk / 風險**: WSL2 VHD fragmentation or near-capacity causes extreme I/O slowdown.
- **風險描述**: WSL2 虛擬硬碟碎片化或容量接近上限，導致極端的 I/O 降速。
- **Impact / 影響**: `npm install` appears to hang; user manually interrupts, causing incomplete installation.
- **Mitigation / 對策**: ✅ Phase 0 checks available disk space (minimum 500MB).

### H. Network Interruption / 網路中斷

- **Risk / 風險**: `git clone` or `npm install` interrupted by network drop mid-transfer.
- **風險描述**: `git clone` 或 `npm install` 在傳輸過程中因網路斷線而中斷。
- **Impact / 影響**: Directory structure exists but files are incomplete. Subsequent steps cannot detect the corruption.
- **Mitigation / 對策**: ✅ Phase 0 pre-checks network connectivity. Phase 3 checks exit codes. Phase 4 runs `git fsck`. Phase 4 checks `node_modules/.package-lock.json`.

### I. OOM (Out of Memory) / 記憶體耗盡

- **Risk / 風險**: LanceDB vector index initialization or `npm install` compilation causes memory spike.
- **風險描述**: LanceDB 向量索引初始化或 `npm install` 編譯造成記憶體峰值暴增。
- **Impact / 影響**: OS OOM killer terminates the OpenClaw process, creating a "silent crash".
- **Mitigation / 對策**: ✅ Phase 0 warns if available memory < 300MB. Phase 2 stops Gateway to free memory before installation.
