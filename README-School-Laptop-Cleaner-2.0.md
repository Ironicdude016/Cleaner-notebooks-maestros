# School Laptop Cleaner 2.0

Asistente PowerShell para revisar y retirar datos personales del usuario actual en Windows 10/11.

## Seguridad

- Inicia en **SIMULACION**: no borra datos.
- Las acciones destructivas requieren cambiar a **LIMPIEZA REAL** y confirmaciones adicionales.
- No desconecta cuentas de trabajo/escuela, no elimina el usuario Windows actual y no borra tokens de Office.
- La identificacion de cuentas personales/institucionales no puede automatizarse con certeza. El operador debe verificar la propiedad.
- La eliminacion de una cuenta local adicional no elimina su carpeta de perfil ni sus archivos.
- Quitar un perfil del navegador elimina datos locales como contrasenas, cookies, sesiones, historial y favoritos. La sincronizacion puede restaurarlos al iniciar sesion de nuevo.
- La limpieza de Firefox se deriva a `about:profiles` para que Firefox actualice correctamente su registro de perfiles.

## Uso

Ejecutar como el usuario cuyos datos se desean limpiar:

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
& "$env:USERPROFILE\Downloads\School-Laptop-Cleaner-2.0.ps1"
```

No requiere administrador para la mayoria de las funciones. Ejecutar como administrador solo si Windows lo solicita para una accion concreta.

## Recomendacion de prueba

1. Mantener SIMULACION.
2. Revisar perfiles de navegadores, credenciales y cuentas.
3. No probar eliminaciones en el perfil personal principal.
4. Para probar eliminacion de perfiles, crear primero un usuario Windows de prueba y perfiles de navegador desechables.
5. Verificar el archivo de registro en `Escritorio\SchoolLaptopCleaner-Logs` (o Documentos/Temp si Escritorio no esta disponible).

## Publicacion

Subir el `.ps1` y este `README.md` a un repositorio GitHub. Antes de ejecutar una copia descargada desde Internet, revisar el contenido y verificar su hash SHA-256.
