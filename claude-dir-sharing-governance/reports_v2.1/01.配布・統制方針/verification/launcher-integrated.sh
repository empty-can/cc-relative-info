#!/usr/bin/env bash
# 既存のランチャーの先頭に同期の部分を入れた形（launcher-integrated-example.ps1）を、状態を変えて PowerShell で通す
# （claude は起動しない）。
#
#   LSHELL=pwsh|powershell  LBOM=0|1  bash launcher-integrated.sh
#
#   LSHELL・LBOM は launcher-states.sh と同じ（5.1 は LBOM=1 で流す）。足場は $VERIF_ROOT/integrated-<LSHELL>-bom<LBOM>。
# 最初に U01 で、例の同期の部分（`. {` と `} @args …` の間）が launcher-example.ps1 の L4〜L77 とバイトで同じかを確かめる。
# 例から変えるのは 2 行だけ:
#   - $SharedUrl の行 → 足場の bare リポジトリ
#   - `& claude @argsArray @ClaudeArgs` → claude の代わりの python（足場の fake-claude.py）。受け取った引数と状態
#     （cwd・.claude のブランチ・部品を読み込んだか・custom.env の値）を stdout に「[claude]」で始めて出し、
#     終了コード VF_CLAUDE_RC（既定 0）で終わる
# 起動は stdout と stderr を分けて取り、stdout に「[claude]」で始まる行のほかが混ざるかを数える。
# 対照の形（例から作る）: B＝同期の部分を包まずに入れる／D＝同期の部分を別のファイル（sync-claude-dir.ps1）にして
#   dot-source する（印の確かめは無し）／S＝同期の部分を Set-StrictMode・$ErrorActionPreference='Stop' の後に置く。
# 共有リポ: main（.gitignore に settings.local.json・custom.env・option-settings.ps1、launcher\setup-environment.ps1 の代役）・
#   java/base・java/design・noignore（.gitignore に custom.env・option-settings.ps1 が無い）・noparts（launcher\ が無い）・
#   gone（U12 でリモートから消す）。部品の代役は、このスクリプトが書く ASCII だけのファイルで、本物は使わない。
# 場面ごとに「期待」と、確かめた項目ごとの「合う／違う」、最後に「判定」を出し、末尾の SUMMARY に数をまとめる。
set -u
. "$(dirname "$0")/lib.sh" || exit 1

LSHELL="${LSHELL:-pwsh}"; LBOM="${LBOM:-0}"
case "$LSHELL" in pwsh|powershell) ;; *) verif_die "LSHELL は pwsh か powershell" ;; esac
case "$LBOM" in 0|1) ;; *) verif_die "LBOM は 0 か 1" ;; esac
SH_EXE="$LSHELL"; [ "$LSHELL" = powershell ] && SH_EXE=powershell.exe

SRC="$VERIF_LIB_DIR/launcher-integrated-example.ps1"
ORIG="$VERIF_LIB_DIR/launcher-example.ps1"
[ -f "$SRC" ] || verif_die "統合の例が無い: $SRC"
[ -f "$ORIG" ] || verif_die "ランチャー例が無い: $ORIG"
command -v "$SH_EXE" >/dev/null || verif_die "$SH_EXE が無い"
command -v python >/dev/null || verif_die "python が無い"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1

NAME="integrated-$LSHELL-bom$LBOM"
verif_fresh_dir "$NAME"
W="$VERIF_ROOT/$NAME"
verif_cd "$W"
W_W="$(verif_winpath "$W")"

echo "######## launcher-integrated.sh $(date '+%Y-%m-%d %H:%M:%S %z') ／ $(git --version) ／ $SH_EXE $("$SH_EXE" -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' | tr -d '\r') ／ BOM=$LBOM ########"
echo "統合の例: $SRC（$(wc -l < "$SRC") 行）"
echo "実行ポリシー（この環境の PSExecutionPolicyPreference=${PSExecutionPolicyPreference:-なし}）: $("$SH_EXE" -NoProfile -Command 'Get-ExecutionPolicy' | tr -d '\r')"

