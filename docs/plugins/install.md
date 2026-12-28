# 安裝、更新、移除與試跑

這份是從 [reference.md](reference.md) 拆出來的。「出處」「實測」的意思與穩定度的定義，都跟 reference.md 相同。

## 檔案佈局與安裝

- 整個套件資料夾複製到 `plugins/<id>/` 就能用（`panel.file` 用相對路徑、`run` 用 `$plugin/…`）。從原始碼裝範例：`scripts/install-plugin.sh docs/plugins/example-tool`（複製時排除 `tests`、`__pycache__`）。
- 套件自己的資料別放在 `plugins/<id>/` 裡（重裝會被覆蓋），放 `~/Library/Application Support/cubi/<id>/` 之類。

## 從 Cubi 安裝與更新（experimental）

**現況**：目錄有兩個套件（`Sources/CubiKit/PluginCatalog.swift#entries`）：

| id | repo | 檔名 | 最低版本 |
|---|---|---|---|
| `lan-nudge` | `jc33654/cubi-lan-nudge` | `lan-nudge.zip` | 0.1.2 |
| `sprint` | `jc33654/cubi-sprint` | `sprint.zip` | 0.2.0 |

最低版本是第一個帶簽章檔的版本。沒有簽章檔的版本（更早的版本，或套件剛發版、作者還沒把 `.sig` 加到 Release 的那段時間）按安裝會看到「下載失敗：GitHub 回應 404，這一版可能沒有附上 Cubi 要的檔案或簽章。」，什麼都不會裝，已經裝好的照舊。照各套件 README 用 curl 安裝照舊可以。

- **只裝目錄裡的套件**：
  - 目錄編在 Cubi 裡，每個套件一筆，寫明 id、GitHub repo、檔名、Ed25519 公鑰，以及最低可接受的版本（`PluginCatalog.swift#Entry`）。
  - 不在目錄裡的 id，什麼都不下載（`Sources/CubiKit/PluginInstall.swift#install`）。
- **最新版本**：
  - 向 `https://api.github.com/repos/<repo>/releases/latest` 查詢，只讀回應裡的 `tag_name`，連線主機只限 `api.github.com`（`PluginInstall.swift#latestTag`）。
  - tag 的格式是 `v` 加三段數字，每段是 0 或不以 0 開頭（`PluginCatalog.swift#PluginVersion`）。
  - 這個值只讀一次。降版比對、下載網址、驗簽與紀錄，用的都是同一個值（`PluginInstall.swift#install`）。
  - 沒有登入的 GitHub API，每個 IP 每小時可以查 60 次（這是 GitHub 的規則）。超過時，訊息會請使用者過一陣子再試。
- **下載**：
  - 網址由目錄的 repo 與檔名自己組成：`https://github.com/<repo>/releases/download/v<版本>/<檔名>`，以及同名加上 `.sig` 的簽章檔（`PluginInstall.swift#install`）。
  - 只接受 https。主機只限 `github.com` 與 `release-assets.githubusercontent.com`，port 只能是 443。開始前、每次轉址、拿到回應後各檢查一次（`Sources/CubiKit/PluginDownload.swift#githubHosts`、`PluginDownload.swift#fetch`、`PluginDownload.swift#allowed`、`PluginDownload.swift#Allowed`）。
  - zip 上限 20 MB，`.sig` 上限 1 KB，逾時 60 秒，不留快取（`PluginDownload.swift#standard`、`PluginDownload.swift#fetch`、`PluginInstall.swift#signatureLimit`）。
  - **取捨：寧可裝不了。** 如果 GitHub 改用別的主機提供下載，Cubi 會拒絕轉址，套件就裝不了，要等新版 Cubi 更新白名單；這段期間請改用 curl 安裝。下載失敗、查不到最新版、這一版沒有簽章檔（404）時，訊息會附上 curl 的備用說明與 repo 網址。簽章對不上、zip 內容不合規則、版本低於最低版本時不附：這幾種可能是被換掉或重新標過版號的檔案，用 curl 裝到的也會是同一份（`Sources/cubi/Plugins/PluginInstaller.swift#PluginInstall.Failure.text`）。
- **驗簽**：
  - `.sig` 是對 `cubi-plugin-v1\n<id>\n<版本>\n<zip 的 sha256>\n` 這段文字的 Ed25519 簽章，必須是 64 bytes 的 base64。
  - 要驗證的這段文字由 Cubi 自己組出來：id 取自目錄，版本取自 tag，sha256 是 Cubi 自己算的。下載來的任何聲明都不讀（`PluginCatalog.swift#statement`、`PluginCatalog.swift#verify`）。
  - 版本比目錄寫的最低版本還舊，也會拒絕。
  - 作者怎麼產生鑰匙、怎麼簽，見 [plugin-signing.md](../plugin-signing.md)。
