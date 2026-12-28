# 發版檢查清單

照順序做。每一步的指令都可以直接貼，在 Cubi 原始碼資料夾裡執行。原理、憑證與 secrets 怎麼設，見 [development.md](development.md) 的「發版」。下面以 v0.4.0 為例。

## 0. 前提（只要確認一次）

- 本機有 `cubi-dev` 憑證：`make cert` 印出 `identity 'cubi-dev' found`。
- GitHub repo 的 Settings → Secrets and variables → Actions 有 `CUBI_CERT_P12` 與 `CUBI_CERT_PASSWORD`，而且是 `.github/workflows/release.yml` 裡 `SIGNING_LEAF` 那張憑證匯出的（換過憑證就要重新匯出、更新這兩個）。不是那張的話，`release` workflow 的驗證步驟會失敗，不會發出去。

## 跟 LAN Nudge、sprint 套件一起發（v0.4.0）

v0.4.0 跟 [jc33654/cubi-lan-nudge](https://github.com/jc33654/cubi-lan-nudge) 的 v0.1.2、[jc33654/cubi-sprint](https://github.com/jc33654/cubi-sprint) 的 v0.2.0 一起發，**照這個順序：LAN Nudge → sprint → Cubi**。兩個套件都要先發，而且 Release 頁要先有簽章檔（`.sig`），Cubi 才發：

- Cubi 0.4.0 的 設定 › 插件 有「從 Cubi 安裝」，目錄裡就是這兩個套件，最低版本是 LAN Nudge 0.1.2、sprint 0.2.0（`Sources/CubiKit/PluginCatalog.swift`）。套件最新的 Release 沒有 `.sig` 時，使用者按安裝只會看到「下載失敗：GitHub 回應 404，這一版可能沒有附上 Cubi 要的檔案或簽章。」，裝不了。
- Cubi 的 README 寫桌面的貓要在 LAN Nudge 的面板打開，那個開關從 LAN Nudge v0.1.2 才有。
- 以後套件每次發新版也一樣：zip 上了 Release 頁、`.sig` 還沒加上去的那段時間，從 Cubi 安裝與更新都會是那句 404。簽章檔跟著 zip 連著加。

本機試裝（下面「4. 本機試裝這個 zip」那一節）時先放套件、再 `make run`：反過來 Cubi 會照舊的套件清單啟動。

**這版包含**：CHANGELOG v0.4.0 列的全部項目。發版前確認 `Sources/CubiKit/ServiceProtocol.swift` 的 `features` 是 `face`、`sticky`、`companion` 這三個（v0.3.0 只有前兩個，收到 `companion` 只寫 log）。

**打 tag 之前**：三個 repo 的更新紀錄，這一版的標題都還寫著「（未發佈）」（Cubi 的 `docs/CHANGELOG.md`、LAN Nudge 的 `CHANGELOG.md`、sprint 的 `docs/CHANGELOG.md`）。各自打 tag 之前換成當天日期並 commit。下面三行都要印 `0` 才打 tag（路徑照你放 clone 的位置改）：

```sh
grep -c '未發佈' docs/CHANGELOG.md
grep -c '未發佈' ../cubi-lan-nudge/CHANGELOG.md
grep -c '未發佈' ../cubi-sprint/docs/CHANGELOG.md
```

0. **先發 LAN Nudge v0.1.2**，照套件 repo README 的「發佈」。
   - 發完：Actions 的 release log 裡「The tag is on main and upstream's pinned tag is present」這一步通過（看得到 `origin/main`，upstream 的 tag 解得出 commit）；Release 頁有 `lan-nudge.zip` 與 `lan-nudge.zip.sha256`。用套件 README 的一行安裝指令從網路裝一次。
   - **簽章檔**：套件作者在自己的 Mac 上照 [plugin-signing.md](plugin-signing.md) 簽出 `lan-nudge.zip.sig`，用同一份文件的 `verify` 驗過，再加到 Release 頁。私鑰不進 CI。
1. **再發 sprint v0.2.0**，照它 README 的「開發」一節。
   - 發完：Release 頁有 `sprint.zip` 與 `sprint.zip.sha256`。先在 Dock 的 Sprint 圖示按右鍵 → 結束（開著的話安裝會被擋），用它的一行安裝指令從網路裝一次。
   - **簽章檔**：同上，`sprint.zip.sig` 驗過再加到 Release 頁。
   - 套件已發、Cubi 還沒發的這段時間，還在用 Cubi 0.3.0 的人會裝到新套件。sprint 的 README 寫「需要 Cubi 0.3.0 以上」：sprint v0.2.0 用到的 Cubi 入口在 v0.3.0 都有，在 0.3.0 上驗到的（都是用 0.3.0 的原始碼編出來、沒有打包的執行檔，不是裝好的 app）：套件載入（`--validate-plugin`）；面板的離線渲染與在 0.4.0 上拍的逐位元組相同；按「執行」後 `jira.brief` 經 0.3.0 執行並回傳；0.3.0 自己的檢查會收下面板組出的開 session 請求（在測試裡照同樣的順序呼叫同樣的函式）。從跳確認框起（確認框、開終端機、session 開起來）在 0.3.0 上沒有實際跑過。LAN Nudge 的「桌寵」在 Cubi 0.3 上是灰的。三個同一天連著發，中間不要隔天。
2. **再發 Cubi**：照下面 1–8。
3. **在裝好的 Cubi 0.4.0 上從 Cubi 裝一次套件**：設定 › 插件 ›「從 Cubi 安裝」，按「檢查更新」，兩個套件各顯示最新版 v0.1.2、v0.2.0；各按一次安裝（或「用 v… 取代…」），確認畫面第一行是「簽章已驗證：這個檔案是用 Cubi 認得的鑰匙簽的。」，按下去之後裝好。這一步同時確認編進 Cubi 的兩把公鑰對得上作者簽的檔；對不上會顯示「沒有安裝：這個版本的簽章對不上 Cubi 認得的鑰匙…」，那就不要對外說可以從 Cubi 安裝，先查是哪一邊錯。

## 1. 版本號與工作樹

```sh
git switch main && git pull --ff-only
git status --short                         # 應該沒有輸出
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Packaging/Info.plist   # 0.4.0
grep 'public static let version' Sources/CubiKit/CubiKit.swift                       # "0.4.0"
```

兩處都要是 `0.4.0`，而且一樣：`make bundle` 會檢查兩者一致，Release 也會檢查 zip 裡的版本等於 tag。

把 [CHANGELOG.md](CHANGELOG.md) 這一版標題的「（未發佈）」換成當天日期並 commit，再往下做；第 5 節 push main 時，CI 跑的是含這個 commit 的版本。

## 2. 測試

```sh
make test
```

兩個都要全過。

## 3. 本機打包並照安裝腳本的方式檢查

```sh
make icon && make dist
cd build && shasum -a 256 -c Cubi.zip.sha256 && cd ..
D=$(mktemp -d) && ditto -x -k build/Cubi.zip "$D"
codesign --verify --strict -R="$(sed -n "s/^REQUIREMENT='\(.*\)'$/\1/p" scripts/install.sh)" "$D/Cubi.app" && echo "簽章 OK"
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$D/Cubi.app/Contents/Info.plist"   # 0.4.0
```

`make dist` 最後一行要寫 `built build/Cubi.app (version 0.4.0, …, signed with: cubi-dev)`。如果寫 `signed with: -`，表示沒找到憑證，不要發。

## 4. 本機試裝這個 zip

```sh
CUBI_LOCAL_ZIP=build/Cubi.zip bash scripts/install.sh
~/Applications/Cubi.app/Contents/MacOS/cubi --version      # cubi 0.4.0
```

這一步會把你自己裝的 Cubi 換成這一版並重開。重開後確認這幾件事：

- 島正常出現，機器人照常更新。
- 設定 › Claude Code 顯示 hooks「已安裝」。
- 設定 › 插件 沒有紅字。
- sprint 用它自己的安裝指令重裝一次（還沒發 Release 時用 cubi-sprint 打包的 zip：在那個 repo 跑 `sh scripts/build.sh dist && SPRINT_LOCAL_ZIP=dist/sprint.zip bash scripts/install.sh`），再到設定 › 插件按「重新載入」、打開 sprint 面板，確認照常。

## 5. 推 main，等 CI 綠

```sh
git push origin main
```

到 GitHub 的 Actions 看 `ci` 這個 workflow 跑完是綠的。

## 6. 打 tag，等 Release

```sh
git tag v0.4.0 && git push origin v0.4.0
```

Actions 裡的 `release` workflow 會依序：跑測試、用 secrets 裡的憑證簽、照安裝腳本的方式驗 zip、把 `Cubi.zip` 與 `Cubi.zip.sha256` 掛到 Release。看它跑完是綠的。

## 7. Release 頁

- 到 repo 的 Releases 打開 v0.4.0，確認附檔有 `Cubi.zip` 與 `Cubi.zip.sha256` 兩個。
- 說明欄預設是從 commit 自動產生的清單。按 Edit，換成 [CHANGELOG.md](CHANGELOG.md) 裡 v0.4.0 那一段，然後儲存。

## 8. 從網路裝一次

README 叫使用者 `git clone --branch v<版本>` 裝範例套件，這個 tag 要第 6 步推上去之後才存在；確認一下：

```sh
D=$(mktemp -d) && git clone -q --branch "v$(~/Applications/Cubi.app/Contents/MacOS/cubi --version | cut -d' ' -f2)" --depth 1 https://github.com/jc33654/cubi.git "$D/cubi" && ls "$D/cubi/scripts/install-plugin.sh" "$D/cubi/docs/plugins/example-tool/manifest.json"
```

sprint 不在這裡裝：用 `jc33654/cubi-sprint` README 的一行安裝指令（第 0 步已經從網路裝過一次）。

再用安裝腳本從網路裝一次：

```sh
curl -fsSL https://raw.githubusercontent.com/jc33654/cubi/main/scripts/install.sh | bash
~/Applications/Cubi.app/Contents/MacOS/cubi --version      # cubi 0.4.0
```

安裝腳本應該印出 `更新 Cubi 0.4.0 → 0.4.0`（如果先做了第 4 步）或 `安裝 Cubi 0.4.0`，沒有「完整性校驗失敗」或「簽章不符」。

## 出錯時

- `release` workflow 失敗：看 Actions 的 log。修好之後發新的版本號（例如 v0.4.1），不要重用同一個 tag。
- 跟套件一起發、當天發不完：已經發的留著，不撤。在它的 Release notes 第一行寫上 Cubi 0.4.0 預計哪天發佈，隔天從失敗的那一步接著做。這段時間 Cubi 還是 0.3.0 的人裝到的是新套件：見上面「跟 LAN Nudge、sprint 套件一起發」第 1 步的說明。Cubi 0.4.0 發了、套件的 `.sig` 還沒加上去的話，從 Cubi 安裝會是 404，先把 `.sig` 補上。
- 換了憑證：順序跟平常不同，照 development.md「換憑證」那段做。
