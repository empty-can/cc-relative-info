#!/usr/bin/env bash
# 本紙 §5-6 のランチャー最小例を、状態を変えて pwsh で通す（claude は起動しない）。
#
#   bash launcher-states.sh [ランチャー例の出どころ]
#
# 出どころの既定は同じディレクトリの launcher-example.ps1。本紙（.md）を渡すと、
# 「# start_claude_code.ps1（Windows 版・最小例）」で始まる powershell のコードブロックを抜き出して使う。
# 出どころから変えるのは 2 行だけ:
#   - $SharedUrl の行 → 足場の bare リポジトリ
#   - 末尾の `claude @ClaudeArgs` → 状態の表示と、claude の代わりに引数を 1 個ずつ表示する python
# 共有リポは main（.gitignore に settings.local.json）・java/base・java/design。
set -u
. "$(dirname "$0")/lib.sh" || exit 1

SRC="${1:-$VERIF_LIB_DIR/launcher-example.ps1}"
[ -f "$SRC" ] || verif_die "ランチャー例が無い: $SRC"
command -v pwsh >/dev/null || verif_die "pwsh が無い"
command -v python >/dev/null || verif_die "python が無い"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1

verif_fresh_dir launcher
W="$VERIF_ROOT/launcher"
verif_cd "$W"
W_W="$(verif_winpath "$W")"

echo "######## launcher-states.sh $(date '+%Y-%m-%d %H:%M:%S %z') ／ $(git --version) ／ pwsh $(pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()') ########"
echo "出どころ: $SRC"

