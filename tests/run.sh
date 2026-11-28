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
unset ZDOTDIR XDG_DATA_HOME NO_COLOR TERMINAL_FORTUNE TERMINAL_FORTUNE_COMFORT \
  TERMINAL_FORTUNE_MOOD TERMINAL_FORTUNE_TONE SSH_TTY SSH_CONNECTION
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
sample_picks() { # $1: count, $2: RANDOM seed -> tone|mood|text
  HOME=$HOME zsh -d -c '
    source "$HOME/.local/share/terminal-fortune/fortune.zsh" || exit 1
    RANDOM='"$2"'
    integer i
    for (( i = 0; i < '"$1"'; i++ )); do
      _terminal_fortune_pick || exit 1
      print -r -- "$_TF_TONE|$_TF_MOOD_RESULT|$REPLY"
    done
  '
}

# --- content contract ---
python3 - "$FORTUNES" <<'PY' || fail "fortunes.json 内容契约"
import json
import sys

items = json.load(open(sys.argv[1], encoding="utf-8"))
MOODS = {"得意", "摆烂", "冲锋", "冷静"}
assert isinstance(items, list) and len(items) == 60, f"条数 {len(items)}"
assert sum(i["tone"] == "comfort" for i in items) == 30
assert sum(i["tone"] == "roast" for i in items) == 30
assert all(i["tone"] in ("comfort", "roast") for i in items)
assert all(i.get("mood") in MOODS for i in items), "mood 缺失或非法"
assert {i["mood"] for i in items} == MOODS, "四种 mood 未全部覆盖"
assert all(isinstance(i["weight"], int) and 1 <= i["weight"] <= 5 for i in items)
texts = [i["text"] for i in items]
assert len(set(texts)) == 60, "有重复句子"
assert all(t.strip() for t in texts)
from collections import Counter
counts = Counter(i["mood"] for i in items)
print("mood counts: " + ", ".join(f"{m}{counts[m]}" for m in ("冷静", "摆烂", "得意", "冲锋")))
PY
ok "fortunes.json: 60 条，comfort/roast 各 30，mood 四类全覆盖，weight 1-5，无重复"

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

# --- per-mood ANSI 256 colour on a real pty ---
for mood in 得意 摆烂 冲锋 冷静; do
  install_tf --mood "$mood"
  pty_out=$(pty_run "")
  printf '%s' "$pty_out" | python3 -c '
import json, re, sys

mood = sys.argv[2]
palette = {"得意": "198", "摆烂": "109", "冲锋": "202", "冷静": "44"}
items = {i["text"]: i["mood"] for i in json.load(open(sys.argv[1], encoding="utf-8"))}
seen = 0
for raw in sys.stdin:
    line = raw.rstrip("\r\n")
    if not line:
        continue
    text = re.sub(r"\x1b\[[0-9;]*m", "", line).strip()
    codes = re.findall(r"\x1b\[38;5;(\d+)m", line)
    if text not in items:
        sys.exit(f"未知输出: {text!r}")
    if items[text] != mood:
        sys.exit(f"输出 mood 不符: 期望 {mood}，实际 {items[text]}")
    if codes != [palette[mood]]:
        sys.exit(f"ANSI 256 码不符: 期望 {palette[mood]}，实际 {codes}")
    seen += 1
assert seen == 1, f"pty 输出行数 {seen}"
print("color-ok")
' "$FORTUNES" "$mood" >/dev/null || fail "mood $mood 的 pty 配色校验失败"
done
install_tf --mood all
ok "pty 下每种 mood 的 ANSI 256 码与配色表一致（198/109/202/44）"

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

# --- --mood / --tone filters ---
for mood in 得意 摆烂 冲锋 冷静; do
  install_tf --mood "$mood"
  sample_picks 100 2026 >"$TMP/filter-$mood.tsv" || fail "mood $mood 采样失败"
  python3 - "$FORTUNES" "$TMP/filter-$mood.tsv" "$mood" <<'PY' || fail "--mood $mood 过滤失败"
