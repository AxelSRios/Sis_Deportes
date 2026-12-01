# Respaldo automático fuera del equipo (nube)

Guía para que la base de datos de A.F.O. tenga una copia automática, cifrada y
fuera de la PC principal, y para que una segunda PC o cuenta pueda conservar
otra copia.

---

## 1. Situación actual

- La base activa está en **Supabase** (PostgreSQL 17).
- El sistema genera respaldos locales con `manage.py backup_bd` en `backups/`.
- Existe una tarea de Windows **“AFO Backup BD”** que corre todos los días a las
  02:00 con `scripts/backup_afo.bat`.
- Los respaldos locales están en la unidad `I:` (FAT32), sin permisos NTFS y en
  el mismo equipo. **Si la PC se pierde, se pierden también.**

Lo que falta es la copia **fuera del equipo**.

---

## 2. Recomendación

Aplicar la regla **3-2-1**:

| Copia | Dónde | Frecuencia |
|---|---|---|
| 1. Base viva | Supabase | Permanente |
| 2. Respaldo local | `backups/` en la PC | Diaria (ya existe) |
| 3. Respaldo externo cifrado | Nube (cuenta distinta) | Diaria |
| 4. Copia adicional | Segunda PC (opcional) | Semanal |

Recomendación concreta:

1. **Cuenta dedicada** de almacenamiento en la nube, distinta de la personal y
   de Supabase (por ejemplo `afo.respaldos@gmail.com`), con verificación en dos
   pasos.
2. **rclone con cifrado (`crypt`)**: sube los respaldos ya cifrados; el proveedor
   solo ve archivos cifrados.
3. **Tarea diaria** a las 02:30 con `scripts/backup_offsite.ps1`.
4. **Segunda PC** que descarga una copia semanal (opcional pero recomendable).
5. **Prueba de restauración** cada 3 meses.

Proveedores sugeridos:

| Proveedor | Ventaja | Uso recomendado |
|---|---|---|
| **Backblaze B2** | 10 GB gratis y luego muy económico; versionado | Producción |
| **Google Drive** | 15 GB gratis; configuración sencilla | Docencia / demo |
| **OneDrive** | 5 GB gratis; integrado con Windows | Alternativa simple |
| **Amazon S3** | Robusto, versionado y Object Lock | Producción con presupuesto |
| **Dropbox** | Sencillo | Alternativa |

Para este proyecto (datos de demostración y uso docente), **Google Drive con
una cuenta dedicada** es la opción más simple. Para datos reales, **B2 o S3**
con versionado son más adecuados.

> El respaldo contiene hashes de contraseñas y datos personales. **Siempre**
> debe subirse cifrado (rclone crypt) y nunca al repositorio Git.

---

## 3. Arquitectura recomendada

```text
Supabase (base viva)
        |
        |  backup_bd (diario 02:30)
        v
PC principal: backups/afo_backup_...json.gz
        |
        |  rclone copy + crypt (cifrado en origen)
        v
Cuenta de respaldos (Google Drive / B2 / S3)
        |
        |  rclone copy (semanal)
        v
Segunda PC: D:\RespaldosAFO
```

La segunda PC no se conecta a la principal: descarga desde la nube. Así no
depende de que ambas estén encendidas al mismo tiempo.

---

## 4. Instalar rclone

### Windows

Opción A, con Winget:

```powershell
winget install Rclone.Rclone
```

Opción B, descarga directa:

1. Descargue `rclone-vX.Y.Z-windows-amd64.zip` desde
   <https://rclone.org/downloads/>.
2. Extraiga en `C:\tools\rclone`.
3. Agregue `C:\tools\rclone` al PATH o use la ruta completa con `-Rclone`.

Verifique:

```powershell
rclone version
```

---

## 5. Crear la cuenta de respaldos

1. Cree una cuenta **nueva y exclusiva** para respaldos (no use la personal ni
   la de Supabase).
2. Active la verificación en dos pasos.
3. Cree una carpeta dedicada, por ejemplo `AFO-Respaldos`.
4. Guarde la contraseña en un gestor seguro.

---

## 6. Configurar rclone

### 6.1 Remoto del proveedor

```powershell
rclone config
```

Flujo típico para Google Drive:

```text
n) New remote
name> afo-drive
Storage> drive
client_id>            (dejar vacío)
client_secret>        (dejar vacío)
scope> 1              (acceso completo; cuenta dedicada)
root_folder_id>       (dejar vacío)
service_account_file> (dejar vacío)
Edit advanced config? n
Use web browser to automatically authenticate? y
Configure this as a Shared Drive? n
Keep this remote? y
q) Quit config
```

