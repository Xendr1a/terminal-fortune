# terminal-fortune

> 中文说明：[README.zh-CN.md](README.zh-CN.md)

Prints one random line of comfort or sarcasm every time a shell starts. Colour follows the mood.

## Install

```sh
git clone https://github.com/Xendr1a/terminal-fortune.git && cd terminal-fortune && ./install.sh
```

Needs zsh. `python3` is used once at install time to compile `fortunes.json` into a plain zsh array. At runtime it is pure zsh and forks nothing.

## Usage

```sh
./install.sh --mute          # keep the install, silence it
./install.sh --unmute        # back on
./install.sh --no-color      # plain text (--color restores)
./install.sh --mood 得意     # one mood only; --mood all clears
./install.sh --mood 诗词     # all poems only
./install.sh --mood 悲       # poems of grief only
./install.sh --tone roast    # comfort|roast only; --tone all clears
```

`悲` = the voice of a fallen state and parting grief, with no comfort and no sarcasm.

Override for a single shell:

```sh
TERMINAL_FORTUNE=off zsh
NO_COLOR=1 zsh
TERMINAL_FORTUNE_MOOD=摆烂 zsh
TERMINAL_FORTUNE_TONE=comfort zsh
```

## How it works

Picks one line from the compiled array and prints it with `print` — no subprocess. Selection runs in three layers: tone first (70% comfort / 30% roast), then mood by weight (each mood carries one ANSI 256 colour), then the line by its own `weight`. An explicit `mood` in `fortunes.json` wins; otherwise comfort and roast fall back to their default moods.

## Uninstall

```sh
./install.sh --uninstall
```

Removes the managed block from `.zshrc` and deletes the runtime directory (`~/.local/share/terminal-fortune`), so the compiled fortune array goes with it.

## Known limits

- Silent in non-interactive shells and in `ssh host command` style invocations.
- Mood narrows which tones are available: some moods only carry comfort lines and others only roast. With both set and compatible, your explicit tone wins; with both set and conflicting, nothing is printed at all.
