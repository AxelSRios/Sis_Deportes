<#
.SYNOPSIS
Registra la tarea diaria de respaldo AFO a la nube.

.EJEMPLO
  .\scripts\programar_backup_offsite.ps1 -Hora 02:30 -Remote "afo-crypt:respaldos"
#>
param(
    [string]$Hora = '02:30',
    [string]$Nombre = 'AFO Backup Nube',
    [string]$Remote = 'afo-crypt:respaldos',
    [string]$Rclone = 'rclone',
    [int]$RetencionDias = 90
)

$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'backup_offsite.ps1'
if (-not (Test-Path $script)) {
    throw "No existe el script: $script"
}

$argumentos = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Remote "{1}" -Rclone "{2}" -RetencionDias {3}' -f `
    $script, $Remote, $Rclone, $RetencionDias

$accion = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argumentos
$disparador = New-ScheduledTaskTrigger -Daily -At $Hora
$configuracion = New-ScheduledTaskSettingsSet `
    -StartWhenAvailable `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Hours 2)

Register-ScheduledTask `
    -TaskName $Nombre `
    -Action $accion `
    -Trigger $disparador `
    -Settings $configuracion `
    -Description 'Respaldo diario de A.F.O. a la nube con rclone.' `
    -Force | Out-Null

Write-Host "Tarea registrada: $Nombre" -ForegroundColor Green
Write-Host "Horario: $Hora"
Write-Host "Remoto: $Remote"
Write-Host "Prueba manual: Start-ScheduledTask -TaskName '$Nombre'"
Write-Host "Estado: Get-ScheduledTaskInfo -TaskName '$Nombre'"
