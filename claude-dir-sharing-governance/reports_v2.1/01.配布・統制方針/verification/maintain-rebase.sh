#!/usr/bin/env bash
# 本紙 §5-4 の「main を更新したときの定常手順」（①〜④）と「中間ブランチだけを更新したとき」を、
# maintain-setup.sh の足場で、次の 6 つの場面で通す。claude は起動しない。
#   1. メンテナー m が実行する（ローカルの main は PR #1 の前のまま）
#   2. main に PR #3。2 人目 m2 が、1. より前の古いローカルブランチのまま実行する
#   3. main に PR #4。m が実行するが、③ と ④ の間に別のメンテナーが java/ut を push する（④ が拒否されるはず）
#   4. 3. の拒否の後、同じ m で ① からやり直す
#   5. m2 に push していないコミットがある状態で実行する（① で止まるはず）
#   6. 中間ブランチ java/base だけが PR で進んだとき、子だけを載せ直す（m で実行）
# 手順の本体（proc・middle）は本紙に載せたコードと同じ。違いは、表示の echo、
# 兄弟の末端ブランチの誤りを時刻で隠さないための sleep（WAIT 秒。既定 2）、場面 3 の割り込みだけである。
# 先に maintain-setup.sh を実行しておくこと。足場は $VERIF_ROOT/maintain。
set -uo pipefail
source "$(dirname "$0")/lib.sh" || exit 1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1

W="$VERIF_ROOT/maintain"
[ -d "$W/shared.git" ] || verif_die "足場がありません。先に maintain-setup.sh を実行してください: $W"

step() { echo "---- $* ----"; }

# 場面 3 の割り込み: 別のメンテナーのクローン other から java/ut を push する
HOOK=""
other_push() {
  (
    verif_enter_repo "$W/other"
    git switch -q java/ut || verif_die "other: switch"
    echo "他メンテナーの追記" >> rules/ut.md
    git commit -qam "java/ut: 他メンテナーの追記" && git push -q origin java/ut || verif_die "other: push"
    echo "  （試験用の割り込み: 他のメンテナーが java/ut を push した）"
  )
}

# PR のマージに当たる操作: 別のクローンから origin の main を進める
pr() {
  (
    verif_cd "$W"
    if [ -e "$W/pr" ]; then verif_under_root "$W/pr" && rm -rf "$W/pr"; fi
    git clone -q shared.git pr || verif_die "clone に失敗: pr"
    verif_enter_repo "$W/pr"
    echo "$1" >> CLAUDE.md && git commit -qam "main: $1" && git push -q origin main || verif_die "PR に失敗: $1"
  )
}

