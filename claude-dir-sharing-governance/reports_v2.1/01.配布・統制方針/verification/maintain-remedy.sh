#!/usr/bin/env bash
# §5-4・§5-7・§7-2 の定常手順（maintain-steady.sh）が止まる場面で、本紙に書いた対処をしてからもう一度実行し、通るかを見る。
# あわせて、① の「origin にあって BRANCHES に無いブランチ」の検査を、PR のブランチの形（squash・rebase マージ・開いている PR など）で通す。
# claude は起動しない。各場面は自分の足場（$VERIF_ROOT/rm-<場面>）を maintain-setup.sh で作る（毎回作り直す）。
#   bash maintain-remedy.sh [場面...]   （既定は全部。場面の名前は下の ALL）
# 手順のスクリプトは、置き換える行（REPO・URL）以外は変えずに使う（diff の行数で確かめる）。
# メンテナーが「BRANCHES・PAIRS・② に足す」「BRANCHES を直す」を行った形は、写しのファイルを書き換えて作り、変えた行を diff で表示する。
# r-path だけは pwsh を使う（表示された clone のコマンドを PowerShell に貼る場面）。
set -uo pipefail
source "$(dirname "$0")/lib.sh" || exit 1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1
S="$(cd "$(dirname "$0")" && pwd)" || verif_die "スクリプトの場所へ移れません"

