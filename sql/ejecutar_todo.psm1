<#
.SYNOPSIS
    Módulo PowerShell auxiliar para reconstruir la base bismac_dw ejecutando
    sql/ejecutar_todo.sql con rutas relativas resueltas automáticamente.

## COMO USARLO ##
.EXAMPLE
    Import-Module .\sql\ejecutar_todo.psm1 -Force
    Invoke-BismacDwh

#>

function Invoke-BismacDwh {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param(
        [Parameter()]
        [string]$ServerInstance = '.\SQLEXPRESS',

        [Parameter()]
        [string]$DataDir
    )

    $repoRoot = Split-Path -Parent $PSScriptRoot
    $masterSql = Join-Path $PSScriptRoot 'ejecutar_todo.sql'

    if (-not (Test-Path -LiteralPath $masterSql)) {
        throw "No se encontró el script maestro en: $masterSql"
    }

    if ([string]::IsNullOrWhiteSpace($DataDir)) {
        $candidateDataDir = Join-Path $repoRoot 'data\processed'
    } else {
        $candidateDataDir = $DataDir
    }

    if (-not (Test-Path -LiteralPath $candidateDataDir)) {
        throw "No existe la carpeta data/processed ($candidateDataDir). Ejecutá primero: python data/preparar_fuentes.py"
    }

    $resolvedDataDir = (Resolve-Path -LiteralPath $candidateDataDir).Path
    $expectedFiles = @(
        'global_superstore_seudonimizado.csv',
        'banco_mundial_poblacion.csv',
        'banco_mundial_metadata_pais.csv'
    )

    foreach ($file in $expectedFiles) {
        $fullPath = Join-Path $resolvedDataDir $file
        if (-not (Test-Path -LiteralPath $fullPath)) {
            throw "Falta el archivo preparado '$file' en $resolvedDataDir. Ejecutá primero: python data/preparar_fuentes.py"
        }
    }

    $sqlcmdExe = Get-Command 'sqlcmd' -ErrorAction SilentlyContinue
    if (-not $sqlcmdExe) {
        throw "No se encontró 'sqlcmd' en el PATH. Instalá SQL Server Command Line Utilities o ejecutá desde SSMS en Modo SQLCMD."
    }

    $vArg = "DATA_DIR=`"$resolvedDataDir`""
    $targetDesc = "Base bismac_dw en '$ServerInstance' usando datos en '$resolvedDataDir'"

    if ($PSCmdlet.ShouldProcess($targetDesc, 'Reconstruir Bronce -> Plata -> Oro')) {
        Push-Location $repoRoot
        try {
            & $sqlcmdExe.Source -S $ServerInstance -E -b -v $vArg -i $masterSql
            if ($LASTEXITCODE -ne 0) {
                throw "sqlcmd finalizó con código de salida $LASTEXITCODE."
            }
        }
        finally {
            Pop-Location
        }
    }
}

Export-ModuleMember -Function Invoke-BismacDwh

