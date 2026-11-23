# start_claude_code.ps1（Windows 版・統合の例）
# 使い方: .\start_claude_code.ps1 [-Branch <ブランチ>] [claude へ渡す引数...]
#
# 既存のランチャー（start_claude_code.ps1。正本は C-BDK）の先頭で .claude/ の同期を通し、続けて既存の処理
# （環境変数・起動オプション・起動）を行う形の例。メンバーの入口はこのファイル 1 つにする。
# - 同期の部分は、launcher-example.ps1 の L4〜L77 を 1 字も変えずに、前後の 2 行（`. {` と `} @args …`）で包んで入れる。
#   本物へ入れるときに変わるのは、$SharedUrl の 1 行だけ。包む理由は 2 つ:
#   (1) 同期の部分の Write-Host・Write-Warning・git の stdout（`HEAD is now at …` など）を stderr へ回し、
#       既存のランチャーの約束（stdout は claude の出力だけ）を保つ。回し方は、既存のランチャーが
#       setup-environment に使っている形と同じ
#   (2) `. { }`（dot-source）なので、同期の部分が作る $ClaudeArgs がこのスクリプトに残り、中の `exit 1` は
#       このスクリプトごと終わる。同期の部分を別のファイルにして dot-source すると、中の `exit 1` はそのファイルだけを
#       終え、既存の処理と claude の起動が続いてしまう（launcher-integrated.sh の U20）
# - 同期の部分は、既存の処理の Set-StrictMode・$ErrorActionPreference より前に置く（検証済みの場面と同じ条件で動かす）
# - 既存の処理は、$args の代わりに $ClaudeArgs（-Branch とその値を抜いた残り）を使う
# - 部品（.claude\launcher\ の下）は共有リポのクローンの中にあるので、初回は clone の後でないと読めない。
#   このため、同期の部分は部品に頼らず、このファイル（作業リポのルート）の中に置く

# ==== 同期の部分（ここから。`. {` と `} @args` の間は launcher-example.ps1 の L4〜L77 そのもの。書き換えない）====
. {
# -Branch だけを受け取り、残りの引数はそのまま claude へ渡す
# （param で受けると、-c・-p などが PowerShell の引数として解釈されるため）
$Branch = "main"
$ClaudeArgs = @()
for ($i = 0; $i -lt $args.Count; $i++) {
    if ($args[$i] -eq "-Branch" -and $i + 1 -lt $args.Count) {
        $Branch = $args[$i + 1]
        $i++
    } else {
        $ClaudeArgs += $args[$i]
    }
}

# 作業リポジトリのルートを基準にする（§5-7「起動はルートから」）
Set-Location $PSScriptRoot

$ClaudeDir = Join-Path $PSScriptRoot ".claude"
$SharedUrl = "<共有リポの URL>"   # 例: https://github.com/<org>/shared-claude.git

# 1. 入れ子クローンの存在確認（無ければ clone）
if (-not (Test-Path (Join-Path $ClaudeDir ".git"))) {
    if (Get-ChildItem -Force $ClaudeDir -ErrorAction SilentlyContinue) {
        [Console]::Error.WriteLine(".claude/ に中身がありますが、共有リポのクローンではありません。中断します。")
        [Console]::Error.WriteLine("個人のファイル（settings.local.json など）を退避し、.claude/ を別の名前（例: .claude.old）へ移してから、もう一度起動してください。")
        exit 1
    }
    git clone --branch $Branch $SharedUrl $ClaudeDir
    if ($LASTEXITCODE -ne 0) {
        [Console]::Error.WriteLine("clone に失敗しました。中断します。")
        exit 1
    }
}

# 2. ローカル変更の検査（switch より前に）
$dirty = git -C $ClaudeDir status --porcelain
if ($LASTEXITCODE -ne 0) {
    [Console]::Error.WriteLine(".claude/ を git リポジトリとして読めません。中断します。")
    exit 1
}
if ($dirty) {
    [Console]::Error.WriteLine(".claude/ にローカル変更があります。更新を中止しました:`n" + ($dirty -join "`n"))
    [Console]::Error.WriteLine("git -C .claude status で中身を確かめてください。覚えのないものは消さずに、メンテナーへ相談してください。")
    exit 1
}

# 3-a. fetch（失敗しても続行 ＝ オフラインでも起動できるようにする）
git -C $ClaudeDir fetch --all --prune
if ($LASTEXITCODE -ne 0) {
    Write-Warning "fetch に失敗しました。手元にある内容で起動します（最新でない可能性があります）。"
}

# 3-b. switch（失敗したら中断。ここで進むとブランチが静かに壊れる）
$before = (git -C $ClaudeDir rev-parse --abbrev-ref HEAD)
git -C $ClaudeDir switch $Branch
if ($LASTEXITCODE -ne 0) {
    [Console]::Error.WriteLine("ブランチ '$Branch' への切替に失敗しました。中断します。")
    exit 1
}
if ($before -ne $Branch) {
    Write-Host ".claude/ のブランチを切り替えました: $before → $Branch"
}

# 3-c. 現在ブランチが指定と一致することを確認してから reset --hard
$current = (git -C $ClaudeDir rev-parse --abbrev-ref HEAD)
if ($LASTEXITCODE -ne 0 -or $current.Trim() -ne $Branch) {
    [Console]::Error.WriteLine("現在のブランチ '$current' が指定 '$Branch' と一致しません。reset を中止します。")
    exit 1
}

git -C $ClaudeDir reset --hard "origin/$Branch"
if ($LASTEXITCODE -ne 0) {
    [Console]::Error.WriteLine("reset --hard に失敗しました。中断します（origin/$Branch が無いときは、リモートでブランチが消された可能性があります）。")
    exit 1
}
} @args 3>&1 6>&1 | ForEach-Object {
    if ($_ -is [System.Management.Automation.WarningRecord]) {
        [Console]::Error.WriteLine("警告: $($_.Message)")
    } else {
        [Console]::Error.WriteLine("$_")
    }
}
# ==== 同期の部分（ここまで）====

