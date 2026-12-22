# 發版檢查清單

照順序做。每一步的指令都可以直接貼，在 Cubi 原始碼資料夾裡執行。原理、憑證與 secrets 怎麼設，見 [development.md](development.md) 的「發版」。下面以 v0.3.0 為例。

## 0. 前提（只要確認一次）

- 本機有 `cubi-dev` 憑證：`make cert` 印出 `identity 'cubi-dev' found`。
- GitHub repo 的 Settings → Secrets and variables → Actions 有 `CUBI_CERT_P12` 與 `CUBI_CERT_PASSWORD`，而且是 `.github/workflows/release.yml` 裡 `SIGNING_LEAF` 那張憑證匯出的（換過憑證就要重新匯出、更新這兩個）。不是那張的話，`release` workflow 的驗證步驟會失敗，不會發出去。

## 跟 LAN Nudge、sprint 套件一起發（v0.3.0）

v0.3.0 跟 `jc33654/cubi-sprint` 的 v0.1.0、`jc33654/cubi-lan-nudge` 的 v0.1.0 一起發，照這個順序。Cubi README、CHANGELOG、docs 裡的這兩個 repo 名稱已經換成連結（`git grep -n 'jc33654/cubi-sprint\|jc33654/cubi-lan-nudge'` 找得到全部），兩個 repo 公開之前連結會是 404。兩個 repo 最晚要在第一次從網路安裝之前公開：私人 repo 的 Release，`curl` 安裝拿不到（推論）。本機試裝（下面「4. 本機試裝這個 zip」那一節）時先放套件、再 `make run`：反過來 Cubi 會照舊的套件清單啟動。

**這版包含**：CHANGELOG v0.3.0 列的全部項目，其中背景服務提醒的後半段是 a982166（協定擴充：features、sticky、confirmed）、b53f3c1（Cubi Cat 畫法）、806c4ba（做鬼臉、點確認才消失）、0c12823（做鬼臉改畫法），耗電改善是 5d40a21，以及 sprint 搬出 Cubi 的原始碼。v0.3.0 不含桌面上常駐的 Cubi Cat（`companion`）：那一版的 `features` 只有 `face`、`sticky`，收到 `companion` 只寫 log。0.4.0 起有（experimental），發版前確認 `Sources/CubiKit/ServiceProtocol.swift` 的 `features` 是 `face`、`sticky`、`companion` 這三個。

**發版日之前（前一天做完）**：把只有在 GitHub 上跑過才知道會不會過的事先做掉，發版當天只剩打 tag 與確認。

- 在 GitHub 建 `jc33654/cubi-sprint` 與 `jc33654/cubi-lan-nudge`（可以先私人），兩個 repo 各自 `git remote add origin git@github.com:jc33654/<repo>.git` 再 `git push -u origin main`，到 Actions 看 `ci` 綠：sprint 的測試要用 macOS 內建的 `jsc`，LAN 要抓得到 submodule 與 upstream 的 tag，這兩件只有在 GitHub 上跑過才知道。私人 repo 的 macOS runner 分鐘數算得比較重（推論）。
- LAN：Settings → Environments 建 `release` 與兩個 secrets，照套件 README 的「發佈」。
- Cubi：secrets 換成 `SIGNING_LEAF` 那張 `cubi-dev`（上面「0. 前提」第二點，做法見 development.md「換憑證」第 2 步）。這只有在打 tag 時才驗得到。
- Cubi：push 開發分支，開一個 draft PR 到 main（不 merge），看 `ci` 綠：`ci.yml` 只在 push main 與 PR 時跑，不開 PR 的話，Cubi 的 CI 要到發版當天第 5 節才第一次跑。代價是分支上的改動（含指向還沒公開的 repo 的連結）會提早出現在 GitHub 的分支與 PR 上；main 與 Release 不變。
- Cubi：把開發分支 fast-forward 併回 main，先不 push：`git switch main && git merge --ff-only lan-nudge-plugin`。發版當天第 5 節 push main 之後，那個 PR 應該會自動變成已合併（推論）。

0. **先發 sprint v0.1.0**，照 `jc33654/cubi-sprint` README 的「開發」一節；Release 頁有 `sprint.zip` 與 `sprint.zip.sha256`。從網路裝之前：在 GitHub 把 cubi-sprint 改成公開；先在 Dock 的 Sprint 圖示按右鍵 → 結束，開著的話安裝會被擋。用它的一行安裝指令從網路裝一次，Cubi 裡「插件 → 重新載入」後面板照常。在 Release 頁編輯 notes（自動產生的），第一行加上「當 Cubi 的套件用需要 Cubi 0.3.0 以上；瀏覽器版不需要 Cubi」。sprint、LAN Nudge、Cubi 0.3.0 同一天連著發，中間不要隔天：sprint 的說明寫的是需要 Cubi 0.3.0（它的 manifest 跟 Cubi v0.2.0 帶的那份相同，但面板在 0.2.x 上沒有實測）。
1. **再發 LAN Nudge 套件**，照套件 repo README 的「發佈」。
   - 發之前：`scripts/install.sh` 的 `REQUIREMENT` 已經填好（不是 `''`）。
   - 發完：Actions 的 release log 裡「The tag is on main and upstream's pinned tag is present」這一步通過（看得到 `origin/main`，upstream 的 tag 解得出 commit）；Release 頁有 `lan-nudge.zip` 與 `lan-nudge.zip.sha256`。
   - 在 Release 頁編輯 notes（自動產生的），第一行加上「需要 Cubi 0.3.0 以上（跟這版同時發佈）」。
   - 跟下一步的 Cubi 0.3.0 在同一段時間連著發，中間不要隔天：在 Cubi 發版前裝了套件的人，舊版 Cubi 只會警告、不啟動它。
