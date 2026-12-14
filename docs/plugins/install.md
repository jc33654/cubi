# 安裝、更新、移除與試跑

這份是從 [reference.md](reference.md) 拆出來的。「出處」「實測」的意思與穩定度的定義，都跟 reference.md 相同。

## 檔案佈局與安裝

- 整個套件資料夾複製到 `plugins/<id>/` 就能用（`panel.file` 用相對路徑、`run` 用 `$plugin/…`）。從原始碼裝範例：`scripts/install-plugin.sh docs/plugins/example-tool`（複製時排除 `tests`、`__pycache__`）。
- 套件自己的資料別放在 `plugins/<id>/` 裡（重裝會被覆蓋），放 `~/Library/Application Support/cubi/<id>/` 之類。

## 從 Cubi 安裝與更新（experimental，設定頁的按鈕還沒做）

**現況**：Cubi 的目錄目前是空的（`Sources/CubiKit/PluginCatalog.swift:33`），所以還沒有任何套件能從 Cubi 安裝。流程已經寫在程式裡，設定頁的按鈕之後的版本才會加上。在那之前，請照各套件 README 用 curl 安裝。

- **只裝目錄裡的套件**：
  - 目錄編在 Cubi 裡，每個套件一筆，寫明 id、GitHub repo、檔名、Ed25519 公鑰，以及最低可接受的版本（`PluginCatalog.swift:10-33`）。
  - 不在目錄裡的 id，什麼都不下載（`Sources/CubiKit/PluginInstall.swift:70`）。
- **最新版本**：
  - 向 `https://api.github.com/repos/<repo>/releases/latest` 查詢，只讀回應裡的 `tag_name`，連線主機只限 `api.github.com`（`PluginInstall.swift:192-197`）。
  - tag 的格式是 `v` 加三段數字，每段是 0 或不以 0 開頭（`PluginCatalog.swift:75`、`:93`）。
  - 這個值只讀一次。降版比對、下載網址、驗簽與紀錄，用的都是同一個值（`PluginInstall.swift:72-75`）。
  - 沒有登入的 GitHub API，每個 IP 每小時可以查 60 次（這是 GitHub 的規則）。超過時，訊息會請使用者過一陣子再試。
- **下載**：
  - 網址由目錄的 repo 與檔名自己組成：`https://github.com/<repo>/releases/download/v<版本>/<檔名>`，以及同名加上 `.sig` 的簽章檔（`PluginInstall.swift:84-93`）。
  - 只接受 https。主機只限 `github.com` 與 `release-assets.githubusercontent.com`，port 只能是 443。開始前、每次轉址、拿到回應後各檢查一次（`Sources/CubiKit/PluginDownload.swift:19`、`:32`、`:41`、`:56-58`、`:62-68`）。
  - zip 上限 20 MB，`.sig` 上限 1 KB，逾時 60 秒，不留快取（`PluginDownload.swift:12`、`:34-36`、`PluginInstall.swift:57`）。
  - **取捨：寧可裝不了。** 如果 GitHub 改用別的主機提供下載，Cubi 會拒絕轉址，套件就裝不了，要等新版 Cubi 更新白名單；這段期間請改用 curl 安裝。下載失敗、驗簽失敗或查不到最新版時，訊息都會附上 curl 的備用說明與 repo 網址（`Sources/cubi/Plugins/PluginInstaller.swift:97-98`）。
- **驗簽**：
  - `.sig` 是對 `cubi-plugin-v1\n<id>\n<版本>\n<zip 的 sha256>\n` 這段文字的 Ed25519 簽章，必須是 64 bytes 的 base64。
  - 要驗證的這段文字由 Cubi 自己組出來：id 取自目錄，版本取自 tag，sha256 是 Cubi 自己算的。下載來的任何聲明都不讀（`PluginCatalog.swift:46-47`、`:56-68`）。
  - 版本比目錄寫的最低版本還舊，也會拒絕。
  - 作者怎麼產生鑰匙、怎麼簽，見 [plugin-signing.md](../plugin-signing.md)。
- **解開**：
  - 驗過的檔案寫進 `Application Support/cubi/.install-<uuid>` 暫存資料夾：資料夾用 mkdir 建立、權限 0700；`asset.zip` 用 O_EXCL 寫入。寫好後用 ditto 解開（`PluginInstall.swift:154-169`）。
  - zip 的每個條目都必須在 `<id>/` 底下、不能有連結，數量與大小有上限。解開之後再檢查一次整個資料夾（`Sources/CubiKit/PluginArchive.swift:46`）。
  - 最後 manifest 要能載入（`PluginInstall.swift:111-115`）。
- **換上**：
  - 依序是：停掉背景服務並等它結束 → 把舊的 `plugins/<id>` 移進暫存資料夾 → 把新的移進來 → 重新載入。任何一步失敗，就把新的移回暫存資料夾、舊的放回原處（`PluginInstall.swift:132-151`）。
  - 換上的過程中，背景服務不會被重新啟動。結束之後（不論成功或失敗）會依開關重新同步服務，所以原本開著服務的套件，更新完會用新版啟動（`PluginInstaller.swift:49-53`）。
- **開關**：
  - 第一次安裝的套件，套件開關與背景服務開關都是關的，而且在換上之前就設好（`PluginInstall.swift:116-119`、`Sources/cubi/Plugins/PluginRegistry.swift:139`）。
  - 更新時保留原本的開關。
