<#
V7 の足場を作る。作業指示者が流す。claude は起動しない。~/.claude.json は読むだけで、書かない。
運用の手順書 §9（V7）の足場。作業指示者が 2026-11-23 に V7 を行ったときに流したスクリプトを、動きを変えずに verification/ へ入れた（この版では流していない）。

  pwsh -NoProfile -ExecutionPolicy Bypass -File <このファイル>                  今日の日付で C:\tmp\v7-<日付>\ を作る
  pwsh -NoProfile -ExecutionPolicy Bypass -File <このファイル> -Try 2           同じ日に作り直す（C:\tmp\v7-<日付>-2\）
  pwsh -NoProfile -ExecutionPolicy Bypass -File <このファイル> -Lookup [-Date <yyyyMMdd>] [-Try <n>]
                                                                               作らずに、trust の記録を読むだけ

作るもの（C:\tmp\v7-<日付>[-<n>]\ の下）
  nested\work   作業リポジトリ。.claude/ は gitignore し、中は別の git リポジトリ。allow は Bash(./trustprobe.sh) の 1 つだけ
  plain\work    対照 1。作業リポジトリ自身が .claude/settings.json（同じ allow）を追跡する普通の形
  empty\work    対照 2。nested と同じ形で、allow が空
  step5-settings.local.json   empty\work\.claude\settings.local.json へ写すもの（V7 を行ったときの手順 5。運用の手順書 §9 の手順では使わない）
各 work には trustprobe.sh（実行されると trustprobe.out を書く）を置く。
~/.claude.json から表示するのは、足場と親（C:/・C:/tmp）の key と hasTrustDialogAccepted の値だけ。
#>
param(
  [int]$Try = 0,
  [ValidatePattern('^\d{8}$')][string]$Date = (Get-Date -Format 'yyyyMMdd'),
  [switch]$Lookup
)
$ErrorActionPreference = 'Stop'

function Stop-Scaffold([string]$Message) {
  [Console]::Error.WriteLine("中止: $Message")
  exit 1
}

$Name = "v7-$Date"
if ($Try -ge 2) { $Name = "$Name-$Try" } elseif ($Try -ne 0) { Stop-Scaffold '-Try は 2 以上の番号にする' }
$Base = Join-Path 'C:\tmp' $Name
$BaseKey = ($Base -replace '\\', '/').ToLowerInvariant()
$ParentKeys = @('c:', 'c:/tmp')

# BOM なし UTF-8・LF で書く。この .ps1 自体は CRLF で保存するので、here-string の改行も LF に直す
function Write-Utf8Lf([string]$Path, [string]$Text) {
  $lf = $Text -replace "`r`n", "`n"
  [System.IO.File]::WriteAllBytes($Path, (New-Object System.Text.UTF8Encoding($false)).GetBytes($lf))
}

# stderr はリダイレクトしない（5.1 で止まる原因になる）。終了コードで判断する
function Invoke-Git([string]$Dir, [string[]]$GitArgs) {
  & git -C $Dir -c user.name=v7 -c user.email=v7@example.invalid @GitArgs
  if ($LASTEXITCODE -ne 0) { Stop-Scaffold "git $($GitArgs -join ' ') が失敗した（$Dir・終了コード $LASTEXITCODE）" }
}

function ConvertTo-PathKey([string]$Path) {
  return (($Path -replace '\\\\', '/') -replace '\\', '/').TrimEnd('/').ToLowerInvariant()
}

# $Start の '{' に対応する '}' までを返す。文字列の中の括弧は数えない
function Get-ObjectText([string]$Text, [int]$Start) {
  $depth = 0; $inStr = $false; $esc = $false
  for ($i = $Start; $i -lt $Text.Length; $i++) {
    $c = $Text[$i]
    if ($inStr) {
      if ($esc) { $esc = $false } elseif ($c -eq '\') { $esc = $true } elseif ($c -eq '"') { $inStr = $false }
      continue
    }
    if ($c -eq '"') { $inStr = $true }
    elseif ($c -eq '{') { $depth++ }
    elseif ($c -eq '}') { $depth--; if ($depth -eq 0) { return $Text.Substring($Start, $i - $Start + 1) } }
  }
  return $null
}

# ~/.claude.json を文字列として読み、足場（$Prefix の下）と親（$Parents）の key だけを表示する。
# 戻り値: 足場の下に hasTrustDialogAccepted = true があれば $true、無ければ $false、確かめられなければ $null
function Show-TrustRecord([string[]]$Parents, [string]$Prefix) {
  $path = Join-Path $HOME '.claude.json'
  if (-not (Test-Path -LiteralPath $path)) { Write-Host '  ~/.claude.json が無い（trust の記録は無い）'; return $false }
  try { $text = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) }
  catch { Write-Warning "~/.claude.json を読めなかったので、trust の記録は確かめられなかった: $($_.Exception.Message)"; return $null }
  $mine = $false; $hits = 0
  foreach ($m in [regex]::Matches($text, '"(?<k>[A-Za-z]:[^"]*)"\s*:\s*\{')) {
    $key = ConvertTo-PathKey $m.Groups['k'].Value
    $isParent = $Parents -contains $key
    $isMine = ($key -eq $Prefix) -or $key.StartsWith("$Prefix/", [System.StringComparison]::Ordinal)
    if (-not ($isParent -or $isMine)) { continue }
    $hits++
    $obj = Get-ObjectText $text ($m.Index + $m.Length - 1)
    $value = '確かめられなかった'
    if ($null -ne $obj) {
      $vm = [regex]::Match($obj, '"hasTrustDialogAccepted"\s*:\s*(true|false)')
      if ($vm.Success) { $value = $vm.Groups[1].Value } else { $value = '項目なし' }
    }
    Write-Host "  $($m.Groups['k'].Value) : hasTrustDialogAccepted = $value"
    if ($isParent -and $value -eq 'true') { Write-Warning "親 $($m.Groups['k'].Value) が trust されている。記録の表に書く" }
    if ($isMine -and $value -ne 'false' -and $value -ne '項目なし') { $mine = $true }
  }
  if ($hits -eq 0) { Write-Host '  該当する key は無い' }
  return $mine
}