2. **再發 Cubi**：照下面 1–8。
3. **從網路裝一次套件**：Cubi 0.3.0 從網路裝好之後，在 GitHub 把 cubi-lan-nudge 改成公開，跑套件 README 的一行安裝指令；重開 Cubi，在設定頁 LAN Nudge 卡片打開背景服務，面板出現「先取一個名字」。
4. **告訴作者**：把套件 repo 的網址給 LAN Nudge 作者，請他加進他的 README。
5. **關掉給作者的 PR**：charliemail/lan-nudge#1。
6. **下一版（v0.3.0 之後的第一個 Release）**：已做（0.4 開發期間）。`scripts/install.sh` 的 `REQUIREMENT` 拿掉了舊憑證那個 H（`902124bf…7189`），只留新的。v0.3.0 兩個都收，是為了發版那段時間 main 與 latest Release 不互擋。拿掉之後，`CUBI_VERSION=v0.2.x` 會「簽章不符」，v0.2.x 就裝不了了。main 的 install.sh 一 push 就生效，不用等發版：最新的 Release（v0.3.0）本來就是新憑證簽的。

## 1. 版本號與工作樹

```sh
git switch main && git pull --ff-only
git status --short                         # 應該沒有輸出
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Packaging/Info.plist   # 0.3.0
grep 'public static let version' Sources/CubiKit/CubiKit.swift                       # "0.3.0"
```

兩處都要是 `0.3.0`，而且一樣：`make bundle` 會檢查兩者一致，Release 也會檢查 zip 裡的版本等於 tag。v0.3.0：開發分支前一天已經併進 main，這裡的 `git pull --ff-only` 應該沒有新東西。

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
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$D/Cubi.app/Contents/Info.plist"   # 0.3.0
```

`make dist` 最後一行要寫 `built build/Cubi.app (version 0.3.0, …, signed with: cubi-dev)`。如果寫 `signed with: -`，表示沒找到憑證，不要發。

## 4. 本機試裝這個 zip

```sh
CUBI_LOCAL_ZIP=build/Cubi.zip bash scripts/install.sh
~/Applications/Cubi.app/Contents/MacOS/cubi --version      # cubi 0.3.0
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
git tag v0.3.0 && git push origin v0.3.0
```

Actions 裡的 `release` workflow 會依序：跑測試、用 secrets 裡的憑證簽、照安裝腳本的方式驗 zip、把 `Cubi.zip` 與 `Cubi.zip.sha256` 掛到 Release。看它跑完是綠的。

## 7. Release 頁

- 到 repo 的 Releases 打開 v0.3.0，確認附檔有 `Cubi.zip` 與 `Cubi.zip.sha256` 兩個。
- 說明欄預設是從 commit 自動產生的清單。按 Edit，換成 [CHANGELOG.md](CHANGELOG.md) 裡 v0.3.0 那一段，然後儲存。

## 8. 從網路裝一次

README 叫使用者 `git clone --branch v<版本>` 裝範例套件，這個 tag 要第 6 步推上去之後才存在；確認一下：

```sh
D=$(mktemp -d) && git clone -q --branch "v$(~/Applications/Cubi.app/Contents/MacOS/cubi --version | cut -d' ' -f2)" --depth 1 https://github.com/jc33654/cubi.git "$D/cubi" && ls "$D/cubi/scripts/install-plugin.sh" "$D/cubi/docs/plugins/example-tool/manifest.json"
```

sprint 不在這裡裝：用 `jc33654/cubi-sprint` README 的一行安裝指令（第 0 步已經從網路裝過一次）。

再用安裝腳本從網路裝一次：

```sh
curl -fsSL https://raw.githubusercontent.com/jc33654/cubi/main/scripts/install.sh | bash
~/Applications/Cubi.app/Contents/MacOS/cubi --version      # cubi 0.3.0
```

安裝腳本應該印出 `更新 Cubi 0.3.0 → 0.3.0`（如果先做了第 4 步）或 `安裝 Cubi 0.3.0`，沒有「完整性校驗失敗」或「簽章不符」。

## 出錯時

- `release` workflow 失敗：看 Actions 的 log。修好之後發新的版本號（例如 v0.3.1），不要重用同一個 tag。
- 跟套件一起發、當天發不完：已經發的留著，不撤。在它的 Release notes 第一行寫上 Cubi 0.3.0 預計哪天發佈，隔天從失敗的那一步接著做。這段時間照 README 裝的人拿到的套件需要 0.3.0：sprint 面板在 0.2.x 上沒有實測，LAN Nudge 在舊版 Cubi 上只會警告、不會啟動。
- 換了憑證：順序跟平常不同，照 development.md「換憑證」那段做。
