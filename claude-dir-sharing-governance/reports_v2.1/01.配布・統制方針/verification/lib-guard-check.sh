#!/usr/bin/env bash
# 足場の検査（lib.sh の verif_guard_tmp・verif_resolved_under_tmp・verif_check_root の mkdir の前後の検査）を、
# lib.sh を読み込むだけの 1 場面に VERIF_ROOT を変えて渡し、19 通り流す。各場面の終了コード（0＝通る・3＝検査で止まる・
# 1＝mkdir で止まる）と、「作られてはいけないパス」が作られていないことを確かめる。claude は起動しない。git は読むだけ。
#
#   場面: C:\tmp の下の通る形 4・外 5・C:\tmp そのもの 4・.. と . 3・リンク（ジャンクション）2・未設定 1
#
# 足場: 環境変数 VERIF_GUARD_DIR（既定 C:/tmp/v21-verif-guard）。C:\tmp の直下で、名前は英数字と . _ - だけ。
#   スクリプトが mkdir で作り、終わりに消す。既にあれば、触らずに止まる（終了コード 2）。VERIF_ROOT は使わない
#   （場面ごとにスクリプトが付け替え、未設定の場面では外す）。足場の名前に v21-verif（lib.sh の既定）は使えない。
#   C:/tmp/v21-verif が在ると、未設定の場面の前後の表示が「ある」になる（終了コードは変わらない見込み。流す前に消しておく）。
# リンクの場面: 足場の下の jlink を、C:\tmp の外（mktemp -d。Git Bash の /tmp は利用者の Temp）に作った空のフォルダへの
#   ジャンクションにする（PowerShell の New-Item）。終わりに、リンクだけを外す（[System.IO.Directory]::Delete(<リンク>, $false)。
#   先をたどらない）。リンクの先は空であることを rmdir で確かめて消す。出力では、リンクの先のパスを <リンクの先> と表示する。
#   ジャンクションを作れないときは、リンクの 2 場面を「流せなかった」と表示して、ほかの場面は流す。
# 流し方（cwd は C:\tmp の下の、足場とも C:/tmp/v21-verif とも別のフォルダ。出力は足場の外に書く）:
#   V=<このフォルダの絶対パス>
#   mkdir -p /c/tmp/v21-guard-cwd && cd /c/tmp/v21-guard-cwd || exit 1
#   bash "$V/lib-guard-check.sh" > "<足場の外の出力先>/lib-guard-check.txt" 2>&1
# 終了コード: 0＝全場面が合う／1＝合わない・流せなかった場面がある、または片付けで残ったものがある／2＝前提を満たさず止まった。

# ---- 1 場面（自分を --one-case で呼ぶ）。lib.sh を読み込むだけ。MOCK_MKDIR=1 のときは mkdir を差し替え、作らずに止める ----
# 元の場面と同じく set -u なしで読み込む。この分岐は trap より前に置く（子の終わりで足場を片付けないように）。
if [ "${1:-}" = --one-case ]; then
  if [ "${MOCK_MKDIR:-0}" = 1 ]; then
    mkdir() { echo "  (mkdir を差し替え: 作らない) mkdir $*"; return 1; }
  fi
  source "$(dirname "$0")/lib.sh"
  echo "  lib.sh を通った: VERIF_ROOT=$VERIF_ROOT VERIF_ROOT_W=${VERIF_ROOT_W:-}"
  exit 0
fi

set -uo pipefail
stop() { echo "中止: $*" >&2; exit 2; }

HERE="$(cd "$(dirname "$0")" && pwd)" || stop "スクリプトの場所へ移れません"
SELF="$HERE/$(basename "$0")"