# ==== 既存の処理の代役（ここから）====
# 本物（C-BDK の start_claude_code.ps1）の L53〜L266 に当たる。本物は大きいので、次の性質だけを持つ小さい代役にした:
# 冒頭で .claude\launcher\ の部品を読み込む・無ければ終了コード 1・ランチャー自身の出力は stderr・
# 引数（-Branch を抜いた残り）をそのまま claude へ渡す・claude の終了コードを返す。本物との対応:
#   L53〜L54   Set-StrictMode・$ErrorActionPreference          → そのまま
#   L64〜L72   部品の存在確認（無ければ終了コード 1）            → そのまま（案内の文だけ入れ子クローンに合わせた）
#   L74〜L80   claude コマンドの存在確認                         → 省いた（場面では claude を起動しないため）
#   L89〜L95   setup-environment の読み込み（警告は stderr へ）  → そのまま
#   L111〜L122 $TeamOpts・$TeamKitCheck                          → 省いた
#   L125〜L139 option-settings の読み込み                        → 読み込みだけ（誤配置の警告は省いた）
#   L141〜L222 キットの前提が崩れる起動オプションの検査          → 省いた
#   L226〜L254 引数の組み立てと -- の補い                        → $Opts だけで組む。$args を $ClaudeArgs にした
#   L257〜L266 起動と終了コード                                  → そのまま（@args を @ClaudeArgs にした）
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RootDir = $PSScriptRoot

$SetupEnv = Join-Path $RootDir '.claude\launcher\setup-environment.ps1'
if (-not (Test-Path $SetupEnv)) {
    [Console]::Error.WriteLine(@"
$SetupEnv が見つかりません。
.claude/ が共有リポのクローンでないか、指定したブランチに部品（launcher\）が無い可能性があります。
"@)
    exit 1
}

. $SetupEnv 3>&1 6>&1 | ForEach-Object {
    if ($_ -is [System.Management.Automation.WarningRecord]) {
        [Console]::Error.WriteLine("警告: $($_.Message)")
    } else {
        [Console]::Error.WriteLine("$_")
    }
}

$Opts = [ordered]@{}
$OptsFile = Join-Path $RootDir '.claude\option-settings.ps1'
if (Test-Path $OptsFile) {
    . $OptsFile   # $Opts を定義（未作成なら空のまま）
}

$cliArgs = [System.Collections.Generic.List[string]]::new()
foreach ($k in $Opts.Keys) {
    $v = $Opts[$k]
    $cliArgs.Add([string]$k)
    if ($null -ne $v -and "$v" -ne '' -and "$v" -ne 'true' -and $v -ne $true) {
        $cliArgs.Add([string]$v)
    }
}
if ($cliArgs.Count -gt 0 -and $ClaudeArgs.Count -gt 0) {
    $onlyPositional = $true
    foreach ($userArg in $ClaudeArgs) {
        if ("$userArg".StartsWith('-')) {
            $onlyPositional = $false
            break
        }
    }
    if ($onlyPositional) {
        $cliArgs.Add('--')
    }
}

$argsArray = $cliArgs.ToArray()
$global:LASTEXITCODE = 0
& claude @argsArray @ClaudeArgs
if (Test-Path Variable:LASTEXITCODE) { exit $LASTEXITCODE } else { exit 0 }
# ==== 既存の処理の代役（ここまで）====