# 定常手順 ①〜④（本紙 §5-4 のコード）。サブシェルで実行するので、fail はこの手順だけを止める。
proc() {
  (
  verif_enter_repo "$1"                       # 本紙では cd <共有リポのパス> || exit 1
  fail() { echo "中断: $*" >&2; exit 1; }

  step "① fetch し、全ブランチ（main を含む）をローカルで origin に合わせる"
  git fetch --prune origin || fail "fetch に失敗"
  git switch -q --detach origin/main || fail "detach に失敗"
  for b in $(git for-each-ref --format='%(refname:strip=3)' refs/remotes/origin/ | grep -vx HEAD); do
    if git show-ref --verify -q "refs/heads/$b"; then
      uniq=$(git cherry "refs/remotes/origin/$b" "refs/heads/$b" refs/remotes/origin/main | grep '^+')
      [ -z "$uniq" ] || fail "ローカルの $b に、origin に無い変更がある: $uniq"
      git branch -q -f "$b" "origin/$b" || fail "$b を origin に合わせられない"
    else
      git branch -q --track "$b" "origin/$b" || fail "$b を作れない"
    fi
  done
  git for-each-ref --format='  %(refname:short) %(objectname:short)' refs/heads/
  declare -A OLD   # rebase 前の値（④ の期待値と、② の --onto の起点）
  for b in java/base java/design java/ut python/base python/coding; do
    OLD[$b]=$(git rev-parse "refs/remotes/origin/$b") || fail "$b が origin に無い"
    echo "  OLD[$b]=${OLD[$b]:0:7}"
  done

  step "② 系列ごとに末端ブランチ 1 本を main へ rebase し、兄弟は動いた親の上へ載せ直す"
  git switch -q java/design || fail "switch"
  git -c rebase.updateRefs=true rebase main || fail "rebase java/design"     # java/base も動く
  sleep "${WAIT:-2}"
  git switch -q java/ut || fail "switch"
  git rebase --onto java/base "${OLD[java/base]}" java/ut || fail "rebase java/ut"
  sleep "${WAIT:-2}"
  git switch -q python/coding || fail "switch"
  git -c rebase.updateRefs=true rebase main || fail "rebase python/coding"   # python/base も動く

  step "③ 検査: main を含まないブランチが無いこと／親子の祖先関係"
  nc=$(git branch --no-contains main --format='%(refname:short)')
  echo "  --no-contains main: [${nc}]"
  [ -z "$nc" ] || fail "main を取り込めていない: $nc"
  for pair in "main java/base" "java/base java/design" "java/base java/ut" \
              "main python/base" "python/base python/coding"; do
    set -- $pair
    git merge-base --is-ancestor "$1" "$2" || fail "$2 は $1 を先祖に持たない"
    echo "  $1 ⊂ $2: YES"
  done
  git log --oneline --graph --decorate main java/design java/ut python/coding

  [ -n "$HOOK" ] && "$HOOK"
  step "④ push（main は含めない。rebase 前の値を期待値に、全部か無しか）"
  git push --atomic origin \
    "--force-with-lease=java/base:${OLD[java/base]}" \
    "--force-with-lease=java/design:${OLD[java/design]}" \
    "--force-with-lease=java/ut:${OLD[java/ut]}" \
    "--force-with-lease=python/base:${OLD[python/base]}" \
    "--force-with-lease=python/coding:${OLD[python/coding]}" \
    java/base java/design java/ut python/base python/coding || fail "push に失敗（拒否されたら ① からやり直す）"
  echo "  push の終了コード: 0"
  )
}

# 中間ブランチ java/base だけが進んだとき（本紙 §5-4 のコード）。① は proc と同じ。
middle() {
  (
  verif_enter_repo "$1"
  fail() { echo "中断: $*" >&2; exit 1; }
  step "① fetch し、全ブランチをローカルで origin に合わせる（定常手順の ① と同じ）"
  git fetch --prune origin || fail "fetch に失敗"
  git switch -q --detach origin/main || fail "detach に失敗"
  for b in $(git for-each-ref --format='%(refname:strip=3)' refs/remotes/origin/ | grep -vx HEAD); do
    if git show-ref --verify -q "refs/heads/$b"; then
      uniq=$(git cherry "refs/remotes/origin/$b" "refs/heads/$b" refs/remotes/origin/main | grep '^+')
      [ -z "$uniq" ] || fail "ローカルの $b に、origin に無い変更がある: $uniq"
      git branch -q -f "$b" "origin/$b" || fail "$b を origin に合わせられない"
    else
      git branch -q --track "$b" "origin/$b" || fail "$b を作れない"
    fi
  done
  declare -A OLD
  for b in java/design java/ut; do
    OLD[$b]=$(git rev-parse "refs/remotes/origin/$b") || fail "$b が origin に無い"
  done

  step "② 子を親の上へ載せ直す（親は早送りで進んだだけなので、素の rebase で足りる）"
  git switch -q java/design || fail "switch"; git rebase java/base || fail "rebase java/design"
  sleep "${WAIT:-2}"
  git switch -q java/ut || fail "switch"; git rebase java/base || fail "rebase java/ut"

  step "③ 検査"
  nc=$(git branch --no-contains main --format='%(refname:short)')
  echo "  --no-contains main: [${nc}]"
  [ -z "$nc" ] || fail "main を取り込めていない: $nc"
  nc=$(git branch --list 'java/*' --no-contains java/base --format='%(refname:short)')
  echo "  --no-contains java/base（java/* の中で）: [${nc}]"
  [ -z "$nc" ] || fail "java/base を取り込めていない: $nc"
  for pair in "main java/base" "java/base java/design" "java/base java/ut"; do
    set -- $pair
    git merge-base --is-ancestor "$1" "$2" || fail "$2 は $1 を先祖に持たない"
    echo "  $1 ⊂ $2: YES"
  done

  step "④ push（動かした子だけ）"
  git push --atomic origin \
    "--force-with-lease=java/design:${OLD[java/design]}" \
    "--force-with-lease=java/ut:${OLD[java/ut]}" \
    java/design java/ut || fail "push に失敗（拒否されたら ① からやり直す）"
  echo "  push の終了コード: 0"
  )
}

