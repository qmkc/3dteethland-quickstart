# 快速測試

一個獨立的資料夾,用來在小型、完全公開的
[3DTeethLand 範例掃描檔](https://www.synapse.org/Synapse:syn57400900/wiki/)
上試跑推論(不需登入或資料使用同意書),而且不會動到 `data/`,也不會覆蓋任何輸入檔案。

```
quickstart/
  input/   要跑推論的掃描檔
  output/  infer.py 的 out_dir -- 預測結果會寫在這裡,不會動到 input
```

## 1. 下載範例掃描檔

```bash
curl -L "https://osf.io/download/vr38s/" -o quickstart/teeth3ds_sample.zip
unzip quickstart/teeth3ds_sample.zip -d quickstart/input/
```

這會把一個上顎掃描檔解壓到
`quickstart/input/teeth3ds_sample/01F4JV8X/01F4JV8X_upper.obj`,
檔名已經符合 `STEM_(lower|upper).obj` 的命名規則。

## 2. 跑推論

`teethland/config/config_local.yaml` 已經設定好
`datamodule.root: 'quickstart/input/teeth3ds_sample'` 和
`out_dir: 'quickstart/output'`。先把裡面的 `checkpoint_path` 填好
(參考主要 [README](../README.md#inference)),再執行:

```bash
python infer.py landmarks --config teethland/config/config_local.yaml --devices 1
```

分割結果(`01F4JV8X_upper.json`,以及一份對齊後的 mesh 副本)會寫到
`quickstart/output/01F4JV8X/`,關鍵點結果(`01F4JV8X_upper__kpt.json`)
則直接寫在 `quickstart/output/` 底下。

## 3. 把結果畫出來

```bash
python render_result.py
```

會讀取 `quickstart/output/`,並在專案根目錄產生 `render_result.png`。
