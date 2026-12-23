<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Cubi">
</p>

<h1 align="center">Cubi</h1>

<p align="center"><b>住在 MacBook 瀏海的 Claude Code 小機器人 Cubiiii。</b></p>

<p align="center">
  <a href="https://github.com/jc33654/cubi/releases"><img src="https://img.shields.io/github/v/release/jc33654/cubi?label=release" alt="release"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-black" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/%E7%AC%AC%E4%B8%89%E6%96%B9%E4%BE%9D%E8%B3%B4-0-brightgreen" alt="零第三方依賴">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT"></a>
</p>

<p align="center">
  <img src="docs/images/hero.png" width="720" alt="瀏海兩側：左邊三隻機器人與一個晚安膠囊，右邊 ＋ 與 5h / 7d 用量">
</p>

每開一個 Claude Code session，瀏海旁就多一隻 Cubiiiii。它在想事情、在跑工具、在等你、累了、睡了，一眼看得出來。要你批准指令或回答問題時，卡片直接從瀏海滑下來，按一下就好，不用去翻是哪個終端分頁在叫。

一個 app 加一個 hook relay。沒有雲端、沒有帳號、沒有遙測：資料只在這台機器的 unix socket 上走。

## 為什麼

同時開三、四個 Claude Code，每個都在不同的終端分頁裡。誰在等我批准？誰已經做完了？哪個 context 快爆了？切來切去很煩，漏掉一個「要不要允許」更煩。

瀏海平常就是一塊黑，剛好拿來住人。住進去的叫 Cubiiii：i 的數量沒有規定，看心情。

## 認識 Cubiiiiii

一隻 Cubiii 就是一個 session，各自一種顏色（右鍵可以換形狀、換顏色，它會記得）。表情就是狀態：

<table>
  <tr>
    <td align="center"><img src="docs/images/bot-idle.png" width="65"><br><b>idle</b><br><sub>等你說話</sub></td>
    <td align="center"><img src="docs/images/bot-thinking.png" width="65"><br><b>thinking</b><br><sub>頭頂三點</sub></td>
    <td align="center"><img src="docs/images/bot-working.png" width="65"><br><b>working</b><br><sub>在跑工具</sub></td>
    <td align="center"><img src="docs/images/bot-waiting.png" width="65"><br><b>waiting</b><br><sub>跳著等你批准或回答</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/bot-happy.png" width="65"><br><b>happy</b><br><sub>做完了，開心 1.5 秒</sub></td>
    <td align="center"><img src="docs/images/bot-error.png" width="65"><br><b>error</b><br><sub>抖一下</sub></td>
    <td align="center"><img src="docs/images/bot-sleeping.png" width="65"><br><b>sleeping</b><br><sub>10 分鐘沒動靜（可調），點一下叫醒</sub></td>
    <td align="center"><img src="docs/images/bot-tired.png" width="65"><br><b>tired</b><br><sub>context ≥ 80%，≥ 90% 紅邊脈動</sub></td>
  </tr>
</table>

眼睛會跟著你的滑鼠轉。

## 它會做的事

- 🛎️ **審批直接在瀏海上按** — Claude Code 要跑指令、改檔案，卡片滑下來：**拒絕／在終端處理／總是允許／允許**。你在終端先答了，卡片自己收回。
- ❓ **AskUserQuestion 也在這裡答** — 每題一組按鈕，多選用勾選；想回終端答也行。
- 🔍 **看它改了什麼** — 清單上的 `+N −M` 徽章點開就是那次 Edit / Write 的 diff。
- 📊 **plan 用量** — 右翼顯示 5h / 7d 用掉的百分比，跨 session 合併，快到上限會變色。
- 🪫 **context 快滿會露出疲憊表情** — 不用自己去看 status line。
- 🧭 **點 Cubiii 跳到它的終端** — Terminal.app、Ghostty 都認得分頁；在 Claude app 裡開的 session 會切到那段對話。
- ➕ **從瀏海開新 session** — 選專案、填第一句話、新對話或接續，⌘↩ 就開在你的終端裡。
- ⭐ **專注獎勵**（預設關，設定頁「專注」打開）— session 在忙的時間每累積滿 25 分鐘，得到一顆星星，島的右翼顯示今天幾顆。
- 🌙 **晚安區** — 放著不管的 session 自動進晚安區不佔位子；也可以手動「去睡覺」或「放生」。
- 🎨 **換形狀、換顏色、拖著排順序** — 全部記得住，Cubi 重啟、session 回來都還在。
- 🪟 **拖出來變浮動視窗** — 沒瀏海的螢幕、外接螢幕都能用，拖回頂端就回去。
- 🔌 **其他 agent 也能接** — 一份 manifest 就能讓別的 agent 的 session 出現在島上（目前只能監看）。
- 🧰 **工具插件** — 一個 HTML 面板加一張白名單指令表就是一個插件，從選單打開；還能在每個 session 的資訊窗掛一塊自己的內容。
- 🗓️ **工時進行事曆** — sprint 套件（另外安裝，見「安裝」）把 session 有在做的時段寫進你選的行事曆、對到 Jira 工單，sprint 結束時回顧頁有估點 vs 實際、burndown 與投入時數。