# ---- 場面の数え方 ----
SC_ID=""; SC_BAD=0; N_SC=0; N_OK=0; BAD_IDS=""
end_scene() {
  [ -n "$SC_ID" ] || return 0
  N_SC=$((N_SC + 1))
  if [ "$SC_BAD" = 0 ]; then N_OK=$((N_OK + 1)); echo "  判定 $SC_ID: 合う"
  else BAD_IDS="$BAD_IDS $SC_ID"; echo "  判定 $SC_ID: 違う"; fi
  SC_ID=""
}
scene() { # $1=ID $2=見出し $3=期待
  end_scene; SC_ID="$1"; SC_BAD=0
  echo; echo "== $1 $2"; echo "  期待: $3"
}
chk() { # $1=確かめる項目 以降=条件のコマンド
  local d="$1"; shift
  if "$@"; then echo "    確認: $d → 合う"; else echo "    確認: $d → 違う"; SC_BAD=1; fi
}
eq() { [ "$1" = "$2" ]; }
ge() { [ "$1" -ge "$2" ]; }
has_out() { grep -qF -- "$1" "$W/out.n"; }
has_err() { grep -qF -- "$1" "$W/err.n"; }

# ---- U01: 同期の部分が launcher-example.ps1 の L4〜L77 とバイトで同じか ----
scene U01 "同期の部分が launcher-example.ps1 の L4〜L77 とバイトで同じか" "\`. {\` と \`} @args …\` の間の 74 行が、launcher-example.ps1 の L4〜L77 とバイトで同じ"
[ "$(grep -c '^\. {$' "$SRC")" = 1 ] || verif_die "\`. {\` の行がちょうど 1 行ではない"
[ "$(grep -c '^} @args 3>&1 6>&1 | ForEach-Object {$' "$SRC")" = 1 ] || verif_die "\`} @args …\` の行がちょうど 1 行ではない"
RS=$(( $(grep -n '^\. {$' "$SRC" | cut -d: -f1) + 1 ))
RE=$(( $(grep -n '^} @args 3>&1 6>&1 | ForEach-Object {$' "$SRC" | cut -d: -f1) - 1 ))
sed -n "${RS},${RE}p" "$SRC" > "$W/region.ps1"
sed -n '4,77p' "$ORIG" > "$W/orig-L4-L77.ps1"
echo "  統合の例の L${RS}〜L${RE}: $(wc -l < "$W/region.ps1") 行 ／ launcher-example.ps1 の L4〜L77: $(wc -l < "$W/orig-L4-L77.ps1") 行"
if cmp -s "$W/orig-L4-L77.ps1" "$W/region.ps1"; then echo "  cmp: バイトで同じ"
else echo "  cmp: 違う。diff:"; diff "$W/orig-L4-L77.ps1" "$W/region.ps1" | sed 's/^/    /'; fi
echo "  包む行（同期の部分のうち、L4〜L77 の外の行）:"
{ sed -n "$((RS - 2)),$((RS - 1))p" "$SRC"; echo "    …（L4〜L77）…"; sed -n "$((RE + 1)),$((RE + 8))p" "$SRC"; } | sed 's/^/    | /'
chk "74 行" eq "$(wc -l < "$W/region.ps1")" 74
chk "バイトで同じ" cmp -s "$W/orig-L4-L77.ps1" "$W/region.ps1"
end_scene

# ---- claude の代わり（fake-claude.py）と部品の代役（setup-environment.ps1） ----
cat > "$W/fake-claude.py" <<'EOF'
import os
import subprocess
import sys


def git(*a):
    try:
        r = subprocess.run(["git", "-C", ".claude", *a], capture_output=True, text=True, encoding="utf-8")
    except OSError:
        return "なし"
    return r.stdout.strip() if r.returncode == 0 else "なし"


args = sys.argv[1:]
print("[claude] 引数 " + str(len(args)) + " 個: " + " ".join("<" + a + ">" for a in args))
print("[claude] 状態: cwd=" + os.getcwd().replace("\\", "/") + " | .claude=" + git("rev-parse", "--abbrev-ref", "HEAD")
      + " | 先頭=" + git("log", "-1", "--format=%s") + " | setup=" + os.environ.get("VF_SETUP_LOADED", "-")
      + " | custom=" + os.environ.get("VF_CUSTOM", "-") + " |")