# ---- ランチャー例を取り出す ----
case "$SRC" in
  *.md)
    awk 'BEGIN{s=0} s==0 && /^```powershell$/ {s=1; next}
         s==1 { if ($0=="# start_claude_code.ps1（Windows 版・最小例）") {s=2; print; next} else {s=0; next} }
         s==2 && /^```$/ {exit} s==2 {print}' "$SRC" > "$W/launcher-original.ps1" ;;
  *) cp "$SRC" "$W/launcher-original.ps1" || verif_die "写せない" ;;
esac
[ "$(grep -c '^\$SharedUrl = ' "$W/launcher-original.ps1")" = 1 ] || verif_die "\$SharedUrl の行がちょうど 1 行ではない"
[ "$(grep -c '^claude @ClaudeArgs$' "$W/launcher-original.ps1")" = 1 ] || verif_die "claude @ClaudeArgs の行がちょうど 1 行ではない"
echo "ランチャー例: $(wc -l < "$W/launcher-original.ps1") 行"

# ---- 共有リポ（bare）とメンテナーのクローン ----
verif_fresh_dir launcher/shared.git
git init -q --bare -b main "$W/shared.git" || verif_die "bare を作れない"
git clone -q "$W/shared.git" "$W/maint" 2>/dev/null || verif_die "maint を作れない"
(
  verif_enter_repo "$W/maint"
  printf 'settings.local.json\n' > .gitignore; echo "main の CLAUDE.md" > CLAUDE.md; mkdir rules; echo a > rules/a.md
  git add -A && git commit -qm "main" && git push -q origin main || exit 1
  git switch -qc java/base && echo j > rules/java.md && git add -A && git commit -qm "java/base" || exit 1
  git switch -qc java/design && echo d > rules/design.md && git add -A && git commit -qm "java/design" || exit 1
  git push -q origin java/base java/design || exit 1
) || verif_die "共有リポの準備に失敗"

# ---- 置き換える 2 行 ----
URL_LINE="\$SharedUrl = \"$W_W/shared.git\""
IFS= read -r CLAUDE_LINE <<'EOF'
Write-Output ("[起動] cwd=" + (Get-Location).Path + " / .claude のブランチ=" + (git -C $ClaudeDir rev-parse --abbrev-ref HEAD) + " / 先頭=" + (git -C $ClaudeDir log --oneline -1)); python -I -X utf8 -c "import sys; print('[claude の引数] ' + str(len(sys.argv) - 1) + ' 個: ' + ' '.join('<' + a + '>' for a in sys.argv[1:]))" @ClaudeArgs
EOF

mk() { # $1=ケース名 [$2=URL] → 作業リポとランチャーを作る
  local c="$W/cases/$1" url="${2:-$W_W/shared.git}"
  verif_fresh_dir "launcher/cases/$1"
  ( verif_cd "$c"; git init -q -b main && printf '.claude/\n' > .gitignore ) || verif_die "作業リポを作れない: $1"
  awk -v u="\$SharedUrl = \"$url\"" -v cl="$CLAUDE_LINE" '
    /^\$SharedUrl = / {print u; next}
    $0=="claude @ClaudeArgs" {print cl; next}
    {print}' "$W/launcher-original.ps1" > "$c/start_claude_code.ps1"
  # 変わったのが 2 行だけであることを確かめる
  [ "$(diff "$W/launcher-original.ps1" "$c/start_claude_code.ps1" | grep -c '^[<>]')" = 4 ] || verif_die "差し替えが 2 行ではない: $1"
}
run() { # $1=ケース名 以降=ランチャーへの引数（pwsh の & で呼ぶ）
  local c="$W/cases/$1"; shift
  echo "  \$ & start_claude_code.ps1 $*"
  pwsh -NoProfile -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '$(verif_winpath "$c")/start_claude_code.ps1' $*; exit \$LASTEXITCODE" 2>&1 | sed 's/^/    | /'
  echo "    → 終了コード ${PIPESTATUS[0]}"
}
run_file() { # $1=ケース名 以降=引数（pwsh -File で呼ぶ）
  local c="$W/cases/$1"; shift
  echo "  \$ pwsh -File start_claude_code.ps1 $*"
  pwsh -NoProfile -File "$(verif_winpath "$c")/start_claude_code.ps1" "$@" 2>&1 | sed 's/^/    | /'
  echo "    → 終了コード ${PIPESTATUS[0]}"
}
clone_ok() { # $1=ケース名 → 作業リポを作り、.claude に共有リポを clone しておく（main）
  mk "$1"; git clone -q "$W/shared.git" "$W/cases/$1/.claude" 2>/dev/null || verif_die "clone できない: $1"
}
in_repo() { # $1=リポジトリ 以降=git の引数（書き込み系はこれを通す）
  local d="$1"; shift
  ( verif_enter_repo "$d"; git "$@" ) || verif_die "git $* に失敗: $d"
}
in_bare() { local d="$1"; shift; ( verif_enter_repo "$d" bare; git "$@" ) || verif_die "git $* に失敗: $d"; }
show_branch() { echo "    .claude のブランチ（後）: $(git -C "$W/cases/$1/.claude" rev-parse --abbrev-ref HEAD 2>/dev/null || echo なし)"; }

echo; echo "== C1 初回（.claude 無し・-Branch 省略）"; mk c1; run c1
echo; echo "== C2 初回（-Branch java/design）"; mk c2; run c2 -Branch java/design
echo; echo "== C3 初回（存在しないブランチ）"; mk c3; run c3 -Branch no/such; echo "    .claude: $( [ -e "$W/cases/c3/.claude" ] && echo ある || echo 無い )"
echo; echo "== C4 初回（URL が壊れている）"; mk c4 "$W_W/nonexistent.git"; run c4
echo; echo "== C5 空の .claude がある"; mk c5; mkdir "$W/cases/c5/.claude"; run c5
echo; echo "== C6 非空で git でない .claude がある（移行前の資産）"; mk c6; mkdir -p "$W/cases/c6/.claude/rules"; echo old > "$W/cases/c6/.claude/rules/old.md"; echo '{"p":1}' > "$W/cases/c6/.claude/settings.local.json"; run c6
echo "    .claude の中身（後）: $(cd "$W/cases/c6/.claude" || exit 1; find . -type f | sort | tr '\n' ' ')"
echo; echo "== C7 追跡ファイルを 2 つ編集した"; clone_ok c7; echo x >> "$W/cases/c7/.claude/CLAUDE.md"; echo x >> "$W/cases/c7/.claude/rules/a.md"; run c7
echo; echo "== C8 未追跡ファイルがある"; clone_ok c8; echo memo > "$W/cases/c8/.claude/memo.md"; run c8; echo "    memo.md（後）: $( [ -f "$W/cases/c8/.claude/memo.md" ] && echo 残っている || echo 無い )"
echo; echo "== C9 ignore 済みの settings.local.json だけがある"; clone_ok c9; echo '{"p":1}' > "$W/cases/c9/.claude/settings.local.json"; run c9; echo "    settings.local.json（後）: $(cat "$W/cases/c9/.claude/settings.local.json" 2>/dev/null || echo 消えた)"
echo; echo "== C10 java/design で作業していたメンバーが -Branch を省略"; clone_ok c10; in_repo "$W/cases/c10/.claude" switch -q java/design; run c10; show_branch c10
echo; echo "== C11 既存クローンで存在しないブランチ"; clone_ok c11; in_repo "$W/cases/c11/.claude" switch -q java/design; run c11 -Branch no/such; show_branch c11; echo "    rules（後）: [$(ls "$W/cases/c11/.claude/rules" | tr '\n' ' ')]"
echo; echo "== C12a fetch 失敗（remote URL を壊す）・手元にあるブランチ"; clone_ok c12a; in_repo "$W/cases/c12a/.claude" remote set-url origin "$W_W/broken.git"; run c12a -Branch java/base
echo; echo "== C12b fetch 失敗・一度も取っていないブランチ（clone 後に作られた）"; clone_ok c12b
( verif_enter_repo "$W/maint"; git switch -qc python/base main && echo p > rules/py.md && git add -A && git commit -qm py && git push -q origin python/base ) || verif_die "python/base を作れない"
in_repo "$W/cases/c12b/.claude" remote set-url origin "$W_W/broken.git"; run c12b -Branch python/base
echo; echo "== C13 メンテナーが rebase して force-push した後"; clone_ok c13; in_repo "$W/cases/c13/.claude" switch -q java/design
( verif_enter_repo "$W/maint"
  git switch -q main && echo "main 追記" >> CLAUDE.md && git commit -qam "main 追記" && git push -q origin main || exit 1
  git switch -q java/design && git -c rebase.updateRefs=true rebase -q main || exit 1
  git push -q --force-with-lease=java/base --force-with-lease=java/design origin java/base java/design ) || verif_die "rebase と push に失敗"
run c13 -Branch java/design; echo "    main 追記が届いたか: $(grep -c 'main 追記' "$W/cases/c13/.claude/CLAUDE.md") 件"
echo; echo "== C14 リモートでブランチが消された（ローカルには残っている）"; clone_ok c14; in_repo "$W/cases/c14/.claude" switch -q python/base
in_bare "$W/shared.git" branch -D python/base >/dev/null; run c14 -Branch python/base
echo; echo "== C15 大文字小文字違い（-Branch Java/Design）"; clone_ok c15; run c15 -Branch Java/Design; git -C "$W/cases/c15/.claude" branch --format='    ローカルブランチ: %(refname:short)'
echo; echo "== C16 detached HEAD のクローン"; clone_ok c16; in_repo "$W/cases/c16/.claude" switch -q --detach HEAD; run c16
echo; echo "== C17 Claude Code が .claude/ の下に書いたファイル（agent-memory を模擬）"; clone_ok c17; mkdir -p "$W/cases/c17/.claude/agent-memory/reviewer"; echo m > "$W/cases/c17/.claude/agent-memory/reviewer/MEMORY.md"; run c17
echo; echo "== C18 サブディレクトリから起動"; clone_ok c18; mkdir -p "$W/cases/c18/sub"
( verif_cd "$W/cases/c18/sub"
  pwsh -NoProfile -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & ../start_claude_code.ps1; exit \$LASTEXITCODE" 2>&1 | sed 's/^/    | /'
  echo "    → 終了コード ${PIPESTATUS[0]}" )

echo; echo "== A1 引数を渡す: -c（既存クローン・main）"; clone_ok a1; run a1 -c
echo; echo "== A2 引数を渡す: --resume abc（-Branch なし。java/design で作業中）"; clone_ok a2; in_repo "$W/cases/a2/.claude" switch -q java/design; run a2 --resume abc; show_branch a2
echo; echo "== A3 引数を渡す: -Branch java/design -p 'a b'"; clone_ok a3; run a3 -Branch java/design -p "'a b'"; show_branch a3
echo; echo "== A4 引数を渡す: -w x -d --model sonnet"; clone_ok a4; run a4 -w x -d --model sonnet
echo; echo "== A5 引数を渡す: 引数の途中に -Branch（--model sonnet -Branch java/base -c）"; clone_ok a5; run a5 --model sonnet -Branch java/base -c; show_branch a5
echo; echo "== A6 pwsh -File で呼ぶ: -Branch java/design -c --resume abc"; clone_ok a6; run_file a6 -Branch java/design -c --resume abc
echo; echo "== A7 初回（.claude 無し）で -Branch java/base -c"; mk a7; run a7 -Branch java/base -c
