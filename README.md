# YMusic (iOS移植版)

AndroidのYMusic（YouTube Musicクライアント）をiOSへ移植したアプリです。
Android専用部分をiOSで一番近いものに置き換えています。

- UI: Android Views/Jetpack → SwiftUI（ホーム/検索/ライブラリ/プレイヤー、ダークテーマ、赤アクセント）
- 再生: ExoPlayer/MediaSession → AVPlayer + AVAudioSession(.playback)、UIBackgroundModes=audio でバックグラウンド再生、MPNowPlayingInfoCenter + MPRemoteCommandCenter でロック画面操作
- データ: YouTube Music / Innertube API を URLSession で実装（検索・ホームおすすめ・playerエンドポイントからの音声ストリームURL取得）。公開クライアントキーを使用し、サインイン不要
- ローカル: お気に入り/プレイリスト/再生履歴（UserDefaults）、オフライン用ダウンロード（Documents/Downloads に保存して再生）

## 制約（正直な注意）
- 音声ストリームはInnertube playerの応答に直接URLが含まれる場合のみ再生できます。暗号化形式（signatureCipher）のみが返る曲・地域・タイミングでは再生できず、その場合はエラーを表示し、YouTube Musicへのリンクから開けます。実機での再生可否は未確認です。
- Android固有の通知リスナー、Android Auto、ウィジェット等はiOSに同等物がないため未実装です。Android Auto相当はCarPlay（要エンタイトルメント）になるため対象外です。

## ビルド
XcodeGen: `xcodegen generate --spec project.yml` → 未署名IPAはGitHub Actions（.github/workflows/build.yml）がReleaseに公開します。
