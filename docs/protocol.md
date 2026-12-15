# cubi-hook ↔ Cubi.app 協定

版本 `v: 1`。relay（`cubi-hook`）不解析 JSON，只做信封與轉送；所有解析在 `CubiKit`。

## Socket

- 路徑：`~/Library/Application Support/cubi/cubi.sock`（目錄 0700、socket 0600）。
- app 端 `getpeereid` 檢查 euid == getuid，其他 UID 直接關閉。
- relay connect 預算 300 ms；`ENOENT` / `ECONNREFUSED` → exit 0、stdout 空。

## 請求（relay → app，一行 JSON + `\n`）

```json
{"v":1,"agent":"claude-code","event":"PermissionRequest","tool":null,"pid":123,"ppid":122,
 "client":{"term_program":"ghostty","bundle_id":"com.mitchellh.ghostty","term_session_id":null,"tty":"/dev/ttys009"},
 "payload":{ ...hook stdin 原樣（去除換行）... }}
```

| 欄位 | 來源 |
|---|---|
| `agent` | `--agent`，預設 `claude-code` |
| `event` | `--event`，或 `statusline` |
| `tool` | `--tool`（只有 PreToolUse 的 AskUserQuestion matcher 會帶） |
| `client.term_program` | `TERM_PROGRAM` |
| `client.bundle_id` | `__CFBundleIdentifier`（LaunchServices 給的） |
| `client.term_session_id` | `TERM_SESSION_ID`（Terminal.app 才有） |
| `client.tty` | 沿 `pbi_ppid` 往上最多 8 層，第一個有 `e_tdev` 的程序 |
| `client.restricted` | 只有 relay 帶 `--restricted` 時才有，值是 `true`；沒帶就沒有這個欄位（信封與以前逐字相同）。Cubi 用受限模式開的 session，它的 hooks 來自 `~/.cubi/restricted-settings.json`，那份檔的指令都帶這個旗標；app 據此不在審批卡給「總是允許」。舊版 relay 不認得旗標會直接忽略 |
| `client.cubi_role` | 環境變數 `CUBI_ROLE`，有設才有這個欄位；沒設就沒有（信封與以前逐字相同）。Cubi 用角色開 session 時，指令前面帶 `CUBI_ROLE=<角色 id>`，只作用在那一個指令。relay 原樣轉送；任何程式都能設這個變數，所以 app 端只接受合格的角色 id（小寫字母、數字、`-`，1–40 字），其他值（包括不是字串）都當作沒有角色，整個信封照樣讀得出來。舊版 app 不認得這個欄位會直接忽略 |
| `payload` | stdin；空 stdin 為 `null` |

## 回覆（app → relay）

- **blocking 事件**（`PermissionRequest`、`PreToolUse` + `AskUserQuestion`）：relay 等一行回覆，**原樣**印到 stdout，exit 0。app 直接送 Claude Code 要的 `hookSpecificOutput` JSON 一行。EOF 無回覆 = 不決定，Claude Code 在終端自己問。relay 自設 deadline 115 s（hook `timeout` 設 120）。
- **其他事件**：relay 寫完 `shutdown(SHUT_WR)` 就退，不等回覆。
- **statusline**：relay 送完信封後以 `/bin/sh -c <--then 之後的字串>` 執行原本的 statusLine 指令，stdin 餵同一份 JSON，stdout 與 exit code 透傳。

## Capture 模式

`--capture` 把信封追加到 `~/Library/Application Support/cubi/capture/<agent>-<event>[-<tool>].jsonl`（0600）。用途：錄真實 payload 當 fixtures（`Tests/CubiKitTests/Fixtures/claude-<version>/`）。

## Claude Code 2.1.312 實錄欄位（2026-10-28，`Tests/CubiKitTests/Fixtures/claude-2.1.312/`）

共通：`session_id`、`transcript_path`、`cwd`、`hook_event_name`、`scratchpad_dir`；第一個 prompt 之後多 `prompt_id`、`permission_mode`（實錄值 `auto`、`default`）、`effort.level`。**沒有 session 名稱、沒有 tty。**

| 事件 | 專屬欄位 | 備註 |
|---|---|---|
| SessionStart | `source`（`startup`）、`model` | 沒有 `permission_mode` |
| UserPromptSubmit | `prompt` | |
| PreToolUse | `tool_name`、`tool_input`、`tool_use_id` | AskUserQuestion 的 `tool_input.questions[]{question, header, options[]{label, description}, multiSelect}` |
| PostToolUse | 同上 + `tool_response`（Bash：`{stdout, stderr, interrupted, ...}`）、`duration_ms` | |
| PermissionRequest | `tool_name`、`tool_input`、`permission_suggestions[]` | 實錄：`[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"curl -s https://example.com"}],"behavior":"allow","destination":"localSettings"}]`。**AskUserQuestion 也會走 PermissionRequest**（`permission_suggestions: null`）：當 PreToolUse 沒給答案時出現；app 對它回「不決定」 |
| Notification | `notification_type`、`message`、`title`（可為 null） | 實錄 `idle_prompt`「Claude is waiting for your input」、`permission_prompt`「Claude needs your permission」 |
| Stop | `last_assistant_message`、`stop_hook_active`、`background_tasks[]`、`session_crons[]` | |
| SubagentStart | `agent_id`、`agent_type`（如 `Explore`） | 沒有 `permission_mode` |
| SubagentStop | `agent_id`、`agent_type`、`agent_transcript_path`、`last_assistant_message`、`background_tasks[]{id,type,status,description,agent_type}` | |
| SessionEnd | `reason`（`prompt_input_exit`） | 預算 1.5 s |
| PostToolUseFailure、StopFailure | 未錄到 | 解析器視為可選 |

## 已驗證（2026-10-28，Claude Code 2.1.312 的 relay 端）

- app 不在：fire-and-forget 與 blocking 都在 ~12 ms 內退出，exit 0，stdout 空。
- 假 app（python unix socket）：fire-and-forget 送達；blocking 收到回覆行並原樣印出，約 47 ms。
- statusline 串接：stdout 透傳、exit code 透傳（`--then 'exit 3'` → 3）、與真實 `~/.claude/statusline.sh` 串接輸出正常。
- JSON 跳脫：引號、換行、中文、控制字元 round-trip 正確。
- `client.tty` 正確指到執行 Claude Code 的 Ghostty 分頁 tty。

## Plugin manifest

套件規格（工具套件、agent 套件、session／tick hook、行事曆規則）在 [plugins/reference.md](plugins/reference.md)。
