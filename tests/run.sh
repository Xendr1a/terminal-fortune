#!/usr/bin/env bash
# End-to-end tests. Never touches the real ~/.zshrc: every HOME is a temp dir.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/terminal-fortune-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

pass=0
ok() { pass=$((pass + 1)); printf 'ok %02d - %s\n' "$pass" "$*"; }
fail() { printf 'not ok - %s\n' "$*" >&2; exit 1; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

export HOME=$TMP/home
mkdir -p "$HOME"
unset ZDOTDIR XDG_DATA_HOME NO_COLOR TERMINAL_FORTUNE TERMINAL_FORTUNE_COMFORT SSH_TTY SSH_CONNECTION
export TERM=${TERM:-xterm-256color}

FORTUNES=$ROOT/fortunes.json
ZSHRC=$HOME/.zshrc
DATA_DIR=$HOME/.local/share/terminal-fortune

install_tf() {
  ( cd "$ROOT" && ./install.sh "$@" ) >"$TMP/last.log" 2>&1 || {
    cat "$TMP/last.log" >&2
    fail "install.sh $*"
  }
}
zsh_i() { HOME=$HOME TERM=$TERM zsh -i -c 'exit' </dev/null 2>&1; }
zsh_di() { HOME=$HOME TERM=$TERM zsh -d -i -c 'exit' </dev/null 2>&1; }
count_fortunes() {
  python3 -c '
import json, re, sys
texts = {item["text"] for item in json.load(open(sys.argv[1], encoding="utf-8"))}
n = 0
for raw in sys.stdin:
    line = re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", raw).rstrip("\r\n")
    n += line in texts
print(n)
' "$FORTUNES"
}
pty_run() { # $1: extra env assignments
  script -qec "env HOME=$HOME TERM=$TERM $1 zsh -d -i -c exit" /dev/null
}

# --- content contract ---
python3 - "$FORTUNES" <<'PY' || fail "fortunes.json 内容契约"
import json
import sys

items = json.load(open(sys.argv[1], encoding="utf-8"))
assert isinstance(items, list) and len(items) == 60, f"条数 {len(items)}"
assert sum(i["tone"] == "comfort" for i in items) == 30
assert sum(i["tone"] == "roast" for i in items) == 30
assert all(i["tone"] in ("comfort", "roast") for i in items)
assert all(isinstance(i["weight"], int) and 1 <= i["weight"] <= 5 for i in items)
texts = [i["text"] for i in items]
assert len(set(texts)) == 60, "有重复句子"
assert all(t.strip() for t in texts)
PY
ok "fortunes.json: 60 条，comfort/roast 各 30，weight 1-5，无重复"

# --- install over an existing .zshrc without trailing newline ---
printf 'export TF_SENTINEL=1\nalias ll="ls -l"' >"$ZSHRC" # deliberately no trailing \n
cp "$ZSHRC" "$TMP/zshrc.orig"
orig_sum=$(sha "$ZSHRC")

install_tf
ok "install.sh 首次安装成功"
grep -q '^# >>> terminal-fortune >>>$' "$ZSHRC" || fail "缺少受管区块起始标记"
grep -q '^# <<< terminal-fortune <<<$' "$ZSHRC" || fail "缺少受管区块结束标记"
[[ -f $DATA_DIR/fortune.zsh && -f $DATA_DIR/fortune-data.zsh ]] || fail "运行时文件缺失"
ok ".zshrc 受管区块与运行时文件就位"

# --- interactive startup: exactly one fortune ---
out=$(zsh_i)
[[ -n $out ]] || fail "zsh -i 没有输出"
[[ $(printf '%s\n' "$out" | count_fortunes) -eq 1 ]] || fail "zsh -i 输出的 fortune 不是恰好一句: $out"
ok "zsh -i 启动有输出，且恰好一句 fortune"

out=$(zsh_di)
[[ -n $out ]] || fail "zsh -d -i 没有输出"
[[ $(printf '%s\n' "$out" | grep -c .) -eq 1 ]] || fail "zsh -d -i 输出不止一行: $out"
[[ $(printf '%s\n' "$out" | count_fortunes) -eq 1 ]] || fail "zsh -d -i 输出的不是 fortune: $out"
ok "zsh -d -i 输出恰好一行"

if printf '%s' "$out" | grep -q $'\x1b'; then
  fail "非 tty 输出不应带颜色"
fi
ok "非 tty（重定向）时无色"

# --- tone colour on a real pty ---
pty_out=$(pty_run "")
printf '%s' "$pty_out" | python3 -c '
import json, re, sys

items = {i["text"]: i["tone"] for i in json.load(open(sys.argv[1], encoding="utf-8"))}
palette = {"comfort": {"32", "36"}, "roast": {"33", "35"}}
seen = 0
for raw in sys.stdin:
    line = raw.rstrip("\r\n")
    if not line:
        continue
    text = re.sub(r"\x1b\[[0-9;]*m", "", line).strip()
    if text not in items:
        sys.exit(f"未知输出: {text!r}")
    codes = [c for c in re.findall(r"\x1b\[(\d+)m", line) if c != "0"]
    if not codes:
        sys.exit(f"文本未上色: {line!r}")
    if any(c not in palette[items[text]] for c in codes):
        sys.exit(f"配色与 tone 不符: {items[text]} {codes}")
    seen += 1
assert seen == 1, f"pty 输出行数 {seen}"
print("color-ok")
' "$FORTUNES" >/dev/null || fail "pty 配色校验失败"
ok "pty 下按 tone 上色（comfort 青/绿，roast 黄/紫）"

# --- NO_COLOR and --no-color ---
pty_out=$(pty_run "NO_COLOR=1")
printf '%s' "$pty_out" | grep -q $'\x1b\[' && fail "NO_COLOR=1 仍有颜色"
ok "NO_COLOR=1 关闭颜色"

install_tf --no-color
pty_out=$(pty_run "")
printf '%s' "$pty_out" | grep -q $'\x1b\[' && fail "--no-color 后仍有颜色"
ok "--no-color 关闭颜色"

install_tf --color
pty_out=$(pty_run "")
printf '%s' "$pty_out" | grep -q $'\x1b\[' || fail "--color 后没有颜色"
ok "--color 恢复颜色"

# --- mute / env off ---
install_tf --mute
[[ -z $(zsh_i) ]] || fail "--mute 后 zsh -i 仍有输出"
[[ -z $(zsh_di) ]] || fail "--mute 后 zsh -d -i 仍有输出"
ok "--mute 后无输出"
install_tf --unmute
[[ -n $(zsh_i) ]] || fail "--unmute 后没有输出"
ok "--unmute 恢复输出"

out=$(HOME=$HOME TERMINAL_FORTUNE=off zsh -d -i -c exit </dev/null 2>&1) || true
[[ -z $out ]] || fail "TERMINAL_FORTUNE=off 仍有输出"
ok "TERMINAL_FORTUNE=off 无输出"

# --- non-interactive / ssh batch ---
out=$(HOME=$HOME zsh -d -c 'source "$HOME/.zshrc"; print -r -- MARKER' 2>&1)
[[ $out == MARKER ]] || fail "非交互 shell 输出了多余内容: $out"
ok "非交互 shell 无输出（[[ -o interactive ]] 为假）"

out=$(HOME=$HOME SSH_CONNECTION='10.0.0.1 22 10.0.0.2 2222' SSH_TTY=/dev/pts/99 \
  zsh -d -c 'source "$HOME/.zshrc"; print -r -- BATCH' 2>&1)
[[ $out == BATCH ]] || fail "ssh 批处理场景输出了多余内容: $out"
ok "ssh 批处理场景无输出"

# --- idempotency ---
before=$(sha "$ZSHRC")
install_tf
after=$(sha "$ZSHRC")
[[ $before == $after ]] || fail "重复安装改变了 .zshrc"
[[ $(grep -c '^# >>> terminal-fortune >>>$' "$ZSHRC") -eq 1 ]] || fail "区块被重复插入"
[[ $(grep -c '^# <<< terminal-fortune <<<$' "$ZSHRC") -eq 1 ]] || fail "结束标记重复"
ok "install.sh 幂等（重复安装不改 .zshrc、不重复区块）"

# --- uninstall restores exactly ---
install_tf --uninstall
[[ ! -e $DATA_DIR ]] || fail "卸载后运行时目录仍存在"
cmp -s "$ZSHRC" "$TMP/zshrc.orig" || fail "卸载后 .zshrc 与原始内容不一致"
[[ $(sha "$ZSHRC") == "$orig_sum" ]] || fail "卸载后 .zshrc 哈希不一致"
ok "卸载后 .zshrc 逐字节复原，运行时目录删除"

# --- sampling distribution (2000 picks, one zsh process) ---
install_tf
HOME=$HOME zsh -d -c '
  source "$HOME/.local/share/terminal-fortune/fortune.zsh" || exit 1
  RANDOM=424242
  integer i
  for (( i = 0; i < 2000; i++ )); do
    _terminal_fortune_pick || exit 1
    print -r -- "$_TF_TONE"$'"'"'\t'"'"'"$REPLY"
  done
' >"$TMP/samples.tsv" || fail "采样失败"

python3 - "$FORTUNES" "$TMP/samples.tsv" <<'PY' || fail "2000 次采样分布不符合 70/30 ±5% 或权重未生效"
import json
import sys
from collections import Counter, defaultdict

items = json.load(open(sys.argv[1], encoding="utf-8"))
by_text = {i["text"]: i for i in items}
lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
assert len(lines) == 2000, f"样本数 {len(lines)}"

tones = Counter()
weights = defaultdict(Counter)
for line in lines:
    tone, text = line.split("\t", 1)
    assert text in by_text, f"未知句子: {text!r}"
    assert by_text[text]["tone"] == tone, f"tone 与数据不符: {tone} {text!r}"
    tones[tone] += 1
    weights[tone][by_text[text]["weight"]] += 1

comfort = tones["comfort"]
pct = comfort * 100 / len(lines)
assert 65 <= pct <= 75, f"comfort 占比 {pct:.1f}%（应为 70 ± 5）"
assert tones["roast"] == 2000 - comfort
for tone in ("comfort", "roast"):
    assert weights[tone][5] >= 2 * weights[tone][1], (
        f"{tone} 权重未生效: w1={weights[tone][1]} w5={weights[tone][5]}"
    )
print(
    f"2000 次: comfort {comfort} ({pct:.1f}%) / roast {tones['roast']}; "
    f"weight5:weight1 comfort {weights['comfort'][5]}:{weights['comfort'][1]}, "
    f"roast {weights['roast'][5]}:{weights['roast'][1]}"
)
PY
ok "2000 次采样 comfort/roast ≈ 70/30，weight 高频句更常出现"

# --- uninstall again, still exact ---
install_tf --uninstall
cmp -s "$ZSHRC" "$TMP/zshrc.orig" || fail "二次安装/卸载后 .zshrc 未复原"
ok "二次安装 + 卸载后仍逐字节复原"

# --- .zshrc absent before install ---
export HOME=$TMP/home2
mkdir -p "$HOME"
install_tf
[[ -f $HOME/.zshrc ]] || fail "新建 .zshrc 失败"
[[ -n $(zsh_i) ]] || fail "无 .zshrc 场景安装后无输出"
install_tf --uninstall
[[ ! -e $HOME/.zshrc ]] || fail "卸载后未恢复为『无 .zshrc』状态"
[[ ! -e $HOME/.local/share/terminal-fortune ]] || fail "卸载后目录残留"
ok "原本没有 .zshrc 时，卸载后文件恢复为不存在"

export HOME=$TMP/home
printf '\n全部通过: %d 项\n' "$pass"