import json
import sys

want = sys.argv[3]
items = {i["text"]: i for i in json.load(open(sys.argv[1], encoding="utf-8"))}
lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
assert len(lines) == 100, f"样本数 {len(lines)}"
for line in lines:
    tone, mood, text = line.split("|", 2)
    assert mood == want, f"输出了 {mood}，期望 {want}"
    assert items[text]["mood"] == want, f"句子 mood 不符: {text!r}"
PY
done
ok "--mood 过滤：四种 mood 各自只出本类（各 100 次）"

install_tf --mood all --tone roast
sample_picks 100 3030 >"$TMP/tone-filter.tsv" || fail "--tone roast 采样失败"
python3 - "$FORTUNES" "$TMP/tone-filter.tsv" <<'PY' || fail "--tone roast 过滤失败"
import json
import sys

items = {i["text"]: i for i in json.load(open(sys.argv[1], encoding="utf-8"))}
lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
assert len(lines) == 100, f"样本数 {len(lines)}"
for line in lines:
    tone, mood, text = line.split("|", 2)
    assert tone == "roast", f"输出了 {tone}，期望 roast"
    assert items[text]["tone"] == "roast"
    assert items[text]["mood"] == mood
PY
install_tf --mood all --tone all
ok "--tone 过滤：只出 roast（100 次）"

# --- tone 70/30 + existing per-line weight (2000 picks) ---
sample_picks 2000 424242 >"$TMP/samples.tsv" || fail "采样失败"

python3 - "$FORTUNES" "$TMP/samples.tsv" <<'PY' || fail "2000 次采样分布不符合 70/30 ±5%"
import json
import sys
from collections import Counter

items = json.load(open(sys.argv[1], encoding="utf-8"))
by_text = {i["text"]: i for i in items}
lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
assert len(lines) == 2000, f"样本数 {len(lines)}"

tones = Counter()
for line in lines:
    tone, mood, text = line.split("|", 2)
    assert text in by_text, f"未知句子: {text!r}"
    assert by_text[text]["tone"] == tone, f"tone 与数据不符: {tone} {text!r}"
    assert by_text[text]["mood"] == mood, f"mood 与数据不符: {mood} {text!r}"
    tones[tone] += 1

comfort = tones["comfort"]
pct = comfort * 100 / len(lines)
assert 65 <= pct <= 75, f"comfort 占比 {pct:.1f}%（应为 70 ± 5）"
assert tones["roast"] == 2000 - comfort
print(f"2000 次: comfort {comfort} ({pct:.1f}%) / roast {tones['roast']}")
PY
ok "2000 次采样 comfort/roast ≈ 70/30"

# --- tone-dimension per-line weight unchanged (fixed tone+mood) ---
install_tf --tone comfort --mood 冷静
sample_picks 500 999 >"$TMP/weight-samples.tsv" || fail "weight 采样失败"
python3 - "$FORTUNES" "$TMP/weight-samples.tsv" <<'PY' || fail "tone 维度 weight 未生效"
import json
import sys
from collections import Counter

items = {i["text"]: i for i in json.load(open(sys.argv[1], encoding="utf-8"))}
lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
assert len(lines) == 500, f"样本数 {len(lines)}"
weights = Counter(items[line.split("|", 2)[2]]["weight"] for line in lines)
assert weights[5] >= 2.5 * weights[1], (
    f"w5 出现 {weights[5]} 次，w1 出现 {weights[1]} 次，未体现 weight"
)
print(f"500 次 comfort+冷静: weight 分布 {dict(sorted(weights.items()))}")
PY
install_tf --mood all --tone all
ok "tone 维度每条 weight 仍生效（固定 comfort+冷静，w5 明显多于 w1）"

# --- mood weight distribution, 1000 picks ---
sample_picks 1000 777777 >"$TMP/mood-samples.tsv" || fail "mood 采样失败"
python3 - "$FORTUNES" "$TMP/mood-samples.tsv" <<'PY' || fail "1000 次 mood 分布偏离预期超过 5 个百分点"
import json
import sys
from collections import Counter