- **不安裝的情況**：面板開著、還有指令在跑，或同一個套件正在安裝或移除（`Sources/cubi/Plugins/PluginRemover.swift:45`、`PluginInstaller.swift:43`）。同一個套件正在安裝時，移除也會被拒絕。
- **版本紀錄**：
  - manifest 沒有版本欄位，版本以簽章為準。
  - Cubi 在自己的 defaults（`installedPlugins`）記下：裝的版本、zip 的 sha256，以及整個資料夾的雜湊（`PluginRegistry.swift:151-164`、`PluginInstall.swift:125`、`:174-189`）。紀錄的用途：
    - 最新版比紀錄的版本舊：拒絕，Cubi 不降版（`PluginInstall.swift:80-81`）。
    - 跟紀錄同版本，而且資料夾的雜湊也跟紀錄相同：已是最新，不下載（`PluginInstall.swift:79`）。
    - 同一個版本，但 zip 跟紀錄不同：拒絕（`PluginInstall.swift:99`）。
    - 用 curl 或手動裝的套件沒有紀錄，Cubi 當成「版本不明」：允許換成驗證過的最新版，但不判斷是不是降版。換上之後開始記錄（`PluginInstall.swift:60-65`）。
    - 同版本，但資料夾在 Cubi 裝好之後被改過（雜湊跟紀錄不同）：不算已是最新，會重新下載並驗簽，再裝一次同一版。改過的資料夾會被蓋掉，舊的在垃圾桶裡（`PluginInstall.swift:64`、`:82`）。資料夾的雜湊只用來分辨「已是最新」還是「要重裝」，不拿來做安全判斷。
  - 移除套件時，這筆紀錄跟兩個開關一起清掉（`PluginRegistry.swift:132`）。
- **沒裝完的殘留**：Cubi 啟動時會檢查 `Application Support/cubi/.install-*`。如果套件資料夾不見了，就把暫存資料夾裡原本的版本放回去；其餘的整個移到垃圾桶，並寫 log（`PluginInstaller.swift:66-92`）。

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

`cubi` 只看第一個參數決定做什麼（`CubiCommand.swift:15-17`），完整清單在 [advanced.md](../advanced.md) 的「命令列」。

除了 `--validate-plugin`（直接給資料夾），下面的指令都只到 `$HOME/Library/Application Support/cubi/plugins/<id>/` 找套件（`PluginRegistry.swift:13-14`、`:42`），而且會真的執行套件的指令。要在不動真資料的情況下試，就把 HOME 換成暫時的資料夾、把套件複製進去，指令範例在 [guide.md](guide.md#7-打開面板)。換了 HOME，腳本用 `~` 組的路徑會跟著換，寫死的絕對路徑與環境變數指到的地方不會。

跟套件有關的指令：

| 指令 | 說明 | 穩定度 | 出處 |
|---|---|---|---|
| `cubi --validate-plugin <資料夾>` | 見 [reference.md](reference.md#載入規則) 的「載入規則」 | stable | `main.swift:25-38` |
| `cubi --render-panel <id> <out.png> [--dark] [--height N] [--eval JS] [--with-service]` | 在螢幕外開真的面板（真的 web view 與 bridge）截圖，設定頁關掉的套件不畫。沒有 `--eval` 時約 4 秒後截圖；有的話 JS 在約 4 秒時執行，結果印成 `eval → …`，再 2 秒截圖。結果是 Promise 時印 `eval → nil error: … unsupported type`，無害，非同步的部分照樣跑完、截圖看得到（實測）。環境多一個 `CUBI_RENDER=1`。背景服務預設不啟動（面板的 `service.*` 回「背景服務沒有在跑」）；加 `--with-service` 才啟動這個套件的背景服務，不看設定頁的開關。它是真的執行：它自己的 defaults、鑰匙圈、網路等副作用 Cubi 管不到，只靠環境裡同樣的 `CUBI_RENDER=1` 告訴它這是乾跑。它的 `notice`、`present` 只印出來，`present` 一律回 `unavailable`；截完圖（成功或失敗）就停掉它的整個行程群組。cubi 被強制結束時，服務的 stdin 會讀到 EOF，照 [reference.md](reference.md)「背景服務」一節裡「結束」的規則，該自己結束 | experimental | `main.swift:75-113`、`ToolPanel.swift:97-101`、`ToolPanel.swift:153-174`、`PluginServices.swift:65-68` |
| `cubi --render-widget <id> <session 名> <out.png>` | 用一個假 session（id `render-widget`、沒有 cwd、沒有時段）跑 `session.info`，畫出資訊窗的列（不含底部按鈕）。環境多一個 `CUBI_RENDER=1` | experimental | `main.swift:117-129`、`SessionWidgetView.swift:100` |
| `cubi --tool-run <id> <action> [args…]` | 走套件的檢查執行一條指令，印 `{ok,out,err}`；參數寫 `-` 從 stdin 讀。跟面板有三處不同：`reveal` 只印路徑、不在 Finder 選取；沒有時限；執行與拒絕不寫 log。找不到套件時印出它被拒載的原因。`text` 參數也可以直接寫在命令列，寫 `-` 才從 stdin 讀。stderr 會多一行 `plugins: …` 的 log，可以忽略 | stable | `main.swift:236-264` |
