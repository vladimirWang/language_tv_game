# Malcom's Cafe

面向 4 岁儿童的俯视 Q 版咖啡店英语游戏（Godot 4.4.1，面向 Android TV / 遥控器，兼容手机）。

顾客点单 → 遥控器方向键在货架里挑商品 → 选对得星星 → 5 单后日结并解锁新货架。

> 引擎基线固定 **Godot 4.4.1**：目标电视（小米电视4）是 Android 6.0.1 / API 23，而 Godot 4.5 起最低要求 API 24。用 4.4 的 GL Compatibility 可以打出 minSdk 21 的包。不要用更新版本重新保存工程，否则电视装不上。

## 运行

```bash
# 首次导入
~/Applications/Godot4.4.app/Contents/MacOS/Godot --headless --path . --import
# 直接玩
~/Applications/Godot4.4.app/Contents/MacOS/Godot --path . --resolution 1280x720
# 逻辑自检（无需显示器）
~/Applications/Godot4.4.app/Contents/MacOS/Godot --headless --path . -- --selftest
# 截图 / 自动演示
~/Applications/Godot4.4.app/Contents/MacOS/Godot --path . -- --shot=shop
~/Applications/Godot4.4.app/Contents/MacOS/Godot --path . -- --demo
```

## 打包并装到电视

```bash
~/Applications/Godot4.4.app/Contents/MacOS/Godot --headless --path . --export-debug "Android" build/malcoms-cafe.apk
adb connect <电视IP>:5555
adb install -r build/malcoms-cafe.apk
adb shell monkey -p com.dongdong.cafe -c android.intent.category.LAUNCHER 1
```

电视需先开启开发者选项与「网络调试(ADB)」。

## 操作

| 动作 | 遥控器 | 键盘 | 手柄 |
| --- | --- | --- | --- |
| 选择 | 方向键 | ←↑↓→ | 十字键 / 左摇杆 |
| 确认 | OK | Enter / Space | A |
| 返回 | 返回键 | Esc | B |
| 重播单词 | — | V | Y |

## 内容扩展

- 每日顾客由后端 `/api/tv/session` 按游戏天编排（主题包 + 间隔复习），结算走 `/api/tv/session/report`；进度存在后端，按电视首次启动生成的 `device_id` 区分。
- 后端地址在 `data/cafe_content.json` 的 `api_base`（家长也可在存档 `settings.api_base` 覆盖）；后端不可用时自动回退到上次缓存的局，再退到本地内容。
- 商品配图、词条读音、句子朗读都按需从后端拉取（TTS 带本地缓存），拉不到时用本地矢量图标与本地音频兜底。
- 本地 `data/cafe_content.json` 里的词汇、句子、货架、解锁门槛只在没有后端内容时使用。
- 语音由 `tools/gen_audio.py` 用系统 TTS 生成（`python3 tools/gen_audio.py`），换真人录音就覆盖 `assets/audio` 里的同名文件。

详细设计、验收清单与后续阶段见 [docs/方案.md](docs/方案.md)。