<p align="center">
  <img src="docs/images/approval.png" width="640" alt="審批卡片：alpha 想要執行指令，拒絕／在終端處理／總是允許／允許"><br>
  <sub>要批准的時候，整張卡片就在瀏海下面。</sub>
</p>

<p align="center">
  <img src="docs/images/question.png" width="640" alt="AskUserQuestion 卡片：三個選項各一張按鈕"><br>
  <sub>Claude 問你問題，Cubiiii 把選項變成按鈕。</sub>
</p>

<p align="center">
  <img src="docs/images/diff.png" width="640" alt="diff 卡片：一次 Edit 的 +2 −1"><br>
  <sub>它剛改了什麼，點徽章就看得到。</sub>
</p>

<p align="center">
  <img src="docs/images/floating.png" width="300" alt="浮動視窗版的島"><br>
  <sub>拖離瀏海就變成浮動視窗，Cubiiiii 哪個螢幕都能住。</sub>
</p>

## 安裝

### 現成的 app

```
curl -fsSL https://raw.githubusercontent.com/jc33654/cubi/main/scripts/install.sh | bash
```

不用 Xcode、不用憑證。腳本會從 GitHub Releases 抓最新的 `Cubi.zip`，做完整性校驗（sha256）與來源驗證（簽章必須是 Cubi 的 `cubi-dev` 憑證，憑證 hash 寫在腳本裡），裝到 `~/Applications/Cubi.app`，拿掉 quarantine 後打開。`CUBI_VERSION=v0.3.0` 可以指定版本；v0.3.0 之前的版本（v0.1.x、v0.2.x）是舊憑證簽的，裝不了（「簽章不符」）。

**你在信任什麼**：Cubi 沒有 Apple 公證（不買 Developer ID 的代價），所以 macOS 的 Gatekeeper 會擋它。腳本替你做的事是：先用 `codesign -R` 確認這個包真的是用 Cubi 的憑證簽的，確認過才拿掉 quarantine。不想跑 `curl | bash` 的話，自己來：

