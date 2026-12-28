# 更新紀錄

## v0.4.0（2026-12-28）

- **背景服務不再是實驗中**：manifest 的 `service`、協定（hello、log、state、notice、present，包括做鬼臉 `face` 與超～醒目 `loud`、call／reply／confirmed）與面板的 `service.*` 升成 stable；`companion` 仍是 experimental。協定的版本規則與「上限不會調低」見 reference.md 的「相容承諾」。
- **桌面上常駐的 Cubi Cat（experimental）**：套件的背景服務送 `companion` 就會在桌面上叫出一隻 Cubi Cat，再送一次 `show: false` 就收起；那個套件的服務停掉、關掉背景服務的開關或移除套件時，貓也會收起。貓平常會晃、眨眼、伸懶腰，眼睛跟著滑鼠，你在打字時會低頭看鍵盤（只問系統離上次按鍵過了幾秒，不讀按了哪個鍵）；開了「減少動態效果」就不動；貓在畫面上時，那個套件的提醒會交給貓演（超～醒目的照舊出卡片，貓也一起演；貓不在畫面上時照舊走卡片）。可以拖著換位置，按兩下打開那個套件的面板。`hello` 的 `features` 加上 `companion`。Cubi 本身沒有叫出貓的開關，要由套件提供。
- **角色**：設定頁多一頁「角色」，可以新增、編輯、刪除（名稱、一行說明、職責、模型、形狀與顏色）。開新 session 的視窗多一列「角色」，選了之後開出來的 session 帶著它：職責附加在 Claude Code 原本的規矩後面（`--append-system-prompt-file`），島上的機器人用角色的形狀與顏色（右鍵另外選過的優先）。Cubi 用角色開的 session 確定沒帶上或帶錯角色時，機器人左下角有黃色小三角形加「!」，資訊裡「角色」那一列寫明。角色不能設定權限；`cubi --new-session` 命令列不能指定角色。已知限制：接續「上次的對話」時不能選角色，那段對話原本有角色的話，壓縮對話之後就不再帶；要保留角色，請從島上那個 session 選「接續」。
- **外觀**：設定 › 顯示多一張「外觀」卡，跟隨系統、亮色或暗色，套用到設定、開新 session、插件面板、選單與對話框。島固定是暗色，不跟著變。
- **開新 session 的視窗**改成跟設定頁一樣的樣子：三張卡片（專案、第一句話、開啟方式）。欄位、預設值與 ⌘↩ 開始都沒變。
- **移除套件**：設定 › 插件的每張卡片（內建的 Claude Code 除外）多一個「移除…」。會先停掉它的背景服務、關掉它在 Cubi 裡的開關，再把套件資料夾移到垃圾桶；「同時刪除這個套件的資料」預設不勾。見 [plugins/install.md](plugins/install.md)。
- **從 Cubi 安裝與更新套件（experimental）**：設定 › 插件多一個「從 Cubi 安裝」區塊，只裝編進 Cubi 的目錄裡的套件，下載的檔要驗過簽章才裝。目錄裡有 LAN Nudge 與 sprint 兩個，要 LAN Nudge v0.1.2、sprint v0.2.0 以上：沒有簽章檔的版本按安裝會看到「下載失敗：GitHub 回應 404…」，什麼都不會裝。照各自 README 用 curl 安裝照舊可以。**只有你按了才連網**：按「檢查更新」，Cubi 才向 `api.github.com` 查這兩個套件的最新版本；按安裝或更新，才從 `github.com` 下載（GitHub 會轉到 `release-assets.githubusercontent.com`），裝的是頁面上顯示的那一版，不會再查一次。打開設定、切換分頁、按「重新載入」都不連網，也不在背景查。Cubi 在請求裡只設一個標頭 `User-Agent: Cubi`（不含版本），網址只有寫死的 repo，下載時再加版本號與檔名；其餘標頭由 macOS 的網路元件自己帶（含語言偏好），實際送出的內容沒有實測過。GitHub 看得到你的 IP，這是任何連線都有的，不是 Cubi 送出的資料。細節見 [plugins/install.md](plugins/install.md)。
- 螢幕鎖定或睡眠時，島上機器人的動畫時鐘停下來，看不到的時候不畫。

### 修正

- 安裝腳本：舊的 Cubi 等 5 秒還沒結束時，不再蓋過正在跑的 app，會停下來、不動已裝的版本並說明原因；裝好卻打不開時也會說清楚。
- hook 與工具逾時的強制結束、跳終端的 5 秒看門狗，改排在各自的佇列，不跟系統共用的佇列排隊。

