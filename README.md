# Nomunetania

Godot 4 で作るノベルゲーム。

テキストのシナリオと画像・音を差し替えるだけで作れるノベルゲームの雛形です。
`main` ブランチに push すると、GitHub Actions が自動で Web 版を書き出し、GitHub Pages で遊べるようにします。

- 選択肢と分岐、選んだことの記録（あとの展開やエンディングを変えられる）
- 背景・立ち絵（表情差分、左／中央／右）
- BGM・効果音
- セーブ／ロード（3スロット、ブラウザに保存）
- タイトル画面

シナリオと素材の作り方は **[SCENARIO_GUIDE.md](SCENARIO_GUIDE.md)** を見てください。

## GitHub で公開するまで

1. GitHub で新しいリポジトリを作る（無料プランで Pages を使うなら **Public**）。
2. このフォルダの中身をすべてリポジトリに入れて `main` ブランチに push する。
   - `.github` フォルダ（ドットで始まる隠しフォルダ）も忘れずに。これがないと自動公開されません。
3. リポジトリの **Settings → Pages → Build and deployment → Source** を **GitHub Actions** にする。
4. **Actions** タブでワークフローが緑になるのを待つ（初回は数分）。
5. `https://ユーザー名.github.io/リポジトリ名/` で遊べます。

以後は、シナリオや画像を変えて push するたびに自動で更新されます（GitHub の画面上で `scenario/main.txt` を直接編集しても OK）。

### Godot のバージョンを合わせる

`.github/workflows/deploy.yml` の `GODOT_VERSION` を、手元で使っている Godot エディタのバージョン（例: `4.6.3`）に合わせてください。4.3 以降に対応しています。C# 版ではなく通常版（GDScript）の Godot を使います。

## 手元で動かす

1. Godot 4（4.3 以降）でこのフォルダの `project.godot` を開く。
2. 右上の ▶（実行）を押す。

Web 版を手元で確認したい場合は、エディタの **プロジェクト → エクスポート → Web** から書き出せます（Web 用のエクスポートテンプレートのダウンロードが必要です）。

## フォルダ構成

```
scenario/            シナリオ（.txt）
assets/bg/           背景
assets/chara/名前/   立ち絵（表情ごとに1ファイル）
assets/bgm/          BGM
assets/se/           効果音
assets/fonts/        フォント（main.otf）
settings.cfg         タイトル・文字速度などの設定
scripts/             ゲーム本体のプログラム（通常は触らなくてよい）
```

背景は交差点以外、まだ仮に同じ画像を置いています（ファイル名は場面ごと）。
フォントは Noto Sans CJK JP（SIL Open Font License 1.1）から日本語の常用範囲を抜き出したものです（`assets/fonts/LICENSE-OFL.txt`）。

## 困ったとき

- **Actions が赤くなる**: Actions タブで失敗したステップを開くとログが見られます。多いのは `GODOT_VERSION` の書き間違い（存在しないバージョン）です。
- **ページが真っ白／404**: Settings → Pages の Source が「GitHub Actions」になっているか確認してください。
- **ゲーム中に「エラー」と出る**: SCENARIO_GUIDE.md の「間違えたとき」を参照。