1. 到 [Releases](https://github.com/jc33654/cubi/releases) 下載 `Cubi.zip`，解開拖到 `~/Applications`。
2. 第一次打開會被擋：到「系統設定 › 隱私權與安全性」，在下方找到 Cubi 被阻擋的訊息，按「強制打開」，再確認一次（依 Apple 2024-08-06 的公告 [Updates to runtime protection in macOS Sequoia](https://developer.apple.com/news/?id=saqachfa)：macOS Sequoia 起不能再用 Control-click（右鍵）「打開」略過，要到系統設定的隱私權與安全性；按鈕字樣取自 macOS 26 的系統設定）。

0.3.0 換了簽章憑證（舊的 2027 年到期），從 0.2.x 升上來時，有些權限要再給一次（自動化會再問是實測；完整清單見 [docs/CHANGELOG.md](docs/CHANGELOG.md) 的「升級注意」）。之後用同一張憑證簽的版本，自動化授權應該不用重做（推論，依 TCC 以 designated requirement 認 app 的規則）。套件存在鑰匙圈的密碼（例如 sprint 的 Jira token）不一樣：每次更新後第一次讀取時會再問一次，按「允許」（實測，同一張憑證也會問）。

`Cubi.zip` 只有 app 本身，套件都另外裝：

- **sprint**（Jira 工單、估點與實際、時數、回顧圖表）：放在另一個 repo：[jc33654/cubi-sprint](https://github.com/jc33654/cubi-sprint)。沒裝 Cubi 也能用瀏覽器開同一個面板，說明在那個 repo 的 README。

  ```bash
  curl -fsSL https://raw.githubusercontent.com/jc33654/cubi-sprint/main/scripts/install.sh | bash
  ```

- **範例套件**：從原始碼裝，版本要跟你裝的 Cubi 一致（下面第一行會讀你裝的 Cubi 版本，clone 同一版）：

  ```
  git clone --branch "v$(~/Applications/Cubi.app/Contents/MacOS/cubi --version | cut -d' ' -f2)" --depth 1 https://github.com/jc33654/cubi.git
  cd cubi
  scripts/install-plugin.sh docs/plugins/example-tool
  ```

裝完到設定 › 插件按「重新載入」。各版的變化見 [docs/CHANGELOG.md](docs/CHANGELOG.md)。

### 從原始碼建置

需要 macOS 15 以上（沒瀏海的螢幕也行，會在頂端置中浮一條小 pill）、Xcode Command Line Tools（`xcode-select --install`，**不需要 Xcode.app**）、Claude Code 2.1.312 以上。

```
git clone https://github.com/jc33654/cubi.git
cd cubi
make cert      # 檢查簽章憑證，第一次會告訴你怎麼建
make icon      # 由程式自己畫出 app icon（可略過，略過就沒有 icon）
make install   # 建置、打包、簽章、安裝到 ~/Applications/Cubi.app
open ~/Applications/Cubi.app
```

憑證怎麼建、其他 make 目標、發版流程都在 [docs/development.md](docs/development.md)。

### 第一次執行

1. 啟動後 menubar 會有一個圖示，但 menubar 太滿時 macOS 會把它藏到瀏海後面。**所有選單在島上按右鍵**也有：顯示／收起、保持顯示、系統通知、音效、登入時啟動、設定…、結束。
2. hooks 還沒裝時會自動打開設定視窗。按 **安裝…**，看完 diff 再按 **寫入**。寫入前會先備份到 `~/.claude/backups/cubi/`。
3. **重開已開著的 Claude Code**：hooks 在 session 啟動時讀取，中途改 settings 不生效。status line 則是熱更新。
4. 第一次點機器人跳回終端時，macOS 會跳 **Automation** 授權（控制 Terminal / Ghostty），按允許。
5. 系統通知預設關；在設定頁開啟時 macOS 會問通知授權。

## 操作一覽

| 動作 | 效果 |
|---|---|
| Cubi 卡住、關不掉 | Spotlight 打「重開 Cubi」（安裝時一起放在 `~/Applications/`）：舊的 3 秒沒在動就強制結束、換成新的；沒卡住的話只是叫出島。從 Finder 再點 Cubi.app 不行，macOS 只會叫醒卡住的那個 |
| Dock 點 Cubi、Spotlight／Finder 再開 Cubi.app | 沒有開著的視窗就打開設定頁（有沒有啟用、插件、hooks 狀態）；已經有設定頁或插件面板開著就只是把它帶到前面。Cubi 在 Dock 與 ⌘Tab 都找得到；⌘Tab 只是切到 Cubi（選單列變 Cubi），不會自己開設定頁 |
| 滑鼠靠近瀏海 | 島滑出來成 compact（機器人一排 + 用量） |
| 點島 | expanded：session 清單（名稱、context %、最近一次編輯的 +N −M）、用量列。高度隨內容長，最多到螢幕七成 |
| 點清單的一列 | 右邊打開這個 session 的資訊：專案、模型／effort／版本、開始時間、使用時間（Claude Code 回報的時長加上之後經過的時間，每秒走）、回合與工具呼叫數、花費、變更行數、context、終端。按「跳到終端」切到它的分頁，✕ 關閉。底下是有掛 session hook 的插件各一塊（例如 sprint：綁的工單與剩餘時數、每列尾端 ✕ 解除那張、今日時數、計時中，按鈕「綁單號…」「▶／⏸ 計時」「同步 Jira」「開面板」） |
| 點機器人 | 跳到那個 session 的終端分頁（Terminal.app 用 tty；Ghostty 用分頁標題比對 session 名字，名字先看 Claude Code 自己的登錄檔 `~/.claude/sessions/`，改名立刻生效；標題比不到才看 cwd，而且只在只有一個分頁在那個目錄時才跳，不然寧可不跳，島右側會短暫提示「找不到它的視窗／請 /rename 取名」，到那個分頁打 `/rename` 取個名字之後就點得到（已經取過名字的則提示「同名的分頁太多」，請關掉不用的分頁或換個名字；取了名字卻沒有任何分頁的標題對得上，提示「標題對不上」，請再打一次 `/rename`）；Claude app 裡的 session 用它的 `claude://code/continue` 連結切到那段對話，對照表在 `~/Library/Application Support/Claude/claude-code-sessions/`，找不到就只切到 app；其他 app 只切到 app）；hooks 環境沒有 `TERM_PROGRAM`／tty 的 session 只能用名稱／cwd 猜：先問 Ghostty 再問 Terminal.app，都沒中就不動。沉睡中的機器人點一下會醒 |
| 有審批 | 島自動打開卡片：**拒絕 / 在終端處理 / 總是允許 / 允許**。「總是允許」會把 Claude Code 自己建議的規則寫進 session 與 `settings.local.json` |
| 有 AskUserQuestion | 每題一組選項按鈕；多選用勾選；也可「在終端回答」 |
| 終端自己答了或按 Esc | 卡片自動收回 |
| session 的 `+N −M` 徽章 | 點開看那次 Edit / Write 的 diff |
| 右鍵機器人（翼上或清單列） | 換形狀（方塊／圓形／三角／六角）與顏色（自動或十色之一），記在這個 session 上：它結束再回來、Cubi 重啟都還在（最多記 200 個 session，超過才丟掉不在線的最舊那些） |
| 在翼上拖一隻機器人 | 水平拖越過其他隻放開就換順序，展開的清單同一順序；順序會記住，排過的 session 回來會歸位，新的 session 接在最後（靠瀏海那側）。拖機器人不會把島拖成浮動視窗 |
| 把島拖離瀏海 | 變成浮動視窗，可以拖到任何螢幕（外接螢幕也行）；卡片會在浮動視窗裡展開，瀏海那邊不再顯示。拖回瀏海頂端放開就回去；右鍵選單「浮動視窗」也能切換 |
| 右鍵機器人 → 去睡覺／起床上班／放生 | **工作中**的 session 在瀏海旁那排；**晚安**的不排，只留一個「💤 N」膠囊，展開清單才分區。沉睡 12 小時自動進晚安區（預設；設定頁可調 1–24 小時或從不。有動靜就回來）；手動「去睡覺」要等你再送訊息、或它要問你才回來。「放生」整個消失，同樣在你再送訊息、它要問你、或 session 重新開始時回來（自動壓縮觸發的重新開始不算）。兩者都記得住 Cubi 重啟 |
| 右鍵 → 保持顯示 | 島不收回，休息時停在 compact；滑入就直接展開，設定頁可關掉（關了滑入只停在 compact，點一下才展開） |
| 用量旁的 ＋（島一滑入就能按，不用展開）、右鍵 → 開新 session…（⌘N） | 對話框：選專案目錄（Cubi 開過的 + Claude Code 記錄過的 `~/.claude.json` projects，或「瀏覽…」）、選填第一句話（一開就送出）、「角色」（不帶角色，或設定頁建的角色之一，見下面「角色」）、「接續」（新對話／接續這個專案上次的對話 `claude --continue`；從某個 session 打開時多一個「接續這個 session」；預設一律是新對話）、終端（自動＝Ghostty 有裝就 Ghostty，否則 Terminal.app）。⌘↩ 開始。專案目錄不能是根目錄、家目錄（或它的上層，例如 `/Users`）、放金鑰與憑證的資料夾（`.ssh`、`.aws`、`.gnupg`、`.kube`、`.docker`、`.config/gcloud`、`.config/atlassian`、`Library/Keychains`）或它們的裡面與上層；比對的是資料夾本身，大小寫不同、符號連結、`/System/Volumes/Data/…` 的寫法都一樣擋。對話框、`cubi --new-session` 與插件的 `session.new` 用同一個檢查，不行時對話框直接說原因、不開。Ghostty 開在最前面視窗的新分頁、Terminal.app 開新視窗，指令當第一行輸入打進去，所以 PATH、shell 都是你自己的 |
| 右鍵機器人 → 開新 session（這個專案）…；資訊面板的同一顆鈕 | 同一個對話框，預填那個 session 的專案目錄與終端，「接續」預設是新對話，可以選「接續這個 session」：`claude --resume <這個 session 的 id>`（不是 `--continue`：同目錄有兩個 session 時才不會接錯）；換到別的專案目錄時這一項就不能選。終端開不了（Automation 沒允許、Ghostty 太舊）會跳一個警告；Ghostty 失敗會改試 Terminal.app |

音效用 macOS 內建系統音，設定頁可關。

## 設定頁

- **Claude Code**：hooks 與 status line 狀態、安裝／解除、舊 hook 退役選項
- **角色**：新增、編輯、刪除角色（名稱、一行說明、職責、模型、形狀與顏色），開新 session 時可以選，見下面「角色」
- **顯示**：外觀（跟隨系統／亮色／暗色，套用到設定、開新 session、插件面板、選單與對話框；島一直是暗色，不受影響）、保持顯示、滑入就展開、機器人大小（小／預設／大）、音效、系統通知、登入時啟動
- **睡眠**：多久沒動靜進入沉睡（5–60 分鐘，預設 10）、沉睡多久自動進晚安區（1–24 小時或從不，預設 12）。只影響機器人的表情與晚安區，不影響工時：工時固定在相隔 10 分鐘沒動靜時切段
- **專注**：計算專注獎勵（預設關）。所有 session 在忙的時段疊起來、重疊只算一次，一天加總每滿 25 分鐘一顆星星；停頓不歸零，當地午夜重算，Claude 自己跑的受限 session（AI 估點、回顧）不算。打開那一刻才開始算，關著的時間不補，關掉不清除已記的。島收起時右翼「★ N」；點開島，用量那列尾端寫著今天專注多久、再幾分鐘下一個，滑過 ★ 也會說（島上的滑過提示只在瀏海模式有，浮動模式目前不顯示，是已知限制）；這頁看今天和最近 14 天。只存在這台電腦（Cubi 的設定裡，每天合併後的忙碌時段、留 90 天，個數每次從時段重算），不連網，跟 sprint 插件的工時無關。
- **行事曆**：允許存取、選要寫入的行事曆（給有 tick hook 的插件用；只寫入、標「空閒」）
- **範圍**：忽略哪些目錄開頭的 session（一行一個，可用 `~`）
- **插件**：Agents（各 agent plugin 開關、安裝、API key）與工具（開關、開啟面板）；「重新載入」掃 plugins 目錄；每張卡片（內建的 Claude Code 除外）有「移除…」，確認視窗可以勾「同時刪除這個套件的資料」，不勾就保留；「從 Cubi 安裝」區塊可以安裝與更新 LAN Nudge 與 sprint，下載的檔驗過簽章才裝；Cubi 不會自己查新版本，按「檢查更新」才連到 api.github.com 查，按了安裝或更新才下載。安裝、更新與移除的細節見 [docs/plugins/install.md](docs/plugins/install.md)

## 角色

在設定 › 角色建幾個角色（例如「審查員」），開新 session 時在「開啟方式」的「角色」選一個，開出來的 session 就帶著它：

- **職責**附加在 Claude Code 原本的規矩後面：指令是 `CUBI_ROLE=<角色 id> claude --append-system-prompt-file <職責檔>`，角色指定了模型就多帶 `--model`。職責寫在檔裡交給 Claude Code，不會出現在指令列上。
- **外觀**：島上的機器人用角色的形狀與顏色；你右鍵另外選過的優先。
- **沒帶上會標出來**：Cubi 用角色開的 session，確定沒帶上或帶錯角色時，機器人左下角出現黃色小三角形加「!」，那個 session 的資訊裡「角色」那一列會寫是沒帶上、還是實際帶了哪一個。
- 角色不能設定權限。接續的對話沿用它開始時的角色，不能換。改了或刪了角色，已經開著的 session 不受影響。
- **已知限制**：接續「上次的對話」時不能選角色。那段對話原本有角色的話，壓縮對話之後就不再帶；要保留角色，請從島上那個 session 選「接續」。
- `cubi --new-session` 命令列不能指定角色，要帶角色請用開新 session 的視窗。

## 桌面的貓（Cubi Cat，experimental）

套件可以在桌面上叫出一隻常駐的 Cubi Cat。**Cubi 本身沒有叫出貓的開關，要由套件提供**；目前是 LAN Nudge 套件面板齒輪裡的「桌寵」開關，顏色也在那裡選。只裝 Cubi 不會出現貓。

- **收起**：關掉套件的那個開關。那個套件的背景服務停掉、在設定 › 插件關掉它的「背景服務」、或移除套件時，貓也會收起。
- **平常**：晃尾巴、眨眼、伸懶腰，眼睛跟著滑鼠。可以拖著貓換位置，位置會記住，拖到螢幕外會被拉回來；在貓身上按兩下打開那個套件的面板。貓的視窗只在貓身上、要按「確認」的泡泡上、與拖曳途中才接滑鼠，其他地方點得穿。螢幕鎖定或睡眠時暫停。
- **打字時的反應**：低頭看鍵盤、瞇眼、尾巴快擺、身體往下一點。判斷有沒有在打字，只問系統「全系統離上次按鍵過了幾秒」（2 秒內算在打字）：拿到的只有秒數，不知道按了哪個鍵，不存、也不送出去。
- **減少動態效果**：系統開了「減少動態效果」，貓就站著不動，眼睛不跟滑鼠、也沒有打字時的反應。
- **提醒**：貓在畫面上時，那個套件的提醒由貓來演，不出右下角的卡片；超～醒目的提醒照舊出卡片，貓也一起演。貓不在你目前的桌面空間時（前面是全螢幕的 app，或切到別的桌面），提醒照舊走卡片。

給套件作者的規格在 [reference.md](docs/plugins/reference.md) 的 `companion`。

## 它動了哪些東西

| 位置 | 內容 |
|---|---|
| `~/.claude/settings.json` | 12 個 hook 事件各一組 `cubi-hook` 指令，加 `PreToolUse` 的 `AskUserQuestion` matcher；`statusLine` 包一層：`cubi-hook … statusline --then '<原指令>'`，原指令照常執行、輸出不變 |
| `~/.claude/backups/cubi/settings.json.bak-<時間>` | 每次寫入前的備份 |
| `~/.cubi/bin/cubi-hook` | relay 本體，app 啟動時從 bundle 複製、內容不同就更新；路徑刻意無空白 |
| `~/.cubi/agents/claude-code.json` | 串接前的 `statusLine`，解除安裝時還原 |
| `~/.cubi/roles/roles.json` | 設定 › 角色建的角色 |
| `~/Library/Application Support/cubi/cubi.sock` | app 的 unix socket（0600，只收同 UID） |
| `~/Library/Application Support/cubi/heartbeat` | 每秒更新修改時間的空檔，「重開 Cubi」靠它分辨卡住還是正常 |
| `~/Applications/重開 Cubi.app` | 安裝時產生的小 app，只做 `open -n ~/Applications/Cubi.app` |
| `~/Library/Application Support/cubi/plugins/` | 插件；`cubi/sprint/` 是 sprint 插件自己的資料 |
| 你選的行事曆 | 有 tick hook 的插件要求時才寫事件（備註最後一行 `由 Cubi 記錄 · …` 是去重記號） |
| `~/Library/Logs/cubi.log` | 事件與錯誤 log，出問題先看這裡 |
| 網路（GitHub） | 設定 › 插件的「從 Cubi 安裝」，只在你按「檢查更新」或安裝／更新的時候：連到 api.github.com、github.com 與 release-assets.githubusercontent.com，送出的內容見 [docs/plugins/install.md](docs/plugins/install.md)。打開設定頁不會連。套件、它們的背景服務與 Claude Code 自己的連線不在這裡 |

你自己原有的 hooks 不會被動；安裝器只追加自己的條目，解除時只刪自己的。設定頁可勾選「同時移除舊的桌面通知 hook」。

## 怎麼運作

- **relay** `cubi-hook` 是 Claude Code 每個 hook 事件跑的小程式：stdin 讀 payload，送進 unix socket，等 app 回覆再寫回 stdout。只 import Darwin，冷啟動個位數毫秒。
- **app** 收事件、更新每個 session 的狀態機、畫機器人。審批這類 blocking 事件最多等 115 秒；app 沒開或當掉，Claude Code 自動退回終端自己問，什麼都不會卡住。
- 島的狀態：`hidden → compact → expanded`。瀏海是物理的，所以島永遠以瀏海為中心留白，機器人在左翼、用量在右翼。沒瀏海的螢幕會在頂端置中浮一條小 pill 當瀏海用。
- 零第三方依賴：AppKit + SwiftUI，SwiftPM，不用 Xcode.app。
- relay 協定與欄位在 [docs/protocol.md](docs/protocol.md)，改程式與發版在 [docs/development.md](docs/development.md)。

## 插件

一個 HTML 面板加一張指令表就是一個套件，放在 `~/Library/Application Support/cubi/plugins/<id>/`，從選單打開；還能在每個 session 的資訊窗掛一塊自己的內容。面板的 JavaScript 只能呼叫表裡的指令，每個參數都有型別，不經 shell。從 [自建套件指南](docs/plugins/guide.md) 開始，約 10 分鐘做出第一個；逐欄位規格與相容承諾在 [docs/plugins/reference.md](docs/plugins/reference.md)，要讓 Claude Code 幫忙寫就貼 [提示範本](docs/plugins/claude-prompt.md)。接其他 agent 的 agent 套件還在實驗中，只能監看。

**背景服務（預設關）**：套件可以帶一個常駐的背景程式（manifest 的 `service`），在設定頁那個套件的卡片打開「背景服務」才會啟動。它可以在島上顯示一行通知、在螢幕右下角叫出圓形 Cubi 提醒（敲門、觸電、震動、做鬼臉，可附一句話，也可以停在原地等使用者按「確認」），面板也能跟它對話。背景程式的權限（例如區域網路）算它自己的，不沿用 Cubi 的。規格在 [reference.md](docs/plugins/reference.md) 的「背景服務」一節。

**sprint 套件**：Jira 工單、估點與實際、時數、回顧圖表。放在另一個 repo：[jc33654/cubi-sprint](https://github.com/jc33654/cubi-sprint)，安裝見上面「安裝」一節。

**LAN Nudge 套件**：同一個區域網路的 Mac 互戳，提醒由 Cubi 呈現，可以跟 LAN Nudge App 互通。放在另一個 repo：[jc33654/cubi-lan-nudge](https://github.com/jc33654/cubi-lan-nudge)。需要 Cubi 0.3.0 以上：

```bash
curl -fsSL https://raw.githubusercontent.com/jc33654/cubi-lan-nudge/main/scripts/install.sh | bash
```

## 解除安裝

1. 設定頁按 **解除安裝…**（或 `cubi --uninstall-hooks`）：移除 Cubi 的 hook 條目、還原 `statusLine`。
2. 「登入時啟動」有開的話先在設定頁關掉。
3. 結束 app，刪 `~/Applications/Cubi.app`、`~/Applications/重開 Cubi.app`、`~/.cubi/`、`~/Library/Application Support/cubi/`、`~/Library/Logs/cubi.log`。
4. 偏好設定：`defaults delete cc.dotdot.cubi`。
5. 有存過 plugin 的 API key 的話，Keychain Access 搜尋 service `cc.dotdot.cubi` 刪掉。
6. `~/.claude/backups/cubi/` 是 settings.json 的歷史備份，可留。

## 開發與發版

改程式、make 目標、命令列、憑證、CI 與發版流程：[docs/development.md](docs/development.md)。

## 致謝

協定與做法借自 [Coucou](https://github.com/louis-cfm/coucou)（MIT）。Cubi 的程式碼、Cubiiii 與圖示都是自己畫的。

## 授權

MIT，見 [LICENSE](LICENSE)。