# ---- 足場と手順のスクリプトの用意（maintain-scenes.sh と同じ形） ----
prep() { bash "$S/maintain-setup.sh" "$1" > /dev/null 2>&1 || verif_die "足場を作れない: $1"; }
inst() { # inst <手順のスクリプト> <クローン> <出力するファイル>: REPO・URL の 2 行だけを差し替える
  local src="$S/$1" repo="$2" out="$3" url rw
  [ -d "$repo/.git" ] || verif_die "クローンが無い: $repo"
  verif_under_root "$repo" || verif_die "VERIF_ROOT の外: $repo"
  url="$(git -C "$repo" remote get-url origin)" || verif_die "origin が無い: $repo"
  rw="$(verif_winpath "$repo")"
  awk -v r="$rw" -v u="$url" '
    $0=="REPO='"'"'<メンテナーのクローンのパス>'"'"'" {print "REPO='"'"'" r "'"'"'"; next}
    $0=="URL='"'"'<共有リポの URL>'"'"'"           {print "URL='"'"'" u "'"'"'"; next}
    {print}' "$src" > "$out"
  [ "$(diff "$src" "$out" | grep -c '^[<>]')" = 4 ] || verif_die "差し替えの行数が合わない: $1"
}
# edit <写し> <BRANCHES に足す名前（空白区切り）> <PAIRS に足す組（"親 子" を | 区切り）> <② の後に足す行（\n 区切り）>
edit() {
  local f="$1" addb="$2" addp="$3" add2="$4" tmp="$1.tmp" pq="" p
  local IFS_OLD="$IFS"; IFS='|'; for p in $addp; do pq="$pq \"$p\""; done; IFS="$IFS_OLD"
  awk -v ab="$addb" -v ap="$pq" -v a2="$add2" '
    /^BRANCHES=\(/ && ab!="" { sub(/\)/, " " ab ")"); print; next }
    /^       "main python\/base" "python\/base python\/coding"\)/ && ap!="" { sub(/\)/, ap ")"); print; next }
    /^# ③ 取り残しが無いことを検査する/ && a2!="" { n=split(a2, L, "\n"); for (i=1;i<=n;i++) print L[i]; print ""; print; next }
    {print}' "$f" > "$tmp" && mv "$tmp" "$f" || verif_die "edit に失敗"
}
runf() { # runf <見出し> <実行するファイル> <入力（\n 区切り。EOF なら空の stdin）> [引数]
  local label="$1" f="$2" input="$3" rc; shift 3
  echo "  \$ bash $(basename "$f") $*  （stdin: $( [ "$input" = EOF ] && echo '/dev/null' || printf '%q' "$input")）"
  if [ "$input" = EOF ]; then
    bash "$f" "$@" < /dev/null 2>&1 | grep -v '^Rebasing' | tr -d '\033' | sed 's/^/    | /'; rc=${PIPESTATUS[0]}
  else
    printf '%b' "$input" | bash "$f" "$@" 2>&1 | grep -v '^Rebasing' | tr -d '\033' | sed 's/^/    | /'; rc=${PIPESTATUS[1]}
  fi
  echo "  #### [$label] 終了コード $rc"
  LAST_RC=$rc
}
runp() { # runp <見出し> <足場> <クローン名> <スクリプト> <入力> [引数]
  local label="$1" w="$VERIF_ROOT/$2" who="$3" scr="$4" input="$5"; shift 5
  local f="$w/run-$(basename "$scr" .sh).sh"
  inst "$scr" "$w/$who" "$f"
  runf "$label" "$f" "$input" "$@"
}
ostate() {
  local w="$VERIF_ROOT/$1" b
  for b in $(git -C "$w/shared.git" for-each-ref --format='%(refname:short)' refs/heads/); do
    printf '    origin %-14s %s  main を含む: %s\n' "$b" "$(git -C "$w/shared.git" rev-parse --short "$b")" \
      "$(git -C "$w/shared.git" merge-base --is-ancestor main "$b" && echo YES || echo NO)"
  done
}
xdo() { # $1=足場 $2=クローン名 以降=bash のコード（別のクローンで。無ければ clone する）
  local w="$VERIF_ROOT/$1" c="$2"; shift 2
  ( verif_cd "$w"; [ -d "$w/$c" ] || git clone -q shared.git "$c" 2>/dev/null || exit 1
    verif_enter_repo "$w/$c"; eval "$*" ) || verif_die "xdo に失敗: $1/$c: $*"
}
mdo() { # $1=足場 $2=クローン名 以降=bash のコード（メンテナーのクローンで）
  local w="$VERIF_ROOT/$1" c="$2"; shift 2
  ( verif_enter_repo "$w/$c"; eval "$*" ) || verif_die "mdo に失敗: $1/$c: $*"
}
anc() { git -C "$VERIF_ROOT/$1/shared.git" merge-base --is-ancestor "$2" main && echo YES || echo NO; }
hdr() { echo; echo "################ $*"; }
want() { case " ${SCENES[*]} " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
fixc() { mdo "$1" m 'printf "main 初版\nmain 追記（PR #1）\ndesign の追記\n" > CLAUDE.md && git add CLAUDE.md && GIT_EDITOR=true git rebase --continue > /dev/null 2>&1'; }
s12prep() { prep "$1"; xdo "$1" x 'git switch -q java/design && echo "design の追記" >> CLAUDE.md && git commit -qam "java/design: CLAUDE.md に追記" && git push -q origin java/design'; }

ALL=(e0 e1 e2 e3 e4 e5 e6 e7 e8 e9 r-e6 r-e7 r-e8 r-e8b r-s10 r-s17 r-push r-s11 r-u1 r-u2 r-s18 r-s12r r-s16 r-s12a r-s12t r-s12u r-s19d r-pushrej r-ng r-path r-acc r-acc2)
SCENES=("$@"); [ ${#SCENES[@]} -gt 0 ] || SCENES=("${ALL[@]}")
echo "######## maintain-remedy.sh $(date '+%Y-%m-%d %H:%M:%S %z') ／ $(git --version) ／ bash $BASH_VERSION ／ VERIF_ROOT=$VERIF_ROOT"

# ---- ① の「origin にあって BRANCHES に無いブランチ」の検査（PR のブランチの形） ----
if want e0; then hdr "E0 基準（BRANCHES に無いブランチなし）"; prep rm-e0; runp "E0" rm-e0 m maintain-steady.sh 'y\n'; fi

if want e1; then
  hdr "E1 squash でマージした PR のブランチ pr/2 が origin に残る"
  prep rm-e1
  xdo rm-e1 pr 'git fetch -q origin && git switch -qc pr/2 origin/main && echo pr2 > rules-pr2.md && git add -A && git commit -qm "pr/2: 追加" && git push -q origin pr/2'
  xdo rm-e1 pr 'git switch -q main && git reset -q --hard origin/main && git checkout -q pr/2 -- rules-pr2.md && git commit -qm "main: pr/2 を squash マージ（#2）" && git push -q origin main'
  echo "    前提: pr/2 は origin/main の先祖か: $(anc rm-e1 pr/2)（squash なので NO）"
  runp "E1 squash" rm-e1 m maintain-steady.sh 'y\n'
fi

if want e2; then
  hdr "E2 rebase マージした PR のブランチ pr/3 が origin に残る（main は別の PR で先に進み、cherry-pick で別のハッシュになる）"
  prep rm-e2
  xdo rm-e2 pr 'git fetch -q origin && git switch -qc pr/3 origin/main && echo pr3 > rules-pr3.md && git add -A && git commit -qm "pr/3: 追加" && git push -q origin pr/3'
  xdo rm-e2 pa 'echo other > other.md && git add -A && git commit -qm "main: 別の PR（#4）" && git push -q origin main'
  xdo rm-e2 pr 'git fetch -q origin && git switch -q main && git reset -q --hard origin/main && git cherry-pick pr/3 > /dev/null && git push -q origin main'
  echo "    前提: pr/3 は origin/main の先祖か: $(anc rm-e2 pr/3)（NO）／ pr/3=$(git -C "$VERIF_ROOT/rm-e2/shared.git" rev-parse --short pr/3) main=$(git -C "$VERIF_ROOT/rm-e2/shared.git" rev-parse --short main)"
  runp "E2 rebase マージ" rm-e2 m maintain-steady.sh 'y\n'
fi

if want e3; then
  hdr "E3 開いている PR のブランチ pr/4（PR #1 の前の main から切った。マージされていない）"
  prep rm-e3
  xdo rm-e3 pr 'git fetch -q origin && git switch -qc pr/4 origin/main~1 && echo pr4 > rules-pr4.md && git add -A && git commit -qm "pr/4: 作業中" && git push -q origin pr/4'
  echo "    前提: pr/4 は origin/main の先祖か: $(anc rm-e3 pr/4)（NO）"
  runp "E3 開いている PR" rm-e3 m maintain-steady.sh 'y\n'
  echo "    origin の pr/4 は変わっていないか: $(git -C "$VERIF_ROOT/rm-e3/shared.git" log --oneline -1 pr/4)"
fi

if want e4; then
  hdr "E4 対照: merge commit でマージした PR のブランチ pr/5 が origin に残る"
  prep rm-e4
  xdo rm-e4 pr 'git fetch -q origin && git switch -qc pr/5 origin/main && echo pr5 > rules-pr5.md && git add -A && git commit -qm "pr/5: 追加" && git push -q origin pr/5'
  xdo rm-e4 pr 'git switch -q main && git reset -q --hard origin/main && git merge -q --no-ff -m "Merge pr/5（#5）" pr/5 && git push -q origin main'
  echo "    前提: pr/5 は origin/main の先祖か: $(anc rm-e4 pr/5)（YES）"
  runp "E4 merge commit" rm-e4 m maintain-steady.sh 'y\n'
fi

if want e5; then
  hdr "E5 origin で消したブランチ pr/6 が、メンテナーの手元に残る（squash でマージして origin から消した）"
  prep rm-e5
  xdo rm-e5 pr 'git fetch -q origin && git switch -qc pr/6 origin/main && echo pr6 > rules-pr6.md && git add -A && git commit -qm "pr/6" && git push -q origin pr/6'
  mdo rm-e5 m 'git fetch -q origin && git branch -q --track pr/6 origin/pr/6'
  xdo rm-e5 pr 'git switch -q main && git reset -q --hard origin/main && git checkout -q pr/6 -- rules-pr6.md && git commit -qm "main: squash（#6）" && git push -q origin main && git push -q origin --delete pr/6'
  echo "    前提: origin に pr/6: $(git -C "$VERIF_ROOT/rm-e5/shared.git" rev-parse -q --verify pr/6 || echo 無い) ／ m の手元に pr/6: $(git -C "$VERIF_ROOT/rm-e5/m" rev-parse -q --verify --short pr/6)"
  runp "E5 origin で消した" rm-e5 m maintain-steady.sh 'y\n'
fi

if want e6; then
  hdr "E6 既にある系列に足したばかりで、BRANCHES に書き忘れた java/coding（旧い java/base から切った）"
  prep rm-e6
  xdo rm-e6 x 'git switch -qc java/coding origin/java/base && echo c > rules/coding.md && git add -A && git commit -qm "java/coding" && git push -q origin java/coding'
  echo "    前提: java/coding は origin/main の先祖か: $(anc rm-e6 java/coding)"
  runp "E6 既にある系列の書き忘れ" rm-e6 m maintain-steady.sh 'y\n'; ostate rm-e6
fi

if want e7; then
  hdr "E7 丸ごと新しい系列 ts/base・ts/coding を作り、BRANCHES に書き忘れた（PR #1 の前の main から切った）"
  prep rm-e7
  xdo rm-e7 x 'git switch -qc ts/base origin/main~1 && mkdir -p rules && echo ts > rules/ts.md && git add -A && git commit -qm "ts/base" && git switch -qc ts/coding && echo tc > rules/tsc.md && git add -A && git commit -qm "ts/coding" && git push -q origin ts/base ts/coding'
  echo "    前提: ts/base は origin/main の先祖か: $(anc rm-e7 ts/base)"
  runp "E7 新しい系列の書き忘れ" rm-e7 m maintain-steady.sh 'y\n'; ostate rm-e7
fi

if want e8; then
  hdr "E8 系列の名前で始まる PR のブランチ java/fix-x（開いている。PR #1 の後の main から切った）"
  prep rm-e8
  xdo rm-e8 pr 'git fetch -q origin && git switch -qc java/fix-x origin/main && echo fx > fix.md && git add -A && git commit -qm "java/fix-x" && git push -q origin java/fix-x'
  echo "    前提: java/fix-x は origin/main の先祖か: $(anc rm-e8 java/fix-x)"
  runp "E8 系列の名前の PR のブランチ" rm-e8 m maintain-steady.sh 'y\n'
fi

if want e9; then
  hdr "E9 系列の名前で、自分のコミットが無い java/empty（旧い main を指す＝新しい main の先祖。maintain-scenes.sh の S09d と同じ形）"
  prep rm-e9
  xdo rm-e9 x 'git push -q origin "origin/main~1:refs/heads/java/empty"'
  echo "    前提: java/empty は origin/main の先祖か: $(anc rm-e9 java/empty)"
  runp "E9 java/empty" rm-e9 m maintain-steady.sh 'y\n'; ostate rm-e9
fi

# ---- 止まった後の対処 → もう一度 ----
if want r-e6; then
  hdr "R-E6 既にある系列の java/coding の書き忘れで止まる → BRANCHES・PAIRS・② に足す → もう一度"
  prep rm-r-e6
  xdo rm-r-e6 x 'git switch -qc java/coding origin/java/base && echo c > rules/coding.md && git add -A && git commit -qm "java/coding" && git push -q origin java/coding'
  runp "R-E6 1 回目" rm-r-e6 m maintain-steady.sh 'y\n'
  W="$VERIF_ROOT/rm-r-e6"; inst maintain-steady.sh "$W/m" "$W/run-e.sh"
  edit "$W/run-e.sh" "java/coding" "java/base java/coding" 'git switch -q java/coding || fail "switch"\ngit rebase --onto java/base "${OLD[java/base]}" java/coding || fail "rebase java/coding（衝突なら git rebase --abort で戻す）"'
  diff "$S/maintain-steady.sh" "$W/run-e.sh" | sed 's/^/    diff: /'
  runf "R-E6 足した後" "$W/run-e.sh" 'y\n'; ostate rm-r-e6
fi

if want r-e7; then
  hdr "R-E7 新しい系列 ts/base・ts/coding の書き忘れ（③' の前に「参考」として出る）→ 3 か所に足す → もう一度"
  prep rm-r-e7
  xdo rm-r-e7 x 'git switch -qc ts/base origin/main~1 && mkdir -p rules && echo ts > rules/ts.md && git add -A && git commit -qm "ts/base" && git switch -qc ts/coding && echo tc > rules/tsc.md && git add -A && git commit -qm "ts/coding" && git push -q origin ts/base ts/coding'
  runp "R-E7 1 回目（n で終える）" rm-r-e7 m maintain-steady.sh 'n\n'
  W="$VERIF_ROOT/rm-r-e7"; inst maintain-steady.sh "$W/m" "$W/run-e.sh"
  edit "$W/run-e.sh" "ts/base ts/coding" "main ts/base|ts/base ts/coding" 'git switch -q ts/coding || fail "switch"\ngit -c rebase.updateRefs=true rebase main || fail "rebase ts/coding（衝突なら git rebase --abort で戻す）"'
  diff "$S/maintain-steady.sh" "$W/run-e.sh" | sed 's/^/    diff: /'
  runf "R-E7 足した後" "$W/run-e.sh" 'y\n'; ostate rm-r-e7
fi

if want r-s10; then
  hdr "R-S10 BRANCHES の python/coding が origin に無い（origin で消した）→「BRANCHES を直す」"
  for v in a b c; do prep rm-r-s10$v; ( verif_enter_repo "$VERIF_ROOT/rm-r-s10$v/shared.git" bare; git branch -q -D python/coding ) || verif_die "消せない"; done
  runp "R-S10 1 回目" rm-r-s10a m maintain-steady.sh 'y\n'
  for v in a b c; do
    W="$VERIF_ROOT/rm-r-s10$v"
    [ $v = c ] && { ( verif_cd "$W"; git clone -q shared.git fresh ) || verif_die "clone"; }
    who=m; [ $v = c ] && who=fresh
    inst maintain-steady.sh "$W/$who" "$W/run-s.sh"
    sed -i 's/^\(BRANCHES=(java\/base java\/design java\/ut python\/base\) python\/coding)/\1)/' "$W/run-s.sh"
    if [ $v = b ]; then
      sed -i -e 's/ "python\/base python\/coding")/)/' \
             -e 's/^git switch -q python\/coding || fail "switch"$/git switch -q python\/base || fail "switch"/' \
             -e 's/^git -c rebase.updateRefs=true rebase main || fail "rebase python\/coding\(.*\)   # python\/base も動く$/git rebase main || fail "rebase python\/base\1/' "$W/run-s.sh"
    fi
    echo "  （対処 $v: $( [ $v = b ] && echo 'BRANCHES・PAIRS・② を直す' || echo 'BRANCHES だけを直す' )$( [ $v = c ] && echo '。python/coding を手元に持たない新しいクローン' )）"
    diff "$S/maintain-steady.sh" "$W/run-s.sh" | sed 's/^/    diff: /'
    runf "R-S10$v 直した後" "$W/run-s.sh" 'y\n'
  done
fi

if want r-s17; then
  hdr "R-S17 --single-branch のクローンで「java/base が origin に無い（BRANCHES を直す）」→ 付けずに clone し直す・git remote set-branches origin '*'"
  prep rm-r-s17; ( verif_cd "$VERIF_ROOT/rm-r-s17"; git clone -q --single-branch shared.git sb ) || verif_die "clone"
  runp "R-S17 1 回目" rm-r-s17 sb maintain-steady.sh 'y\n'
  ( verif_cd "$VERIF_ROOT/rm-r-s17"; git clone -q shared.git full ) || verif_die "clone"
  runp "R-S17 付けずに clone し直したクローン" rm-r-s17 full maintain-steady.sh 'y\n'
  prep rm-r-s17b; ( verif_cd "$VERIF_ROOT/rm-r-s17b"; git clone -q --single-branch shared.git sb ) || verif_die "clone"
  mdo rm-r-s17b sb "git remote set-branches origin '*'"; echo "    （対処: git remote set-branches origin '*'）"
  runp "R-S17b set-branches の後" rm-r-s17b sb maintain-steady.sh 'y\n'
fi

if want r-push; then
  hdr "R-PUSH §7-2 手順 3: 新しく作った土台 go/base を push し忘れた（go/coding だけ push）→ go/base を push → もう一度"
  prep rm-r-push
  mdo rm-r-push m 'git fetch -q origin && git switch -qc go/base --no-track origin/main && mkdir -p rules && echo g > rules/go.md && git add -A && git commit -qm "go/base" && git switch -qc go/coding && echo gc > rules/goc.md && git add -A && git commit -qm "go/coding" && git push -q -u origin go/coding && git switch -q --detach'
  W="$VERIF_ROOT/rm-r-push"; inst maintain-steady.sh "$W/m" "$W/run-g.sh"
  edit "$W/run-g.sh" "go/base go/coding" "main go/base|go/base go/coding" 'git switch -q go/coding || fail "switch"\ngit -c rebase.updateRefs=true rebase main || fail "rebase go/coding（衝突なら git rebase --abort で戻す）"'
  runf "R-PUSH 1 回目" "$W/run-g.sh" 'y\n'
  mdo rm-r-push m 'git push -q -u origin go/base'; echo "    （対処: git push -u origin go/base）"
  runf "R-PUSH push した後" "$W/run-g.sh" 'y\n'; ostate rm-r-push
fi

if want r-s11; then
  hdr "R-S11 commit していない変更で止まる → git stash／commit（push しない）"
  for v in as ac bc; do prep rm-r-s11$v; done
  mdo rm-r-s11as m 'echo 手元の編集 >> CLAUDE.md'; mdo rm-r-s11ac m 'echo 手元の編集 >> CLAUDE.md'
  mdo rm-r-s11bc m 'git switch -q java/base && echo 手元の編集 >> rules/java.md'
  runp "R-S11a 1 回目" rm-r-s11as m maintain-steady.sh 'y\n'
  mdo rm-r-s11as m 'git stash -q'; echo "    （対処: git stash）"
  runp "R-S11a stash の後" rm-r-s11as m maintain-steady.sh 'y\n'
  echo "    stash は残っているか: $(git -C "$VERIF_ROOT/rm-r-s11as/m" stash list | wc -l) 件"
  mdo rm-r-s11ac m 'git commit -qam "手元の編集"'; echo "    （対処: main で commit。push しない）"
  runp "R-S11a commit の後" rm-r-s11ac m maintain-steady.sh 'y\n'
  mdo rm-r-s11bc m 'git commit -qam "手元の編集"'; echo "    （対処: java/base で commit。push しない）"
  runp "R-S11b commit の後" rm-r-s11bc m maintain-steady.sh 'y\n'
fi

if want r-s18; then
  hdr "R-S18 push していないコミットで ① が止まる → 先に push する／git branch -f で捨てる／switch して reset --hard で捨てる"
  for v in p b r; do prep rm-r-s18$v; mdo rm-r-s18$v m2 'git switch -q java/design && echo 未push >> rules/design.md && git commit -qam "java/design: まだ push していない"'; done
  runp "R-S18 1 回目" rm-r-s18p m2 maintain-steady.sh 'y\n'
  mdo rm-r-s18p m2 'git log --oneline origin/java/design..java/design | sed "s/^/    log: /" && git push -q origin java/design'; echo "    （対処 p: 先に push する）"
  runp "R-S18p push の後" rm-r-s18p m2 maintain-steady.sh 'y\n'
  runp "R-S18b 1 回目" rm-r-s18b m2 maintain-steady.sh 'y\n'
  echo "    中断の後の HEAD: $(git -C "$VERIF_ROOT/rm-r-s18b/m2" rev-parse --abbrev-ref HEAD)"
  mdo rm-r-s18b m2 'git branch -q -f java/design origin/java/design'; echo "    （対処 b: git branch -f java/design origin/java/design）"
  runp "R-S18b 捨てた後" rm-r-s18b m2 maintain-steady.sh 'y\n'
  runp "R-S18r 1 回目" rm-r-s18r m2 maintain-steady.sh 'y\n'
  mdo rm-r-s18r m2 'git switch -q java/design && git reset -q --hard origin/java/design'; echo "    （対処 r: git switch java/design → git reset --hard origin/java/design）"
  runp "R-S18r 捨てた後" rm-r-s18r m2 maintain-steady.sh 'y\n'
fi

if want r-s12r; then
  hdr "R-S12r 衝突を解いて continue した後に ① で止まる → 捨てる → もう一度（同じ衝突で止まる）"
  s12prep rm-r-s12r
  runp "R-S12r 1 回目（衝突）" rm-r-s12r m maintain-steady.sh 'y\n'; fixc rm-r-s12r
  runp "R-S12r 解いた後" rm-r-s12r m maintain-steady.sh 'y\n'
  mdo rm-r-s12r m 'git branch -q -f java/design origin/java/design && git branch -q -f java/base origin/java/base'; echo "    （対処: git branch -f で origin の値に戻して捨てる）"
  runp "R-S12r 捨てた後" rm-r-s12r m maintain-steady.sh 'y\n'
  mdo rm-r-s12r m 'git rebase --abort'
  echo "  -- --abort の後に、そのままもう一度"
  runp "R-S12r --abort の後" rm-r-s12r m maintain-steady.sh 'y\n'
  mdo rm-r-s12r m 'git rebase --abort'
fi

if want r-s16; then
  hdr "R-S16 旧い名前のローカルブランチ java で「java/base を作れない」→ git branch -D java → もう一度"
  prep rm-r-s16; ( verif_cd "$VERIF_ROOT/rm-r-s16"; git clone -q shared.git fresh ) || verif_die "clone"; mdo rm-r-s16 fresh 'git branch -q java "origin/main~1"'
  runp "R-S16 1 回目" rm-r-s16 fresh maintain-steady.sh 'y\n'
  mdo rm-r-s16 fresh 'git branch -q -D java'; echo "    （対処: git branch -D java）"
  runp "R-S16 消した後" rm-r-s16 fresh maintain-steady.sh 'y\n'
fi

if want r-s12a; then
  hdr "R-S12a ② の衝突 → --abort で戻し、main の変更か末端ブランチの変更を直してからやり直す"
  for v in 1 2m 2x 3; do s12prep rm-r-s12a$v; runp "R-S12a$v 1 回目（衝突）" rm-r-s12a$v m maintain-steady.sh 'y\n'; mdo rm-r-s12a$v m 'git rebase --abort'; done
  xdo rm-r-s12a1 x 'git switch -q java/design && git pull -q && grep -v "design の追記" CLAUDE.md > c.tmp && mv c.tmp CLAUDE.md && echo "design の追記" >> rules/design.md && git commit -qam "java/design: 追記を rules/design.md へ移す" && git push -q origin java/design'
  echo "    （対処 1: 末端ブランチに、衝突する行を別のファイルへ移すコミットを足して push）"
  runp "R-S12a1 足した後" rm-r-s12a1 m maintain-steady.sh 'y\n'; mdo rm-r-s12a1 m 'git rebase --abort 2>/dev/null; true'
  mdo rm-r-s12a2m m 'git switch -q java/design && git reset -q --hard origin/java/design && git reset -q --hard HEAD~1 && echo "design の追記" >> rules/design.md && git commit -qam "java/design: 追記（rules/design.md へ）" && git push -q --force-with-lease=java/design:$(git rev-parse origin/java/design) origin java/design && git switch -q --detach'
  echo "    （対処 2m: 実行するクローン m で、末端ブランチの衝突するコミットを書き換え、値を付けた --force-with-lease で push）"
  runp "R-S12a2m 書き換えた後" rm-r-s12a2m m maintain-steady.sh 'y\n'
  xdo rm-r-s12a2x x 'git switch -q java/design && git pull -q && git reset -q --hard HEAD~1 && echo "design の追記" >> rules/design.md && git commit -qam "java/design: 追記（rules/design.md へ）" && git push -q --force-with-lease origin java/design'
  echo "    （対処 2x: 別のクローン x で同じ書き換え）"
  runp "R-S12a2x 書き換えた後（m）" rm-r-s12a2x m maintain-steady.sh 'y\n'
  mdo rm-r-s12a2x m 'git branch -q -f java/design origin/java/design'; echo "    （m で捨てる: git branch -f java/design origin/java/design）"
  runp "R-S12a2x 捨てた後" rm-r-s12a2x m maintain-steady.sh 'y\n'
  xdo rm-r-s12a3 pa 'grep -v "main 追記" CLAUDE.md > c.tmp && mv c.tmp CLAUDE.md && echo "main 追記（PR #1）" > rules-main.md && git add -A && git commit -qm "main: PR #1 の追記を rules-main.md へ移す（PR #2）" && git push -q origin main'
  echo "    （対処 3: main の変更を直す新しい PR をマージ）"
  runp "R-S12a3 main を直した後" rm-r-s12a3 m maintain-steady.sh 'y\n'
fi

if want r-s12t; then
  hdr "R-S12t resume の版で、解いている間に別のメンテナーが push して ④ が拒否 → resume を付けずにやり直す"
  s12prep rm-r-s12t
  runp "R-S12t 1 回目（衝突）" rm-r-s12t m maintain-steady-resume.sh 'y\n'; fixc rm-r-s12t
  xdo rm-r-s12t x 'git switch -q java/ut && echo 他 >> rules/ut.md && git commit -qam "java/ut: 他メンテナー" && git push -q origin java/ut'
  runp "R-S12t resume（拒否）" rm-r-s12t m maintain-steady-resume.sh 'y\n' resume
  runp "R-S12t resume を付けずにやり直す" rm-r-s12t m maintain-steady-resume.sh 'y\n'
  mdo rm-r-s12t m 'git branch -q -f java/design origin/java/design && git branch -q -f java/base origin/java/base && git branch -q -f java/ut origin/java/ut && git branch -q -f python/base origin/python/base && git branch -q -f python/coding origin/python/coding'
  echo "    （対処: BRANCHES の各ブランチを git branch -f で origin の値に戻す）"
  runp "R-S12t 戻した後（衝突する）" rm-r-s12t m maintain-steady-resume.sh 'y\n'; fixc rm-r-s12t
  runp "R-S12t 解いて resume" rm-r-s12t m maintain-steady-resume.sh 'y\n' resume
  echo "    他のメンテナーの追記は origin の java/ut に残ったか: $(git -C "$VERIF_ROOT/rm-r-s12t/shared.git" log --oneline java/ut | grep -c '他メンテナー') 件"
fi

if want r-s19d; then
  hdr "R-S19d 入力待ちの間に java/base へ commit → push の直前の ③ で止まる → もう一度実行すると"
  prep rm-r-s19d
  W="$VERIF_ROOT/rm-r-s19d"; inst maintain-steady.sh "$W/m" "$W/run-maintain-steady.sh"; out="$W/s19d.out"; : > "$out"
  # sleep で待たずに、coproc で出力の行を読み、入力待ちの案内が出たところで commit してから y を送る
  coproc P { bash "$W/run-maintain-steady.sh" 2>&1; }
  ppid_="$P_PID"; exec {pin}<&"${P[0]}" {pout}>&"${P[1]}"
  while IFS= read -r line <&"$pin"; do echo "$line" >> "$out"; case "$line" in *"③ の検査に合格した"*) break ;; esac; done
  mdo rm-r-s19d m 'git switch -q java/base && echo 入力待ちの間 >> rules/java.md && git commit -qam "java/base: 入力待ちの間"' >> "$out" 2>&1
  echo "（試験: 入力待ちの間に m の java/base へ commit した）" >> "$out"
  echo y >&"$pout"; exec {pout}>&-; cat <&"$pin" >> "$out"; exec {pin}<&-; wait "$ppid_"; rc=$?
  grep -v 'Rebasing\|git clone --branch' "$out" | tr -d '\033' | sed 's/^/    | /'; echo "  #### [R-S19d 1 回目] 終了コード $rc"
  echo "    中断の後の HEAD: $(git -C "$W/m" rev-parse --abbrev-ref HEAD)"
  runp "R-S19d そのままもう一度" rm-r-s19d m maintain-steady.sh 'y\n'
  mdo rm-r-s19d m 'git switch -q --detach && git branch -q -f java/base origin/java/base'
  echo "    （対処: git switch --detach の後、動かした java/base を git branch -f java/base origin/java/base で捨てる）"
  runp "R-S19d 捨てた後" rm-r-s19d m maintain-steady.sh 'y\n'
fi

if want r-ng; then
  hdr "R-NG ③' で不合格（n）→ 末端ブランチを直して、もう一度"
  for v in 1 2; do prep rm-r-ng$v; runp "R-NG$v n" rm-r-ng$v m maintain-steady.sh 'n\n'; done
  mdo rm-r-ng1 m 'git switch -q java/design && echo 直し >> rules/design.md && git commit -qam "java/design: 直し（push しない）" && git switch -q --detach'
  echo "    （対処 1: メンテナーのクローンの rebase 済みの java/design で直しを commit し、push せずにもう一度）"
  runp "R-NG1 push せずに" rm-r-ng1 m maintain-steady.sh 'y\n'
  xdo rm-r-ng2 x 'git switch -q java/design && echo 直し >> rules/design.md && git commit -qam "java/design: 直し" && git push -q origin java/design'
  echo "    （対処 2: origin の java/design の上で直しを commit して先に push し、もう一度）"
  runp "R-NG2 先に push" rm-r-ng2 m maintain-steady.sh 'y\n'; ostate rm-r-ng2
  prep rm-r-ng3; runp "R-NG3 n" rm-r-ng3 m maintain-steady.sh 'n\n'
  mdo rm-r-ng3 m 'git switch -q --detach && git branch -q -f java/design origin/java/design && git switch -q java/design && echo 直し >> rules/design.md && git commit -qam "java/design: 直し" && git push -q origin java/design && git switch -q --detach'
  echo "    （対処 3: 同じクローンで、git switch --detach → git branch -f java/design origin/java/design → git switch java/design → 直しを commit → push してから、もう一度）"
  runp "R-NG3 同じクローンで直して push した後" rm-r-ng3 m maintain-steady.sh 'y\n'; ostate rm-r-ng3
fi

if want r-path; then
  hdr "R-PATH ③' が表示する clone のコマンドを、Git Bash と PowerShell（pwsh）に貼る"
  prep rm-r-path
  W="$VERIF_ROOT/rm-r-path"; inst maintain-steady.sh "$W/m" "$W/run.sh"
  printf 'n\n' | bash "$W/run.sh" > "$W/out.txt" 2>&1; echo "    n の終了コード: $?"
  line=$(grep -m1 'git clone --branch java/design' "$W/out.txt" | sed 's/^ *//'); echo "    表示: $line"
  verif_fresh_dir "rm-r-path/vb"; verif_fresh_dir "rm-r-path/vp"; verif_fresh_dir "rm-r-path/vw"
  cmd_b="${line/<検証用のリポジトリ>/$(verif_winpath "$W/vb")}"
  cmd_p="${line/<検証用のリポジトリ>/$(verif_winpath "$W/vp")}"
  src_u="$(cd "$W/m" && pwd)"; src_w="$(verif_winpath "$W/m")"
  cmd_w="${cmd_p/\"$src_u\"/\"$src_w\"}"; cmd_w="${cmd_w/<検証用のリポジトリ>/$(verif_winpath "$W/vw")}"; cmd_w="${cmd_w/$(verif_winpath "$W/vp")/$(verif_winpath "$W/vw")}"
  ( verif_cd "$W/vb"; eval "$cmd_b" > /dev/null 2>&1 && echo "    Git Bash に貼る: OK（$(git -C .claude rev-parse --abbrev-ref HEAD)）" || echo "    Git Bash に貼る: NG" )
  ( verif_cd "$W/vp"; pwsh -NoProfile -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; $cmd_p; if (\$LASTEXITCODE -eq 0) { '    PowerShell に貼る（表示のまま）: OK' } else { '    PowerShell に貼る（表示のまま）: NG' }" 2>&1 | tr -d '\r' | sed 's/^/    ps| /' )
  echo "    C:/… の形に直したコマンド: $cmd_w"
  ( verif_cd "$W/vw"; pwsh -NoProfile -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; $cmd_w; if (\$LASTEXITCODE -eq 0) { '    PowerShell に貼る（C:/… に直す）: OK' } else { '    PowerShell に貼る（C:/… に直す）: NG' }" 2>&1 | tr -d '\r' | sed 's/^/    ps| /' )
fi

if want r-acc; then
  hdr "R-ACC §5-7 誤った force-push（java/design）を、メンテナーが reflog から正しい値を探して push し直す → メンバーの同期（§5-5 の 3 コマンド）"
  prep rm-r-acc
  xdo rm-r-acc mem 'git switch -q java/design'
  right=$(git -C "$VERIF_ROOT/rm-r-acc/shared.git" rev-parse java/design)
  mdo rm-r-acc m 'git fetch -q origin'
  xdo rm-r-acc x 'git push -q --force origin "origin/java/ut:refs/heads/java/design"'; echo "    （誤り: x が java/design を java/ut の値で force-push）"
  xdo rm-r-acc mem 'git fetch -q --all --prune && git switch -q java/design && git reset -q --hard origin/java/design'
  echo "    メンバーの .claude（誤りの後）: $(git -C "$VERIF_ROOT/rm-r-acc/mem" rev-parse --abbrev-ref HEAD) / rules: $(ls "$VERIF_ROOT/rm-r-acc/mem/rules" | tr '\n' ' ')"
  mdo rm-r-acc m 'git fetch -q origin && git reflog show --format="%h %gs" origin/java/design | sed "s/^/    reflog: /"'
  good=$(git -C "$VERIF_ROOT/rm-r-acc/m" rev-parse 'origin/java/design@{1}')
  echo "    reflog の 1 つ前: ${good:0:7} ／ 誤りの前の origin の値: ${right:0:7}"
  mdo rm-r-acc m "git push -q --force-with-lease=java/design:\$(git rev-parse origin/java/design) origin $good:refs/heads/java/design"
  echo "    （対処: reflog の値を、値を付けた --force-with-lease で push し直す）"
  xdo rm-r-acc mem 'git fetch -q --all --prune && git switch -q java/design && git reset -q --hard origin/java/design'
  echo "    メンバーの .claude（戻した後）: $(git -C "$VERIF_ROOT/rm-r-acc/mem" rev-parse --abbrev-ref HEAD) / rules: $(ls "$VERIF_ROOT/rm-r-acc/mem/rules" | tr '\n' ' ') / 先頭が正しい値か: $( [ "$(git -C "$VERIF_ROOT/rm-r-acc/mem" rev-parse HEAD)" = "$right" ] && echo 一致 || echo 不一致 )"
  runp "R-ACC 戻した後の定常手順" rm-r-acc m maintain-steady.sh 'y\n'
fi

if want r-acc2; then
  hdr "R-ACC2 R-ACC と同じ戻し方で、メンテナーの最後の fetch の後に、別のメンテナーの正しい push と誤った force-push が続いたとき"
  prep rm-r-acc2
  mdo rm-r-acc2 m 'git fetch -q origin'
  xdo rm-r-acc2 x2 'git switch -q java/design && echo 正しい追記 >> rules/design.md && git commit -qam "java/design: 正しい追記（別のメンテナー）" && git push -q origin java/design'
  right=$(git -C "$VERIF_ROOT/rm-r-acc2/shared.git" rev-parse java/design)
  xdo rm-r-acc2 x 'git push -q --force origin "origin/java/ut:refs/heads/java/design"'; echo "    （正しい push の後に、x が java/design を java/ut の値で force-push）"
  mdo rm-r-acc2 m 'git fetch -q origin && git reflog show --format="%h %gs" origin/java/design | sed "s/^/    reflog: /"'
  good=$(git -C "$VERIF_ROOT/rm-r-acc2/m" rev-parse 'origin/java/design@{1}')
  echo "    reflog の 1 つ前: ${good:0:7} ／ 誤りの直前の origin の値: ${right:0:7}"
  mdo rm-r-acc2 m "git push -q --force-with-lease=java/design:\$(git rev-parse origin/java/design) origin $good:refs/heads/java/design"
  echo "    （対処: reflog の 1 つ前の値を、値を付けた --force-with-lease で push し直す）"
  echo "    origin の java/design に「正しい追記」が残ったか: $(git -C "$VERIF_ROOT/rm-r-acc2/shared.git" log --oneline java/design | grep -c '正しい追記') 件 ／ 先頭が誤りの直前の値か: $( [ "$(git -C "$VERIF_ROOT/rm-r-acc2/shared.git" rev-parse java/design)" = "$right" ] && echo 一致 || echo 不一致 )"
fi

if want r-e8; then
  hdr "R-E8 系列の名前で始まる、開いている PR のブランチ java/fix-x（PR #1 の前の main から切った）で ① が止まる → BRANCHES・PAIRS・② に足すと"
  prep rm-r-e8
  xdo rm-r-e8 pr 'git fetch -q origin && git switch -qc java/fix-x origin/main~1 && echo fx > fix.md && git add -A && git commit -qm "java/fix-x: 作業中" && git push -q origin java/fix-x'
  before=$(git -C "$VERIF_ROOT/rm-r-e8/shared.git" rev-parse --short java/fix-x)
  runp "R-E8 1 回目" rm-r-e8 m maintain-steady.sh 'y\n'
  W="$VERIF_ROOT/rm-r-e8"; inst maintain-steady.sh "$W/m" "$W/run-e.sh"
  edit "$W/run-e.sh" "java/fix-x" "main java/fix-x" 'git switch -q java/fix-x || fail "switch"\ngit rebase main || fail "rebase java/fix-x"'
  diff "$S/maintain-steady.sh" "$W/run-e.sh" | sed 's/^/    diff: /'
  runf "R-E8 足した後" "$W/run-e.sh" 'y\n'
  echo "    origin の java/fix-x: 前 $before → 後 $(git -C "$W/shared.git" rev-parse --short java/fix-x)（PR のブランチが書き換わったか）"
fi

if want r-u1; then
  hdr "R-U1 手元の main に commit した変更を PR のブランチ pr/9 にして push → マージの前に実行 → squash でマージした後に実行"
  prep rm-r-u1
  mdo rm-r-u1 m 'git switch -q main && echo u1 > u1.md && git add u1.md && git commit -qm "main: u1（手元）" && git push -q origin HEAD:refs/heads/pr/9'
  runp "R-U1 マージの前" rm-r-u1 m maintain-steady.sh 'y\n'
  xdo rm-r-u1 pa 'git fetch -q origin && git switch -q main && git reset -q --hard origin/main && git checkout -q origin/pr/9 -- u1.md && git commit -qm "main: pr/9 を squash マージ（#9）" && git push -q origin main'
  echo "    （pr/9 を squash で origin の main にマージした）"
  runp "R-U1 マージの後" rm-r-u1 m maintain-steady.sh 'y\n'
fi

if want r-u2; then
  hdr "R-U2 手元の main に 2 つのコミット → PR のブランチ pr/10 にして push → 1 つに squash してマージ → 実行（① で止まる）→ 手元の main を origin の値に合わせる → もう一度"
  prep rm-r-u2
  mdo rm-r-u2 m 'git switch -q main && echo u2a > u2.md && git add u2.md && git commit -qm "main: u2 その 1（手元）" && echo u2b >> u2.md && git commit -qam "main: u2 その 2（手元）" && git push -q origin HEAD:refs/heads/pr/10'
  xdo rm-r-u2 pa 'git fetch -q origin && git switch -q main && git reset -q --hard origin/main && git checkout -q origin/pr/10 -- u2.md && git commit -qm "main: pr/10 を 1 つに squash してマージ（#10）" && git push -q origin main'
  echo "    （pr/10 の 2 つのコミットを、1 つに squash して origin の main にマージした）"
  runp "R-U2 マージの後" rm-r-u2 m maintain-steady.sh 'y\n'
  echo "    中断の後の HEAD: $(git -C "$VERIF_ROOT/rm-r-u2/m" rev-parse --abbrev-ref HEAD)"
  mdo rm-r-u2 m 'git switch -q main'
  echo "    （メンテナーが main に戻った状態を作る: git switch main）"
  ( verif_enter_repo "$VERIF_ROOT/rm-r-u2/m"; git branch -f main origin/main 2>&1 | sed 's/^/    branch| /'; echo "    HEAD が main のままの git branch -f main origin/main の終了コード: ${PIPESTATUS[0]}" )
  mdo rm-r-u2 m 'git switch -q --detach && git branch -q -f main origin/main'
  echo "    （対処: git switch --detach の後に git branch -f main origin/main）"
  runp "R-U2 合わせた後" rm-r-u2 m maintain-steady.sh 'y\n'
fi

if want r-e8b; then
  hdr "R-E8b 系列の名前で始まる開いている PR のブランチ java/fix-x で ① が止まる → 同じ中身を pr/fix-x で出し直し、java/fix-x を origin から消す → もう一度"
  prep rm-r-e8b
  xdo rm-r-e8b pr 'git fetch -q origin && git switch -qc java/fix-x origin/main~1 && echo fx > fix.md && git add -A && git commit -qm "java/fix-x: 作業中" && git push -q origin java/fix-x'
  runp "R-E8b 1 回目" rm-r-e8b m maintain-steady.sh 'y\n'
  xdo rm-r-e8b pr 'git push -q origin java/fix-x:refs/heads/pr/fix-x && git push -q origin --delete java/fix-x'
  echo "    （対処: 同じブランチを pr/fix-x として push し、origin の java/fix-x を消した。メンテナーの手元の java/fix-x: $(git -C "$VERIF_ROOT/rm-r-e8b/m" rev-parse -q --verify --short java/fix-x || echo 無い)）"
  runp "R-E8b 出し直した後" rm-r-e8b m maintain-steady.sh 'y\n'
fi

if want r-s12u; then
  hdr "R-S12u resume の版で、解いている間に別のメンテナーが push して ④ が拒否 → git switch --detach の後に各ブランチを戻す → resume を付けずにやり直す → 解いて resume"
  s12prep rm-r-s12u
  runp "R-S12u 1 回目（衝突）" rm-r-s12u m maintain-steady-resume.sh 'y\n'; fixc rm-r-s12u
  xdo rm-r-s12u x 'git switch -q java/ut && echo 他 >> rules/ut.md && git commit -qam "java/ut: 他メンテナー" && git push -q origin java/ut'
  runp "R-S12u resume（拒否）" rm-r-s12u m maintain-steady-resume.sh 'y\n' resume
  echo "    拒否の後の HEAD: $(git -C "$VERIF_ROOT/rm-r-s12u/m" rev-parse --abbrev-ref HEAD)"
  mdo rm-r-s12u m 'git switch -q --detach && for b in java/base java/design java/ut python/base python/coding; do git branch -q -f "$b" "origin/$b" || exit 1; done'
  echo "    （対処: git switch --detach の後、BRANCHES の各ブランチを git branch -f で origin の値に戻す）"
  runp "R-S12u 付けずにやり直す（衝突する）" rm-r-s12u m maintain-steady-resume.sh 'y\n'; fixc rm-r-s12u
  runp "R-S12u 解いて resume" rm-r-s12u m maintain-steady-resume.sh 'y\n' resume
  echo "    他のメンテナーの追記は origin の java/ut に残ったか: $(git -C "$VERIF_ROOT/rm-r-s12u/shared.git" log --oneline java/ut | grep -c '他メンテナー') 件"
fi

if want r-pushrej; then
  hdr "R-PUSHREJ 載せ直した手元のブランチを、手で push する（衝突を解いた後の java/design・③' の後に commit した java/base）"
  s12prep rm-r-pushrej
  runp "R-PUSHREJ 1 回目（衝突）" rm-r-pushrej m maintain-steady.sh 'y\n'; fixc rm-r-pushrej
  runp "R-PUSHREJ 解いた後" rm-r-pushrej m maintain-steady.sh 'y\n'
  ( verif_enter_repo "$VERIF_ROOT/rm-r-pushrej/m"; git push origin java/design 2>&1 | sed 's/^/    push| /'; echo "    git push origin java/design の終了コード: ${PIPESTATUS[0]}" )
  prep rm-r-pushrej2
  runp "R-PUSHREJ2 ③' で n" rm-r-pushrej2 m maintain-steady.sh 'n\n'
  mdo rm-r-pushrej2 m 'git switch -q java/base && echo 手元の追記 >> rules/java.md && git commit -qam "java/base: 手元の追記"'
  ( verif_enter_repo "$VERIF_ROOT/rm-r-pushrej2/m"; git push origin java/base 2>&1 | sed 's/^/    push| /'; echo "    git push origin java/base の終了コード: ${PIPESTATUS[0]}" )
fi
echo; echo "######## 終了 ########"
