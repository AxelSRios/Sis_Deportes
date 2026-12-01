<#
.SYNOPSIS
Genera un respaldo de la base de datos y lo sube cifrado a la nube con rclone.

.DESCRIPTION
1. Ejecuta manage.py backup_bd y valida el SHA-256 del manifiesto.
2. Sube el archivo al remoto de rclone (idealmente un remoto crypt).
3. Aplica retencion en la nube (borra copias mayores a -RetencionDias).
4. Registra todo en backups\offsite.log.

Antes de usarlo:
  rclone config        # cree el remoto normal y el remoto crypt
  rclone lsd afo-crypt:respaldos

Ejemplos:
  .\scripts\backup_offsite.ps1 -Simular
  .\scripts\backup_offsite.ps1 -Remote "afo-crypt:respaldos"
  .\scripts\backup_offsite.ps1 -Remote "afo-crypt:respaldos" -Verificar
#>
param(
    [string]$Remote = 'afo-crypt:respaldos',
    [int]$RetencionDias = 90,
    [string]$Rclone = 'rclone',
    [switch]$Simular,
    [switch]$Verificar
)

$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
$carpeta = Join-Path $raiz 'backups'
$log = Join-Path $carpeta 'offsite.log'
$python = Join-Path $raiz '.venv\Scripts\python.exe'
New-Item -ItemType Directory -Force -Path $carpeta | Out-Null

function Registrar {
    param([string]$Nivel, [string]$Mensaje)
    $linea = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Nivel, $Mensaje
    Add-Content -LiteralPath $log -Value $linea -Encoding UTF8
    Write-Host $linea
}

try {
    if (-not (Test-Path $python)) {
        throw "No se encontro el entorno virtual: $python"
    }

    Registrar 'INFO' 'Generando respaldo local...'
    Push-Location $raiz
    try {
        & $python manage.py backup_bd --etiqueta nube
        if ($LASTEXITCODE -ne 0) {
            throw "backup_bd termino con codigo $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }

    $manifiestoRuta = Join-Path $carpeta 'ultimo_respaldo.json'
    if (-not (Test-Path $manifiestoRuta)) {
        throw 'No existe backups\ultimo_respaldo.json'
    }
    $manifiesto = Get-Content -LiteralPath $manifiestoRuta -Raw -Encoding UTF8 | ConvertFrom-Json
    $archivo = Join-Path $carpeta $manifiesto.archivo
    if (-not (Test-Path $archivo)) {
        throw "No existe el archivo de respaldo: $archivo"
    }

    $hash = (Get-FileHash -LiteralPath $archivo -Algorithm SHA256).Hash.ToLower()
    if ($hash -ne ([string]$manifiesto.sha256).ToLower()) {
        throw 'El SHA-256 del archivo no coincide con el manifiesto.'
    }
    Registrar 'OK' ("Respaldo local verificado: {0} ({1} bytes)" -f $manifiesto.archivo, $manifiesto.bytes)

    if ($Verificar) {
        Registrar 'INFO' 'Probando restauracion en SQLite temporal...'
        Push-Location $raiz
        try {
            & $python manage.py verificar_respaldo --ruta $archivo --restaurar
            if ($LASTEXITCODE -ne 0) {
                throw "verificar_respaldo termino con codigo $LASTEXITCODE"
            }
        } finally {
            Pop-Location
        }
        Registrar 'OK' 'Restauracion de prueba correcta.'
    }

    $fecha = Get-Date
    $destino = '{0}/{1}/{2}' -f $Remote.TrimEnd('/'), $fecha.ToString('yyyy'), $fecha.ToString('MM')
    $argumentosCopia = @('copy', $archivo, $destino, '--log-file', $log, '--log-level', 'INFO')

    if ($Simular) {
        Registrar 'SIMULACION' ('rclone ' + ($argumentosCopia -join ' '))
    } else {
        if (-not (Get-Command $Rclone -ErrorAction SilentlyContinue)) {
            throw "No se encontro rclone ('$Rclone'). Instalelo o use -Rclone <ruta>."
        }

        Registrar 'INFO' ("Subiendo respaldo a {0}" -f $destino)
        & $Rclone @argumentosCopia
        if ($LASTEXITCODE -ne 0) {
            throw "rclone copy termino con codigo $LASTEXITCODE"
        }

        $edad = '{0}d' -f $RetencionDias
        $argumentosLimpieza = @('delete', $Remote, '--min-age', $edad, '--include', 'afo_backup_*', '--log-file', $log, '--log-level', 'INFO')
        Registrar 'INFO' ("Aplicando retencion de {0} dias en la nube" -f $RetencionDias)
        & $Rclone @argumentosLimpieza
        if ($LASTEXITCODE -ne 0) {
            throw "rclone delete termino con codigo $LASTEXITCODE"
        }

        Registrar 'OK' 'Respaldo subido y retencion aplicada.'
    }

    exit 0
} catch {
    Registrar 'ERROR' $_.Exception.Message
    exit 1
}
