[CmdletBinding()]
param(
  [string]$Root,
  [string]$LuacPath,
  [string[]]$LuacArguments = @(),
  [switch]$SelfTestOnly
)

<#
.SYNOPSIS
  Compiles the distributed addon Lua files with native Lua 5.1 and checks upvalue budgets.

.DESCRIPTION
  Only src/**/*.lua is checked because the package copies src/ into the addon.
  Functions using 45-49 upvalues are reported; functions using 50-60 are
  reported as near the Lua 5.1 limit. More than 60 is a hard failure.

  The built-in self-test verifies the compiler's detailed listing at the
  warning thresholds and verifies native rejection of a function capturing
  more than 60 upvalues. LuacArguments can prefix a compiler launcher, for
  example wsl.exe --exec env LD_LIBRARY_PATH=... /path/to/luac5.1.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent)
}
$Root = (Resolve-Path -LiteralPath $Root -ErrorAction Stop).Path

function Resolve-Luac {
  param([string]$Explicit)

  if (-not [string]::IsNullOrWhiteSpace($Explicit)) {
    if (Test-Path -LiteralPath $Explicit -PathType Leaf) {
      return (Resolve-Path -LiteralPath $Explicit).Path
    }

    $explicitCommand = Get-Command $Explicit -CommandType Application -ErrorAction SilentlyContinue
    if ($explicitCommand) { return $explicitCommand.Source }
    throw "The Lua compiler was not found at '$Explicit' or on PATH."
  }

  $candidates = @()
  if ($env:LOCALAPPDATA) {
    $candidates += Join-Path $env:LOCALAPPDATA 'Programs\Lua\5.1\luac.exe'
  }
  if ($env:ProgramFiles) { $candidates += Join-Path $env:ProgramFiles 'Lua\5.1\luac.exe' }
  if (${env:ProgramFiles(x86)}) { $candidates += Join-Path ${env:ProgramFiles(x86)} 'Lua\5.1\luac.exe' }

  foreach ($candidate in $candidates) {
    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
      return (Resolve-Path -LiteralPath $candidate).Path
    }
  }

  $versionedCommand = Get-Command 'luac5.1' -CommandType Application -ErrorAction SilentlyContinue
  if ($versionedCommand) { return $versionedCommand.Source }

  if ($env:LOCALAPPDATA) {
    $genericCandidate = Join-Path $env:LOCALAPPDATA 'Programs\Lua\luac.exe'
    if (Test-Path -LiteralPath $genericCandidate -PathType Leaf) {
      return (Resolve-Path -LiteralPath $genericCandidate).Path
    }
  }
  $genericCommand = Get-Command 'luac' -CommandType Application -ErrorAction SilentlyContinue
  if ($genericCommand) { return $genericCommand.Source }

  throw 'A native Lua 5.1 compiler was not found. Install Lua 5.1 or pass -LuacPath.'
}

$script:LuacPath = Resolve-Luac -Explicit $LuacPath
$script:LuacArguments = @($LuacArguments)

function Invoke-Luac {
  param(
    [Parameter(Mandatory = $true)]
    [string[]]$Arguments,
    [string]$InputText
  )

  $argumentsToRun = @($script:LuacArguments) + @($Arguments)
  $previousErrorActionPreference = $ErrorActionPreference
  try {
    $ErrorActionPreference = 'Continue'
    if ($PSBoundParameters.ContainsKey('InputText')) {
      $output = $InputText | & $script:LuacPath @argumentsToRun 2>&1
    }
    else {
      $output = & $script:LuacPath @argumentsToRun 2>&1
    }
  }
  finally {
    $ErrorActionPreference = $previousErrorActionPreference
  }
  $exitCode = $LASTEXITCODE
  $outputText = (@($output) | ForEach-Object { "$_" }) -join [Environment]::NewLine

  return [pscustomobject]@{
    ExitCode = $exitCode
    Output   = $outputText
  }
}

