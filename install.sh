#!/usr/bin/env bash
# terminal-fortune installer. Needs zsh at runtime and python3 at install time.
set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
INSTALL_DIR=$DATA_HOME/terminal-fortune
ZSHRC=${ZDOTDIR:-$HOME}/.zshrc

usage() {
  cat <<'EOF'
用法: ./install.sh [选项]

  --mute       关闭当前安装的 fortune（保留安装）
  --unmute     重新打开
  --no-color   关闭配色（保留安装）
  --color      恢复配色
  --mood <m>   只出该 mood：得意|摆烂|冲锋|冷静|诗词|悲；all 清除过滤
  --tone <t>   只出该 tone：comfort|roast；all 清除过滤
  --uninstall  卸载：移除 .zshrc 受管区块并删除运行时目录
  -h, --help   显示本帮助
EOF
}

MODE=install
MUTE_FLAG=''
COLOR_FLAG=''
MOOD_FLAG=''
TONE_FLAG=''

while (($#)); do
  case $1 in
    --uninstall) MODE=uninstall ;;
    --mute) MUTE_FLAG=on ;;
    --unmute) MUTE_FLAG=off ;;
    --no-color) COLOR_FLAG=off ;;
    --color) COLOR_FLAG=on ;;
    --mood)
      MOOD_FLAG=${2:-}
      case $MOOD_FLAG in
        得意|摆烂|冲锋|冷静|诗词|悲|all) ;;
        *) echo "install.sh: --mood 需要 得意|摆烂|冲锋|冷静|诗词|悲|all" >&2; exit 2 ;;
      esac
      shift
      ;;
    --tone)
      TONE_FLAG=${2:-}
      case $TONE_FLAG in
        comfort|roast|all) ;;
        *) echo "install.sh: --tone 需要 comfort|roast|all" >&2; exit 2 ;;
      esac
      shift
      ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: 未知选项: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

command -v python3 >/dev/null 2>&1 || {
  echo "install.sh: 需要 python3" >&2
  exit 1
}

STATE=$INSTALL_DIR/install-state.json

if [[ $MODE == uninstall ]]; then
  if [[ ! -d $INSTALL_DIR ]]; then
    echo "terminal-fortune 未安装（$INSTALL_DIR 不存在）"
    exit 0
  fi
  python3 - "$STATE" "$ZSHRC" "$INSTALL_DIR" <<'PY'
import json
import os
import shutil
import sys

state_path, default_zshrc, install_dir = sys.argv[1:4]
state = {}
if os.path.exists(state_path):
    try:
        with open(state_path, encoding="utf-8") as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}

zshrc = state.get("zshrc") or default_zshrc
begin = b"# >>> terminal-fortune >>>\n"
end = b"# <<< terminal-fortune <<<"

def read_bytes(path):
    with open(path, "rb") as f:
        return f.read()

def write_bytes(path, data):
    mode = None
    if os.path.exists(path):
        mode = os.stat(path).st_mode & 0o7777
    with open(path, "wb") as f:
        f.write(data)
    if mode is not None:
        os.chmod(path, mode)

removed = False
content = read_bytes(zshrc) if os.path.exists(zshrc) else b""
i = content.find(begin)
if i >= 0:
    j = content.find(end, i)
    if j < 0:
        sys.stderr.write("install.sh: .zshrc 里的 terminal-fortune 区块损坏，未改动该文件\n")
        sys.exit(1)
    j_end = content.find(b"\n", j)
    j_end = len(content) if j_end < 0 else j_end + 1
    prefix = content[:i]
    if state.get("separator_added") and prefix.endswith(b"\n"):
        prefix = prefix[:-1]
    content = prefix + content[j_end:]
    removed = True

backup = state.get("backup")
if state.get("created_file"):
    if content.strip():
        write_bytes(zshrc, content)
    elif os.path.exists(zshrc):
        os.remove(zshrc)
elif backup and os.path.exists(backup):
    original = read_bytes(backup)
    # Restore byte-for-byte when nothing else changed; keep user edits otherwise.
    write_bytes(zshrc, original if content == original else content)
else:
    write_bytes(zshrc, content)

shutil.rmtree(install_dir, ignore_errors=True)
print("已卸载 terminal-fortune" + ("，.zshrc 已复原" if removed else ""))
PY
  exit 0