- **解開**：
  - 驗過的檔案寫進 `Application Support/cubi/.install-<uuid>` 暫存資料夾：資料夾用 mkdir 建立、權限 0700；`asset.zip` 用 O_EXCL 寫入。寫好後用 ditto 解開（`PluginInstall.swift#makeStage`、`PluginInstall.swift#writeAndUnpack`）。
  - zip 的每個條目都必須在 `<id>/` 底下、不能有連結，數量與大小有上限。解開之後再檢查一次整個資料夾（`Sources/CubiKit/PluginArchive.swift#unpack`）。
  - 最後 manifest 要能載入（`PluginInstall.swift#install`）。
- **確認**：
  - 只裝工具套件，agent 套件直接拒絕（`PluginInstall.swift#install`）。
  - 驗簽、解開，而且 manifest 載入成功之後，才把「它要的」交給設定頁，展開在那一列，使用者按了才換上（`PluginInstall.swift#install`）。畫面怎麼呈現見下方「設定頁」。
  - 確認之後、停服務之前，再查一次面板是否開著、指令是否在跑，因為下載與確認的這段時間可能有人打開（`PluginInstall.swift#install`）。
- **換上**：
  - 依序是：停掉背景服務並等它結束 → 把舊的 `plugins/<id>` 移進暫存資料夾 → 把新的移進來 → 重新載入。任何一步失敗，就把新的移回暫存資料夾、舊的放回原處（`PluginInstall.swift#replace`）。
  - 換上的過程中，背景服務不會被重新啟動。結束之後（不論成功或失敗）會依開關重新同步服務，所以原本開著服務的套件，更新完會用新版啟動（`PluginInstaller.swift#install`）。
- **開關**：
  - 第一次安裝的套件，套件開關與背景服務開關都是關的，在使用者確認之後、換上之前設好；使用者取消的話，開關不動（`PluginInstall.swift#install`、`Sources/cubi/Plugins/PluginRegistry.swift#setNewSwitchesOff`）。
  - 更新時保留原本的開關。
- **不安裝的情況**：面板開著、還有指令在跑，或同一個套件正在安裝或移除（`Sources/cubi/Plugins/PluginRemover.swift#isBusy`、`PluginInstaller.swift#install`）。同一個套件正在安裝時，移除也會被拒絕。
- **版本紀錄**：
  - manifest 沒有版本欄位，版本以簽章為準。
  - Cubi 在自己的 defaults（`installedPlugins`）記下：裝的版本、zip 的 sha256，以及整個資料夾的雜湊（`PluginRegistry.swift#setInstallRecord`、`PluginInstall.swift#install`、`PluginInstall.swift#treeSHA256`）。紀錄的用途：
    - 最新版比紀錄的版本舊：拒絕，Cubi 不降版（`PluginInstall.swift#install`）。
    - 跟紀錄同版本，而且資料夾的雜湊也跟紀錄相同：已是最新，不下載（`PluginInstall.swift#install`）。
    - 同一個版本，但 zip 跟紀錄不同：拒絕（`PluginInstall.swift#install`）。
    - 用 curl 或手動裝的套件沒有紀錄，Cubi 當成「版本不明」：允許換成驗證過的最新版，但不判斷是不是降版。換上之後開始記錄（`PluginInstall.swift#installed`）。
    - 同版本，但資料夾在 Cubi 裝好之後被改過（雜湊跟紀錄不同）：不算已是最新，會重新下載並驗簽，再裝一次同一版。改過的資料夾會被蓋掉，舊的在垃圾桶裡（`PluginInstall.swift#installed`、`PluginInstall.swift#install`）。資料夾的雜湊只用來分辨「已是最新」還是「要重裝」，不拿來做安全判斷。
  - 移除套件時，這筆紀錄跟兩個開關一起清掉（`PluginRegistry.swift#clearSwitches`）。
