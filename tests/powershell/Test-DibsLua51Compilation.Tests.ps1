$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$guardScript = Join-Path $PSScriptRoot 'Test-DibsLua51Compilation.ps1'
$lua51CompilerPath = $env:DIBS_LUAC51_PATH
$lua51CompilerArguments = @()
if ($env:DIBS_LUAC51_ARGUMENTS) {
    $lua51CompilerArguments = @(ConvertFrom-Json -InputObject $env:DIBS_LUAC51_ARGUMENTS)
}
if ([string]::IsNullOrWhiteSpace($lua51CompilerPath)) {
    $lua51Compiler = Get-Command 'luac5.1' -CommandType Application -ErrorAction SilentlyContinue
    if ($lua51Compiler) { $lua51CompilerPath = $lua51Compiler.Source }
}
$skipWithoutCompiler = [string]::IsNullOrWhiteSpace($lua51CompilerPath)

Describe 'Native Lua 5.1 compilation guard' {
    It 'self-tests detailed upvalue thresholds and compiler rejection above 60' -Skip:$skipWithoutCompiler {
        $output = & $guardScript -Root $repositoryRoot -LuacPath $lua51CompilerPath `
            -LuacArguments $lua51CompilerArguments -SelfTestOnly 2>&1

        ($output -join "`n") | Should Match 'Self-test PASS: native Lua 5.1 rejects a function with 61 captures'
    }
}