fi

# --- install ---
mkdir -p "$INSTALL_DIR"
cp "$SCRIPT_DIR/fortune.zsh" "$INSTALL_DIR/fortune.zsh"
python3 - "$SCRIPT_DIR/fortunes.json" "$SCRIPT_DIR/data/poems.tsv" "$INSTALL_DIR/fortune-data.zsh" <<'PY'
import json
import os
import sys

src, poems_src, out = sys.argv[1:4]
with open(src, encoding="utf-8") as f:
    items = json.load(f)

if not isinstance(items, list) or not items:
    sys.exit("install.sh: fortunes.json 必须是非空数组")

MOODS = ("得意", "摆烂", "冲锋", "冷静")
DEFAULT_MOOD = {"comfort": "冷静", "roast": "摆烂"}

def zq(text):
    return '"' + (text.replace("\\", "\\\\").replace('"', '\\"')
                  .replace("$", "\\$").replace("`", "\\`")) + '"'

rows = []
present = {"comfort": set(), "roast": set()}
counts = {"comfort": {}, "roast": {}}
seen = set()
for idx, item in enumerate(items):
    if not isinstance(item, dict):
        sys.exit(f"install.sh: fortunes.json 第 {idx + 1} 条不是对象")
    text = item.get("text")
    tone = item.get("tone")
    weight = item.get("weight")
    mood = item.get("mood") or DEFAULT_MOOD.get(tone)
    if not isinstance(text, str) or not text.strip():
        sys.exit(f"install.sh: fortunes.json 第 {idx + 1} 条缺少 text")
    if tone not in present:
        sys.exit(f"install.sh: fortunes.json 第 {idx + 1} 条 tone 非法: {tone!r}")
    if mood not in MOODS:
        sys.exit(f"install.sh: fortunes.json 第 {idx + 1} 条 mood 非法: {mood!r}")
    if not isinstance(weight, int) or not 1 <= weight <= 5:
        sys.exit(f"install.sh: fortunes.json 第 {idx + 1} 条 weight 不在 1-5: {weight!r}")
    if text in seen:
        sys.exit(f"install.sh: fortunes.json 有重复句子: {text}")
    seen.add(text)
    rows.append((text, tone, weight, mood))
    present[tone].add(mood)
    counts[tone][mood] = counts[tone].get(mood, 0) + 1

poem_rows = []
seen_poems = set()
try:
    with open(poems_src, encoding="utf-8") as f:
        for lineno, raw in enumerate(f, 1):
            line = raw.rstrip("\n")
            if not line.strip() or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) != 3:
                sys.exit(f"install.sh: poems.tsv 第 {lineno} 行不是 3 列")
            text, source, sub = (part.strip() for part in parts)
            if not text or not source:
                sys.exit(f"install.sh: poems.tsv 第 {lineno} 行有空字段")
            if sub not in ("诗词", "悲"):
                sys.exit(f"install.sh: poems.tsv 第 {lineno} 行分类非法: {sub!r}")
            if text in seen_poems or text in seen:
                sys.exit(f"install.sh: poems.tsv 第 {lineno} 行句子重复: {text}")
            seen_poems.add(text)
            poem_rows.append((text, source, sub))
except OSError as exc:
    sys.exit(f"install.sh: 无法读取 poems.tsv: {exc}")
if not poem_rows:
    sys.exit("install.sh: poems.tsv 不能为空")

lines = ["# Generated by install.sh from fortunes.json and data/poems.tsv. Do not edit.", ""]
lines.append("typeset -ga _TF_TEXT=(")
lines.extend("  " + zq(text) for text, _, _, _ in rows)
lines.append(")")
lines.append("typeset -ga _TF_TONE_TAG=(")
lines.extend("  " + tone for _, tone, _, _ in rows)
lines.append(")")
lines.append("typeset -ga _TF_MOOD=(")
lines.extend("  " + zq(mood) for _, _, _, mood in rows)
lines.append(")")
lines.append("typeset -ga _TF_WEIGHT=(")
lines.extend(f"  {weight}" for _, _, weight, _ in rows)
lines.append(")")
for tone in ("comfort", "roast"):
    if not present[tone]:
        sys.exit(f"install.sh: {tone} 档为空")
    moods = [mood for mood in MOODS if mood in present[tone]]
    lines.append("typeset -ga _TF_%s_MOODS=( %s )"
                 % (tone.upper(), " ".join(zq(mood) for mood in moods)))
    lines.append("typeset -ga _TF_%s_MOOD_COUNTS=( %s )"
                 % (tone.upper(), " ".join(str(counts[tone][mood]) for mood in moods)))
