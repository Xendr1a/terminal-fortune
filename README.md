# terminal-fortune 🎲

每次开 shell 随机一句安慰/嘲讽，配色随心情。

> 给 seriousness 一点不 seriousness。

## 安装

```sh
git clone https://github.com/Xendr1a/terminal-fortune.git && cd terminal-fortune && ./install.sh
```

需要 zsh；`python3` 只在安装时用（把 `fortunes.json` 生成纯 zsh 数组）。
运行时是纯 zsh，启动不 fork 任何进程。

## 关掉

```sh
./install.sh --mute        # 保留安装，静音
./install.sh --unmute      # 恢复
./install.sh --no-color    # 关配色（--color 恢复）
./install.sh --uninstall   # 卸载并删除运行时
```

临时关闭：`TERMINAL_FORTUNE=off zsh`；临时无色：`NO_COLOR=1 zsh`。
非交互 shell 和 `ssh host command` 这类批处理场景不会输出。

## 动了哪些文件

- `~/.zshrc`：追加一个 `# >>> terminal-fortune >>>` 受管区块（重复安装不重复插入）
- `~/.local/share/terminal-fortune/`：`fortune.zsh`、`fortune-data.zsh`、静音/无色标记
- 安装时把原 `.zshrc` 备份到该目录；`--uninstall` 移除区块并逐字节复原

想改配色或句子：编辑 `fortunes.json` 后重跑 `./install.sh`。

## 内容

60 条（comfort 30 / roast 30），默认 70% 安慰、30% 嘲讽，档内按 `weight`（1-5）加权。
`weight` 越高越常出现。

## 测试

```sh
./tests/run.sh
```

临时 HOME 里安装、启动、静音、卸载，并抽查 2000 次采样的 70/30 分布。

## License

MIT
