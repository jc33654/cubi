# 套件簽名鑰匙（`scripts/plugin-key.swift`）

Cubi 只安裝目錄裡的套件（sprint、LAN Nudge），而且要驗過簽章：每個套件一把 Ed25519 鑰匙，公鑰編進 Cubi，私鑰只在作者自己的 Mac 上。發版時由作者在本機簽名，把簽章檔 `<asset>.sig` 加到 GitHub Release。GitHub 帳號被盜的人簽不出 Cubi 會接受的版本。

## 私鑰放在哪裡

- 一個用通行碼加密的檔案，建議放在 `~/.config/cubi/plugin-keys/<id>.key`，權限 0600。
- 加密方式：PBKDF2-HMAC-SHA256（60 萬次，salt 16 bytes）衍生出金鑰，再用 AES-256-GCM 加密。檔頭（格式、套件 id、迭代數、salt）也一起受驗證：檔頭被改過、或拿別的套件的檔來用，都打不開。
- 不能放在任何 git 工作樹裡，腳本會拒絕。
- 私鑰本身不會出現在畫面上，也不會寫到任何其他地方。通行碼只從終端機讀，不會顯示。

**一定要知道的代價**

- **通行碼忘了，或檔案不見又沒有備份，就等於鑰匙丟了**：要產生新的鑰匙、把新的公鑰放進 Cubi、發一版 Cubi，這個套件才能再更新。已經裝好的套件不受影響。
- 備份就是複製這個加密檔，可以放隨身碟或雲端，**但通行碼不要跟檔案放在同一處**。
- `~/.config/cubi/plugin-keys/` 會被 Time Machine 備份。備份裡是加密過的檔，打開一樣要通行碼。
- 只能在有這個檔的 Mac 上簽名；換電腦時把檔案複製過去就好。

## 指令

**每次跑之前**，先確認腳本就是審過的那一份：算它的 SHA-256，跟維護者告知的值比對，不一樣就不要跑。比對的是檔案本身，所以工作樹裡沒 commit 的修改也看得出來：

```bash
shasum -a 256 ~/Documents/cubi/scripts/plugin-key.swift
```

**產生鑰匙**（每個套件一次）：

```bash
mkdir -p -m 700 ~/.config/cubi/plugin-keys
swift ~/Documents/cubi/scripts/plugin-key.swift generate lan-nudge ~/.config/cubi/plugin-keys/lan-nudge.key
```

- 會請你設通行碼兩次，至少 12 個字，畫面上不會顯示。
- 最後印出 `PUBLIC=…`，這是公鑰，不是秘密，要交給維護者放進 Cubi 的目錄。

確認檔案的權限和位置：

```bash
ls -l ~/.config/cubi/plugin-keys/
```

應該看到 `-rw-------`，檔名是 `<id>.key`。

**簽名**（每次發版）：

```bash
cd "$(mktemp -d)"
curl -fsSLO https://github.com/jc33654/cubi-lan-nudge/releases/download/v0.1.2/lan-nudge.zip
curl -fsSLO https://github.com/jc33654/cubi-lan-nudge/releases/download/v0.1.2/lan-nudge.zip.sha256
swift ~/Documents/cubi/scripts/plugin-key.swift sign lan-nudge 0.1.2 lan-nudge.zip lan-nudge.zip.sha256 \
  --key ~/.config/cubi/plugin-keys/lan-nudge.key --repo ~/Documents/cubi-lan-nudge --tag v0.1.2 \
  > lan-nudge.zip.sig.tmp && mv lan-nudge.zip.sig.tmp lan-nudge.zip.sig
open .
```

簽名先寫進 `.sig.tmp`，成功才改名成 `lan-nudge.zip.sig`。**資料夾裡沒有 `lan-nudge.zip.sig` 就是沒簽成**（比對不過、通行碼錯…），不要上傳任何東西；留下的 `.sig.tmp` 是空的，可以不理它。

腳本會依序：
1. 確認 zip 跟 `.sha256` 對得上；
2. 印出 tag 指到的 commit，請確認就是你剛推上去的那個；
3. 把 zip 裡的每個檔跟你本機 repo 在那個 tag 的內容逐一比對。建置產生的檔（LAN 的 `bin/lan-nudge-helper`、`Licenses.txt`）會列成「沒有比對」，其他任何一個檔不同，或 repo 裡沒有，就不簽；
4. 問通行碼；
5. 印出這把鑰匙的公鑰，請跟 Cubi 目錄裡的對一眼；
6. 簽名，自己驗過一次，才把簽章印出來；上面那行指令只在成功時才把它存成 `lan-nudge.zip.sig`。

然後在 GitHub 那個 Release 按 Edit，把 `lan-nudge.zip.sig` 拖進附件，按 Update release。sprint 一樣做：網址換成 `cubi-sprint`、檔名換成 `sprint.zip`、id 換成 `sprint`、`--repo` 換成 sprint 的 repo。

**驗證**（任何人都可以，用公鑰）：

```bash
swift ~/Documents/cubi/scripts/plugin-key.swift verify lan-nudge 0.1.2 lan-nudge.zip lan-nudge.zip.sig <PUBLIC 那串>
```