### 開發

- `make probe` 建出內嵌自己 bundle id 的 cubi，`--probe-present` 與新的 `--probe-companion` 只能從它執行。`--probe-present` 從它執行：點確認才消失的浮層實跑過一次，上螢幕後成為前景 app（原因沒有查出來），自己消失的沒有量過；`--probe-companion` 還沒有實際跑過。見 [development.md](development.md)。
- 套件簽名鑰匙的腳本 `scripts/plugin-key.swift`，見 [plugin-signing.md](plugin-signing.md)。

## v0.3.0（2026-12-10）

距上一版 v0.2.0 的變化。跟 LAN Nudge 套件（[jc33654/cubi-lan-nudge](https://github.com/jc33654/cubi-lan-nudge)）的第一個 Release、sprint 套件（[jc33654/cubi-sprint](https://github.com/jc33654/cubi-sprint)）的 v0.1.0 一起發。

### 升級注意

這版換了簽章憑證（舊的 2027 年到期，新的有效到 2036 年）。macOS 記住的權限綁的是舊憑證，有些之前給過的要再給一次：

- **行事曆、文件檔案夾**：用到時會再問一次，按「允許」。
- **自動化**（點 Cubiii 跳到終端機或 Ghostty 用的）：第一次跳的時候會再問一次，按「好」（實測）。如果點了沒反應，到系統設定 › 隱私權與安全性 › 自動化，確認 Cubi 底下的終端機／Ghostty 是開的。
- **通知**：如果沒有跳出詢問、之後也收不到通知，到系統設定 › 通知 › Cubi 確認是開的。
- **登入時啟動**：在選單列的 Cubi 選單確認「登入時啟動」還勾著。
- **套件存在鑰匙圈的密碼**（例如 sprint 的 Jira token）：這跟換憑證無關，每次更新 Cubi 後第一次讀取都會再問一次，按「允許」（實測，同一張憑證也會問）。

sprint 套件搬到自己的 repo [jc33654/cubi-sprint](https://github.com/jc33654/cubi-sprint)，不再放在 Cubi 的原始碼裡：

- 已經裝好的 sprint 照常可用，資料位置（`~/Library/Application Support/cubi/sprint/`）不變。
- 要更新就跑它的一行安裝指令（見 [README](../README.md) 的「安裝」），再到設定 › 插件按「重新載入」。
- 沒裝 Cubi 的人也能用：sprint 有瀏覽器版，說明在它的 README。

### 新功能

- **套件的背景服務**（實驗中，預設關）：
  - manifest 新增 `service` 欄位，套件可以帶一個常駐程式。在設定頁那個套件的卡片打開「背景服務」才會啟動，設定頁也顯示它的狀態。
  - 它的權限（例如區域網路）算它自己的，不沿用 Cubi 的。
  - 異常結束會等一下再重啟，10 分鐘內失敗 5 次就停下；正常結束不重啟。
- **背景服務的提醒**：
  - 島上一行通知（標題加套件名稱），同一個服務 5 秒最多一則。
  - 螢幕右下角的圓形 Cubi：敲門像乒乓球彈進來、觸電從右邊滾進來（✕ 眼加黃光）、震動從右緣探頭。白色對話泡泡寫著誰、附帶的一句話（最多 60 字）與套件名稱，配音效；服務可以指定顏色（島上機器人的調色盤）與顯示幾秒。
  - 超～醒目：巨大的 Cubi 滾到螢幕中央做表情再滾出去。Cubi 不另外限制次數、也不問收到的人願不願意：要不要送由套件自己把關（例如收的人在套件裡先同意）。一次只會有一張，跟一般提醒一樣。
  - 第四種提醒「做鬼臉」：戴貓耳的 Cubi Cat 吐一道彩虹，至少顯示 4 秒。
  - 點確認才消失：服務可以要求提醒播完停在原地，使用者按泡泡上的「確認」才收起來，Cubi 會告訴服務「已確認」（例如 LAN Nudge 用來回已讀）。螢幕鎖定或休眠時先收起，回來再放回。
  - 開了「減少動態效果」時不動；閃動每秒最多 2 次；螢幕鎖定或休眠時立刻收掉。
- **面板跟背景服務對話**：`service.call`、`service.state` 與 `cubiservicestate` 事件，見 [plugins/reference.md](plugins/reference.md)。
- **LAN Nudge 套件**（另外安裝）：同一個區域網路的 Mac 互戳，可以跟 LAN Nudge App 互通。在 [jc33654/cubi-lan-nudge](https://github.com/jc33654/cubi-lan-nudge)，安裝方式見 [README](../README.md) 的「插件」。
- `cubi --validate-plugin` 也檢查 `service` 的執行檔。

### 改善

- **島上機器人耗電約減 4–7 成**（問題從 v0.1.0 就有）：島開著「保持顯示」或拖成浮動視窗時，島上每隻機器人都以螢幕的更新率（120 Hz 螢幕上每秒 120 次）不停重畫，就算它只是靜靜待著。現在所有機器人共用一個時鐘：有東西在動時每秒畫 30 次（眨眼、眼睛轉向滑鼠、思考的點點、工作中、等待的彈跳、tired 90% 以上的脈動、開心或出錯的那一下），只有睡著的在呼吸時每秒 15 次，全部靜止時不畫，到下次眨眼才再畫。連續的動作因此比以前少了一些順暢度。
  - 實測：10 隻機器人畫在螢幕外的視窗，修改前後交錯各量多次，只算 Cubi 本身的 CPU。1 隻工作、4 隻閒置、5 隻睡著、滑鼠一直在動時，約降 4–5 成；10 隻都睡著約降 6–7 成；10 隻閒置降得更多。各輪的絕對數字差很多，下降的比例則一致。
  - 限制：螢幕外量不到系統把畫面合成到螢幕上的成本（WindowServer），實際省多少會因螢幕、機器人數量和狀態而不同。要再大幅降低需要改用另一種畫法，排在之後的版本。

### 開發

- `--render-panel <id> <png> --with-service`：離線面板截圖時連同背景服務一起跑（服務會收到 `CUBI_RENDER=1`）。
- `--render-island service-notice`、`service-overlay-<effect>[-loud]`：預覽提醒，可以用 `CUBI_RENDER_*` 環境變數指定內容、時間點與背景。

### 相容

- 舊版 Cubi 讀到 `service` 只警告、不啟動。`service` 與面板的 `service.*` 都是 experimental，之後的版本可能改變。
- Cubi 一連上服務就告訴它這版做好了哪些額外功能（`hello` 的 `features`，這版是做鬼臉與點確認才消失），服務只用列出來的。新版套件在舊一點的 Cubi 上只是少了新功能。
- manifest 的 `service.events` 遇到這版 Cubi 不認得的名稱會略過並警告，套件照常載入。
- `companion`（桌面上常駐的 Cubi Cat）這個名稱已經認得，但這版還不會畫，收到會丟掉並寫 log；之後的版本才有。

## v0.2.0

距上一版 v0.1.0（2026-11-02）的變化。

### 新功能

- **從島上開新 Claude Code session**：右翼用量旁的 ＋、右鍵「開新 session…」或 ⌘N。選專案、填第一句話、選新對話或接續，開在你的終端（Ghostty 或 Terminal.app）。
- **機器人可以排順序**：在翼上拖曳換位置，順序、形狀與顏色都會記住。
- **更多設定**：
  - 滑入就展開可以關掉。
  - 機器人大小分小、預設、大。
  - 多久沒動靜進入沉睡（5–60 分鐘）、沉睡多久進晚安區（1–24 小時或從不）。
- **點機器人跳終端更準**：
  - 名字改讀 Claude Code 自己的 session 紀錄，改名立刻生效。
  - 跳不到時，島上會說原因與怎麼辦（例如請用 `/rename` 取名）。
  - Claude app 裡開的 session，找得到對話紀錄時會切到那段對話，找不到就只把 app 叫到前面。
- **浮動的島可以拖到其他螢幕**。
- **工具套件**：一個 HTML 面板加一張指令表就是一個套件，可以在 session 的資訊窗掛一塊內容，也可以定時把事件寫進行事曆。
  - 規格是 schema 1，有相容承諾。
  - 有自建套件指南、JSON Schema，以及給 Claude Code 的提示範本，見 [plugins/guide.md](plugins/guide.md)。
  - 新指令 `cubi --validate-plugin <資料夾>` 可以在載入前檢查。
- **sprint 套件**：Jira 工單、估點與實際、時數、計時、回顧圖表、AI 估點、寫進行事曆。說明在 [plugins/sprint/README.md](https://github.com/jc33654/cubi/blob/v0.2.0/docs/plugins/sprint/README.md)（v0.2.0 的版本；之後搬到 `jc33654/cubi-sprint`）。
- **受限模式的 session**：套件把別人寫的文字（例如工單內容）交給 Claude 時，用 Claude Code 的受限模式開，只能執行套件指定的動作。
- **專注獎勵**（預設關）：所有 session 在忙的時間每滿 25 分鐘得一顆星星，在設定頁「專注」打開。
- **設定頁改版**：左側導覽、卡片，淺色深色各一套。
- **Cubi 出現在 Dock 與 ⌘Tab**。點 Dock 圖示時，沒有開著的視窗就打開設定頁。
- **輸入框支援 ⌘V、⌘Z**；⌘W 可以關設定與面板。
- **「重開 Cubi.app」**：裝 Cubi 時一起建立。Cubi 卡住時，從 Spotlight 打開它會換一份新的接手。

### 改變

- 工時切段固定是相隔 10 分鐘，不再跟著「多久沒動靜進入沉睡」的設定。之前記下的時段不重算。
- 島上的提問卡會完整顯示長問題；選項說明可以展開，太長時卡內可以捲動。
- Cubi 在背景時，瀏海上的島也會顯示滑過提示。
- 點島之後按 ⌘Q 不會關掉 Cubi，避免誤關。
- 套件 manifest 的載入規則變嚴：
  - 資料夾名必須等於 `id`。
  - 動作名稱只能用小寫英數與 `. _ -`，開頭是英數。
  - `schema` 寫比 1 大的數字會被拒，請更新 Cubi。
  - 不認得的欄位會在設定頁用黃字警告。
  - 被拒的原因用中文寫在設定頁與 log。
- 命令列只看第一個參數決定做什麼，例如 `cubi --dark --render-settings …` 不再進 render，而是直接開 app。

### 安全性

- 受限模式的 session 不能再在 `cubi --tool-run` 後面加別的旗標（例如開新 session、改 hooks），藉此跳出受限模式。
- 套件 manifest 裡極大的數字不再讓 Cubi 一啟動就當掉。Claude Code 傳來的異常數字也不會讓資訊窗或差異卡當掉。

### 已知限制

- 沒有 Apple 公證：下載的 app 會被 Gatekeeper 擋。安裝腳本驗過簽章後會替你拿掉 quarantine；手動安裝的話，被擋後到「系統設定 › 隱私權與安全性」找到 Cubi，按「強制打開」（依 Apple 2024-08-06 的公告 [Updates to runtime protection in macOS Sequoia](https://developer.apple.com/news/?id=saqachfa)：macOS Sequoia 起不能再用 Control-click（右鍵）「打開」略過，要到系統設定的隱私權與安全性；按鈕字樣取自 macOS 26 的系統設定）。
- **sprint 與範例套件不包在 Cubi.zip 裡**，它們是選用的官方範例。要用 sprint，clone 跟 Cubi 同一版的原始碼（版本要一致）：

  ```sh
  git clone --branch v0.2.0 --depth 1 https://github.com/jc33654/cubi.git
  cd cubi
  scripts/install-plugin.sh docs/plugins/sprint
  ```

  裝完到設定 › 插件按「重新載入」。範例套件同理，把最後一行換成 `scripts/install-plugin.sh docs/plugins/example-tool`。
- 島浮動時，滑過提示不會出現。
- 套件面板只能是一個 HTML 檔，同資料夾的 js、css、圖片載不到。
- 接其他 agent 的 agent 套件還在實驗中，只能監看，審批不會上島。

### 升級注意（從 v0.1.0）

- **hooks 不用重裝**：用 v0.1.0 的安裝程式產生的 `~/.claude/settings.json`，這一版的 `cubi --hooks-status` 回報已安裝，`--hooks-plan` 回報不需要改（實測）。
- **原本的設定都保留**：這一版新增 10 個設定鍵，沒有刪除或改名；每個新鍵沒有值時都有預設值（讀程式碼確認，例如「滑入就展開」預設開、沉睡預設 10 分鐘、晚安預設 12 小時）。
- **relay 會自動更新**：Cubi 啟動時發現 `~/.cubi/bin/cubi-hook` 跟 app 裡的不同就換成新的（讀程式碼確認；真機升級後實際換掉這一步未實測）。
- 用安裝腳本升級：`curl -fsSL https://raw.githubusercontent.com/jc33654/cubi/main/scripts/install.sh | bash`。Automation 授權應該不用重給（推論：依 macOS 以簽章認 app 的規則；未實測）。
- 自己寫過 manifest 的話，先跑 `~/Applications/Cubi.app/Contents/MacOS/cubi --validate-plugin <資料夾>`，看新規則有沒有擋到。