function Get-UpvalueRecords {
  param([Parameter(Mandatory = $true)][string]$Listing)

  $records = New-Object 'System.Collections.Generic.List[object]'
  $functionName = 'unknown function'
  foreach ($line in ($Listing -split '\r?\n')) {
    if ($line -match '^\s*(?<name>.+?)\s+\(\d+\s+instructions?,') {
      $functionName = $Matches.name.Trim()
    }
    if ($line -match '^\s*\d+\+?\s+params,\s+\d+\s+slots,\s+(?<count>\d+)\s+upvalues?,') {
      $records.Add([pscustomobject]@{
        Function = $functionName
        Upvalues = [int]$Matches.count
      })
    }
  }
  return $records.ToArray()
}

function Get-UpvalueSeverity {
  param([int]$Count)

  if ($Count -gt 60) { return 'hard-fail' }
  if ($Count -ge 50) { return 'reinforced-warning' }
  if ($Count -ge 45) { return 'warning' }
  return 'none'
}

function ConvertTo-LuacFileArgument {
  param([Parameter(Mandatory = $true)][string]$Path)

  if ([IO.Path]::DirectorySeparatorChar -eq '\' -and
      [IO.Path]::GetFileName($script:LuacPath) -ieq 'wsl.exe') {
    $converted = & $script:LuacPath --exec wslpath -a $Path 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
      throw "Could not convert '$Path' to a WSL path: $converted"
    }
    return (@($converted) | ForEach-Object { "$_" }) -join ''
  }
  return $Path
}

function New-CaptureSource {
  param([ValidateRange(1, 100)][int]$Count)

  $declarations = New-Object 'System.Collections.Generic.List[string]'
  $references = New-Object 'System.Collections.Generic.List[string]'
  for ($index = 1; $index -le $Count; $index++) {
    $name = 'captured_{0:D3}' -f $index
    $declarations.Add("local $name = $index")
    $references.Add($name)
  }
  return (($declarations.ToArray() -join "`n") +
    "`nreturn function() return " +
    ($references.ToArray() -join ' + ') +
    " end`n")
}

function Invoke-CompilerSelfTest {
  Write-Output 'Running Lua 5.1 upvalue compiler self-test...'
  $thresholdCases = @(
    @{ Count = 44; Expected = 'none' }
    @{ Count = 45; Expected = 'warning' }
    @{ Count = 49; Expected = 'warning' }
    @{ Count = 50; Expected = 'reinforced-warning' }
    @{ Count = 60; Expected = 'reinforced-warning' }
  )

  foreach ($case in $thresholdCases) {
    $listing = Invoke-Luac -Arguments @('-l', '-l', '-') -InputText (New-CaptureSource $case.Count)
    if ($listing.ExitCode -ne 0) {
      throw "Lua 5.1 could not list the $($case.Count)-capture self-test fixture: $($listing.Output)"
    }

    $records = @(Get-UpvalueRecords -Listing $listing.Output)
    $captureFunction = @($records | Where-Object { $_.Upvalues -eq $case.Count } | Select-Object -First 1)
    if ($captureFunction.Count -eq 0) {
      throw "Lua 5.1 detailed listing did not report a function with $($case.Count) upvalues."
    }

    $actualSeverity = Get-UpvalueSeverity -Count $captureFunction[0].Upvalues
    if ($actualSeverity -ne $case.Expected) {
      throw "The $($case.Count)-upvalue threshold was classified as '$actualSeverity', expected '$($case.Expected)'."
    }
  }

  $overLimit = Invoke-Luac -Arguments @('-p', '-') -InputText (New-CaptureSource 61)
  if ($overLimit.ExitCode -eq 0) {
    throw 'Lua 5.1 unexpectedly accepted a function with 61 captured upvalues.'
  }
  if ($overLimit.Output -notmatch '(?i)more than\s+60\s+upvalues') {
    throw "Lua 5.1 rejected the 61-capture fixture for an unexpected reason: $($overLimit.Output)"
  }
  if ((Get-UpvalueSeverity -Count 61) -ne 'hard-fail') {
    throw 'The upvalue classifier did not hard-fail counts above 60.'
  }

  Write-Output 'Self-test PASS: listing thresholds 44, 45, 49, 50, and 60.'
  Write-Output 'Self-test PASS: native Lua 5.1 rejects a function with 61 captures.'
}

