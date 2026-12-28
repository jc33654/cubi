# 開發與發版

README 放的是給使用者看的東西；這裡是改程式、打包、發版的細節。

## 目錄

```
Sources/CubiKit/     純邏輯：事件模型、解碼、session 狀態機、回覆編碼、安裝器、plugin 協定（可測）
Sources/cubi/        AppKit + SwiftUI app；Plugins/（面板、hook 執行、資訊窗掛件、ticker）、Calendar/（EventKit）
Sources/cubi-hook/   relay，只 import Darwin，冷啟動個位數 ms
Tests/CubiKitTests/  單元測試；Fixtures/claude-2.1.312/ 是實錄的 hook payload
scripts/             bundle.sh（打包、strip、簽章、路徑守門）、install.sh（使用者安裝）、install-plugin.sh（複製插件到 plugins/）、make-icns.sh、import-fixtures.py
.github/workflows/   ci.yml、release.yml
docs/                protocol.md（relay socket 協定）、advanced.md（命令列）、plugins/（套件指南 guide.md、規格 reference.md、schema、範例套件）、images/（README 的圖）
```

## make 目標

| 目標 | 做什麼 |
|---|---|
| `make build` / `make release` | debug / release 建置到 `.build/` |
| `make test` | 跑 CubiKit 單元測試（CLT 的 swift-testing 需要額外 rpath，Makefile 已處理）。sprint 套件的 manifest 以 `Tests/Fixtures/sprint/` 的副本測，它自己的測試在 [jc33654/cubi-sprint](https://github.com/jc33654/cubi-sprint) |
| `make cert` | 檢查簽章憑證 `cubi-dev`，第一次會告訴你怎麼建 |
| `make icon` | 由程式自己畫出 app icon |
| `make bundle` | 只打包簽章到 `build/Cubi.app`，不安裝；會 strip 掉 debug 符號，並檢查兩個執行檔裡沒有任何 `/Users/…` 本機路徑，有就失敗 |
| `make dist` | `make bundle` 再壓成 `build/Cubi.zip` + `Cubi.zip.sha256`（release 用的固定檔名） |
| `make install` | 建置、打包、簽章、安裝到 `~/Applications/Cubi.app` |
| `make run` | 安裝並重啟 app |
| `make hook-test` | app 沒開時餵 relay 一筆假資料，必須 exit 0 且無輸出 |
| `make probe` | 建 `--probe-present` 用的 cubi（`--probe-companion` 也只能從它執行，但還沒有實際跑過）到 `build/probe/debug/cubi`：內嵌 `Packaging/probe-Info.plist`（bundle id `cc.dotdot.cubi.scratch-probe`、LSUIElement），不跟 Cubi 共用設定；點確認才消失的浮層實跑過一次，上螢幕後它成為前景 app，自己消失的沒有量過（見下面 `--probe-present` 那一條）；正式版的 `.build` 不受影響 |

## 常用的驗證方式

- `make test`
- 離線渲染島：`.build/release/cubi --render-island <hidden|compact|expanded|detail|approval|question|question-long|usage|usage-compact|focus-miss|focus-miss-named|focus-miss-untitled|focus-miss-detail|diff|focus|focus-12|focus-expanded|focus-nousage|floating|floating-approval> <botState> out.png`。`question-long` 是超過兩行的問題與放不下的選項；`focus-miss*` 是點機器人跳不到終端時的提示（沒取名、同名太多、標題對不上，`-detail` 是詳情頁跑馬燈）；`focus*` 是專注獎勵（翼上一位數、`-12` 兩位數、`-expanded` 用量列、`-nousage` 還沒有用量）。任何模式後面加 `-gear`（例如 `compact-gear`）會在翼上多畫 12 個專注獎勵，看誰讓位給誰。環境變數 `CUBI_RENDER_BOTS=n` 畫 n 隻（預設 4，第三隻在晚安區）、`CUBI_RENDER_BOT_SIZE=small|large` 換機器人大小（預設 regular，不吃這台機器的設定）。README 的圖就是這樣渲染再裁的；`ScrollView`（session 清單）畫不出來，所以沒有 expanded 清單的圖。最後加 `--color-scheme light|dark`，就是亮色或暗色的面板交給 SwiftUI 的樣子（不加是不覆寫）；用系統語意色或材質畫的東西，這個選項看不出差別。不加選項畫出來的是亮色的樣子，而 app 裡的島（`OverlayPanel` 與 `ServiceOverlayPanel`）固定是暗色：幾處系統具名色（提示字、徽章、火花、脈動）跟離線圖每個 channel 差 ≤10，比顏色時要用 `--color-scheme dark`。加 `--role-looks`，4 隻機器人改成「角色開的 session」的固定樣本：alpha 的角色是六角形、顏色 4，beta 的角色是圓形但右鍵選了方塊與自動，gamma 的角色已刪，delta 沒有角色；兩個角色都是虛構的，不讀真的角色檔（`IconRenderer+RoleLooks.swift`）。
- 離線渲染工具插件面板：`cubi --render-panel <tool id> out.png [--dark] [--height N] [--eval JS]`。真的 web view、真的 bridge（命令會真的執行），視窗在螢幕外；`--eval` 在載入後跑，2 秒後截圖，`eval →` 印出回傳值。要測非同步的東西就在 JS 裡 `setTimeout` 之後把結果寫進 `document.body` 再讀截圖。插件要指到假資料（sprint 用 `CUBI_SPRINT_DIR`，HOME 也換成暫存目錄、把插件複製進去），不然會動到真的資料。注意 `focus()` 對隱藏分頁或收起的 `<details>` 裡的元素無效。
- 離線渲染資訊窗裡工具插件的區塊：`cubi --render-widget <tool id> "<session 名>" out.png`。真的跑插件的 `session.info`（假 session，id `render-widget`、沒有 cwd 與活動時段），只畫列（含列尾按鈕），不畫底部按鈕列。插件一樣要指到假資料；兩種渲染都會設 `CUBI_RENDER=1`，sprint 沒指定 `CUBI_SPRINT_DIR` 時不存檔（但讀的是真資料、仍會建資料夾與空的 `.lock`）。
- 離線渲染設定頁：`cubi --render-settings <claude|roles|display|sleep|focus|calendar|plugins|scope> out.png [--dark] [--catalog-sample] [--roles-sample <empty|two|broken>]`（`roles` 頁讀 `$HOME/.cubi/roles`、不寫檔，加 `--roles-sample` 改畫範例角色，範例不接任何存放、按鈕什麼都不做；`focus` 頁畫的是虛構的天數，不存檔；`plugins` 頁不連 GitHub，加 `--catalog-sample` 會用範例資料畫出「從 Cubi 安裝」的每一種狀態，視窗加高到 2600，範例只有文字、不能安裝）。讀這台機器真的設定，不建立 Notifier、不寫設定（會建 plugins 目錄、寫一行 log）。視窗在螢幕外、不是作用中視窗，所以按鈕與開關畫成灰色，強調色要真機看。
- 離線渲染開新 session 視窗：`cubi --render-new-session out.png [--dark] [--empty | --refused] [--roles none|unselected|selected|continuing|last|none-continuing|none-last|unreadable]`（目錄是 `$HOME/Projects/alpha`、`beta` 這兩個虛構的，不讀真的最近專案；`--empty` 是一個都沒有的樣子；`--refused` 是選了 `/` 按開始後被擋下的樣子，紅字是 DirectoryGuard 的原文；「終端」的「自動」看這台機器有沒有裝 Ghostty；`--roles` 是「角色」那一列的幾種樣子，用兩個虛構的角色、不讀真的角色檔：`none` 沒有角色（預設）、`unselected` 有角色但選「不帶角色」、`selected` 選了一個、`continuing` 從島上帶角色的 session 打開並接續它、`last` 接續這個專案上次的對話（角色鎖住）、`none-continuing`／`none-last` 是沒有任何角色時的這兩種接續、`unreadable` 是角色檔讀不出來時的那一句；視窗在螢幕外、不會到前面）。
- 真的服務浮層：`build/probe/debug/cubi --probe-present '<present 那一行>'`（先 `make probe`）。會上螢幕、會出聲，用來在一台 Mac 上試點穿、確認、焦點；印出 Cubi 會回給服務的 `presented`／`confirmed`。只能從 `make probe` 的建置跑，其他的 cubi 會印出原因並以 4 結束（沒打包的執行檔一啟動就會被系統推到前景、搶走鍵盤焦點）。**`make probe` 的建置也會拿走前景**：2026-12-28 在一台 macOS 26 上實跑一次（點確認才消失的浮層），浮層上螢幕後約 2 秒探針成為前景 app，一直到結束；原本的視窗沒有被蓋掉，鍵盤輸入有沒有被拿走沒有確認。原因沒有查出來：這條路上沒有任何一行程式要求前景。同一天把浮層放在螢幕外的改裝建置量到的是沒有成為前景，所以螢幕外的結果不能代表螢幕上的；這份文件之前寫的「不拿走前景」拿掉了。探針出自己消失的浮層時會不會，沒有量過。正式的 Cubi.app 同一天量到的不一樣，見 [plugins/reference.md](plugins/reference.md) 的 `present`。跑之前先把手上的輸入停下來。
- 只叫出一隻貓來量：`build/probe/debug/cubi --probe-companion [--seconds N] [--pointer still|circle] [--typing off|on] [--offscreen]`（先 `make probe`）。貓是正式程式的貓（視窗、圖層、眼睛與打字反應），不接任何服務、不寫任何設定，`--seconds` 到了自己結束。游標與鍵盤是它自己算的，不讀真的、也不送任何事件；`--offscreen` 把貓放在所有螢幕之外。每一行以 `probe-companion:` 開頭。結束碼：參數不對 2、不是 `make probe` 的建置 4、`--offscreen` 卻會在或變成在螢幕上 5／6、算出來的游標會落在貓的視窗上 7（那樣視窗會收走你的點擊，所以不顯示就結束）。
- 重播實錄 payload：`python3 -c 'import json;print(json.dumps(json.load(open("Tests/CubiKitTests/Fixtures/claude-2.1.312/SessionStart-1.json"))["payload"]))' | ~/.cubi/bin/cubi-hook --agent claude-code --event SessionStart`
- 錄新版 Claude Code 的 payload：先 `make release`（capture 用的是 `.build/release/cubi-hook`），repo 要在 `$HOME/Documents/cubi`（`docs/capture.settings.local.json` 寫死這個路徑，放別處就改它）。把那份 hooks 放進某個專案的 `.claude/settings.local.json`，跑一輪後用 `scripts/import-fixtures.py <版本>` 匯入（會把路徑洗掉）。錄完要把那些 hooks 拿掉，不然該專案的事件會重複觸發：在 `~/Documents/cubi` 錄的可以在設定頁按「移除」（預設只看這個目錄），在別的專案錄的要自己手動刪。

## 命令列

全部列在 [advanced.md](advanced.md) 的「命令列」。模式旗標（`--render-settings`、`--tool-run`、`--hooks-plan`…，清單是 `CubiCommand.modes`）必須是第一個參數，只有它決定做什麼：`cubi --dark --render-settings …` 會直接啟動 app，不會進 render（cubi 沒有 `--help`，不認得的第一個參數就是開 app）。`--tool-run <id> <action>` 之後的每個字都是那個動作的參數，旗標也一樣，不會切到別的模式（受限 session 的放行規則允許在後面接任意參數）。開發時常用：`--tool-run <id> <action> -`（參數 `-` 從 stdin 讀，餵 hook 命令的 JSON）、`HOME=/tmp/x cubi --hooks-plan`（對假目錄測）。

## 自簽憑證 `cubi-dev`

沒有 Developer ID 也能用，但要有一張**穩定的**憑證：macOS 的 TCC（Automation、通知授權）認的是「bundle id + 憑證」，ad-hoc 簽章每次重編都會變，授權就會靜默失效。所以一次性在 Keychain Access 建一張：

1. 開 **Keychain Access** → 選單 **Keychain Access → Certificate Assistant → Create a Certificate…**
2. Name：`cubi-dev`；Identity Type：**Self Signed Root**；Certificate Type：**Code Signing**
3. Create。之後 `make cert` 會回報 `identity 'cubi-dev' found`。

沒有這張憑證時 `make install` 會退回 ad-hoc 簽章並印警告，app 仍可用，但每次重編後要重新授權 Automation。

## 發版

1. 一次性：把 `cubi-dev` 憑證放進 GitHub secrets。Keychain Access → 我的憑證 → `cubi-dev` → 右鍵「輸出」存成 `.p12`（設一個密碼），然後 `base64 -i cubi-dev.p12 | pbcopy`。到 repo Settings → Secrets and variables → Actions 新增 `CUBI_CERT_P12`（貼上）與 `CUBI_CERT_PASSWORD`。匯出後把 `.p12` 刪掉。
2. 每次：`git tag v0.2.0 && git push origin v0.2.0`。`.github/workflows/release.yml` 會在 macOS runner 跑測試、用這張憑證簽、把 `Cubi.zip` 與 `Cubi.zip.sha256` 掛到 Release，release notes 由 commit 自動生成。版本號來自 tag（`bundle.sh` 只在剛好在 tag 上時覆寫 `CFBundleShortVersionString`）；打 tag 前先把 `Packaging/Info.plist` 與 `CubiInfo.version` 改成同一個號碼，`make bundle` 會檢查兩者一致。只接受 `vX.Y.Z`，`-rc` 之類的 tag 不會觸發。
3. 備援：本機 `make dist`，把 `build/Cubi.zip` 與 `.sha256` 手動上傳到 Release。

**把私鑰放 GitHub secrets 的風險**：有 repo 寫入權或能跑 Actions 的人可能拿到它；拿到只能簽出「在已裝 Cubi 的機器上繼承 Automation 授權」的假 app，Gatekeeper 仍不信任那張憑證。fork 來的 PR 讀不到 secrets，`ci.yml` 也不引用 secrets。

### 換憑證

憑證的 SHA-1 寫在兩處，換的時候兩處都要改：`scripts/install.sh` 的 `REQUIREMENT`（安裝時驗 zip），以及 `.github/workflows/release.yml` 的 `SIGNING_LEAF`（發版時檢查 `REQUIREMENT` 包含它，並要求 zip 是它簽的）。使用者跑的是 **main** 上的 `install.sh`、下載的是**最新的 Release**；`release.yml` 驗 zip 用的是**被 tag 的那個 commit** 裡的 `install.sh`。

兩種情況都要做：

1. 照上面「自簽憑證 `cubi-dev`」建新的（`make cert` 只檢查有沒有，不會建）。建好後確認鑰匙圈裡叫 `cubi-dev` 的金鑰只剩新憑證那一對；多的要用公鑰 hash（等於憑證的 hpky）對出來刪，不能照名稱刪，因為名稱都一樣。`security` 沒有刪金鑰的指令；用 `SecItemDelete` 時只帶 `kSecAttrApplicationLabel` 只會刪掉公鑰，要再加 `kSecAttrKeyClass` = `kSecAttrKeyClassPrivate` 才刪得到私鑰。
2. 照「發版」第 1 步重新匯出 `.p12`，更新 `CUBI_CERT_P12` 與 `CUBI_CERT_PASSWORD`。
3. 在同一個 commit 裡改 `REQUIREMENT` 與 `SIGNING_LEAF`。

**到期換**（私鑰沒外洩，趕在到期前換）：

- `REQUIREMENT` 新舊兩個 H 都收，`SIGNING_LEAF` 填新的。push `main` 與打 tag 照平常的順序：兩個都收，main 與最新的 Release 不會互擋，用 `CUBI_VERSION` 指定舊版也裝得了。
- 下一版拿掉舊的 H。拿掉之後 main 的 `install.sh` 只收新憑證，用 `CUBI_VERSION` 指定舊憑證簽的版本會「簽章不符」，那些版本就裝不了了。
- 到期那天就是最後能發版的一天：憑證過期後 `codesign` 回 `no identity found`，簽不出來。

**外洩換**：

- `REQUIREMENT` 只留新的 H，舊的立刻拿掉：留著的話，拿到舊私鑰的人簽的 zip 照樣通過 `install.sh`。
- commit 之後在同一個 commit 上打 tag，**只 push tag**：`git push origin v0.2.0`，先不 push `main`。Actions 綠了、Release 掛上新 zip 之後，再 `git push origin main`。順序反過來會有空窗：main 上的腳本只收新憑證，最新的 Release 卻還是舊憑證簽的，所有 `curl | bash` 都會「簽章不符」。
- 舊憑證簽的版本從此裝不了，用 `CUBI_VERSION` 指定舊版會「簽章不符」。
- 已經裝好的人要再跑一次安裝指令換成新版，並重新允許權限。在那之前，他們機器上記住的權限認的還是舊憑證，用外洩私鑰簽的假 app 可能沿用這些權限。

換了憑證，使用者更新後行事曆、文件檔案夾、自動化都要再允許一次，通知與登入時啟動要確認還開著（寫法見 [CHANGELOG.md](CHANGELOG.md) v0.3.0 的「升級注意」）。

`ci.yml` 在 push `main` 與 PR 時跑 `swift test`、`make bundle`（沒憑證走 ad-hoc，仍會跑本機路徑守門）。

## 設計上刻意的事

- 協定與做法借自 [Coucou](https://github.com/louis-cfm/coucou)（MIT），程式碼與素材都是自己的。
- relay 等回覆最多 115 秒（hook timeout 120），app 沒開或當掉時 Claude Code 自動退回終端自己問。
- 每條連線一個待決請求，以 fd 為鍵；終端先答了就關連線，卡片跟著收。
- 用量讀數跨 session 合併：只有最近有活動的 session 能覆寫 5h / 7d，閒置 session 送來的空值不會清掉既有數字。
- 島在瀏海兩側不對稱（機器人那翼會變寬）：整個島往左挪讓瀏海留白永遠對準瀏海，compact 與 expanded 都一樣；面板本身 1400 pt 寬、透明，容得下十幾隻。
