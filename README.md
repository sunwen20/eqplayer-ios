# eqplayer-ios

FxSound 那套频点的 iOS 本地版：一个自带 10 段参数均衡器的播放器。

- 频点：62 / 115 / 250 / 450 / 630 / 1.25k / 2.7k / 5.3k / 7.5k / 13k Hz，每段 ±12dB
- 主增益 ±12dB，一键重置
- 导入走系统文件选择器，文件复制进沙盒，断网可播
- 只处理本 App 播放的音频（iOS 不允许第三方处理其他 App 的声音）

## 编译

推送后 GitHub Actions 自动在 macOS 上编译，产物为 `EQPlayer.ipa`，同时发布到 Release。

本地产出可执行：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project EQPlayer.xcodeproj -scheme EQPlayer -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO
```

## 安装

用 TrollStore 打开 `EQPlayer.ipa` 安装即可。App 为 ad-hoc 签名，未申请任何特殊权限。