echo "########## 1. メンテナー m が手順を実行（ローカルの main は PR #1 の前のまま）"
echo "  m のローカルの main: $(git -C "$W/m" log --oneline -1 main) ／ origin/main: $(git -C "$W/shared.git" log --oneline -1 main)"
proc "$W/m" 2>&1; echo "########## 1. の終了コード: $?"

echo; echo "########## 2. main に PR #3。2 人目 m2 が、1. より前の古いローカルブランチのまま手順を実行"
pr "PR #3"
echo "  m2 のローカルの java/base: $(git -C "$W/m2" rev-parse --short java/base) ／ origin の java/base: $(git -C "$W/shared.git" rev-parse --short java/base)"
proc "$W/m2" 2>&1; echo "########## 2. の終了コード: $?"

echo; echo "########## 3. main に PR #4。m が手順を実行するが、③ と ④ の間に別のメンテナーが java/ut を push する"
pr "PR #4"
( verif_cd "$W"; if [ -e "$W/other" ]; then verif_under_root "$W/other" && rm -rf "$W/other"; fi
  git clone -q shared.git other ) || verif_die "clone に失敗: other"
HOOK=other_push proc "$W/m" 2>&1; echo "########## 3. の終了コード: $?（拒否されれば 1）"
HOOK=""
echo "  origin の java/base は動いていないか（atomic）: $(git -C "$W/shared.git" log --oneline -1 java/base)"

echo; echo "########## 4. 拒否の後、同じ m で手順を最初からやり直す"
proc "$W/m" 2>&1; echo "########## 4. の終了コード: $?"
echo "  他のメンテナーの追記は origin の java/ut に残ったか: $(git -C "$W/shared.git" log --oneline java/ut | grep -c '他メンテナー') 件"

echo; echo "########## 5. m2 に push していないコミットがある状態で手順を実行（止まるべき）"
( verif_enter_repo "$W/m2"
  git switch -q java/design || verif_die "m2: switch"
  echo "未 push" >> rules/design.md && git commit -qam "java/design: まだ push していない変更" || verif_die "m2: commit"
  echo "  m2 の java/design に push していないコミットを作った: $(git rev-parse --short HEAD)" )
proc "$W/m2" 2>&1; echo "########## 5. の終了コード: $?（止まれば 1）"

echo; echo "########## 6. 中間ブランチ java/base だけが PR で進んだとき（m で実行）"
( verif_cd "$W"; if [ -e "$W/pr2" ]; then verif_under_root "$W/pr2" && rm -rf "$W/pr2"; fi
  git clone -q shared.git pr2 || verif_die "clone に失敗: pr2"
  verif_enter_repo "$W/pr2"
  git switch -q java/base || verif_die "pr2: switch"
  echo "java 共通の追記（PR #2）" >> rules/java.md && git commit -qam "java/base: PR #2 で追記" && git push -q origin java/base || verif_die "pr2: push" )
echo "=== origin: java/base だけが進んだ"
git -C "$W/shared.git" log --oneline --graph --decorate java/base java/design java/ut | sed 's/^/  /'
middle "$W/m" 2>&1; echo "########## 6. の終了コード: $?"
git -C "$W/shared.git" log --oneline --graph --decorate --all | sed 's/^/  /'
