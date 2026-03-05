# 🛡️ Safe OpenClaw Installer / 防禦性 OpenClaw 安裝器

> Install OpenClaw skills & plugins **without crashing your gateway.**
> 安裝 OpenClaw 技能與外掛，**不再讓你的 Gateway 死機。**

[![Agent Skills](https://img.shields.io/badge/Agent_Skills-compatible-blue)](https://agentskills.io/)

---

## The Problem / 問題

When OpenClaw's built-in AI agent installs a plugin, it often:

1. Starts `npm install` (which takes minutes for native modules)
2. **Immediately** modifies `openclaw.json` to register the new plugin
3. Gateway hot-reloads, tries to load the unfinished plugin → 💀 **Crash**

This is especially common with heavy plugins like **LanceDB**, **Sharp**, or any plugin with C++ bindings.

當 OpenClaw 內建的 AI 代理安裝外掛時，常常會：

1. 開始執行 `npm install`（原生模組需要數分鐘）
2. **立即**修改 `openclaw.json` 來註冊新外掛
3. Gateway 熱載入，嘗試載入尚未完成的外掛 → 💀 **死機**

這在安裝 **LanceDB**、**Sharp** 或任何含 C++ 綁定的外掛時特別常見。

---

## The Solution / 解決方案

This skill wraps the installation in a **9-phase defensive process** with automatic rollback:

```
Phase 0: Pre-flight     → 環境預檢 (磁碟/記憶體/工具/網路)
Phase 1: Backup          → 備份設定檔與 lockfile
Phase 2: Stop Gateway    → 防止熱載入競態條件
Phase 3: Isolated Build  → 在暫存目錄安裝，不動正式設定
Phase 4: Validate        → git fsck + 關鍵檔案存在性檢查
Phase 5: Smoke Test      → node require() 測試
Phase 6: Fix Permissions → chown 校正檔案擁有權
Phase 7: Deploy          → 原子化移動至正式目錄
Phase 8: Restart + Check → 重啟 Gateway + 60s 健康檢查
Phase 9: Report          → 完成摘要 + 日誌路徑
```

**Any failure at any phase → automatic rollback to last known good state.**
**任何階段失敗 → 自動回滾至上一個正常狀態。**

---

## Install / 安裝

This repo follows the [Agent Skills](https://agentskills.io/) open standard.

```bash
cd ~/.openclaw
```

| Agent | Command |
|---|---|
| **AntiGravity** | `git clone https://github.com/<your-username>/safe-openclaw-installer .agent/skills/safe-openclaw-installer` |
| **Claude Code** | `git clone https://github.com/<your-username>/safe-openclaw-installer .claude/skills/safe-openclaw-installer` |
| **Cursor** | `git clone https://github.com/<your-username>/safe-openclaw-installer .cursor/skills/safe-openclaw-installer` |
| **Codex** | `git clone https://github.com/<your-username>/safe-openclaw-installer .codex/skills/safe-openclaw-installer` |

---

## Usage / 使用方式

### Quick Start / 快速開始

```bash
# 1. 先測試不實際執行 / Dry-run first
bash ~/.agent/skills/safe-openclaw-installer/scripts/safe-install.sh \
  https://github.com/win4r/memory-lancedb-pro --dry-run

# 2. 正式安裝 / Live install
bash ~/.agent/skills/safe-openclaw-installer/scripts/safe-install.sh \
  https://github.com/win4r/memory-lancedb-pro --port 56789
```

### Options / 選項

| Flag | Description |
|---|---|
| `--port <PORT>` | Gateway port (default: 56789) / Gateway 連線埠 |
| `--dry-run` | Simulate without making changes / 模擬執行不實際變更 |

### Environment Variables / 環境變數

| Variable | Default | Description |
|---|---|---|
| `OPENCLAW_HOME` | `~/.openclaw` | OpenClaw home directory |
| `OPENCLAW_BIN` | `~/openclaw_222/node_modules/.bin/openclaw` | Path to OpenClaw CLI |
| `OPENCLAW_PORT` | `56789` | Default gateway port |

---

## Known Failure Modes / 已知風險

See [docs/failure-modes.md](docs/failure-modes.md) for a comprehensive analysis of **9 identified failure modes** across 3 layers (Agent, Application, Infrastructure).

請參閱 [docs/failure-modes.md](docs/failure-modes.md) 以瞭解跨 3 個層級（代理、應用、基礎設施）的 **9 大已知風險**分析。

---

## Requirements / 系統需求

- **Node.js** ≥ 18
- **Git** ≥ 2.x
- **bash** ≥ 4.x
- (Optional) `gcc`, `make` — for plugins with native C++ modules

---

## License

MIT
