# 套件規格參考（schema 1）

第一次做套件先看 [guide.md](guide.md)。這份是逐欄位的規格；給工具讀的版本是 [manifest.schema.json](manifest.schema.json)（manifest）、[hook-io.schema.json](hook-io.schema.json)（hook 的 stdin／stdout）、[bridge.d.ts](bridge.d.ts)（面板 JS）。

- 「出處」寫成檔名加符號，例如 `PluginInstall.swift#install`：`#` 後面是那個行為所在的宣告（函式、型別、屬性或 case，需要分辨時寫成 `型別.成員`，例如 `PluginIO.swift#WidgetOutput.parse`）。main.swift 是頂層程式碼，沒有宣告可寫，改寫命令列參數，例如 `Sources/cubi/main.swift#--render-panel`，代表那個檔裡的 "--render-panel" 字串。檔名在 repo 裡重名時寫完整路徑。不寫行號：行號會隨著上面的程式改動跑掉；代價是一個大函式裡的幾條規則會指到同一個名字。`Tests/CubiKitTests/DocReferencesTests.swift` 檢查 docs/plugins 裡每一處引用的檔與符號都存在，並擋住行號引用。
- 標「實測」的是實際跑過；沒標的是讀程式碼得到的。
- 穩定度：**stable** 在 schema 1 內保持相容；**experimental** 任何版本都可能改；**deprecated** 還能用，之後會拿掉。

## 相容承諾

- `schema` 是 manifest 格式的版本，沒寫等於 1（`Sources/CubiKit/PluginManifest.swift#check`）。這個 Cubi 認得到 1（`PluginManifest.swift#supportedSchema`）；寫更大的數字會被拒載，並請你更新 Cubi；不是 1 以上的整數也拒載。
- **stable** 欄位在 schema 1 內不會改意思、不會被拿掉。要淘汰時，先在這份文件標成 deprecated，並且至少保留一個版本照常能用，之後才拿掉。改變不相容就升 `schema`。
- **experimental** 的欄位與整個 agent 套件，任何版本都可能改，不另行通知。標準：等有第二個真實套件也在用，才考慮升成 stable。**例外：背景服務在 0.4 破例升成 stable，當時只有 LAN Nudge 一個套件在用。代價是規格照它一個套件定，之後只能加、不能改：第二個套件需要的東西用 `features` 加上去，現有的欄位與行為不動。**
- 新增欄位不算破壞：舊的 Cubi 遇到不認得的欄位只警告、照樣載入（`PluginManifest.swift#unknownKeys`）。
- **背景服務的協定**：hello 的 `protocol` 只在不相容的改動時加一，目前是 1。Cubi 改用新的數字之後，**至少再一個小版**仍然認得舊的（例如 0.5 還認得 1）。新功能只透過 `features` 加，服務要略過不認得的欄位與 `type`。**三個上限不會調低**：每行 16384 bytes、每秒 10 行、寫給服務的緩衝 65536 bytes。

## 載入規則

| 規則 | 說明 | 穩定度 | 出處 |
|---|---|---|---|
| 位置 | `~/Library/Application Support/cubi/plugins/<id>/manifest.json`；設定頁「插件」的「重新載入」重掃一次 | stable | `Sources/cubi/Plugins/PluginRegistry.swift#pluginsDirectory`、`PluginRegistry.swift#PluginRegistry.init` |
| 資料夾名 | 必須等於 `id`，不一樣就拒載 | stable | `PluginManifest.swift#check` |
| `kind` | `tool`、`agent` 或不寫（等於 agent）；其他值拒載 | stable | `PluginManifest.swift#check` |
| 不認得的欄位 | 照樣載入，但設定頁用黃字列出，log 寫 `plugin <資料夾> warning:`；以 `x-` 開頭的是你自己的，不警告 | stable | `PluginManifest.swift#unknownKeys`、`PluginRegistry.swift#reload`、`Sources/cubi/Settings/PluginsSection.swift#PluginsSection` |
| 拒載 | 原因用紅字列在設定頁，log 寫 `plugin <資料夾> rejected:` | stable | `PluginRegistry.swift#reload`、`PluginsSection.swift#PluginsSection` |
| id 命名空間 | 兩種套件共用；跟內建的 `claude-code` 撞名就拒載 | stable | `PluginRegistry.swift#PluginRegistry.init` |
| 預設開關 | 工具套件預設開，agent 套件預設關。在設定頁關掉工具套件後，已開著的面板送來的請求也會被拒，資訊窗區塊與 tick 也停 | stable | `PluginRegistry.swift#isEnabled`、`ToolBridge.swift#userContentController` |
| 檢查指令 | `cubi --validate-plugin <資料夾>`：照上面的規則檢查，加上面板檔、每個命令與 `service` 的執行檔在不在、能不能執行；不開 app、不寫 log。結束碼 0 載得進來（可能有警告）、1 有錯、2 用法錯 | stable | `Sources/cubi/main.swift#--validate-plugin`、`PluginManifest.swift#fileProblems` |

schema 檔比 Cubi 嚴格一點：不認得的欄位在 schema 是錯誤，在 Cubi 只是警告；`service.run` 裡 `$` 後面接一串長到放不進整數的數字，schema 會拒，Cubi 當一般字串。有些規則 schema 寫不出來，請用 `--validate-plugin` 檢查：資料夾名要等於 `id`、`text` 參數要走 stdin、`stdin` 不能超過參數數量、`$1`…`$n` 要有對應參數、hook 命令的形狀（包括 `session.info`／`tick.action` 指到的命令存在）、agent 套件 `install.entries[].command` 要含 `cubi-hook --agent <id> `、檔案在不在。

## 工具套件 manifest

