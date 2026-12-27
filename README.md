# Dongdong Cafe

面向 4 岁儿童的俯视 Q 版咖啡店英语游戏（Godot 4.8，面向 Android TV / 遥控器，兼容手机）。

顾客点单 → 遥控器方向键在货架里挑商品 → 选对得星星 → 5 单后日结并解锁新货架。

## 运行

```bash
# 首次导入
~/Downloads/Godot.app/Contents/MacOS/Godot --headless --path . --import
# 直接玩
~/Downloads/Godot.app/Contents/MacOS/Godot --path . --resolution 1280x720
# 逻辑自检（无需显示器）
~/Downloads/Godot.app/Contents/MacOS/Godot --headless --path . -- --selftest
# 截图 / 自动演示
~/Downloads/Godot.app/Contents/MacOS/Godot --path . -- --shot=shop
~/Downloads/Godot.app/Contents/MacOS/Godot --path . -- --demo
```

## 操作

| 动作 | 遥控器 | 键盘 | 手柄 |
| --- | --- | --- | --- |
| 选择 | 方向键 | ←↑↓→ | 十字键 / 左摇杆 |
| 确认 | OK | Enter / Space | A |
| 返回 | 返回键 | Esc | B |
| 重播单词 | — | V | Y |

## 内容扩展

- 所有词汇、句子、货架、解锁门槛都在 `data/cafe_content.json`，改配置不用改代码。
- 语音由 `tools/gen_audio.py` 用系统 TTS 生成（`python3 tools/gen_audio.py`），换真人录音就覆盖 `assets/audio` 里的同名文件。

详细设计、验收清单与后续阶段见 [docs/方案.md](docs/方案.md)。