Cree la carpeta remota:

```powershell
rclone mkdir afo-drive:AFO-Respaldos
rclone lsd afo-drive:
```

Para Backblaze B2, el flujo es similar con `Storage> b2`, el `keyID` y la
`applicationKey` de la cuenta.

### 6.2 Remoto cifrado (crypt)

El cifrado se configura **encima** del remoto anterior:

```powershell
rclone config
```

```text
n) New remote
name> afo-crypt
Storage> crypt
remote> afo-drive:AFO-Respaldos
filename_encryption> standard
directory_name_encryption> true
password>        (contraseña larga y única)
password2>       (sal adicional, también única)
y) Yes this is OK
q) Quit config
```

Pruebe:

```powershell
rclone lsd afo-crypt:
```

> Guarde las dos contraseñas del crypt en un gestor. **Si se pierden, los
> respaldos no se pueden recuperar**, ni siquiera con la cuenta de la nube.

---

## 7. Probar el respaldo externo

Primero una simulación (genera el respaldo local y muestra el comando, sin
subir nada):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\backup_offsite.ps1 -Simular
```

Luego la subida real:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\backup_offsite.ps1 -Remote "afo-crypt:respaldos"
```

Verifique en la nube:

```powershell
rclone lsf afo-crypt:respaldos -R
```

El script:

- Ejecuta `manage.py backup_bd`.
- Valida el SHA-256 contra `backups/ultimo_respaldo.json`.
- Sube el archivo a `respaldos/AAAA/MM/`.
- Borra copias con más de 90 días (`-RetencionDias`).
- Escribe todo en `backups/offsite.log`.