sys.exit(int(os.environ.get("VF_CLAUDE_RC", "0")))
EOF
cat > "$W/setup-stub.ps1" <<'EOF'
# Stand-in for .claude\launcher\setup-environment.ps1 (written by launcher-integrated.sh). Not the real one.
$env:VF_SETUP_LOADED = '1'
$CustomEnvStub = Join-Path $PSScriptRoot '..\custom.env'
if (Test-Path $CustomEnvStub) {
    foreach ($line in Get-Content -Encoding UTF8 $CustomEnvStub) {
        if ($line -match '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { Set-Item -Path ("Env:" + $Matches[1]) -Value $Matches[2] }
    }
}
Write-Warning 'stand-in setup-environment loaded'
EOF

# ---- 共有リポ（bare）とメンテナーのクローン ----
verif_fresh_dir "$NAME/shared.git"
git init -q --bare -b main "$W/shared.git" || verif_die "bare を作れない"
git clone -q "$W/shared.git" "$W/maint" 2>/dev/null || verif_die "maint を作れない"
(
  verif_enter_repo "$W/maint"
  printf 'settings.local.json\ncustom.env\noption-settings.ps1\n' > .gitignore; echo "main の CLAUDE.md" > CLAUDE.md
  mkdir rules launcher; echo a > rules/a.md; cp "$W/setup-stub.ps1" launcher/setup-environment.ps1
  git add -A && git commit -qm "main" && git push -q origin main || exit 1
  git switch -qc java/base && echo j > rules/java.md && git add -A && git commit -qm "java/base" || exit 1
  git switch -qc java/design && echo d > rules/design.md && git add -A && git commit -qm "java/design" || exit 1
  git switch -q main && git switch -qc noignore && printf 'settings.local.json\n' > .gitignore && git commit -qam "noignore" || exit 1
  git switch -q main && git switch -qc noparts && git rm -rq launcher && git commit -qm "noparts" || exit 1
  git switch -q main && git switch -qc gone && echo g > rules/g.md && git add -A && git commit -qm "gone" || exit 1
  git push -q origin java/base java/design noignore noparts gone || exit 1
) || verif_die "共有リポの準備に失敗"

# ---- 形を作る（P＝例そのもの・B・D・S。どれも例から機械的に作り、変えた行数を確かめる） ----
URL_LINE="\$SharedUrl = \"$W_W/shared.git\""
CLAUDE_LINE="& python -I -X utf8 '$W_W/fake-claude.py' @argsArray @ClaudeArgs"
D_LINE='. (Join-Path $PSScriptRoot '"'"'sync-claude-dir.ps1'"'"') @args 3>&1 6>&1 | ForEach-Object { if ($_ -is [System.Management.Automation.WarningRecord]) { [Console]::Error.WriteLine("警告: $($_.Message)") } else { [Console]::Error.WriteLine("$_") } }'
ndiff() { diff "$1" "$2" | grep -c '^[<>]'; }
awk -v u="$URL_LINE" -v cl="$CLAUDE_LINE" '
  /^\$SharedUrl = / {print u; next}
  $0=="& claude @argsArray @ClaudeArgs" {print cl; next}
  {print}' "$SRC" > "$W/launcher-P.ps1"
[ "$(ndiff "$SRC" "$W/launcher-P.ps1")" = 4 ] || verif_die "P: 差し替えが 2 行ではない"
awk 'k>0 {k--; next} $0==". {" {next} /^} @args 3>&1 6>&1 \| ForEach-Object \{$/ {k=6; next} {print}' "$W/launcher-P.ps1" > "$W/launcher-B.ps1"
[ "$(ndiff "$W/launcher-P.ps1" "$W/launcher-B.ps1")" = 8 ] || verif_die "B: 外した行が 8 行ではない"
sed -n "${RS},${RE}p" "$W/launcher-P.ps1" > "$W/sync-claude-dir.ps1"
awk -v rep="$D_LINE" '$0==". {" {print rep; s=1; next} s==1 && /^} @args 3>&1 6>&1 \| ForEach-Object \{$/ {s=2; k=6; next} s==1 {next} k>0 {k--; next} {print}' "$W/launcher-P.ps1" > "$W/launcher-D.ps1"
[ "$(grep -c '^\$SharedUrl = ' "$W/launcher-D.ps1")" = 0 ] && [ "$(grep -c '^\$SharedUrl = ' "$W/sync-claude-dir.ps1")" = 1 ] || verif_die "D: 同期の部分を分けられない"
awk -v a='Set-StrictMode -Version Latest' -v b="\$ErrorActionPreference = 'Stop'" '
  /^# ==== 同期の部分（ここから/ {print a; print b}
  $0==a || $0==b {next}
  {print}' "$W/launcher-P.ps1" > "$W/launcher-S.ps1"
[ "$(ndiff "$W/launcher-P.ps1" "$W/launcher-S.ps1")" = 4 ] || verif_die "S: 動かした行が 2 行ではない"
put() { # $1=元 $2=先（LBOM=1 なら先頭に BOM を足す）
  if [ "$LBOM" = 1 ]; then { printf '\357\273\277'; cat "$1"; } > "$2"; else cp "$1" "$2"; fi || verif_die "写せない: $2"
}
mk() { # $1=ケース名 [$2=形 P|B|D|S] → 作業リポとランチャーを作る
  local c="$W/cases/$1" v="${2:-P}"
  verif_fresh_dir "$NAME/cases/$1"
  ( verif_cd "$c"; git init -q -b main && printf '.claude/\n' > .gitignore ) || verif_die "作業リポを作れない: $1"
  put "$W/launcher-$v.ps1" "$c/start_claude_code.ps1"
  [ "$v" != D ] || put "$W/sync-claude-dir.ps1" "$c/sync-claude-dir.ps1"
}
clone_ok() { # $1=ケース名 [$2=形] → 作業リポを作り、.claude に共有リポを clone しておく（main）
  mk "$1" "${2:-P}"; git clone -q "$W/shared.git" "$W/cases/$1/.claude" 2>/dev/null || verif_die "clone できない: $1"
}
in_repo() { local d="$1"; shift; ( verif_enter_repo "$d"; git "$@" ) || verif_die "git $* に失敗: $d"; }
in_bare() { local d="$1"; shift; ( verif_enter_repo "$d" bare; git "$@" ) || verif_die "git $* に失敗: $d"; }
show_branch() { echo "    .claude のブランチ（後）: $(git -C "$W/cases/$1/.claude" rev-parse --abbrev-ref HEAD 2>/dev/null || echo なし)"; }
# 起動の後に、stdout（1|）と stderr（2|）を分けて出し、数を RC・OUT_N・OUT_OTHER・CL・SETUP・ARGS_LINE に入れる
show_run() {
  tr -d '\r' < "$W/out.txt" > "$W/out.n"; tr -d '\r' < "$W/err.txt" > "$W/err.n"
  sed 's/^/    1| /' "$W/out.n"; sed 's/^/    2| /' "$W/err.n"
  OUT_N=$(grep -c '' "$W/out.n"); OUT_OTHER=$(grep -vc '^\[claude\]' "$W/out.n")
  CL=$(grep -c '^\[claude\] 引数' "$W/out.n"); SETUP=$(grep -c 'stand-in setup-environment loaded' "$W/err.n")
  ARGS_LINE="$(grep '^\[claude\] 引数' "$W/out.n" | head -n 1)"
  echo "    → 終了コード $RC ／ stdout $OUT_N 行（[claude] のほか $OUT_OTHER 行）／ 部品の読み込み $SETUP 回 ／ claude の代わりの起動 $CL 回"
}
# & で呼ぶ（launcher-states.sh の run と同じ。終わり方は lib.sh の VERIF_PS_EXIT）
run_s() { # $1=ケース名 以降=ランチャーへの引数
  local c="$W/cases/$1"; shift
  echo "  \$ & start_claude_code.ps1 $*"
  "$SH_EXE" -NoProfile -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '$(verif_winpath "$c")/start_claude_code.ps1' $*; $VERIF_PS_EXIT" > "$W/out.txt" 2> "$W/err.txt"
  RC=$?; show_run
}
run_f() { # $1=ケース名 以降=引数（-File で呼ぶ）
  local c="$W/cases/$1"; shift
  echo "  \$ $SH_EXE -File start_claude_code.ps1 $*"
  "$SH_EXE" -NoProfile -File "$(verif_winpath "$c")/start_claude_code.ps1" "$@" > "$W/out.txt" 2> "$W/err.txt"
  RC=$?; show_run
}
run_c() { # $1=ケース名 $2=ランチャーを呼ぶ PowerShell の 1 行（caller.ps1 に書いて -File で呼ぶ）
  local c="$W/cases/$1"
  printf '\357\273\277[Console]::OutputEncoding=[Text.Encoding]::UTF8\n%s\n%s\n' "$2" "$VERIF_PS_EXIT" > "$c/caller.ps1"
  echo "  caller.ps1: $2"
  "$SH_EXE" -NoProfile -File "$(verif_winpath "$c")/caller.ps1" > "$W/out.txt" 2> "$W/err.txt"
  RC=$?; show_run
}
run_sub() { # $1=ケース名 → 作業リポのサブディレクトリ sub から ../start_claude_code.ps1 を呼ぶ
  local c="$W/cases/$1"; mkdir -p "$c/sub"
  echo "  （sub から）\$ & ../start_claude_code.ps1"
  ( verif_cd "$c/sub"; "$SH_EXE" -NoProfile -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & ../start_claude_code.ps1; $VERIF_PS_EXIT" > "$W/out.txt" 2> "$W/err.txt" )
  RC=$?; show_run
}
# 止まったときの共通の確かめ: 終了コード 1・stdout は空・部品を読まない・claude を起こさない
chk_stop() {
  chk "終了コード 1" eq "$RC" 1
  chk "stdout は空" eq "$OUT_N" 0
  chk "既存の処理は走らない（部品を読まない）" eq "$SETUP" 0
  chk "claude を起こさない" eq "$CL" 0
}
# 起動したときの共通の確かめ: 終了コード $1・stdout は [claude] の行だけ・部品を 1 回読む・claude を 1 回起こす
chk_run() {
  chk "終了コード $1" eq "$RC" "$1"
  chk "stdout は [claude] の行だけ" eq "$OUT_OTHER" 0
  chk "部品を読み込んだ" eq "$SETUP" 1
  chk "claude を 1 回起こした" eq "$CL" 1
}

echo; echo "形: P（例から 2 行差し替え）・B（P から包む 8 行を外す）・D（同期の部分 $((RE - RS + 1)) 行を sync-claude-dir.ps1 へ分け、1 行の dot-source に替える）・S（P の Set-StrictMode と \$ErrorActionPreference の 2 行を同期の部分の前へ動かす）"

# ======== 初回・stdout ========
scene U02 "初回（.claude 無し・-Branch 省略）" "clone → 部品の読み込み → 起動が 1 回で通る（0）。stdout は [claude] の行だけ。.claude は main"
mk u02; run_s u02
chk_run 0
chk "引数 0 個" eq "$ARGS_LINE" "[claude] 引数 0 個: "
chk ".claude は main" has_out ".claude=main |"
chk "clone の表示は stderr" has_err "Cloning into"

scene U03 "初回（-Branch java/design -c）" "clone して java/design で起動（0）。claude へは -c だけが渡る"
mk u03; run_s u03 -Branch java/design -c
chk_run 0
chk "引数は <-c>" eq "$ARGS_LINE" "[claude] 引数 1 個: <-c>"
chk ".claude は java/design" has_out ".claude=java/design |"

scene U04 "java/design で作業中に -Branch 省略（切替と reset の出力が出る）" "main へ切り替えて起動（0）。「切り替えました」と git の HEAD is now at は stderr に出て、stdout は [claude] の行だけ"
clone_ok u04; in_repo "$W/cases/u04/.claude" switch -q java/design; run_s u04
chk_run 0
chk "「切り替えました」は stderr" has_err "切り替えました: java/design → main"
chk "HEAD is now at は stderr" has_err "HEAD is now at"
chk ".claude は main" has_out ".claude=main |"

scene U05 "対照 B（同期の部分を包まずに入れる）・U04 と同じ状態" "起動する（0）が、stdout に「切り替えました」（Write-Host）と HEAD is now at（git の stdout）が混ざる"
clone_ok u05 B; in_repo "$W/cases/u05/.claude" switch -q java/design; run_s u05
chk "終了コード 0" eq "$RC" 0
chk "stdout に「切り替えました」が混ざる" has_out "切り替えました: java/design → main"
chk "stdout に HEAD is now at が混ざる" has_out "HEAD is now at"

# ======== 引数 ========
scene U06 "引数（A1〜A5 と同じ形・'--'。既存のクローン）" "どれも起動（0）し、-Branch とその値だけが抜かれて、残りがそのまま渡る。stdout は [claude] の行だけ"
clone_ok u06
run_s u06 -c
chk_run 0; chk "<-c>" eq "$ARGS_LINE" "[claude] 引数 1 個: <-c>"
run_s u06 --resume abc
chk_run 0; chk "<--resume> <abc>" eq "$ARGS_LINE" "[claude] 引数 2 個: <--resume> <abc>"
run_s u06 -Branch java/design -p "'a b'"
chk_run 0; chk "<-p> <a b>" eq "$ARGS_LINE" "[claude] 引数 2 個: <-p> <a b>"; chk ".claude は java/design" has_out ".claude=java/design |"
run_s u06 -w x -d --model sonnet
chk_run 0; chk "<-w> <x> <-d> <--model> <sonnet>" eq "$ARGS_LINE" "[claude] 引数 5 個: <-w> <x> <-d> <--model> <sonnet>"
run_s u06 --model sonnet -Branch java/base -c
chk_run 0; chk "<--model> <sonnet> <-c>" eq "$ARGS_LINE" "[claude] 引数 3 個: <--model> <sonnet> <-c>"; chk ".claude は java/base" has_out ".claude=java/base |"
run_s u06 -p q "'--'" x
chk_run 0; chk "<-p> <q> <--> <x>" eq "$ARGS_LINE" "[claude] 引数 4 個: <-p> <q> <--> <x>"

scene U07 "-File で呼ぶ（A6 と同じ形）" "java/design で起動（0）し、<-c> <--resume> <abc> が渡る"
clone_ok u07; run_f u07 -Branch java/design -c --resume abc
chk_run 0
chk "<-c> <--resume> <abc>" eq "$ARGS_LINE" "[claude] 引数 3 個: <-c> <--resume> <abc>"
chk ".claude は java/design" has_out ".claude=java/design |"

scene U08 "二重引用符を含む値と空の値（N13 と同じ形。caller.ps1 から呼ぶ）" "起動（0）。pwsh は 4 個（<-p> <say \"hi\" now> <--x> <>）。5.1 は二重引用符が消え、空の引数が落ちて 3 個（N13 と同じ）"
clone_ok u08; run_c u08 "& \"\$PSScriptRoot\\start_claude_code.ps1\" -p 'say \"hi\" now' --x ''"
chk_run 0
if [ "$LSHELL" = pwsh ]; then chk "4 個" eq "$ARGS_LINE" '[claude] 引数 4 個: <-p> <say "hi" now> <--x> <>'
else chk "3 個（N13 と同じ落ち方）" eq "$ARGS_LINE" '[claude] 引数 3 個: <-p> <say hi now> <--x>'; fi

# ======== 同期の部分が止まるとき（既存の処理は 1 行も走らない） ========
scene U09 "非空で git でない .claude（C6 と同じ）" "「共有リポのクローンではありません」で止まる（1）。stdout は空、部品を読まず、claude を起こさない"
mk u09; mkdir -p "$W/cases/u09/.claude/rules"; echo old > "$W/cases/u09/.claude/rules/old.md"; run_s u09
chk_stop; chk "中断の文" has_err "共有リポのクローンではありません"

scene U10 "追跡ファイルを編集した（C7 と同じ）" "「ローカル変更があります」で止まる（1）。既存の処理は走らない"
clone_ok u10; echo x >> "$W/cases/u10/.claude/CLAUDE.md"; run_s u10
chk_stop; chk "中断の文" has_err "ローカル変更があります"

scene U11 "既存のクローンで存在しないブランチ（C11 と同じ）" "切替に失敗して止まる（1）。既存の処理は走らない"
clone_ok u11; run_s u11 -Branch no/such
chk_stop; chk "中断の文" has_err "への切替に失敗しました"; show_branch u11

scene U12 "リモートで消されたブランチ（C14 と同じ。reset の失敗）" "reset --hard に失敗して止まる（1）。既存の処理は走らない"
clone_ok u12; in_repo "$W/cases/u12/.claude" switch -q gone; in_bare "$W/shared.git" branch -D gone >/dev/null; run_s u12 -Branch gone
chk_stop; chk "中断の文" has_err "reset --hard に失敗しました"

scene U13 "初回・存在しないブランチ（C3 と同じ。clone の失敗）" "clone に失敗して止まる（1）。.claude は作られない。既存の処理は走らない"
mk u13; run_s u13 -Branch no/such
chk_stop; chk "中断の文" has_err "clone に失敗しました"; chk ".claude は無い" test ! -e "$W/cases/u13/.claude"

# ======== 終了コード・fetch の失敗 ========
scene U14 "claude の終了コード（代わりの python が 3・0・5 で終わる）" "ランチャーの終了コードが 3・0・5（-File）になる"
clone_ok u14
VF_CLAUDE_RC=3 run_s u14 -c; chk_run 3
VF_CLAUDE_RC=0 run_s u14 -c; chk_run 0
VF_CLAUDE_RC=5 run_f u14 -c; chk_run 5

scene U15 "fetch の失敗・手元にあるブランチ（C12a と同じ）" "「警告: fetch に失敗しました」を stderr に出し、手元の内容で java/base を起動（0）。stdout は [claude] の行だけ"
clone_ok u15; in_repo "$W/cases/u15/.claude" remote set-url origin "$W_W/broken.git"; run_s u15 -Branch java/base
chk_run 0
chk "警告は stderr" has_err "警告: fetch に失敗しました"
chk ".claude は java/base" has_out ".claude=java/base |"

# ======== 個人のファイル（custom.env・option-settings.ps1 は入れ子クローンの中の未追跡のファイルになる） ========
scene U16 "custom.env・option-settings.ps1 を置いた。共有リポの .gitignore にある" "止まらずに起動（0・0）。2 つのファイルは残り、custom.env の値と option-settings の起動オプションが届く。プロンプトだけのときは -- が補われる"
clone_ok u16
printf 'VF_CUSTOM=from-custom-env\n' > "$W/cases/u16/.claude/custom.env"
printf '%s\n' "\$Opts['--model'] = 'sonnet'" > "$W/cases/u16/.claude/option-settings.ps1"
run_s u16 -Branch java/design
chk_run 0
chk "<--model> <sonnet>" eq "$ARGS_LINE" "[claude] 引数 2 個: <--model> <sonnet>"
chk "custom.env の値が届く" has_out "custom=from-custom-env |"
chk ".claude は java/design" has_out ".claude=java/design |"
run_s u16 "'hello world'"
chk_run 0
chk "-- が補われる" eq "$ARGS_LINE" "[claude] 引数 4 個: <--model> <sonnet> <--> <hello world>"
chk "custom.env は残る" test -f "$W/cases/u16/.claude/custom.env"
chk "option-settings.ps1 は残る" test -f "$W/cases/u16/.claude/option-settings.ps1"

scene U17 "同じファイルを置いた。共有リポの .gitignore に無い（ブランチ noignore）" "「ローカル変更があります」と ?? custom.env・?? option-settings.ps1 で止まる（1）。ファイルは残る"
clone_ok u17; in_repo "$W/cases/u17/.claude" switch -q noignore
printf 'VF_CUSTOM=from-custom-env\n' > "$W/cases/u17/.claude/custom.env"
printf '%s\n' "\$Opts['--model'] = 'sonnet'" > "$W/cases/u17/.claude/option-settings.ps1"
run_s u17 -Branch noignore
chk_stop
chk "?? custom.env" has_err "?? custom.env"
chk "?? option-settings.ps1" has_err "?? option-settings.ps1"
chk "custom.env は残る" test -f "$W/cases/u17/.claude/custom.env"

# ======== 部品が無い・サブディレクトリ ========
scene U18 "部品（launcher\\）が無いブランチ（noparts）" "同期は通る（「切り替えました」）が、部品が無いので止まる（1）。claude を起こさない"
clone_ok u18; run_s u18 -Branch noparts
chk "終了コード 1" eq "$RC" 1
chk "stdout は空" eq "$OUT_N" 0
chk "claude を起こさない" eq "$CL" 0
chk "同期は通った" has_err "切り替えました: main → noparts"
chk "部品が無い文" has_err "setup-environment.ps1 が見つかりません"

scene U19 "作業リポのサブディレクトリから起動（C18 と同じ）" "ルートへ移って起動（0）。claude の cwd は作業リポのルート"
clone_ok u19; run_sub u19
chk_run 0
chk "cwd は作業リポのルート" has_out "cwd=$(verif_winpath "$W/cases/u19") |"

scene U22 "コミットの件名が日本語（-File で呼ぶ。OutputEncoding を設定しない）" "起動（0）。stdout は [claude] の行だけ。stderr の HEAD is now at の行の件名が化けるかは参考（同期の部分の git の stdout は、パイプラインを通るので PowerShell が文字を読み直す）"
( verif_enter_repo "$W/maint"; git switch -q main && echo "追記" >> CLAUDE.md && git commit -qam "main 日本語の件名" && git push -q origin main ) || verif_die "日本語の件名を push できない"
clone_ok u22; run_f u22
chk_run 0
echo "    参考: stderr の HEAD is now at の行: $(grep 'HEAD is now at' "$W/err.n" | head -n 1) ／ 件名がそのまま出たか: $(has_err 'main 日本語の件名' && echo そのまま || echo 化けた・無い)"
echo "    参考: stdout の 先頭= の件名: $(has_out '先頭=main 日本語の件名 |' && echo そのまま || echo 化けた・無い)"

# ======== 対照: 別のファイルにした形・Set-StrictMode の後に置いた形 ========
scene U20 "対照 D（同期の部分を別のファイルにして dot-source。印の確かめなし）・U10 と同じ状態" "同期の部分は「ローカル変更があります」を出すが、中の exit 1 は別のファイルだけを終え、既存の処理が続いて claude を起こす（0）"
clone_ok u20 D; echo x >> "$W/cases/u20/.claude/CLAUDE.md"; run_s u20
chk "中断の文は出る" has_err "ローカル変更があります"
chk "それでも部品を読み込む" eq "$SETUP" 1
chk "それでも claude を起こす" eq "$CL" 1
chk "終了コード 0" eq "$RC" 0

scene U21 "形 S（同期の部分を Set-StrictMode・\$ErrorActionPreference='Stop' の後に置く）で U02・U04・U15・U11・U10 と同じ状態" "P と同じ: 0・0・0（警告）・1・1。stdout は [claude] の行だけか空"
mk u21a S; run_s u21a
chk_run 0
clone_ok u21b S; in_repo "$W/cases/u21b/.claude" switch -q java/design; run_s u21b
chk_run 0; chk "「切り替えました」は stderr" has_err "切り替えました: java/design → main"
clone_ok u21c S; in_repo "$W/cases/u21c/.claude" remote set-url origin "$W_W/broken.git"; run_s u21c -Branch java/base
chk_run 0; chk "警告は stderr" has_err "警告: fetch に失敗しました"
clone_ok u21d S; run_s u21d -Branch no/such
chk_stop; chk "中断の文" has_err "への切替に失敗しました"
clone_ok u21e S; echo x >> "$W/cases/u21e/.claude/CLAUDE.md"; run_s u21e
chk_stop; chk "中断の文" has_err "ローカル変更があります"
end_scene

echo; echo "== SUMMARY 集計"
echo "  場面 $N_SC ・合う $N_OK ・違う: ${BAD_IDS:- なし}"
echo; echo "######## 終了 ########"