$LookupArgs = "-Lookup -Date $Date"
if ($Try -ge 2) { $LookupArgs = "$LookupArgs -Try $Try" }

if ($Lookup) {
  Write-Host "trust の記録（~/.claude.json を読むだけ）: $Base の下"
  $null = Show-TrustRecord -Parents @() -Prefix $BaseKey
  exit 0
}

# ---- 作る前の確認 ----
if (Test-Path -LiteralPath $Base) { Stop-Scaffold "$Base がすでにある。-Try 2 のように番号を付け、別の名前で作る" }
if ($null -eq (Get-Command git -ErrorAction SilentlyContinue)) { Stop-Scaffold 'git が見つからない' }
if ($env:CLAUDECODE) { Write-Warning 'Claude Code のセッションの中で流している。claude はセッションの外の端末から起動すること' }
foreach ($p in @('C:\CLAUDE.md', 'C:\.claude', 'C:\tmp\CLAUDE.md', 'C:\tmp\.claude')) {
  if (Test-Path -LiteralPath $p) { Write-Warning "$p がある（足場の上位）。記録の表に書く" }
}
Write-Host 'trust の記録（~/.claude.json を読むだけ。足場の名前の下と、親の C:/・C:/tmp）:'
$found = Show-TrustRecord -Parents $ParentKeys -Prefix $BaseKey
if ($found -eq $true) { Stop-Scaffold "$Name の下に trust の記録が残っている（か、値を読めなかった）。-Try で別の名前にする" }
if ($null -eq $found) { Write-Warning 'trust の記録を確かめられないまま作る。記録の表に書く' }

# ---- 足場に置く中身 ----
$AllowOne = @'
{
  "permissions": {
    "allow": ["Bash(./trustprobe.sh)"]
  }
}
'@
$AllowNone = @'
{
  "permissions": {
    "allow": []
  }
}
'@
$Probe = @'
#!/usr/bin/env bash
echo "TRUSTPROBE-RAN-$(date +%s)" | tee trustprobe.out
'@

function New-WorkRepo([string]$Work, [string]$Gitignore) {
  New-Item -ItemType Directory -Path $Work -Force | Out-Null
  Invoke-Git $Work @('init', '-q')
  Write-Utf8Lf (Join-Path $Work '.gitignore') $Gitignore
  Write-Utf8Lf (Join-Path $Work 'trustprobe.sh') "$Probe`n"
}

# 入れ子の形: 作業リポジトリは .claude/ を gitignore し、.claude/ は別の git リポジトリ
function New-NestedScaffold([string]$Work, [string]$Allow) {
  New-WorkRepo $Work ".claude/`ntrustprobe.out`n"
  Invoke-Git $Work @('add', '-A')
  Invoke-Git $Work @('commit', '-q', '-m', 'init')
  $dir = Join-Path $Work '.claude'
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  Invoke-Git $dir @('init', '-q')
  Write-Utf8Lf (Join-Path $dir 'settings.json') "$Allow`n"
  Invoke-Git $dir @('add', '-A')
  Invoke-Git $dir @('commit', '-q', '-m', 'init')
  $status = & git -C $Work status --porcelain --ignored
  if ($LASTEXITCODE -ne 0 -or -not (@($status) -contains '!! .claude/')) { Stop-Scaffold "$Work で .claude/ が ignore されていない（status: $($status -join ' | ')）" }
  $top = & git -C $dir rev-parse --show-toplevel
  if ($LASTEXITCODE -ne 0 -or (ConvertTo-PathKey $top) -ne (ConvertTo-PathKey $dir)) { Stop-Scaffold "$dir が別の git リポジトリになっていない（toplevel: $top）" }
}

# 普通の形（対照 1）: 作業リポジトリ自身が .claude/settings.json を追跡する
function New-PlainScaffold([string]$Work) {
  New-WorkRepo $Work "trustprobe.out`n"
  $dir = Join-Path $Work '.claude'
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  Write-Utf8Lf (Join-Path $dir 'settings.json') "$AllowOne`n"
  Invoke-Git $Work @('add', '-A')
  Invoke-Git $Work @('commit', '-q', '-m', 'init')
  $tracked = & git -C $Work ls-files .claude/settings.json
  if ($LASTEXITCODE -ne 0 -or $tracked -ne '.claude/settings.json') { Stop-Scaffold "$Work で .claude/settings.json が追跡されていない" }
}

# ---- 作る ----
New-Item -ItemType Directory -Path $Base -Force | Out-Null
New-NestedScaffold (Join-Path $Base 'nested\work') $AllowOne
New-PlainScaffold (Join-Path $Base 'plain\work')
New-NestedScaffold (Join-Path $Base 'empty\work') $AllowNone
Write-Utf8Lf (Join-Path $Base 'step5-settings.local.json') "$AllowOne`n"

Write-Host ''
Write-Host "足場を作った（claude は起動していない）: $Base"
Write-Host "  本番:   $Base\nested\work"
Write-Host "  対照 1: $Base\plain\work"
Write-Host "  対照 2: $Base\empty\work"
Write-Host "  手順 5 で写すもの: $Base\step5-settings.local.json"
Write-Host "手順 6 で trust の記録を読むときは、同じスクリプトに次の引数を付けて流す: $LookupArgs"
exit 0
