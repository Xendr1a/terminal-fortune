# terminal-fortune 🎲

每次开 shell 随机一句安慰/嘲讽，配色随心情。

> 给 seriousness 一点不 seriousness。

## 安装

```sh
git clone https://github.com/Xendr1a/terminal-fortune.git && cd terminal-fortune && ./install.sh
```

需要 zsh；`python3` 只在安装时用（把 `fortunes.json` 生成纯 zsh 数组）。
运行时是纯 zsh，启动不 fork 任何进程。

## 关掉 / 过滤

```sh
./install.sh --mute          # 保留安装，静音
./install.sh --unmute        # 恢复
./install.sh --no-color      # 关配色（--color 恢复）
./install.sh --mood 得意     # 只出该情绪；--mood all 清除
./install.sh --tone roast    # 只出该 tone；--tone all 清除
./install.sh --uninstall     # 卸载并删除运行时
```

临时覆盖：`TERMINAL_FORTUNE=off zsh`、`NO_COLOR=1 zsh`、
`TERMINAL_FORTUNE_MOOD=摆烂 zsh`、`TERMINAL_FORTUNE_TONE=comfort zsh`。
非交互 shell 和 `ssh host command` 这类批处理场景不会输出。

## 情绪与配色

tone 决定安慰/嘲讽：默认 70% comfort / 30% roast。
mood 决定颜色与档内权重，两套维度并存：

| mood | 采样权重 | ANSI 256 | 颜色 |
|---|---|---|---|
| 得意 | 2 | `198` | 品红/洋红 `#ff0087` |
| 摆烂 | 2 | `109` | 蓝灰 `#87afaf` |
| 冲锋 | 1 | `202` | 橙红 `#ff5f00` |
| 冷静 | 2 | `44` | 青 `#00d7d7` |

抽样顺序：先按 tone 70/30 选档 → 档内按 `条目数 × mood 权重` 挑情绪 → 该情绪内按每条 `weight` 挑句子。
`fortunes.json` 里的 `mood` 优先；没写时默认 comfort→冷静、roast→摆烂。
每条句子仍保留原 `weight`（1-5），tone 维度的频率不变。

## 动了哪些文件

- `~/.zshrc`：追加一个 `# >>> terminal-fortune >>>` 受管区块（重复安装不重复插入）
- `~/.local/share/terminal-fortune/`：`fortune.zsh`、`fortune-data.zsh`、静音/无色/`mood-*`/`tone-*` 标记
- 安装时把原 `.zshrc` 备份到该目录；`--uninstall` 移除区块并逐字节复原

想改配色或句子：编辑 `fortunes.json` 后重跑 `./install.sh`。

## 内容

60 条（comfort 30 / roast 30），每条带 `tone`、`mood`、`weight`（1-5）。

## 测试

```sh
./tests/run.sh
```

临时 HOME 里安装、启动、静音、过滤、卸载，并抽查 tone 70/30 与 mood 权重分布。

## License

MIT
