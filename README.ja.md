# Image to SF Symbol

手元の画像から、SwiftUIやUIKitで使えるカスタムSFシンボルを作るスキルです。macOS上の **CodexとClaude Code** に対応しています。[English](README.md)

![灯台のシンボルを白背景と濃紺背景で表示した例。上からLight、Regular、Bold](examples/proof.png)

[灯台のSVG](examples/beacon.svg)を変換し、XcodeでコンパイルしたものをAppKitで描画しました。左から13・17・24・32・40ptです。線の太さを変えても、配置に使う幅は揃います。

## インストール

Node.jsとnpmが使える環境で、導入先プロジェクトのルートから実行します。片方だけ使う場合は、不要な方のエージェント名を省いてください。

```sh
npx skills add KantoYamamoto/image-to-sf-symbol --skill image-to-sf-symbol -a codex claude-code
```

手動で導入する場合は、[スキルのフォルダ](skills/image-to-sf-symbol)を丸ごと、Codexなら `.agents/skills/`、Claude Codeなら `.claude/skills/` にコピーします。導入後にプロジェクトで新しいセッションを開きます。

変換にはmacOS 13以降とSwiftを使います。コンパイル後のプレビューにはフル版のXcodeが必要です。変換スクリプトはMac内で完結し、外部ライブラリの追加は不要です。エージェントに渡す画像は、利用中のモデルや設定に応じてサービス提供元に送られる場合があります。

## 依頼の例

**Codex**

```text
$image-to-sf-symbol assets/beacon.png を custom.beacon にして。
Light、Regular、Boldで、17ptでも窓の穴が見えるか確認して。
```

**Claude Code**

```text
/image-to-sf-symbol この写真の灯台をタブバー用のシンボルにして。
左右の光と窓を残して、背景は省略。組み込む前にプレビューを見せて。
```

透過アイコンや背景が単色のロゴが得意です。背景が複雑な写真では、エージェントが特徴を選んで簡潔なSVGに描き起こしてから変換します。形を厳密に保ちたいロゴは、輪郭が明確な元画像を使ってください。

## サンプルを試す

このリポジトリをクローンしたディレクトリで実行します。出力先にはまだ存在しないディレクトリを指定します。

```sh
scripts=skills/image-to-sf-symbol/scripts
swift "$scripts/symbol.swift" examples/beacon.svg custom.beacon output --weights variable --layers accents
swift "$scripts/check.swift" output
```

1. `output/preview.png` で、輪郭や穴が元画像の意図に合っているか確認します。一致率は抽出した白黒のマスクとベクター図形を比較した値です。
2. `output/proof.png` で、Xcodeの `actool` でコンパイルしたシンボルが小さいサイズでも読めるか確認します。
3. [alignment.png](examples/alignment.png) で、文字と並べたときの太さや余白を確認します。サンプルでは[光線を別の色にした描画結果](examples/palette.png)も確認できます。
4. アプリ側に同名のアセットがないことを確かめ、`output/Assets.xcassets/custom.beacon.symbolset` だけを既存のアセットカタログにコピーします。

```swift
Image("custom.beacon")
    .font(.body.weight(.semibold))
    .symbolRenderingMode(.palette)
    .foregroundStyle(.primary, .orange)
    .accessibilityLabel("灯台")
```

UIKitでは `UIImage(named: "custom.beacon")` で読み込みます。最終的な位置や周囲の文字とのバランスは、使うアプリの画面でも確認してください。

## 変換の調整

PNG、JPEG、HEIC、WebP、基本図形やパスで構成したSVGに対応します。入力は32 MBまでです。SVGも長辺768pxで輪郭を取り直すので、細部が変わることがあります。HEICが制限付きの環境で単色になる場合は、PNGやJPEGに書き出してから試してください。

| 困りごと | 試すこと |
| --- | --- |
| 背景まで塗られる | 黒い図形は `--ink dark`、白い図形は `--ink light`、透過部分で切り分ける場合は `--ink alpha` |
| 線が途切れる、穴が潰れる | `--threshold` を1〜254で指定。線が途切れたら下げ、穴が潰れたら上げる |
| 小さな点や穴が消える | `--min-area` を初期値の24より小さくする |
| 輪郭が単純になりすぎる | `--tolerance` を初期値の1.35より小さくする |
| 太字で隣の線がつながる | 元の隙間を広げるか、`--weights regular` で標準の太さだけ作る |

標準ではRegularのS・M・Lを生成します。用途に応じてオプションを選べます。

| オプション | 使いどころ |
| --- | --- |
| `--weights variable` | Ultralight-S・Regular-S・Black-Sの対応する点を保ち、システムが9ウェイト×3スケールに補間できるようにします。細い線や狭い隙間で形を保てない場合は出力を中止します。 |
| `--weights three` | Light・Regular・Boldの各3スケールを静的に作ります。 |
| `--layers accents` | 最大の輪郭と内側を主役にし、外のパーツを第2レイヤーにします。階層表示とパレット表示に対応します。`regular` か `variable` と組み合わせます。 |
| `--left-margin 6 --right-margin 10` | 見た目の偏りを補正します。M基準で初期値は左右各8、指定範囲は−32〜32です。負の値では隣の文字との重なりを確認してください。 |
| `--template 7` | Xcode 26以降向けの形式を選びます。旧環境との互換性のため、初期値は4です。 |

色の分け方は図形の位置から推定します。自動で色を埋め込む機能やDrawアニメーションの注釈は含みません。必要に応じて[Appleのツールを使った仕上げ方](skills/image-to-sf-symbol/references/apple.md)を参照してください。操作用のアイコンでは、VoiceOverが操作の内容を読み上げるようにラベルを設定します。

テストは `bash tests/run.sh` で実行できます。[MITライセンス](LICENSE)