範例：`docs/plugins/example-tool/`（最小）；完整的例子是另一個 repo 的 sprint 套件（[jc33654/cubi-sprint](https://github.com/jc33654/cubi-sprint)）。

| 欄位 | 必填 | 說明 | 穩定度 | 出處 |
|---|---|---|---|---|
| `schema` | | 見「相容承諾」 | stable | `PluginManifest.swift#check` |
| `kind` | ✔ | `"tool"` | stable | `PluginManifest.swift#check` |
| `id` | ✔ | `[a-z0-9-]`，1–24 字，等於資料夾名 | stable | `Sources/CubiKit/ToolPlugin+Load.swift#parse`、`Sources/CubiKit/AgentPlugin.swift#isValid` |
| `name` | ✔ | 視窗標題、選單文字、資訊窗區塊標題 | stable | `ToolPlugin+Load.swift#parse` |
| `panel.file` | ✔ | 一個 HTML 檔：相對套件資料夾、`~` 或絕對路徑；每次開窗重讀。以字串載入、沒有基底網址（origin 是 null），**同資料夾的 js、css、圖片用相對路徑載不到，要全部寫在這個 HTML 裡**（實測：同資料夾的 `app.js` 沒有載入）。外部網址的 script、img、fetch 不擋：面板跟 manifest 一樣是你自己放的，一樣信任 | stable | `ToolPlugin+Load.swift#parse`、`Sources/cubi/Plugins/ToolPanel.swift#show` |
| `panel.width`、`panel.height` | | 視窗大小，預設 900×640 | stable | `ToolPlugin+Load.swift#parse` |
| `panel.style` | | `"cubi"`：注入樣式包（見「樣式包」）；不寫或 `null` 就不注入，既有面板不受影響 | stable | `ToolPlugin+Load.swift#parse`、`ToolPanel.swift#install` |
| `panel.bridge` | | JS 用的 handler 名，預設 `cubi`；既有面板寫死別的名字時在這裡宣告，不用改面板 | experimental | `ToolPlugin+Load.swift#parse`、`ToolPanel.swift#show` |
| `commands.<action>` | | 動作名稱：小寫英數與 `.`、`_`、`-`，第一個字要是英數，1–64 字；`pick.file`、`pick.dir`、`session.new`、`service.call`、`service.state` 是內建的，不能自己定義 | stable | `ToolPlugin+Load.swift#parse`、`PluginManifest.swift#isValidActionName` |
| `commands.<action>.run` | ✔ | argv，**不經 shell**。第一格是執行檔：絕對路徑、`~`、`$plugin/…` 或含 `/` 的相對路徑，只寫名字不會去 PATH 找。自己寫的腳本要 `chmod +x`，或第一格寫直譯器，例如 `["/usr/bin/python3", "$plugin/main.py"]`。任何一格可用 `$plugin`（整格是它或以 `$plugin/` 開頭）；`$1`…`$n` 換成呼叫端的第 n 個參數；走 stdin 的那個參數不能再寫成 `$n`（會拒載）。工作目錄是套件資料夾 | stable | `ToolPlugin+Load.swift#parse`、`ToolPlugin+Load.swift#absolutePath`、`Sources/cubi/Plugins/ToolRunner.swift#Running` |
| `commands.<action>.args[]`：`"text"` | | ≤256 KB，只能走 stdin | stable | `ToolPlugin+Load.swift#parse`、`ToolPlugin+Invoke.swift#problem` |
| `commands.<action>.args[]`：`"value"` | | 可印字元，1–512 字，不能以 `-` 開頭（變不成選項） | stable | `ToolPlugin+Invoke.swift#problem` |
| `commands.<action>.args[]`：`"name"` | | `[A-Za-z0-9._-]`，1–64 字，不能是 `.`／`..`（走不出目錄） | experimental | `ToolPlugin+Invoke.swift#problem` |
| `commands.<action>.args[]`：`{"enum": […]}` | | 只能是列出的字串之一 | experimental | `ToolPlugin+Load.swift#parse`、`ToolPlugin+Invoke.swift#problem` |
| `commands.<action>.stdin` | | 1-based 整數：第 n 個參數餵 stdin、不放 argv。hook 命令與面板指令都適用，例如面板要收長文字就寫 `"args": ["text"], "stdin": 1`（依據：兩個以上套件使用）。送進去的是那個字串的 UTF-8 原樣：結尾不補換行、CRLF 不轉換（實測：面板、`--tool-run` 參數、`--tool-run -` 三種來源都一樣）；Cubi 自己組給 hook 的 JSON 結尾也沒有換行 | stable | `ToolPlugin+Load.swift#parse`、`ToolRunner.swift#run`、`PluginIO.swift#encode` |
| `commands.<action>.reveal` | | `true`：stdout 去頭尾空白當路徑，在 Finder 選取；回 `{ok, out: 路徑}` | stable | `ToolPlugin+Load.swift#parse`、`ToolBridge.swift#userContentController` |
| `commands.<action>.sessionAllowed` | | 只有 `true` 算數：受限 session 可以不經核准跑它（見「受限 session」）。只標「把結果交回來」的命令，不要標會寫外部系統或改設定的 | experimental | `ToolPlugin+Load.swift#parse` |
| `session.info` | | hook 命令名：資訊窗選到 session 時執行 | stable | `ToolPlugin+Load.swift#parse` |
| `session.refresh` | | 秒，整數，≥10，預設 60；資訊窗離開畫面（換 session、島收起）就停 | stable | `ToolPlugin+Load.swift#seconds`、`Sources/cubi/Island/SessionWidgetView.swift#WidgetSection` |
| `tick.action` | | hook 命令名：定時執行，不管島開不開 | experimental | `ToolPlugin+Load.swift#parse` |
| `tick.every` | | 秒，整數，≥30，預設 60。Cubi 每 30 秒檢查一次，所以實際間隔是 30 的倍數往上湊（寫 45 約每 60 秒一次） | experimental | `Sources/cubi/Plugins/PluginTicker.swift#start`、`PluginTicker.swift#tick` |
| `builtins` | | 目前只收 `"session.new"`：要用它得先在這裡寫 | experimental | `ToolPlugin+Load.swift#parse` |
| `service` | | 背景服務：套件開著、而且使用者在設定 › 插件打開這個套件的「背景服務」開關（預設關）時，由 Cubi 啟動並看管的一支程式，見「背景服務」。不認得 `service` 的 Cubi（0.2.0 和更早的版本）會在設定頁與 `--validate-plugin` 顯示黃字「不認得的欄位 service」，套件其他部分照常載入，背景服務不會啟動；它也不在 `commands` 裡，所以面板與 `--tool-run` 都叫不到它 | stable | `ToolPlugin+Load.swift#parse`、`ToolPlugin+Service.swift#parseService`、`Sources/cubi/Plugins/PluginRegistry.swift#isServiceOn` |
| `service.run` | ✔（寫了 `service` 時） | 它自己的 argv，寫法跟 `commands.<action>.run` 一樣：不經 shell；執行檔要是路徑（絕對、`~`、`$plugin/…` 或含 `/` 的相對路徑），只寫名字不會去 PATH 或 `commands` 找；`$plugin` 是套件資料夾。比 `commands` 嚴兩點：每一格都要是字串（`commands` 的非字串格會被略過），而且不能有 `$1`…`$n`（沒有參數，stdin 留給 Cubi 跟它溝通）。`--validate-plugin` 會檢查執行檔在不在、能不能執行 | stable | `ToolPlugin+Service.swift#parseService`、`PluginManifest.swift#fileProblems` |
| `service.restart` | | `on-failure`（預設）或 `never`。以 0 結束算是自己停，不重新啟動；其他結束在 `on-failure` 時依 1、2、4、8 秒重新啟動，10 分鐘內第 5 次就不再啟動。見「背景服務」 | stable | `ToolPlugin+Service.swift#Restart`、`ToolPlugin+Service.swift#parseService`、`ServiceSupervision.swift#ServiceRestartPolicy` |
| `service.events` | ✔（寫了 `service` 時） | 它可以在 stdout 請 Cubi 做的事：`notice`、`present`、`state`、`log`、`reply`、`companion` 裡挑，至少一個、不能重複；沒列的會被丟掉。格式見「背景服務」。`companion` 從 Cubi 0.3.0 起才認得（0.2.x 不認得整個 `service`，只警告、不跑服務，套件其他部分照常）；0.3.0 起，這個 Cubi 不認得的名稱（比它新、或拼錯）**略過並顯示警告**，套件照常載入、只用認得的那幾種，所以新版套件可以多列新的名稱、舊一點的 Cubi 只是少了那項；全部都不認得、空陣列、同一個名稱列兩次、不是字串，整個套件拒收（`ToolPlugin+Service.swift#parseService`、`ToolPlugin+Service.swift#unknownServiceEvents`、`PluginManifest.swift#check`）。schema 比 Cubi 嚴格：不認得的名稱在 schema 是錯誤其中 `companion` 仍是 experimental。 | stable | `ToolPlugin+Service.swift#ServiceEvent`、`ToolPlugin+Service.swift#parseService`、`ToolPlugin+Service.swift#unknownServiceEvents`、`ServiceProtocol.swift#event` |

**hook 命令**：`session.info`、`tick.action` 與資訊窗按鈕叫的命令，形狀固定是 `"args": ["text"], "stdin": 1`，不能 `reveal`，不符就整份 manifest 拒載（`ToolPlugin+Load.swift#checkHook`）。app 把 JSON 餵進 stdin、讀 stdout 的 JSON。hook 命令有 20 秒上限，到期整組行程 SIGKILL（`ToolRunner.swift#hookTimeout`、`ToolRunner.swift#run`）；**不要留背景子行程**，孫行程握著 stdout 會讓 app 一直等到時限。面板與 `--tool-run` 叫的命令沒有時限。

**環境變數**（experimental）：每個命令都有 `CUBI_BIN`，是正在跑的 cubi 執行檔路徑（`ToolRunner.swift#cubiBinary`）。離線渲染（`--render-panel`／`--render-widget`）時多一個 `CUBI_RENDER=1`（`Sources/cubi/main.swift#--render-panel`），代表乾跑：不該寫使用者真的資料（寫測試資料可以），也不該碰外部服務（用使用者的帳密連線、改遠端資料）。建議的寫法是腳本讀一個自己的環境變數決定資料夾，有 `CUBI_RENDER` 又沒設那個變數時就不寫檔（範例在 [guide.md](guide.md#下一步)）。sprint 的做法：有 `CUBI_RENDER` 又沒指定 `CUBI_SPRINT_DIR` 時不存檔、不連 Jira、不寫回顧檔，畫面照算。

## 面板 JS（bridge）

型別見 [bridge.d.ts](bridge.d.ts)。

```js
const bridge = window.webkit?.messageHandlers?.cubi;          // 或 manifest 的 panel.bridge
const r = await bridge.postMessage({ action: "skill.on", args: ["my-skill"] });   // {ok, out, err}
const picked = await bridge.postMessage({ action: "pick.file", args: [] });      // 內建：{ok, path, cancelled?}
await bridge.postMessage({ action: "session.new", args: [JSON.stringify({ directory: "~/proj", prompt: "第一句話" })] });
// 有 service 的套件：叫自己的背景服務、讀它最新的 state
const sent = await bridge.postMessage({ action: "service.call", args: ["send", JSON.stringify({ peer: "…" })] });  // {ok, out, err}
const { state } = await bridge.postMessage({ action: "service.state", args: [] });
window.addEventListener("cubiservicestate", e => render(e.detail));   // detail 是 null：服務結束了
// 從資訊窗「開面板」打開時：
window.cubiSession   // {id, name, cwd, projectDirectory, agent, segments}；之後換 session 會收到 "cubisession" 事件
```

| 項目 | 說明 | 穩定度 | 出處 |
|---|---|---|---|
| `{action, args}` → `{ok, out, err}` | `ok` 是 exit code 為 0 | stable | `ToolBridge.swift#userContentController` |
| 拒絕 | 動作不在表裡、參數數量或型別不符、套件在設定頁關掉 → 不執行，Promise reject，原因是中文。每次執行與拒絕都寫進 log | stable | `ToolBridge.swift#userContentController`、`ToolPlugin+Invoke.swift#invocation` |
| 舊形狀 `{action, name, value}` | name、value 依序當成 args | deprecated | `ToolBridge.swift#userContentController` |
| `pick.file`、`pick.dir` | 原生選擇器，回 `{ok, path, cancelled?}` | experimental | `ToolBridge.swift#userContentController` |
| `session.new` | 見「受限 session」 | experimental | `ToolBridge.swift#userContentController` |
| `service.call` | 只給寫了 `service` 的套件。`args[0]` 是動作名稱（規則同 `commands`），`args[1]` 選填、是 JSON 物件的字串（最多 16384 bytes）。Cubi 寫一行 `call` 給服務，等它的 `reply`，回 `{ok, out, err}`：`ok`、`out` 是服務給的，`out` 原樣交回（沒有就是 `null`），`err` 是 `""`。服務沒在跑、`service.events` 沒列 `reply`、送不出去、10 秒內沒回、等的時候服務結束，都回 `{ok:false, out:null, err}`，`err` 是中文原因；格式錯也是這樣回，不會 reject。不限次數，可以同時有好幾個在等 | stable | `ToolBridge.swift#userContentController`、`PluginServices+Panel.swift#call`、`ServiceProtocol.swift#callTimeout`、`ServiceProtocol.swift#panelCall` |
| `service.state`、`cubiservicestate` 事件 | `service.state` 回 `{ok:true, state}`：服務最後一次送的 `state.data`；還沒送過、或服務已經結束是 `null`。之後服務每送一次 `state`，開著的面板就收到 `cubiservicestate` 事件，`event.detail` 是同一份資料；服務結束時收到一次 `detail` 為 `null` 的 | stable | `ToolBridge.swift#userContentController`、`PluginServices.swift#take`、`PluginServices.swift#ended`、`ToolPanel.swift#serviceStateChanged`、`ToolPanel.swift#dispatchServiceState` |
| `window.cubiSession`、`cubisession` 事件 | 從資訊窗打開時設定；面板已開時換 session 不重載頁面 | stable | `ToolPanel.swift#show`、`ToolPanel.swift#sessionAssignment` |
| 導頁 | 任何離開已載入 HTML 的導頁一律取消；主頁面的 http(s) 改用系統瀏覽器開，iframe 裡的只取消。bridge 只給面板自己的頁面用 | stable | `ToolPanel.swift#webView` |
| `location.reload()` | 別用：HTML 以字串載入，重載只剩空白頁。要重抓資料就重新呼叫自己的讀取函式；改了 HTML 要看效果就關掉面板再開（每次開窗重讀檔案） | stable | `ToolPanel.swift#show` |

安全邊界：manifest 與面板是你自己放進 `plugins/` 的，Cubi 信任它們；邊界在「面板的 JS 只能叫到表裡的指令、參數過型別檢查、不經 shell」。

## 樣式包（`panel.style: "cubi"`）

stable，class 名稱清單本身也在承諾範圍內。Cubi 在頁面載入前塞一段 `<style>` 到最前面（面板自己的規則照樣蓋得過去），外加 `window.cubiIcon(name, size?)` 回一段 SVG 字串（`ToolPanel.swift#install`、`Sources/cubi/Plugins/PanelStyleKit.swift`）。淺色、深色跟系統走，顏色跟 Cubi 設定頁同一套。所有 class 以 `cubi-` 開頭；body、按鈕、輸入框、表格的基本樣式也只套在有要求的頁面。最小範例：`docs/plugins/example-tool/index.html`。

| 用途 | class |
|---|---|
| 版面 | `cubi-app`（左側導覽＋右邊內容）、`cubi-nav`、`cubi-nav-item`（加 `on` 是選中）、`cubi-nav-foot`、`cubi-brand`、`cubi-main`、`cubi-header`、`cubi-title`、`cubi-spacer`、`cubi-grid`、`cubi-split`、`cubi-row` |
| 卡片 | `cubi-card`、`cubi-card-head`、`cubi-card-title`、`cubi-section-title`、`cubi-muted` |
| 數字卡 | `cubi-kpis`（一排）、`cubi-kpi`、`cubi-kpi-head`、`cubi-kpi-value`、`cubi-kpi-sub`、`cubi-delta`（加 `up`／`down`／`flat`） |
| 狀態 | `cubi-pill`、`cubi-dot`、`cubi-bar`（進度條），都可加 `good`／`warning`／`danger`（`pill`、`dot` 另有 `info`） |
| 表單與按鈕 | `cubi-form`、`cubi-field`、`cubi-inline`、`cubi-btn`（加 `primary`／`danger`／`small`／`icon`）、`cubi-tip`（ⓘ 提示：`title` 的字滑上去就出現、點一下固定，用樣式包自己的框，不靠系統 tooltip） |
| 其他 | `cubi-table`、`cubi-status`（右下角訊息，加 `err` 是錯誤）、`cubi-icon` |

`cubiIcon` 的名字：`dashboard` `review` `settings` `play` `pause` `plus` `minus` `clock` `refresh` `external` `x` `check` `flag` `target` `hourglass` `users` `sparkles` `download` `info` `link`。名字不認得就回空字串（`PanelStyleKit.swift#script`）。

## session hook

stdin 是一個 session（型別：`hook-io.schema.json#/$defs/sessionInput`，`Sources/CubiKit/PluginIO.swift#SessionInput`）：

```json
{"id":"3d22…","name":"範例工單","cwd":"/Users/me/proj","projectDirectory":"/Users/me/proj","agent":"claude-code",
 "segments":[{"start":1762218720,"end":1762228000,"open":false},{"start":1762230000,"end":1762231500,"open":true}]}
```

- `segments`：Cubi 看到的活動時段，epoch 秒，最近 7 天；`open` 是還在進行的那段（`Sources/CubiKit/SessionStore.swift#segmentRetention`、`Sources/cubi/SessionCoordinator+Plugins.swift#input`）。
- `cwd`、`projectDirectory` 沒有值時整個欄位不出現（實測：`--render-widget` 給的 stdin 就沒有這兩個欄位）。
- `input` 只在按了帶 `input`／`arg` 的按鈕時才有。

stdout（型別：`hook-io.schema.json#/$defs/widgetOutput`，`PluginIO.swift#WidgetOutput.parse`）：

```json
{"title":"Sprint",
 "rows":[{"label":"PROJ-12","value":"剩 12h30m / 28h","url":"https://jira.example/browse/PROJ-12","tone":"good","progress":0.45,
          "action":{"label":"解除 PROJ-12","action":"session.unbind","arg":"PROJ-12","icon":"xmark"}},
         ["今日","2h 35m"],
         {"label":"計時中","value":"","clock":{"since":1762230000,"offset":0}}],
 "actions":[{"label":"同步 Jira","action":"session.sync","icon":"arrow.clockwise"}],
 "error":"（選填）顯示成紅字的一行"}
```

| 欄位 | 說明 | 穩定度 | 出處 |
|---|---|---|---|
| `title` | 截到 60 字 | stable | `PluginIO.swift#titleLimit`、`PluginIO.swift#WidgetOutput.parse` |
| `rows[]` | `[label, value]` 或 `{label, value, url?, …}`；最多 10 列，value 最多 200 字；`url` 只收 http(s)，label 帶 `↗`、點了用瀏覽器開 | stable | `PluginIO.swift#maxRows`、`PluginIO.swift#valueLimit`、`PluginIO.swift#Row`、`Sources/cubi/Island/SessionWidgetView.swift#WidgetRows` |
| `rows[].tone` | `good`／`warning`／`danger`／`info`／`neutral`：value 前多一個色點、字上色 | experimental | `PluginIO.swift#Tone`、`PluginIO.swift#Row` |
| `rows[].progress` | 0…1：value 底下一條細進度條 | experimental | `PluginIO.swift#Row` |
| `rows[].clock` | `{since, offset?, down?}`：Cubi 每秒算 `offset ± (now − since)` 秒顯示（`down: true` 倒數）。倒數低於零寫成「超 …」、最後一小時顯示到秒。`since` 是 epoch 秒、在現在前後一年內 | experimental | `PluginIO.swift#Clock` |
| `rows[].action` | 列尾一顆小按鈕（預設畫 ✕，`label` 是滑鼠提示；島浮動時滑鼠提示目前不顯示），規則同 `actions[]`；一列最多一顆，適合「解除這張單」這種跟著某一列的動作 | experimental | `PluginIO.swift#WidgetOutput.parse` |
| `actions[]` | 按鈕，最多 5 個；`action` 必須是同一個套件的 hook 命令，否則整份輸出拒收。按了以同一份 stdin 執行，成功才重抓 `session.info`，失敗訊息留在區塊上 | experimental | `PluginIO.swift#maxActions`、`PluginIO.swift#WidgetOutput.parse`、`PluginIO.swift#action`、`Sources/cubi/Plugins/SessionWidgetStore.swift#act` |
| `actions[].input` | 先跳對話框問一行字：tab、換行換成空白，洗掉控制字元，截到 512 字，放進 stdin 的 `input`；取消就不執行 | experimental | `PluginIO.swift#cleanInput`、`SessionWidgetStore.swift#act` |
| `actions[].arg` | 不問人，直接把這個值當 `input` 送（`input` 有寫時忽略） | experimental | `PluginIO.swift#action` |
| `actions[].icon` | SF Symbol 名（`[a-z0-9.]`，1–40 字）：畫成 icon 按鈕，`label` 變成滑鼠提示；不合規就照舊畫文字 | experimental | `PluginIO.swift#action`、`PluginIO.swift#isValidSymbol` |
| `error` | 顯示成紅字一行 | stable | `PluginIO.swift#WidgetOutput.parse` |

- `tone`／`progress`／`clock` 不合規**不報錯、直接略過**：`tone` 拼錯、`progress` 超出 0…1、`clock.since` 誤給毫秒，畫面上就是少了那個效果；沒出現時先檢查拼字與單位。schema 檔把它們當錯誤，比 Cubi 嚴格。
- stdout 超過 64 KB、不是 JSON 物件、列的形狀不對、action 不合規 → 區塊顯示錯誤（`PluginIO.swift#stdoutLimit`、`PluginIO.swift#decode`）。
- 區塊固定多一顆「開面板」。
- 活動時段的切法：真事件（statusline 不算）延長當前段（`SessionStore.swift#apply`）；跟上一個事件相隔 10 分鐘以上就收段、開新段（`Sources/CubiKit/SessionInfo.swift#noteActivity`）；沉默 10 分鐘也收段，結束點是最後一個事件，不含閒置尾巴（`SessionStore.swift#tick`）；SessionEnd 收段（`SessionStore.swift#apply`）；點機器人叫醒不算事件（`SessionStore.swift#wake`）。這 10 分鐘是固定的，跟設定頁「多久沒動靜進入沉睡」無關（那個只管表情）（`SessionStore.swift#workGap`）；改成固定值之前記下的時段照原樣，不重算。

## tick hook（experimental）

stdin（`hook-io.schema.json#/$defs/tickInput`，`PluginIO.swift#TickInput`）：`{"now": <epoch 秒>, "sessions": [<同上的 session 物件>…]}`。帶的是所有活著的 session；剛結束或放生的那一次也會帶到，讓最後一段能送出（`SessionCoordinator+Plugins.swift#tickInput`）。同一個 session 立刻 `--resume` 回來時，那一次可能同 id 出現兩筆，以 id 合併即可。`segments` 只帶 48 小時內的（`SessionCoordinator+Plugins.swift#tickWindow`）。

stdout（`hook-io.schema.json#/$defs/tickOutput`）：

```json
{"calendar":[{"title":"PROJ-12 範例工單","start":1762218720,"end":1762228000,"notes":"https://jira.example/browse/PROJ-12","marker":"sprint:3d221898:1762218720"}]}
```

- `calendar[]`（最多 50 筆，多的不收）：要出現在行事曆上的事件（`PluginIO.swift#maxCalendarEntries`、`PluginIO.swift#TickOutput`）。`marker`（`[A-Za-z0-9:._-]{1,80}`）是這筆的穩定識別，Cubi 埋在事件備註最後一行 `由 Cubi 記錄 · <marker>…`（`Sources/CubiKit/CalendarMerge.swift#markerLinePrefix`）。同一個 marker 再送：時間變長就延長那筆事件，碰到旁邊自己的事件也併進去，都沒變就略過。所以**每次 tick 把該在行事曆上的東西全部重送就對了**。
- 單筆要 start < end、不超過 24 小時、start 在現在前後一年內（毫秒誤當秒會被擋），不合規的那筆單獨略過（log 列原因），其他照寫（`PluginIO.swift#CalendarEntry.validate`）；不到 60 秒的不寫（`CalendarMerge.swift#minDuration`、`CalendarMerge.swift#plan`）。
- 同標題、前後 5 分鐘內的事件合成一筆（延長既有事件、刪掉多的，備註與記號合併，使用者自己加的備註行保留）。只併 Cubi 自己寫的，別人手動建的不碰（`CalendarMerge.swift`）。
- 事件標「空閒」（`Sources/cubi/Calendar/SystemCalendar.swift#fill`）。EventKit 設不了「私人」，那本行事曆別分享給人。
- 行事曆沒授權或沒選（設定頁「行事曆」）時整批略過；log 每 10 分鐘提醒一次（`PluginTicker.swift#logQuiet`、`PluginTicker.swift#run`）。
- 其他 tick 失敗（exit 非 0、逾時、輸出不合規）只進 log，同一類 10 分鐘一次。

## 背景服務（`service`）

stable（0.4 起），`companion` 與 `--render-panel --with-service` 除外，這兩項標 experimental。`present` 的 `face`（做鬼臉）與 `emphasis: loud`（超～醒目）也是 stable：之後做桌面的貓時，這兩個效果給套件的介面只能加、不能改。

套件開著、而且使用者打開它的「背景服務」開關（預設關）時，Cubi 啟動 `service.run` 並一直看管它；開關或套件關掉、重新載入後 `service` 變了、Cubi 結束時讓它結束。設定頁在開關旁顯示狀態：執行中、幾秒後重新啟動、一啟動就結束（黃）、不再重新啟動（紅），黃、紅會附上它 stderr 的最後一行（`Sources/cubi/Plugins/PluginServices.swift#sync`、`PluginServices.swift#ended`、`Sources/cubi/Settings/PluginsSection.swift`）。

**怎麼啟動**（`ServiceProcess.swift`）：
- 不經 shell，在套件資料夾裡，環境跟命令一樣多一個 `CUBI_BIN`；在 `--render-panel --with-service` 裡啟動時還有 `CUBI_RENDER=1`，這時服務不該上網路、不該碰鑰匙圈或使用者真的資料，只回畫面要用的 state（`ServiceProcess.swift#start`、`PluginServices.swift#launch`）。
- 它自己承擔權限：macOS 的區域網路、輔助使用等權限算它的，不是 Cubi 的。**已知風險**：用的是 libsystem 的 `responsibility_spawnattrs_setdisclaim`（不是公開 API）；這個 macOS 沒有它時就不啟動並顯示紅字，不會改用 Cubi 的權限跑（`ServiceProcess.swift#start`）。系統設定 › 隱私權與安全性 › 區域網路的清單裡，顯示的是服務執行檔的名字（12-10 在真機看到 LAN Nudge 的 `lan-nudge-helper`，可能有兩筆）；輔助使用的清單還沒在真機確認。
- 所有訊號回到預設、沒有遮罩（Cubi 自己忽略 SIGPIPE，忽略的訊號會被繼承），自成一個行程群組，除了 stdin、stdout、stderr 拿不到 Cubi 的其他檔案（`ServiceProcess.swift#start`）。

**對話**（`ServiceProtocol.swift`）：一行一個 JSON 物件。
- Cubi 的第一行是 `{"features":["face","sticky","companion"],"protocol":1,"type":"hello"}`（`ServiceProtocol+Outgoing.swift#hello`、`PluginServices.swift#launch`）。服務在收到這一行之前不該做任何事；沒收到、或 `protocol` 不是它認得的數字就結束。這樣從面板、hook 或終端機直接執行它都不會動作。`protocol` 的版本規則見「相容承諾」。
- `features` 是這個 Cubi 做好的額外功能（`ServiceProtocol.swift#features`）。**這一版是 `face`（第四種效果，見 `present`）、`sticky`（`present` 等使用者按確認，見 `present` 的 `sticky`）與 `companion`（桌面上常駐的 Cubi Cat，experimental，見 `companion` 事件）。** 之後的版本會在這裡列出新的效果與功能；服務只用列出來的，沒列的就當這個 Cubi 沒有（0.3.x 的 `features` 沒有 `companion`）。服務解析 hello 時要略過不認得的欄位，比 0.3.0 舊的 Cubi 沒有 `features`，當成空的。
- 服務的 stdout：每行最多 16384 bytes，超過整行丟；每秒最多 10 行（`ServiceProtocol.swift#lineLimit`、`PluginServices.swift#take`）。`state` 也算在內，超過的丟掉，所以狀態常變的服務要自己合併（例如每秒最多送一次）。例外是回答面板還在等的 `call` 的 `reply`：超過限制時，含 `"reply"` 的行還會讀，最多讀還在等的呼叫數那麼多行，是在等的 `reply` 就放行（`ServiceSupervision.swift#ServiceReplyBudget`）。`type` 是 `service.events` 沒列的、或欄位不合規則的，丟掉並寫一行 log（每分鐘最多 5 行）。
- 面板叫 `service.call` 時，Cubi 寫 `{"action":…,"args":{…},"id":n,"type":"call"}`（沒有參數就沒有 `args`）；`id` 每次加一，服務用同一個 `id` 回 `reply`（`ServiceProtocol+Outgoing.swift#call`、`PluginServices+Panel.swift#call`）。服務結束或被關掉時，還在等的呼叫都回失敗（`PluginServices.swift#stop`、`PluginServices.swift#ended`）。
- `features` 列出 `sticky` 的 Cubi，在使用者按了 sticky 卡片的確認之後寫 `{"id":n,"type":"confirmed"}`，`id` 是那個 `present` 的（`ServiceProtocol+Outgoing.swift#confirmed`）。只寫給送那張卡片的那次執行：服務重啟過就不寫（`PluginServices.swift#confirmed`）。服務收到不認得的 `type` 要略過。
- Cubi 寫給服務的訊息不會等它讀：它沒讀的累積超過 65536 bytes，新的那則就丟掉並寫一行 log；一則訊息不會只送一半（`ServiceProcess.swift#send`、`PluginServices.swift#take`）。

| type | 欄位 | 這一版 Cubi 怎麼處理 |
|---|---|---|
| `log` | `text`：1–200 字 | 寫進 cubi.log，每分鐘最多 20 行（`PluginServices.swift#ended`） |
| `state` | `data`：物件 | 留著最新的一份給面板讀（`service.state`），並發給開著的面板（`cubiservicestate` 事件）；服務結束就清掉（`PluginServices.swift#take`、`PluginServices.swift#ended`） |
| `notice` | `title` 1–40 字，`body` 選填 1–120 字，`sound` 選填 `knock`／`zap`／`thud` | 島的右翼顯示 5 秒：第一行 `title`，第二行是套件名稱（取自 manifest，服務不能自己決定），太長就尾端截斷；島收著時先滑出來一下。**島上只顯示 `title` 與套件名稱，`body` 目前只寫進 log。**`sound` 播 macOS 內建音效（knock＝Bottle、zap＝Funk、thud＝Submarine），跟著 Cubi 的音效開關。同一個服務 5 秒內只顯示一則，多的丟掉並寫 log（`PluginServices.swift#take`、`ServiceProtocol.swift#noticeInterval`、`ServiceProtocol.swift#noticeLines`、`AppDelegate.swift#launch`、`IslandState.swift#serviceNoticeSeconds`、`Sounds.swift#name`） |
| `present` | `id` 0 以上整數，`effect` 是 `knock`／`zap`／`shake`／`face`，`from` 1–40 字；選填：`windowShaken`、`message` 1–60 字、`seconds` 數字、`emphasis` 是 `normal`／`loud`、`color` 是 0–9 的整數、`sticky` 是 true／false（不是布林整行拒收；`features` 列出 `sticky` 的 Cubi 才照它做，見下面的 **`sticky`**，比 0.3.0 舊的 Cubi 會忽略它、照 `seconds` 自己消失；`face` 也只有 `features` 列出 `face` 的 Cubi 才收，舊的整行拒收） | **一般**：滑鼠所在螢幕右下角，沒有外框：一顆圓形 Cubi（島上機器人的畫法）加一個白色對話泡泡，泡泡三行是「`from` 在敲你的門」（knock）／「`from` 戳了你一下」（zap）／「`from` 震了你一下」（shake）／「`from` 對你做鬼臉」（face）、`message`（有才顯示，最多 5 行，60 字都放得下）、套件名稱；每一行文字都裁在自己的範圍內，組合符號再多也蓋不到別行、出不了泡泡。進場：knock 像乒乓球從右上方落下彈三下停進角落，泡泡在旁邊，接著叩三下；zap 從螢幕右邊滾進來，泡泡從頭上冒出，接著 ✕ 眼、抖、發黃光（Cubi 外圍一圈柔光，面板四周都留了它需要的空間，不會被切掉）；shake 從螢幕右邊探頭（一部分在邊緣外），泡泡在旁邊，`windowShaken` 不是 true 時 Cubi 自己左右晃；face 是 Cubi Cat（圓形 Cubi 加貓耳，右邊一條往上彎的尾巴）跟 knock 一樣從右上方彈進角落、泡泡在旁邊，接著鼓腮、頭往左歪、張開一張深色寬嘴（跟著頭斜），一道六色彩虹從嘴直直往下流，連邊線都不會比嘴寬，落到腳邊積成約 1.4 倍嘴寬的波浪邊小灘，吐完閉嘴、一臉沒事（眼睛一直是平常的樣子）。彩虹的顏色固定，只有形狀在動，不算閃動。進場算在 `seconds` 裡，最多占 35%（`seconds` 1 時，knock 的叩門也在 1 秒內走完），音效在進場結束、表情開始時才響；最後 0.25 秒淡出。面板貼著可見範圍（不含 Dock 與選單列）的右下角，畫面不會畫到隔壁的螢幕。**`loud`**：巨大圓形 Cubi（螢幕高度的 40%）從右邊滾到中央停下做同樣的表情，頭上冒出同樣的白色泡泡（放大，套件名稱也在），再往左滾出去（face 是 Cubi Cat 停在中央往下吐到自己腳邊，滾出去時小灘留在原地縮小）；滾入、滾出各占顯示時間的 1/4、最多 0.8 秒，音效在停下時才響。Cubi 不另外限制 `loud` 的次數（一次只會有一張，跟一般卡片一樣受每秒 10 行與 `busy` 限制），也不問收到的人願不願意：要不要送 `loud`（例如收的人在套件面板開了「願意接收」才送）由服務負責。**兩種都**：附音效（knock、zap 各自，shake 用 thud，face 用 macOS 的 Purr）；設計上不要求前景（視窗設成不啟用），滑鼠點得穿。量過的範圍（2026-12-28，一台 macOS 26，Cubi 不是前景時收到）：不附 `message`、自己消失的 knock，右下角卡片 2 則、桌面的貓的開關開著時 2 則（照開關應由貓演；當下沒有人看著確認是哪一種），顯示期間每 0.5 秒記一次的前景 app 都沒有變成 Cubi。同一天另一次（桌面的貓的開關開著）：不附 `message`、自己消失的 knock 與 zap 各 1 則，收到時前景是量測用的另一個 app 的一般視窗（不是平常在用的 app），鍵盤在它手上；量了 100 秒（到第二則送出後約 40 秒為止），那個視窗都沒有失去鍵盤（每 0.25 秒記一次，視窗的事件也記），前景 app 也沒有變成 Cubi。這兩則有沒有真的出現在螢幕上，當下沒有人看到，依據只有送的那一端收到的「已顯示」回覆；由貓演還是走卡片也不知道。沒有量過的：`loud`、`sticky`、附 `message` 的、`shake` 與 `face`；鍵盤焦點只量過上面那一次（一台機器、各 1 則、那一種視窗），確定走右下角卡片時、前景是別的 app 時都沒有量。另外：出現在開始時滑鼠所在的螢幕、之後不跟著換螢幕，所有 Space 都看得到，也蓋在全螢幕 app 上面；螢幕鎖定或休眠時立刻收掉（`sticky` 的例外，見下）。光：任何閃動每秒最多 2 次（只有 Cubi 自己的黃光會閃，不會整個畫面閃）。開了「減少動態效果」：什麼都不動、不閃（不進場、不彈出、不淡出），zap 保留 ✕ 眼；`loud` 改成畫面中央的泡泡加靜止的 Cubi，淡入淡出。顯示 `seconds` 秒：沒給是 2，小於 1（含 0、負數）當 1，大於 10（含 1e300）當 10；`face` 至少 4 秒（沒給或小於 4 都當 4，彩虹才看得到，`ServiceProtocol.swift#faceMinSeconds`、`ServiceProtocol.swift#event`）；不是數字（字串、true、null）整行拒收。`color` 是島上機器人調色盤（`SessionPalette`）的編號，Cubi 用那個顏色；沒給時 knock 是琥珀色、其他是黃色。泡泡一律白底深字。Cubi 回 `presented`：畫出來是 `ok:true`；已有一張還在（整段 `seconds` 都算，`loud` 也是；`sticky` 的算到按確認為止）是 `busy`；螢幕鎖定或休眠（含 `sticky` 卡片暫時收起來的期間）是 `unavailable`。**`sticky`**（`features` 列出 `sticky` 的 Cubi）：照 `seconds` 演完後不淡出，停在靜止的樣子（shake 的 Cubi 會滑回畫面內），泡泡右下多一顆「確認」；`loud` 演完換成右下角這張卡片等確認。滑鼠在泡泡上時只有泡泡收點擊，其他地方照樣點得穿；設計上按確認不讓 Cubi 跑到前景、不搶鍵盤焦點（視窗設成不啟用）；用探針建置實跑過一次點確認才消失的浮層，它成為前景 app（見 [development.md](../development.md)）；正式的 Cubi.app 沒有量過：等確認的卡片在螢幕上時、滑鼠移到泡泡上時與按確認那一下，前景有沒有變都不知道。按了就收掉，Cubi 寫 `confirmed` 給送這張卡片的那次執行；沒有逾時。螢幕鎖定或休眠時先收起來，解鎖或喚醒後放回原處（那個螢幕不在了就放主螢幕右下角），不算確認。送它的服務結束（停止、當掉、套件被關掉）就收掉、不回 `confirmed`；Cubi 結束也一樣。開了「減少動態效果」：一出現就是靜止的樣子加確認鈕（`ServiceOverlay+Sticky.swift`、`NudgeMotion.swift#settleLength`、`NudgeMotion.swift#peek`）。**欄位不合規則就整行拒收、只寫 log，不會回 `presented`**：服務要自己處理等不到回覆的情況（`ServiceProtocol.swift#event`、`ServiceProtocol.swift#seconds`、`PluginServices.swift#take`、`ServiceOverlay.swift#ServiceOverlay.init`、`ServiceOverlay.swift#show`、`ServiceOverlay+View.swift#ServiceOverlayView`、`ServiceOverlay+Sticky.swift`、`NudgeParts.swift`、`NudgeFace.swift`、`BotPainter+Cat.swift`、`RainbowPainter.swift`、`ServiceLoudOverlay.swift`、`NudgeMotion.swift#maxFlashesPerSecond`、`NudgeMotion.swift#pose`、`NudgeMotion.swift#entrance`、`NudgeMotion.swift#enter`、`NudgeMotion.swift#roll`、`NudgeMotion+Face.swift`） |
| `reply` | `id`、`ok`、`out` 任意 JSON | 回答同一個 `id` 的 `call`：`ok`、`out` 原樣交回面板。沒有在等的 `id`（已逾時或沒送過）丟掉並寫 log（`PluginServices.swift#take`） |
| `companion` | `show`：true／false（必填）；選填 `color` 0–9 的整數 | （experimental）請 Cubi 在桌面上畫或收起一隻常駐的 Cubi。只有 `features` 列出 `companion` 的 Cubi 才畫，0.4.0 起有；沒列的 Cubi（0.3.x）收到就丟掉並寫 log（每分鐘最多 5 行，`PluginServices.swift#take`）。套件的服務結束（停掉、當掉、關掉背景服務的開關）時，它叫出的貓跟著收起。0.3.0 起才認得這個名稱；0.2.x 不認得整個 `service`，只警告、不跑服務（`ServiceProtocol.swift#event`、`ToolPlugin+Service.swift#ServiceEvent`） |

文字欄位不能有控制字元、換行（含 U+2028、U+2029）、文字方向控制字元，不能只有空白；以字算長度，另外最多是上限 ×4 個 Unicode 字元（`ServiceProtocol.swift` 的 `optionalText`）。

**結束**：
- Cubi 要它停時先關它的 stdin（服務讀到 EOF 就該結束），2 秒後對整個群組送 SIGTERM，再 2 秒送 SIGKILL；Cubi 結束時改成立刻送 SIGTERM、1 秒後 SIGKILL（`ServiceProcess.swift#stop`）。這種結束不論怎麼結束都不算失敗，不重新啟動、不計入次數（`ServiceSupervision.swift#decide`、`PluginServices.swift#ended`）。
- Cubi 被強制結束或當掉時，不會送任何訊號：服務只會讀到 stdin 的 EOF。不處理 EOF 的服務（和它啟動的程式）會一直留著，所以一定要在 EOF 時結束。
- 它自己結束時，它啟動的其他程式（同一個群組）一起被結束（`ServiceProcess.swift#start`）。
- 以 0 結束：不重新啟動；啟動後 10 秒內就以 0 結束的顯示黃字。其他結束：`restart: on-failure` 時 1、2、4、8 秒後重新啟動，10 分鐘內第 5 次就停下來顯示紅字，要使用者關掉再打開開關才會再試；`never` 直接紅字（`ServiceSupervision.swift#ServiceRestartPolicy`、`PluginServices.swift#ended`）。
- 它的 stderr 只留最後 8192 bytes，顯示最後一行時控制字元改成 `\u{…}`、最多 200 字（`ServiceSupervision.swift#ServiceTail`）。

## 受限 session（`session.new`，experimental）

`session.new` 把一段文字交給一個 agent，所以 manifest 要先寫 `"builtins": ["session.new"]`，而且每次都會跳確認框列出目錄與第一句話（`ToolBridge.swift#userContentController`）。目錄要存在，prompt 選填；失敗回 `{ok:false, err}`，取消回 `{ok:false, cancelled:true}`。

欄位只有五個，其他一律拒絕，不能傳旗標、指令或規則（`Sources/CubiKit/SessionNewSpec.swift#fields`）：

- `directory`、`prompt`
- `restricted`：JSON 布林。
- `readDirs`：目錄路徑陣列，最多 8 個，每個都要是存在的目錄。根目錄、家目錄（或它的上層），以及家目錄下放金鑰與憑證的資料夾如 `.ssh`、`.aws`、`.gnupg`（或它們的裡面與上層）會被拒，`directory` 本身也一樣；比對的是資料夾本身，大小寫、符號連結、`/System/Volumes/Data/…` 的寫法繞不過（`Sources/CubiKit/DirectoryGuard.swift`）。
- `allowActions`：動作名稱陣列，最多 4 個，只能是這個套件標了 `"sessionAllowed": true` 的命令。

後兩個只能跟 `restricted: true` 一起用。

第一句話指向別人寫的文字（工單內容、外部文件）時請帶 `restricted: true`。Cubi 用 Claude Code 的受限模式開 session，而且**完全不問人**：`claude --restricted --permission-mode dontAsk --strict-mcp-config --disable-slash-commands --tools 'Read,Grep,Glob,Bash' --settings … --add-dir … --allowedTools …`（旗標寫死在 `Sources/CubiKit/SessionLaunch.swift#command`；`--restricted` 需要 Claude Code 2.1.248 以上；以下行為對 2.1.322 實測，本次文件整理沒有重測）：

- 使用者自己的允許規則、MCP、skills 與自訂指令都不套用。需要詢問的呼叫一律自動拒絕，沒有任何提示可按。
  - 不用逐條詢問的模式，原因：那個模式在每個提示上都有「允許並切到 accept edits」，選了之後檔案指令就不再問，而且沒有設定能拿掉它。
- 能執行的只有 `allowActions` 列的動作，而且只有 `<這個 Cubi 的完整路徑> --tool-run <套件 id> <動作> <參數>` 這一種寫法。
  - 放行規則是 `Bash(<cubi> --tool-run <id> <action>:*)`（`SessionLaunch.swift#allowRule`）。
  - 前面加 `cd … &&`、後面接 `&&`、`;`、`|`，或用 here-document 餵參數，整條都會被拒。所以給 session 的說明要把完整指令印好：路徑用環境變數 `CUBI_BIN`，參數放單引號裡，文字裡的單引號寫成 `'\''`。
  - 動作後面接的每個字，cubi 都當成那個動作的參數，旗標也一樣，不會切到別的模式（`Sources/CubiKit/CubiCommand.swift#toolRun`），參數數量或型別不符就拒絕。
- Claude Code 內建不問的唯讀指令（`ls`、`cat`、`grep`、`head`）仍然能跑，但讀不到工作目錄與 `readDirs` 以外的檔。
- 確認框寫明是受限模式、不會問、能執行哪些動作、另外能讀哪些資料夾。
- **`readDirs` 不受使用者拒絕規則保護**：拒絕規則大多寫成 `**/.env` 這種相對工作目錄的樣式，蓋不到 `--add-dir` 的資料夾。所以 `readDirs` 只能指向專門放要給 session 看的檔的資料夾（sprint 用它資料目錄底下的 `briefs/`）。這一條是推論，沒有用 Claude Code 實測過。
- 路徑以連續的點結尾之類、Claude Code 覺得可疑的資料夾，讀取一定要人核准，在不問的模式下等於讀不到。工作目錄與 `readDirs` 都要避開。
- Cubi 執行檔的路徑有英數、`/`、`.`、`_`、`-` 以外的字元時，帶 `allowActions` 的受限 session 不開，訊息會說是安裝路徑（`SessionLaunch.swift#isPlainPath`、`ToolBridge.swift#userContentController`）。
- 受限模式不讀使用者的設定檔，Cubi 的 hooks 也跟著不見。所以每次開受限 session 前，Cubi 把以下內容寫到 `~/.cubi/restricted-settings.json`，用 `--settings` 帶進去（`Sources/cubi/HookSetup.swift#writeRestrictedSettings`、`Sources/CubiKit/ClaudeHookInstaller.swift#restrictedSettings`）：
  - Cubi 的 hooks。
  - 你的拒絕規則：`~/.claude/settings.json`、工作目錄的 `.claude/settings.json` 與 `.claude/settings.local.json` 三份的 `permissions.deny` 合併；允許規則與其他設定一律不帶。
  - 固定寫上 `disableAutoMode`、`disableBypassPermissionsMode`（按 shift+tab 切不到那兩種模式）與 `blockReadsOutsideWorkingDirectories`。
- 合併拒絕規則的細節：
  - 檔案類工具（Read、Edit、Write、MultiEdit、NotebookEdit、Glob、Grep）規則裡單一斜線開頭的路徑會改寫：那種寫法是從規則所在的設定檔算起的，原樣搬到 `~/.cubi/` 會指到別處而失效。所以使用者層的 `/x` 寫成 `~/.claude/x`，專案與本機層的寫成 `//<工作目錄>/x`。其他寫法與其他工具的規則不動。
  - 讀哪幾份跟 Claude Code 一樣：專案層只看工作目錄本身的 `.claude/settings.json`（不往上找）；本機層在 git repo 裡讀 repo 根目錄的 `.claude/settings.local.json`，不在 repo 裡才讀工作目錄的。
  - Claude Code 在檔案擁有者檢查不過時不讀本機層，Cubi 沒有做這個檢查；那種情況會多帶一份拒絕規則，只會更嚴。
  - 任何一份讀不了就不開 session。
  - 這個檔只有一份、每次受限啟動前重寫，所以不要在一兩秒內從不同目錄接連開兩個受限 session。
  - 解除安裝 Cubi 的 hooks 時刪掉這個檔（`HookSetup.swift#apply`）。沒安裝 Cubi hooks 時這個檔照寫照帶，只是裡面沒有 hooks（瀏海上就看不到這個 session）。
- 終端那一行太長時（超過約 900 位元組），Cubi 把指令寫進 `~/.cubi/launch/<隨機名>.sh`，終端裡只打一行 `source '…'`（`SessionLaunch.swift#maxTypedBytes`、`SessionLaunch.swift#typed`、`Sources/cubi/SessionLauncher.swift#launchDirectory`）。
  - 原因：macOS 的終端在 shell 還沒準備好時，一行最多收 1024 位元組。
  - 那個資料夾只有你進得去，超過一小時的舊檔下一次啟動時清掉。
  - 所以受限 session 的分頁上看到的是這行 `source`；完整指令在那個檔，以及 log 的 launch 那行（寫了位元組數與檔名）。
- 受限模式管不到的：終端的環境變數、`~/.claude.json` 裡的狀態、工作目錄與家目錄的 `CLAUDE.md`，這些 session 照用。
- 受限 session 不會跳審批卡；relay 仍會標記它是受限的，萬一有卡，卡上也不給「總是允許」。

## agent 套件（實驗中，不承諾相容）

整章 experimental，目前沒有真實使用者。範例：`docs/plugins/example-agent/manifest.json`；載入在 `Sources/CubiKit/ManifestPlugin.swift`。

| 欄位 | 必填 | 說明 | 穩定度 | 出處 |
|---|---|---|---|---|
| `id` | ✔ | `[a-z0-9-]`，最多 24 字，等於資料夾名；也是 relay 的 `--agent` 值與 socket 信封的 `agent` | experimental | `ManifestPlugin.swift#parse` |
| `name` | ✔ | 設定頁顯示名 | experimental | `ManifestPlugin.swift#parse` |
| `color` | | `#RRGGBB`，沒給或不合規用灰 | experimental | `ManifestPlugin.swift#parse` |
| `capabilities` | | 只有 `statusline` 有作用。`approvals`、`questions` 會被忽略：manifest 沒有回覆模板，審批與問題不會上島 | experimental | `ManifestPlugin.swift#parse` |
| `secrets[]` | | `{key, label, required}`；值存登入鑰匙圈，不進 manifest；沒有 `key` 的那筆略過 | experimental | `ManifestPlugin.swift#parse` |
| `install.mode` | | `json-hooks` 或 `manual`（預設）；其他值拒載。`manual` 時 `install.instructions` 顯示給使用者自己貼 | experimental | `ManifestPlugin.swift#parse` |
| `install.file` | json-hooks 必填 | 要寫的 JSON 檔，可用 `~`；格式比照 Claude Code 的 `hooks.<event>[] = { hooks: [{type, command, timeout}] }` | experimental | `ManifestPlugin.swift#parse` |
| `install.entries[]` | | `{event, command, timeout}`。`command` 必須含 `cubi-hook --agent <id> `（尾端空白），安裝狀態與解除靠它認出自己的條目，沒有就拒載。`timeout` 是 1–600 的整數秒，不寫是 10 | experimental | `ManifestPlugin.swift#parse`、`ManifestPlugin.swift#timeoutRange` |
| `events.<native>.canonical` | ✔ | `sessionStart`、`prompt`、`toolStart`、`toolEnd`、`permissionRequest`、`question`、`notification`、`stop`、`sessionEnd`；沒寫或寫別的就拒載 | experimental | `ManifestPlugin.swift#canonicalEvents`、`ManifestPlugin.swift#parse` |
| `events.<native>.map` | | canonical 欄位 → JSON path（只支援 `$.a.b` 物件走訪，沒有陣列索引）；沒對映的用 Claude Code 的預設路徑 | experimental | `ManifestPlugin.swift#mapFields`、`ManifestPlugin.swift#path` |

`map` 可用的欄位（括號是預設路徑）：

| 欄位 | 用於 | 預設 |
|---|---|---|
| `session` | 全部，必要 | `$.session_id` |
| `cwd`、`transcript` | 全部 | `$.cwd`、`$.transcript_path` |
| `tool` | toolStart、toolEnd、permissionRequest | `$.tool_name` |
| `input` | toolStart、toolEnd、permissionRequest、question | `$.tool_input` |
| `toolUseID` | 全部 | `$.tool_use_id` |
| `ok`、`response` | toolEnd | `$.ok`、`$.tool_response` |
| `source` | sessionStart | `$.source` |
| `prompt` | prompt | `$.prompt` |
| `type`、`message` | notification | `$.notification_type`、`$.message` |
| `message` | stop | `$.last_assistant_message` |
| `reason` | sessionEnd | `$.reason` |

行為：

- 未知 `agent` 的信封直接丟棄；套件關閉時不裝 hooks、不顯示、不解碼。
- 解除安裝只刪 `command` 含自己 tag 的 group，其他套件與使用者自己的 hooks 不動（`ClaudeHookInstaller.swift#groupIsOurs`）。
- blocking 事件（`permissionRequest`、`question`）decode 出來後，套件沒有對應能力時，app 不開卡片、不出聲，直接關連線讓 agent 用自己的提示；機器人當成 `toolStart` 顯示 working（`Sources/cubi/SessionCoordinator.swift#handle`）。manifest 套件一律如此（`ManifestPlugin.swift#reply`）。

## 安裝、更新、移除與試跑

見 [install.md](install.md)：檔案佈局、從 Cubi 安裝與更新、移除，以及試跑套件的命令列（`--validate-plugin`、`--render-panel`、`--render-widget`、`--tool-run`）。
