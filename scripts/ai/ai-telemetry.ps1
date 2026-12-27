<#PSScriptInfo
.SYNOPSIS
  Télémétrie IA légère et locale (JSONL) pour la gouvernance ai-cost-governance.
.DESCRIPTION
  Ajoute un enregistrement JSONL par tâche dans scripts/ai/ai-telemetry.jsonl
  (gitignoré). Aucun secret, code source ou donnée personnelle n'est collecté.
  Champs mesurés sont ceux réellement fournis ; les autres sont marqués "indisponible".
.PARAMETER TaskId
  Identifiant de la tâche (obligatoire).
.PARAMETER Model
  Modèle utilisé (ex: L1-ollama, L2-standard, L3-codex).
.PARAMETER InputTokens
  Tokens d'entrée (mesuré ou "indisponible").
.PARAMETER OutputTokens
  Tokens de sortie (mesuré ou "indisponible").
.PARAMETER Credits
  Crédits estimés (numérique ou "estime").
.PARAMETER CostCAD
  Coût estimé en CAD (numérique ou "estime").
.PARAMETER ValidationStatus
  Statut de validation (reussi/echec/non-execute).
.PARAMETER Notes
  Notes libres.
.EXAMPLE
  .\scripts\ai\ai-telemetry.ps1 -TaskId T42 -Model L2-standard -ValidationStatus reussi -Credits 30
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$TaskId,
    [string]$Model="indisponible",
    [string]$InputTokens="indisponible",
    [string]$OutputTokens="indisponible",
    [string]$Credits="estime",
    [string]$CostCAD="estime",
    [string]$ValidationStatus="non-execute",
    [string]$Notes=""
)

$ErrorActionPreference = 'Stop'
$logDir = "$PSScriptRoot\ai"
if (!(Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir 'ai-telemetry.jsonl'

$record = [ordered]@{
    task_id              = $TaskId
    agent_id             = $env:USERNAME
    model                = $Model
    provider             = "inconnu"
    input_tokens         = $InputTokens
    output_tokens        = $OutputTokens
    cache_read_tokens    = "indisponible"
    cache_write_tokens   = "indisponible"
    credits_consumed     = $Credits
    estimated_cost_cad   = $CostCAD
    actual_cost_cad      = "indisponible"
    execution_duration   = "indisponible"
    delegation_count     = "indisponible"
    retry_count          = "indisponible"
    escalation_count     = "indisponible"
    validation_status    = $ValidationStatus
    task_completion_status = $ValidationStatus
    notes                = $Notes
    recorded_at          = (Get-Date -Format o)
}

$json = $record | ConvertTo-Json -Compress
Add-Content -Path $logFile -Value $json -Encoding UTF8
Write-Host "Telemetry appended: $logFile"