MOOD_WEIGHT = {"得意": 2, "摆烂": 2, "冲锋": 1, "冷静": 2}
items = json.load(open(sys.argv[1], encoding="utf-8"))
by_text = {i["text"]: i for i in items}
entry_counts = Counter((i["tone"], i["mood"]) for i in items)
present = {
    tone: {i["mood"] for i in items if i["tone"] == tone}
    for tone in ("comfort", "roast")
}
mass = {
    tone: {m: entry_counts[(tone, m)] * MOOD_WEIGHT[m] for m in present[tone]}
    for tone in present
}
denom = {tone: sum(mass[tone].values()) for tone in present}
expected = {
    m: 0.7 * mass["comfort"].get(m, 0) / denom["comfort"]
    + 0.3 * mass["roast"].get(m, 0) / denom["roast"]
    for m in MOOD_WEIGHT
}

lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
assert len(lines) == 1000, f"样本数 {len(lines)}"
counts = Counter()
for line in lines:
    tone, mood, text = line.split("|", 2)
    assert by_text[text]["mood"] == mood, f"句子 mood 不符: {text!r}"
    assert by_text[text]["tone"] == tone, f"句子 tone 不符: {text!r}"
    counts[mood] += 1

for mood, exp in expected.items():
    share = counts[mood] / len(lines)
    assert counts[mood] > 0, f"{mood} 一次都没出现"
    assert abs(share - exp) <= 0.05, (
        f"{mood} 占比 {share:.1%}，预期 {exp:.1%}，偏差超过 5pp"
    )
print(
    "1000 次 mood: "
    + " / ".join(f"{m} {counts[m]} ({counts[m] / 10:.1f}%, 预期 {expected[m]:.1%})"
                 for m in MOOD_WEIGHT)
)
PY
ok "1000 次 mood 权重抽样偏离预期 < 5 个百分点（得意2/摆烂2/冲锋1/冷静2）"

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

# --- missing mood falls back to comfort→冷静 / roast→摆烂 ---
mkdir -p "$TMP/default-src"
cp "$ROOT/install.sh" "$ROOT/fortune.zsh" "$TMP/default-src/"
python3 - "$FORTUNES" "$TMP/default-src/fortunes.json" <<'PY'
import json
import sys

items = json.load(open(sys.argv[1], encoding="utf-8"))
for item in items:
    item.pop("mood", None)
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(items, f, ensure_ascii=False, indent=2)
    f.write("\n")
PY
export HOME=$TMP/home3
mkdir -p "$HOME"
( cd "$TMP/default-src" && bash install.sh ) >"$TMP/default.log" 2>&1 || {
  cat "$TMP/default.log" >&2
  fail "无 mood 字段时安装失败"
}
sample_picks 200 555 >"$TMP/default-samples.tsv" || fail "默认 mood 采样失败"
python3 - "$FORTUNES" "$TMP/default-samples.tsv" <<'PY' || fail "默认 mood 映射不符"
import json
import sys

items = {i["text"]: i for i in json.load(open(sys.argv[1], encoding="utf-8"))}
expected = {"comfort": "冷静", "roast": "摆烂"}
tones = set()
for line in open(sys.argv[2], encoding="utf-8").read().splitlines():
    tone, mood, text = line.split("|", 2)
    assert items[text]["tone"] == tone
    assert mood == expected[tone], f"{tone} 的默认 mood 是 {mood}，应为 {expected[tone]}"
    tones.add(tone)
assert tones == {"comfort", "roast"}, f"只采到 {tones}"
PY
( cd "$TMP/default-src" && HOME=$HOME bash install.sh --uninstall ) >/dev/null 2>&1
ok "JSON 缺 mood 时默认 comfort→冷静、roast→摆烂"

export HOME=$TMP/home
printf '\n全部通过: %d 项\n' "$pass"