lines.append("typeset -ga _TF_POEM_TEXT=(")
lines.extend("  " + zq(text) for text, _, _ in poem_rows)
lines.append(")")
lines.append("typeset -ga _TF_POEM_SOURCE=(")
lines.extend("  " + zq(source) for _, source, _ in poem_rows)
lines.append(")")
lines.append("typeset -ga _TF_POEM_MOOD=(")
lines.extend("  " + zq(sub) for _, _, sub in poem_rows)
lines.append(")")
lines.append("")

tmp = out + ".tmp"
with open(tmp, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines))
os.replace(tmp, out)
PY

case $MUTE_FLAG in
  on) : > "$INSTALL_DIR/muted" ;;
  off) rm -f "$INSTALL_DIR/muted" ;;
esac
case $COLOR_FLAG in
  off) : > "$INSTALL_DIR/nocolor" ;;
  on) rm -f "$INSTALL_DIR/nocolor" ;;
esac
case $MOOD_FLAG in
  '') ;;
  all) rm -f "$INSTALL_DIR"/mood-* ;;
  *) rm -f "$INSTALL_DIR"/mood-*; : > "$INSTALL_DIR/mood-$MOOD_FLAG" ;;
esac
case $TONE_FLAG in
  '') ;;
  all) rm -f "$INSTALL_DIR"/tone-* ;;
  *) rm -f "$INSTALL_DIR"/tone-*; : > "$INSTALL_DIR/tone-$TONE_FLAG" ;;
esac

python3 - "$STATE" "$ZSHRC" "$INSTALL_DIR/fortune.zsh" <<'PY'
import json
import os
import shutil
import sys

state_path, zshrc, runtime = sys.argv[1:4]
begin = b"# >>> terminal-fortune >>>\n"
end = b"# <<< terminal-fortune <<<"

def zsh_quote(text):
    return "'" + text.replace("'", "'\\''") + "'"

body = (
    "# managed by install.sh; remove with ./install.sh --uninstall\n"
    "[[ -r %s ]] && source %s\n" % (zsh_quote(runtime), zsh_quote(runtime))
)
block = begin + body.encode("utf-8") + end + b"\n"

state = {}
if os.path.exists(state_path):
    try:
        with open(state_path, encoding="utf-8") as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}

def read_bytes(path):
    with open(path, "rb") as f:
        return f.read()

def write_bytes(path, data):
    mode = os.stat(path).st_mode & 0o7777 if os.path.exists(path) else None
    with open(path, "wb") as f:
        f.write(data)
    if mode is not None:
        os.chmod(path, mode)

exists = os.path.exists(zshrc)
content = read_bytes(zshrc) if exists else b""

if not state:
    state = {"zshrc": zshrc, "created_file": not exists,
             "separator_added": False, "backup": None}
    if exists:
        backup = os.path.join(os.path.dirname(state_path), "zshrc.backup")
        shutil.copyfile(zshrc, backup)
        state["backup"] = backup

i = content.find(begin)
if i >= 0:
    j = content.find(end, i)
    if j < 0:
        sys.exit("install.sh: .zshrc 里的 terminal-fortune 区块损坏，未改动该文件")
    j_end = content.find(b"\n", j)
    j_end = len(content) if j_end < 0 else j_end + 1
    content = content[:i] + block + content[j_end:]
else:
    if content and not content.endswith(b"\n"):
        content += b"\n"
        state["separator_added"] = True
    content += block

write_bytes(zshrc, content)
state["zshrc"] = zshrc
tmp = state_path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(state, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.replace(tmp, state_path)
PY

echo "terminal-fortune 已安装"
echo "  运行时: $INSTALL_DIR"
echo "  .zshrc: $ZSHRC"
echo "  新开一个交互式 zsh 即可看到；./install.sh --mute 可关闭，./install.sh --uninstall 可卸载。"