- **沒裝完的殘留**：Cubi 啟動時會檢查 `Application Support/cubi/.install-*`。如果套件資料夾不見了，就把暫存資料夾裡原本的版本放回去；其餘的整個移到垃圾桶，並寫 log（`PluginInstaller.swift#recoverInterruptedInstalls`）。
- **設定頁**（設定 › 插件 › 從 Cubi 安裝）：
  - **什麼時候連網**：
    - 只有兩種時候，都是你按了才發生：
      - 按「檢查更新」（查不到時那一列的「再查一次」是同一件事）：向 api.github.com 查各目錄套件的最新版（`Sources/cubi/Plugins/PluginCatalogModel.swift#refresh`）。查詢進行中這顆按鈕不能按。
      - 按安裝或更新：從 github.com 下載 zip 與 `.sig`，GitHub 會轉到 release-assets.githubusercontent.com。裝的是頁面上顯示的那一版，不會再向 api.github.com 查一次（`PluginCatalogModel.swift#install`）。
    - 打開設定、打開或切到插件分頁、按「重新載入」都不連網，也不在背景連網（`PluginCatalogModel.swift#appeared`）。沒查過的時候，每一列只寫這台 Mac 上裝了什麼，加上「還沒有查最新版本」，沒有安裝按鈕。
    - 查到的結果留到 Cubi 結束，不存檔；按鈕旁寫著上次檢查的時間。重開 Cubi 之後要再按一次。
    - 每次真的去查，`~/Library/Logs/cubi.log` 會多一行 `catalog: check latest`。
    - **送出什麼**：查最新版是對 `https://api.github.com/repos/<repo>/releases/latest` 的 GET，沒有內容（body）。網址只有目錄寫死的 repo，沒有 Cubi 的版本、已裝套件的版本，也沒有這台電腦或使用者的任何資料（`PluginInstall.swift#latestTag`）。Cubi 只設一個標頭 `User-Agent: Cubi`，不含版本，轉址之後也是（`PluginDownload.swift#userAgent`、`PluginDownload.swift#Allowed`）；不登入、不留 cookie 與快取（`PluginDownload.swift#fetch`）。其餘標頭（Accept、Accept-Language、Accept-Encoding）由 macOS 的網路元件自己帶，Cubi 沒有固定，所以 GitHub 看得到語言偏好。測試驗的是 Cubi 交給系統的請求。線路上實際送出的內容量過一次（2026-12-28，一台 macOS 26）：把「只允許 https」的檢查放寬的改裝建置，對本機的明文接收端送直達與轉址共三個請求，那一次每一個請求看到的都是六個標頭：`User-Agent: Cubi`、Host、Accept、Accept-Language、Accept-Encoding、Connection，沒有別的。沒有量到的：出貨的 Cubi 對 GitHub 的加密連線送出的是不是一樣。GitHub 跟任何網站一樣看得到你的 IP，這是一般的網路行為，不是 Cubi 送出的資料。
    - 查不到時（離線，或被 GitHub 擋了，這兩種 Cubi 分不出來）那一列顯示「查不到最新版本」與「再查一次」，已經裝好的套件不受影響。
    - 目錄是空的話（出貨的 Cubi 不是）連「檢查更新」與那句說明都不顯示（`Sources/cubi/Settings/PluginCatalogSection.swift#hasEntries`）。
  - **每一列**：顯示已安裝的版本、GitHub 上的最新版，以及能做的事：安裝、更新、用驗證過的版本取代、換回原樣，或不降版。每種狀態的文字見 `PluginCatalogSection.swift#make`。
  - **確認內容**：
    - 展開在那一列，列出 manifest 宣告的每個指令與背景服務的完整命令列、受限 session 可直接執行的指令、reveal、builtins 等，並寫明「Cubi 不檢查套件會不會連網」。
    - 只差在指令自己名稱（和它的參數位置）的指令有 3 個以上時，合成一行；其他指令都逐行列出（`PluginCatalogSection.swift#shown`）。
    - 換行、tab 與看不見的格式字元，例如讓文字反向的 U+202E，都寫成跳脫字元（`PluginCatalogSection.swift#visible`）。
    - 確認按鈕沒有 Return 快捷鍵，要用點的。
  - **離開就是不裝**：等確認時換到別的分頁或關掉設定視窗，一律當成取消，套件不會卡在忙碌中。頁面不在畫面上時，也不會去等確認（`Sources/cubi/Settings/SettingsWindow.swift#windowWillClose`、`PluginCatalogModel.swift#disappeared`、`PluginCatalogModel.swift#ask`）。
  - **安裝中**：那個套件卡片上的「開啟」「移除…」會變灰（`Sources/cubi/Settings/PluginsSection.swift#ToolCard`）。
  - **離線畫面**：`cubi --render-settings plugins out.png` 不連 GitHub（`SettingsWindow.swift#render`）。加上 `--catalog-sample`，會用範例資料畫出每一種狀態；範例只有文字，不能安裝。見 [development.md](../development.md)。

## 移除（設定 › 插件 › 移除…）

除了內建的 Claude Code，每張卡片都有「移除…」（`PluginRemoval.swift`、`PluginRemover.swift`）：

- **會動的路徑只有兩個**：`plugins/<id>`，以及勾選「同時刪除資料」時的 `Application Support/cubi/<id>`。
  - 兩個都必須是真的資料夾（不能是連結），而且剛好在各自的上層資料夾底下一層。
  - id 必須是小寫英數與 `-`，1–64 字。
  - manifest 裡的任何字串都不會被拿來當路徑。
  - 不符合就不動，並說明原因。