$versionResult = Invoke-Luac -Arguments @('-v')
if ($versionResult.ExitCode -ne 0 -or $versionResult.Output -notmatch 'Lua\s+5\.1(?:\.\d+)?\b') {
  throw "The compiler at '$script:LuacPath' is not a working Lua 5.1 compiler: $($versionResult.Output)"
}
Write-Output "Compiler: $script:LuacPath"
Write-Output "Version:  $($versionResult.Output.Trim())"

Invoke-CompilerSelfTest
if ($SelfTestOnly) {
  Write-Output 'RESULT: SELF-TEST PASS'
  $global:LASTEXITCODE = 0
  return
}

$sourceRoot = Join-Path $Root 'src'
if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) {
  throw "The addon source directory was not found at '$sourceRoot'."
}

$files = @(
  Get-ChildItem -LiteralPath $sourceRoot -Recurse -File -Force |
    Where-Object { $_.Extension -ceq '.lua' } |
    Sort-Object FullName
)
if ($files.Count -eq 0) { throw "No src/**/*.lua addon files were found under '$sourceRoot'." }
Write-Output ("Files:    {0,5}" -f $files.Count)

$failures = New-Object 'System.Collections.Generic.List[string]'
$warnings = 0
foreach ($file in $files) {
  $relative = $file.FullName.Substring($Root.TrimEnd([char[]]'\/').Length + 1).Replace('\', '/')
  $compilerFile = ConvertTo-LuacFileArgument -Path $file.FullName
  $compile = Invoke-Luac -Arguments @('-p', $compilerFile)
  if ($compile.ExitCode -ne 0) {
    $detail = $compile.Output.Trim()
    if ($detail -match '(?i)more than\s+60\s+upvalues') {
      $failures.Add("$relative :: HARD FAIL: exceeds the Lua 5.1 limit of 60 upvalues. $detail")
    }
    else {
      $failures.Add("$relative :: compilation failed. $detail")
    }
    continue
  }

  $listing = Invoke-Luac -Arguments @('-l', '-l', $compilerFile)
  if ($listing.ExitCode -ne 0) {
    $failures.Add("$relative :: detailed listing failed. $($listing.Output.Trim())")
    continue
  }

  $records = @(Get-UpvalueRecords -Listing $listing.Output)
  if ($records.Count -eq 0) {
    $failures.Add("$relative :: could not read function upvalue counts from the Lua 5.1 listing.")
    continue
  }

  foreach ($record in $records) {
    if ($record.Upvalues -gt 60) {
      $failures.Add("$relative :: HARD FAIL: $($record.Function) has $($record.Upvalues) upvalues; Lua 5.1 allows at most 60.")
      continue
    }
    if ($record.Upvalues -ge 50) {
      $warnings++
      Write-Output "WARNING (50+ upvalues): $relative :: $($record.Function) uses $($record.Upvalues)/60 upvalues."
    }
    elseif ($record.Upvalues -ge 45) {
      $warnings++
      Write-Output "WARNING (45+ upvalues): $relative :: $($record.Function) uses $($record.Upvalues)/60 upvalues."
    }
  }
}

if ($failures.Count -gt 0) {
  Write-Output ''
  Write-Output 'Lua 5.1 validation failures:'
  foreach ($failure in $failures) { Write-Output "  $failure" }
  Write-Output ''
  Write-Output ("RESULT: FAIL ({0} failure(s), {1} warning(s))" -f $failures.Count, $warnings)
  exit 1
}

Write-Output ''
Write-Output ("Every src/**/*.lua file compiles under Lua 5.1; {0} upvalue warning(s)." -f $warnings)
Write-Output 'RESULT: PASS'
exit 0
