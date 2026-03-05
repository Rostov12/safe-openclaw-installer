---
name: safe-openclaw-installer
version: 1.0.0
description: "Defensive OpenClaw skill/plugin installer with auto-rollback — 防禦性 OpenClaw 擴充功能安裝器，含自動回滾機制"
---

# Safe OpenClaw Installer / 防禦性 OpenClaw 安裝器

## Purpose / 目的

This skill provides a **crash-proof** installation process for OpenClaw skills and plugins.
It prevents the common failure mode where OpenClaw's internal agent modifies `config` before dependencies are fully installed — causing a "deadlock" that requires manual recovery.

本技能提供**防死機**的 OpenClaw 擴充功能安裝流程。
它能避免 OpenClaw 內建的 AI 代理在依賴項尚未安裝完成時就修改設定檔（`config`），導致系統死鎖並需要手動修復。

---

## When to Use / 適用時機

- Installing **any** OpenClaw skill, plugin, or memory provider from a GitHub repository
- Especially when the plugin includes **native modules** (C++ bindings like LanceDB, Sharp, etc.)
- When operating in **resource-constrained** environments (WSL2, containers, small VMs)

- 從 GitHub 安裝**任何** OpenClaw 技能、外掛或記憶體提供者
- 特別是當外掛包含**原生模組**（如 LanceDB、Sharp 等 C++ 綁定）時
- 在**資源受限**的環境中運行時（WSL2、容器、小型 VM）

---

## 9-Phase Installation Flow / 9 階段安裝流程

```
Phase 0: 環境預檢 (Pre-flight) → 磁碟/記憶體/工具鏈/網路
Phase 1: 備份 (Backup)         → ~/.openclaw → backup dir
Phase 2: 停止 Gateway (Stop)   → 防止熱載入衝突
Phase 3: 隔離安裝 (Isolate)    → tmp 目錄中克隆 + npm install
Phase 4: 完整性驗證 (Validate) → git fsck + 關鍵檔案檢查
Phase 5: 冒煙測試 (Smoke Test) → node -e require() test
Phase 6: 權限校正 (Permissions) → chown to current user
Phase 7: 部署 (Deploy)         → 原子化移動至正式目錄
Phase 8: 重啟 + 健康檢查       → 60s timeout + HTTP probe
Phase 9: 報告 (Report)         → 完成摘要 + 日誌路徑
```

**Any failure at any phase triggers automatic rollback.**
**任何階段的失敗都會觸發自動回滾。**

---

## How to Use / 使用方式

### As an AI Agent / 作為 AI 代理

When a user asks you to install an OpenClaw skill or plugin, follow these steps:

當使用者要求安裝 OpenClaw 技能或外掛時，請遵循以下步驟：

1. **Locate the script:**

   ```bash
   # 腳本位置 / Script location:
   ~/.agent/skills/safe-openclaw-installer/scripts/safe-install.sh
   # 或 / or:
   <playground>/safe-openclaw-installer/scripts/safe-install.sh
   ```

2. **Dry-run first (recommended):**

   ```bash
   bash <path-to>/safe-install.sh <GITHUB_URL> --dry-run
   ```

3. **Execute the installation:**

   ```bash
   bash <path-to>/safe-install.sh <GITHUB_URL> --port 56789
   ```

4. **Check the log file** at `~/.openclaw/.install_log_*.txt` if any issues occur.

### Important Notes / 重要注意事項

> [!CAUTION]
> **Never** modify `openclaw.json` manually before the script completes all 9 phases.
> **絕對不要**在腳本完成所有 9 個階段前手動修改 `openclaw.json`。

> [!TIP]
> Always run with `--dry-run` first to verify the environment is ready.
> 請務必先使用 `--dry-run` 驗證環境就緒。

---

## Configuration / 配置

| Environment Variable | Default | Description |
|---|---|---|
| `OPENCLAW_HOME` | `~/.openclaw` | OpenClaw 主目錄 |
| `OPENCLAW_BIN` | `~/openclaw_222/node_modules/.bin/openclaw` | OpenClaw CLI 路徑 |
| `OPENCLAW_PORT` | `56789` | Gateway 連線埠 |

---

## Failure Modes / 已知風險

See [docs/failure-modes.md](docs/failure-modes.md) for a comprehensive list of 9 known failure modes and their mitigations.

請參閱 [docs/failure-modes.md](docs/failure-modes.md) 以瞭解 9 大已知風險與對策。