- **不移除的情況**：
  - 面板開著，或它還有指令在跑；
  - agent 套件的 hooks 還裝在 agent 的設定裡，要先在卡片上按「移除」拿掉 hooks。
- **順序**：
  1. 停掉背景服務，等它真的結束；最多約 5 秒，沒結束就整個不動。移除途中它不會被重新啟動。
  2. 清掉它在 Cubi 的兩個開關。之後重新安裝同一個 id，背景服務預設是關的，不會沿用之前的「開」。
  3. 套件資料夾移到垃圾桶。
  - 中途失敗時，留下的是「已停用」的狀態。
- **預設保留資料**：勾了「同時刪除這個套件的資料」才會：
  - 把 `Application Support/cubi/<id>` 移到垃圾桶；
  - 刪掉 Cubi 鑰匙圈裡帳號是 `<id>.` 開頭的密語，包括 manifest 已經不宣告的。
- **做完列出還留在這台 Mac 上的**：保留的資料、系統權限，以及套件自己存的東西。
  - 系統權限 Cubi 關不掉，畫面會寫明到「系統設定 → 隱私權與安全性 → 區域網路」「輔助使用」找服務執行檔的名稱。
  - 套件自己存的東西（它自己的 defaults、鑰匙圈項目、裝在別處的 app），Cubi 不知道內容。**套件的 README 要寫清楚怎麼清。**

## 命令列

`cubi` 只看第一個參數決定做什麼（`CubiCommand.swift#mode`），完整清單在 [advanced.md](../advanced.md) 的「命令列」。

除了 `--validate-plugin`（直接給資料夾），下面的指令都只到 `$HOME/Library/Application Support/cubi/plugins/<id>/` 找套件（`PluginRegistry.swift#pluginsDirectory`、`PluginRegistry.swift#PluginRegistry.init`），而且會真的執行套件的指令。要在不動真資料的情況下試，就把 HOME 換成暫時的資料夾、把套件複製進去，指令範例在 [guide.md](guide.md#7-打開面板)。換了 HOME，腳本用 `~` 組的路徑會跟著換，寫死的絕對路徑與環境變數指到的地方不會。

跟套件有關的指令：

| 指令 | 說明 | 穩定度 | 出處 |
|---|---|---|---|
| `cubi --validate-plugin <資料夾>` | 見 [reference.md](reference.md#載入規則) 的「載入規則」 | stable | `Sources/cubi/main.swift#--validate-plugin` |
| `cubi --render-panel <id> <out.png> [--dark] [--height N] [--eval JS] [--with-service]` | 在螢幕外開真的面板（真的 web view 與 bridge）截圖，設定頁關掉的套件不畫。沒有 `--eval` 時約 4 秒後截圖；有的話 JS 在約 4 秒時執行，結果印成 `eval → …`，再 2 秒截圖。結果是 Promise 時印 `eval → nil error: … unsupported type`，無害，非同步的部分照樣跑完、截圖看得到（實測）。環境多一個 `CUBI_RENDER=1`。背景服務預設不啟動（面板的 `service.*` 回「背景服務沒有在跑」）；加 `--with-service` 才啟動這個套件的背景服務，不看設定頁的開關。它是真的執行：它自己的 defaults、鑰匙圈、網路等副作用 Cubi 管不到，只靠環境裡同樣的 `CUBI_RENDER=1` 告訴它這是乾跑。它的 `notice`、`present` 只印出來，`present` 一律回 `unavailable`；截完圖（成功或失敗）就停掉它的整個行程群組。cubi 被強制結束時，服務的 stdin 會讀到 EOF，照 [reference.md](reference.md)「背景服務」一節裡「結束」的規則，該自己結束 | experimental | `Sources/cubi/main.swift#--render-panel`、`ToolPanel.swift#show`、`ToolPanel.swift#render`、`PluginServices.swift#environment` |
| `cubi --render-widget <id> <session 名> <out.png>` | 用一個假 session（id `render-widget`、沒有 cwd、沒有時段）跑 `session.info`，畫出資訊窗的列（不含底部按鈕）。環境多一個 `CUBI_RENDER=1` | experimental | `Sources/cubi/main.swift#--render-widget`、`SessionWidgetView.swift#WidgetRows.render` |
| `cubi --tool-run <id> <action> [args…]` | 走套件的檢查執行一條指令，印 `{ok,out,err}`；參數寫 `-` 從 stdin 讀。跟面板有三處不同：`reveal` 只印路徑、不在 Finder 選取；沒有時限；執行與拒絕不寫 log。找不到套件時印出它被拒載的原因。`text` 參數也可以直接寫在命令列，寫 `-` 才從 stdin 讀。stderr 會多一行 `plugins: …` 的 log，可以忽略 | stable | `Sources/cubi/main.swift#--tool-run`、`Sources/cubi/TerminalCommands.swift#toolRunCommand` |