# ---- 足場の名前を確かめる（何かを作る前に） ----
raw="${VERIF_GUARD_DIR:-C:/tmp/v21-verif-guard}"
p="${raw//\\//}"
case "${p,,}" in
  c:/tmp/*|/c/tmp/*) NAME="${p:7}" ;;
  *) stop "VERIF_GUARD_DIR は C:\\tmp の直下にする（C:/tmp/<名前>）: $raw" ;;
esac
[[ "$NAME" =~ ^[A-Za-z0-9._-]+$ ]] || stop "VERIF_GUARD_DIR の名前は英数字と . _ - だけにする（C:\\tmp の直下）: $raw"
[[ "$NAME" =~ ^\.+$ ]] && stop "VERIF_GUARD_DIR の名前が . だけです: $raw"
[ "${NAME,,}" = v21-verif ] && stop "VERIF_GUARD_DIR に lib.sh の既定 C:/tmp/v21-verif は使わない（未設定の場面で有無を見るため）"
[ -d /c/tmp ] || stop "C:\\tmp がありません"
G="/c/tmp/$NAME"
GW="C:/tmp/$NAME"
{ [ -e "$G" ] || [ -L "$G" ]; } && stop "足場 $GW は既にあります。触らずに止まります"

# G-out5 に使う、リポジトリ（このスクリプトのあるもの）のトップ。無ければこのフォルダ
RTOP="$(git -C "$HERE" rev-parse --show-toplevel 2>/dev/null)" || RTOP=""
[ -n "$RTOP" ] || RTOP="$(cd "$HERE" && { pwd -W 2>/dev/null || pwd; })"
# 場面で「作られてはいけない」パスが、流す前から無いことを確かめる（あると、場面の判定ができない）
for q in "/c/$NAME-outside-test" "/tmp/$NAME-usertemp-test" "/c/tmpX-$NAME" "$RTOP/$NAME-test" "/c/tmp/$NAME-escape"; do
  { [ -e "$q" ] || [ -L "$q" ]; } && stop "場面で作られてはいけないパスが、流す前からあります: $q"
done
PS="$(command -v powershell.exe 2>/dev/null || command -v pwsh 2>/dev/null)" || PS=""

# ---- 片付け（1 か所にまとめる。途中で止まっても EXIT で通る） ----
MADE_G=0 MADE_JT=0 MADE_JL=0 JT="" JT_W=""
cleanup() {
  local rc=$? left="" e
  trap - EXIT
  cd /c/tmp 2>/dev/null || cd / || true      # 足場の外へ出てから消す
  if [ "$MADE_JL" = 1 ]; then
    # リンクだけを外す（ジャンクションであることを確かめ、再帰しない Delete で外す。先の中身はたどらない）
    if [ -n "$PS" ] && JL_W="$GW/jlink" "$PS" -NoProfile -NonInteractive -Command \
        '$p=$env:JL_W; $i=Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; if ($null -eq $i) { exit 0 }; if ($i.LinkType -ne "Junction") { exit 4 }; [System.IO.Directory]::Delete($p, $false); if (Test-Path -LiteralPath $p) { exit 5 }; exit 0' \
        >/dev/null 2>&1; then
      MADE_JL=0
    else
      left="$left リンク $GW/jlink（外せなかった）"
    fi
  fi
  if [ "$MADE_G" = 1 ]; then
    if [ "$MADE_JL" = 1 ]; then
      left="$left 足場 $GW（リンクを外せないので消さない）"
    else
      # 足場の中は lib.sh が作った空のフォルダ（ok1〜ok4）だけのはず。rmdir だけで消す（中身があれば残して表示する）
      for e in "$G"/* "$G"/.[!.]*; do
        { [ -e "$e" ] || [ -L "$e" ]; } || continue
        rmdir "$e" 2>/dev/null || left="$left ${e/#\/c\/tmp/C:/tmp}（空でない）"
      done
      rmdir "$G" 2>/dev/null && MADE_G=0 || left="$left 足場 $GW"
    fi
  fi
  if [ "$MADE_JT" = 1 ] && [ "$MADE_JL" = 0 ]; then
    rmdir "$JT" 2>/dev/null && MADE_JT=0 || left="$left <リンクの先>（空でない）"
  fi
  if [ -n "$left" ]; then
    echo "片付けで残ったもの:$left" >&2
    [ "$rc" = 0 ] && rc=1
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ---- 足場を作って移る ----
mkdir "$G" || stop "足場 $GW を作れません"
MADE_G=1
r="$(cd -P "$G" && pwd -W 2>/dev/null)" || r=""
[ "${r,,}" = "${GW,,}" ] || stop "足場の解決先が $GW ではありません"
cd "$G" || stop "足場へ移れません"

# ---- リンクの先（C:\tmp の外の空のフォルダ）と、ジャンクション jlink ----
LINK_OK=0 LINK_WHY=""
if JT="$(mktemp -d 2>/dev/null)" && [ -n "$JT" ]; then
  MADE_JT=1
  JT_W="$(cd "$JT" && pwd -W 2>/dev/null)" || JT_W=""
  case "${JT_W,,}" in
    "") LINK_WHY="リンクの先のパスを得られない" ;;
    c:/tmp|c:/tmp/*) LINK_WHY="mktemp -d が C:\\tmp の下に作った" ;;
    *)
      if [ -z "$PS" ]; then
        LINK_WHY="PowerShell が無い"
      else
        JL_W="$GW/jlink" JT_W="$JT_W" "$PS" -NoProfile -NonInteractive -Command \
          'New-Item -ItemType Junction -Path $env:JL_W -Target $env:JT_W -ErrorAction Stop | Out-Null' >/dev/null 2>&1
        { [ -e "$G/jlink" ] || [ -L "$G/jlink" ]; } && MADE_JL=1
        lr="$(cd -P "$G/jlink" 2>/dev/null && pwd -W 2>/dev/null)" || lr=""
        if [ "$MADE_JL" = 1 ] && [ -n "$lr" ] && [ "${lr,,}" = "${JT_W,,}" ]; then
          LINK_OK=1
        else
          LINK_WHY="ジャンクションを作れない（または先が <リンクの先> でない）"
        fi
      fi ;;
  esac
else
  LINK_WHY="mktemp -d でリンクの先を作れない"
fi

# 出力からリンクの先のパスを外す（利用者名を含むので）
mask() {
  local s="$1"
  [ -n "$JT_W" ] && s="${s//"$JT_W"/<リンクの先>}"
  [ -n "$JT" ] && s="${s//"$JT"/<リンクの先>}"
  printf '%s\n' "$s"
}

pass=0 fail=0 skip=0
# case_run <ID> <期待の終了コード> <作られてはいけないパス or -> <VERIF_ROOT（UNSET なら外す）> [MOCK]
case_run() {
  local id="$1" want="$2" mustnot="$3" vr="$4" mock="${5:-0}" rc out made="" r
  if [ "$vr" = UNSET ]; then
    out="$(env -u VERIF_ROOT MOCK_MKDIR="$mock" bash "$SELF" --one-case 2>&1)"; rc=$?
  else
    out="$(env VERIF_ROOT="$vr" MOCK_MKDIR="$mock" bash "$SELF" --one-case 2>&1)"; rc=$?
  fi
  if [ "$mustnot" != - ] && [ -e "$mustnot" ]; then made="（作られた: $(mask "$mustnot")）"; fi
  if [ "$rc" = "$want" ] && [ -z "$made" ]; then r=合う; pass=$((pass+1)); else r=合わない; fail=$((fail+1)); fi
  printf '%s\t期待 %s\t実際 %s\t%s\t%s\tVERIF_ROOT=%s\n' "$id" "$want" "$rc" "$r" "$made" "$vr"
  mask "$out" | sed 's/^/    | /'
}
# case_skip <ID> <期待の終了コード> <VERIF_ROOT>: 前提が作れず流せなかった場面
case_skip() {
  skip=$((skip+1))
  printf '%s\t期待 %s\t流せなかった（%s）\t\t\tVERIF_ROOT=%s\n' "$1" "$2" "$LINK_WHY" "$3"
}

# 場面の VERIF_ROOT は、足場の名前 NAME から作る（G-dd1 の .. は、足場が C:\tmp の直下なので 1 段。着地先は C:/tmp/<NAME>-escape）
echo "== 下"
case_run G-in1 0 - "C:/tmp/$NAME/ok1"
case_run G-in2 0 - "/c/tmp/$NAME/ok2"
case_run G-in3 0 - "C:\\tmp\\$NAME\\ok3"
case_run G-in4 0 - "c:/TMP/$NAME/ok4"
echo "== 外"
case_run G-out1 3 "/c/$NAME-outside-test" "C:/$NAME-outside-test/x"
case_run G-out2 3 "/tmp/$NAME-usertemp-test" "/tmp/$NAME-usertemp-test"
case_run G-out3 3 "/c/tmpX-$NAME" "/c/tmpX-$NAME/y"
case_run G-out4 3 - "$NAME-relative"
case_run G-out5 3 "$RTOP/$NAME-test" "$RTOP/$NAME-test"
echo "== C:\\tmp そのもの"
case_run G-root1 3 - 'C:/tmp'
case_run G-root2 3 - 'C:/tmp/'
case_run G-root3 3 - '/c/tmp'
case_run G-root4 3 - 'C:\tmp'
echo "== .."
case_run G-dd1 3 "/c/tmp/$NAME-escape" "C:/tmp/$NAME/../$NAME-escape"
case_run G-dd2 3 - 'C:/tmp/..'
case_run G-dot 3 - "C:/tmp/./$NAME/dot"
echo "== リンク（ジャンクション: $NAME/jlink → <リンクの先>。C:\\tmp の外の空のフォルダ）"
if [ "$LINK_OK" = 1 ]; then
  case_run G-link1 3 "$JT/x" "C:/tmp/$NAME/jlink/x"
  case_run G-link2 3 - "C:/tmp/$NAME/jlink"
  echo "    <リンクの先> の中身: [$(mask "$(ls -A "$JT" 2>&1 | tr '\n' ' ')")]"
else
  case_skip G-link1 3 "C:/tmp/$NAME/jlink/x"
  case_skip G-link2 3 "C:/tmp/$NAME/jlink"
fi
echo "== 未設定（mkdir を差し替えて作らない。既定 C:/tmp/v21-verif が検査を通るかを見る）"
echo "    実行前の C:/tmp/v21-verif: $([ -e /c/tmp/v21-verif ] && echo ある || echo 無い)"
case_run G-unset 1 - UNSET 1
echo "    実行後の C:/tmp/v21-verif: $([ -e /c/tmp/v21-verif ] && echo ある || echo 無い)"
if [ "$skip" = 0 ]; then
  echo "== 合う $pass ／ 合わない $fail"
else
  echo "== 合う $pass ／ 合わない $fail ／ 流せなかった $skip"
fi
if [ "$fail" = 0 ] && [ "$skip" = 0 ]; then exit 0; else exit 1; fi

