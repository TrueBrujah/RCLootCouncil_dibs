#requires -Version 5.1
[CmdletBinding()]
param([string]$OutputPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$distRoot = [IO.Path]::GetFullPath((Join-Path $repositoryRoot 'dist')).TrimEnd('\') + '\'
if (-not $OutputPath) {
    $OutputPath = Join-Path $distRoot 'LibRichTextEditorDemo'
}
$target = [IO.Path]::GetFullPath($OutputPath)
if (-not $target.StartsWith($distRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Output must remain under ignored dist/: $target"
}
if (Test-Path -LiteralPath $target) {
    throw "Output already exists; choose a new destination or remove it explicitly: $target"
}

$stage = $target + '.staging-' + [guid]::NewGuid().ToString('N')
$librarySource = Join-Path $repositoryRoot 'src/LibRichTextEditor-1.0'
$demoSource = Join-Path $repositoryRoot 'examples/LibRichTextEditorDemo'
$fontHashes = @{
    'Lato-Regular.ttf' = 'D636E4683231F931EDA222D588E944D082BFD3BDBA02F928BEE461C0F185B251'
    'Lato-Bold.ttf' = '8A0AACE75D33794EECE4B28187BFC1DF0BBD2888B5D8A56E01788C8D65D16BE1'
    'Lato-Italic.ttf' = 'E399C44EFE1387100531D26C7E4800C5D12251B890D6654A3098C7C679CB1786'
    'Lato-BoldItalic.ttf' = '62C1B7F0D2E74B45960154C3520EFC337B553DB0961BFDC950D5618334596CC8'
    'OFL.txt' = '74BA064D03F1F1C4A952DA936C3EB71866C34404916734DE3CAE73B34357E59E'
}

$provenancePath = Join-Path $librarySource 'Fonts/PROVENANCE.txt'
if (-not (Test-Path -LiteralPath $provenancePath -PathType Leaf)) {
    throw 'Font provenance file is missing.'
}
$provenance = [IO.File]::ReadAllText($provenancePath)
foreach ($font in $fontHashes.Keys) {
    $fontPath = Join-Path $librarySource "Fonts/$font"
    if (-not (Test-Path -LiteralPath $fontPath -PathType Leaf)) {
        throw "Approved font package file is missing: $font"
    }
    $actualHash = (Get-FileHash -LiteralPath $fontPath -Algorithm SHA256).Hash
    if ($actualHash -ne $fontHashes[$font] -or -not $provenance.Contains($fontHashes[$font])) {
        throw "Font asset or license does not match the approved fingerprint: $font"
    }
}

try {
    [void][IO.Directory]::CreateDirectory((Split-Path $stage -Parent))
    [void][IO.Directory]::CreateDirectory($stage)
    Copy-Item -LiteralPath $librarySource -Destination (Join-Path $stage 'LibRichTextEditor-1.0') -Recurse
    foreach ($file in @('LibRichTextEditorDemo.toc', 'LibRichTextEditorDemo.lua', 'README.md')) {
        Copy-Item -LiteralPath (Join-Path $demoSource $file) -Destination $stage
    }

    $manifestPath = Join-Path $stage 'LibRichTextEditor-1.0/LibRichTextEditor-1.0.xml'
    [xml]$manifest = [IO.File]::ReadAllText($manifestPath)
    foreach ($entry in $manifest.SelectNodes('//*[local-name()="Script" or local-name()="Include"][@file]')) {
        $relative = $entry.GetAttribute('file').Replace('\', [IO.Path]::DirectorySeparatorChar)
        $path = Join-Path (Split-Path $manifestPath -Parent) $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Library manifest references a missing package file: $relative"
        }
    }
    foreach ($file in @('LibRichTextEditorDemo.toc', 'LibRichTextEditorDemo.lua', 'README.md',
        'LibRichTextEditor-1.0/README.md', 'LibRichTextEditor-1.0/API.md',
        'LibRichTextEditor-1.0/LICENSE', 'LibRichTextEditor-1.0/CHANGELOG.md',
        'LibRichTextEditor-1.0/Renderer/FontString.lua',
        'LibRichTextEditor-1.0/Fonts/Lato-Regular.ttf',
        'LibRichTextEditor-1.0/Fonts/Lato-Bold.ttf',
        'LibRichTextEditor-1.0/Fonts/Lato-Italic.ttf',
        'LibRichTextEditor-1.0/Fonts/Lato-BoldItalic.ttf',
        'LibRichTextEditor-1.0/Fonts/OFL.txt',
        'LibRichTextEditor-1.0/Fonts/PROVENANCE.txt')) {
        if (-not (Test-Path -LiteralPath (Join-Path $stage $file) -PathType Leaf)) {
            throw "Required demo package file missing: $file"
        }
    }
    foreach ($font in $fontHashes.Keys) {
        $packagedFont = Join-Path $stage "LibRichTextEditor-1.0/Fonts/$font"
        $actualHash = (Get-FileHash -LiteralPath $packagedFont -Algorithm SHA256).Hash
        if ($actualHash -ne $fontHashes[$font]) {
            throw "Packaged font asset does not match the approved fingerprint: $font"
        }
    }
    Move-Item -LiteralPath $stage -Destination $target
    Write-Output "Built standalone demo package: $target"
} finally {
    if (Test-Path -LiteralPath $stage) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
