# terminal-fortune 🎲

每次开 shell 随机一句安慰/嘲讽，配色随心情。

## 装法

```sh
git clone https://github.com/Xendr1a/terminal-fortune.git && cd terminal-fortune && ./install.sh
```

需要 zsh；`python3` 只在安装时用（把 `fortunes.json` 生成纯 zsh 数组）。运行时是纯 zsh，启动不 fork 任何进程。

## 用法

tone 决定安慰/嘲讽（默认 70% comfort / 30% roast），mood 决定颜色与档内权重（得意、摆烂、冲锋、冷静四档），两套维度并存。

```sh
./install.sh --mute          # 保留安装，静音（--unmute 恢复）
./install.sh --no-color      # 关配色（--color 恢复）
./install.sh --mood 得意     # 只出该情绪；--mood all 清除
./install.sh --mood 诗词     # 只出古诗词
./install.sh --mood 悲       # 只出悲凉诗词
./install.sh --tone roast    # 只出该 tone；--tone all 清除
```

`悲` = 亡国之音/离愁别恨，不掺鸡汤和解嘲。

临时覆盖：`TERMINAL_FORTUNE=off zsh`、`NO_COLOR=1 zsh`、`TERMINAL_FORTUNE_MOOD=摆烂 zsh`、`TERMINAL_FORTUNE_TONE=comfort zsh`。想改句子或配色：编辑 `fortunes.json` 后重跑 `./install.sh`。

## 卸载

```sh
./install.sh --uninstall
```

移除 `.zshrc` 受管区块，删除 `~/.local/share/terminal-fortune/` 全部运行时文件，`.zshrc` 逐字节复原。

## 行为边界

- 采样顺序：先按 tone 70/30 选档 → 档内按条目数 × mood 权重挑情绪 → 该情绪内按每条 `weight`（1–5）挑句子；tone 维度的频率不受影响。
- 非交互 shell 和 `ssh host command` 这类批处理场景不会输出。
- 动的文件只有：`.zshrc` 一个受管区块（重复安装不重复插入）和 `~/.local/share/terminal-fortune/`（`fortune.zsh`、`fortune-data.zsh`、静音/无色/过滤标记）；安装时把原 `.zshrc` 备份进该目录。
- 内容共 60 条（comfort 30 / roast 30），每条带 `tone`、`mood`、`weight`。
- 验收：`./tests/run.sh`，临时 `HOME` 里安装、启动、静音、过滤、卸载，并抽查 tone 70/30 与 mood 权重分布。

## License

MIT

> English: [README.md](README.md)