Opcional: probar también la restauración en cada ejecución:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\backup_offsite.ps1 -Verificar
```

---

## 8. Programar la tarea diaria

```powershell
powershell -ExecutionPolicy Bypass -File scripts\programar_backup_offsite.ps1 -Hora 02:30 -Remote "afo-crypt:respaldos"
```

Compruebe:

```powershell
Get-ScheduledTask -TaskName "AFO Backup Nube"
Start-ScheduledTask -TaskName "AFO Backup Nube"
Get-ScheduledTaskInfo -TaskName "AFO Backup Nube"
```

### Evitar respaldos duplicados

La tarea actual “AFO Backup BD” corre a las 02:00 y la nueva a las 02:30. Si
quiere un solo respaldo diario, elimine la tarea local antigua:

```powershell
.\.venv\Scripts\python.exe manage.py programar_backup --eliminar
```

La tarea nueva genera el respaldo local **y** lo sube; si la nube falla, el
respaldo local queda igual.

### Equipo apagado o sesión cerrada

La tarea se registra con el usuario actual y se ejecuta cuando el equipo está
encendido y el usuario tiene sesión iniciada. Para un servidor desatendido:

- Use una cuenta de servicio con permisos sobre `backups/`.
- Registre la tarea con `-User` y `-Password` (no lo guarde en el repositorio).
- O ejecute el respaldo desde una máquina que permanezca encendida.

---

## 9. Segunda PC (copia adicional)

En la segunda PC:

1. Instale rclone.
2. Configure el mismo remoto crypt (misma carpeta, mismas contraseñas) o copie
   `rclone.conf` de forma segura.
3. Programe una tarea semanal:

```powershell
rclone copy afo-crypt:respaldos D:\RespaldosAFO --log-file D:\RespaldosAFO\sync.log --log-level INFO
```

Use `copy` (no `sync`) para no borrar archivos locales por error. Verifique que
los archivos se puedan restaurar con `verificar_respaldo`.

Alternativa sin nube: compartir una carpeta de la segunda PC por red
(`\\PC2\Respaldos`) y copiar allí. Es menos confiable porque depende de que
ambas PCs estén encendidas; la nube es preferible.

---

## 10. Restaurar un respaldo

### Verificación segura (no toca producción)

```powershell
rclone copy afo-crypt:respaldos/2026/12/afo_backup_20261201_023000_nube.json.gz D:\restore
.\.venv\Scripts\python.exe manage.py verificar_respaldo --ruta "D:\restore\afo_backup_20261201_023000_nube.json.gz" --restaurar
```

El comando crea un SQLite temporal, aplica migraciones y carga los datos. Nunca
modifica Supabase.

### Restauración completa (emergencia)

1. Cree una base nueva (Supabase o PostgreSQL local) y configure `DATABASE_URL`.
2. Ejecute `python manage.py migrate`.
3. Descomprima el `.json.gz` a `.json`.
4. Cargue los datos en la base vacía:

```powershell
.\.venv\Scripts\python.exe manage.py loaddata "D:\restore\afo_backup_....json"
```

5. Verifique el sistema en local antes de cambiar la base de producción.
6. Actualice `DATABASE_URL` en Render y en la PC, y redespliegue.

> No cargue un respaldo sobre una base con datos: `loaddata` puede duplicar o
> chocar con registros existentes. Restaure primero en una base vacía.

---

## 11. Retención y monitoreo

- **Local:** 14 copias (`AFO_BACKUP_RETENTION`).
- **Nube:** 90 días (`-RetencionDias`). Para conservar un año, use 365.
- **Bitácora:** `backups/offsite.log`.
- **Windows:** `Get-ScheduledTaskInfo -TaskName "AFO Backup Nube"` muestra el
  último resultado.
- **Revisión mensual:** confirme que la carpeta de la nube tenga los archivos
  del mes y que el log no tenga `[ERROR]`.
- **Prueba de restauración:** cada 3 meses.
- Opcional: al final del script, avisar a un servicio de monitoreo
  (Healthchecks.io, UptimeRobot) o enviar un correo si falla.

---

## 12. Seguridad

- Cuenta de respaldos **dedicada**, con 2FA y contraseña distinta.
- Cifrado `crypt` obligatorio: el proveedor no debe poder leer los datos.
- Contraseñas del crypt en un gestor; **sin ellas no hay recuperación**.
- `rclone.conf` contiene tokens: está en `%APPDATA%\rclone\` y no debe subirse a
  Git.
- Los respaldos incluyen hashes de contraseñas y datos personales; trátelos como
  información confidencial.
- No suba respaldos al repositorio (`.gitignore` ya excluye `backups/`).
- Mueva los respaldos locales a una unidad NTFS restringida si es posible; la
  unidad `I:` es FAT32 y no aplica permisos.
- Verifique que la cuenta de la nube no sea la misma que la personal ni la de
  Supabase.

---

## 13. Alternativa sin rclone

Si no desea usar rclone, puede instalar **Google Drive para escritorio** o
**OneDrive** en la PC y sincronizar la carpeta `backups/`. Es más simple, pero:

- Los archivos viajan **sin cifrar** (el proveedor puede leerlos).
- La copia depende de la misma cuenta de la PC.
- No hay control de retención ni verificación automática.

Para datos reales, rclone + crypt es la opción recomendada.

---

## 14. Problemas frecuentes

| Problema | Solución |
|---|---|
| `No se encontro rclone` | Instalar rclone o usar `-Rclone "C:\tools\rclone\rclone.exe"` |
| `directory not found` al subir | `rclone mkdir afo-drive:AFO-Respaldos` y revisar el remoto crypt |
| Error 403 / token vencido | `rclone config reconnect afo-drive:` |
| No puedo descifrar | Contraseña o sal del crypt incorrectas; sin ellas no hay recuperación |
| La tarea no corre con la sesión cerrada | Registrar con cuenta de servicio o dejar la PC encendida con sesión |
| El log muestra `[ERROR]` | Revisar la conexión, el espacio en la nube y las credenciales |
| El respaldo local está en FAT32 | Mover `AFO_BACKUP_DIR` a NTFS o confiar en la copia cifrada |

---

## 15. Puesta en marcha resumida

```powershell
# 1. Instalar rclone
winget install Rclone.Rclone

# 2. Configurar remoto normal y crypt
rclone config

# 3. Probar
powershell -ExecutionPolicy Bypass -File scripts\backup_offsite.ps1 -Simular
powershell -ExecutionPolicy Bypass -File scripts\backup_offsite.ps1 -Remote "afo-crypt:respaldos"

# 4. Programar
powershell -ExecutionPolicy Bypass -File scripts\programar_backup_offsite.ps1 -Hora 02:30

# 5. Verificar
Get-ScheduledTaskInfo -TaskName "AFO Backup Nube"
rclone lsf afo-crypt:respaldos -R

# 6. Restaurar de prueba
.\.venv\Scripts\python.exe manage.py verificar_respaldo --ruta "backups\afo_backup_....json.gz" --restaurar
```

Con esto, la base queda con copia local diaria y copia externa cifrada, y una
segunda PC puede mantener una tercera copia.
