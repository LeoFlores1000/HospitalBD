# Reporte Técnico de Arquitectura y Configuración del SGBD - Hospital App

Este reporte resume la arquitectura multi-base de datos, las políticas de seguridad implementadas, el estado del despliegue y las correcciones de errores aplicadas para el proyecto **hospital-sgbd-app**.

---

## 1. Arquitectura Multi-Base de Datos

El sistema utiliza tres motores de bases de datos diferentes, cada uno asignado a un propósito específico del negocio clínico:

```mermaid
graph TD
    App[Aplicación Express Node.js] -->|Core Transaccional + Seguridad RBAC| PG[(PostgreSQL 15)]
    App -->|Módulo de Auditoría y Logs| MB[(MariaDB 10.11)]
    App -->|Planes de Contingencia y Backups| SS[(SQL Server 2022)]

    subgraph PostgreSQL [hospital_db]
        T_PG[15 Tablas Clínicas/Catálogos]
        V_PG[5 Vistas Operativas]
        SP_PG[5 Procedimientos Almacenados]
        TR_PG[5 Triggers de Automatización]
    end

    subgraph MariaDB [hospital_audit]
        T_MB[2 Tablas de Auditoría]
        TR_MB[5 Triggers de Auditoría]
        IDX_MB[10 Índices de Rendimiento]
    end

    subgraph SQL_Server [HospitalDB]
        PITR[Point-in-Time Recovery]
        FULL_REC[Recuperación FULL]
    end
```

### A. PostgreSQL 15 (Núcleo Operativo y Seguridad)
* **Función**: Almacena todos los datos transaccionales (pacientes, médicos, consultas, expedientes, facturación y recetas).
* **Tablespaces Físicos**: Para optimizar el rendimiento y organizar el almacenamiento del sistema operativo, el script separa los datos en tres tablespaces:
  * `ts_datos`: Para el almacenamiento físico de las tablas operativas.
  * `ts_index`: Para almacenar los índices primarios y secundarios.
  * `ts_logs`: Para el almacenamiento exclusivo de los logs y bitácoras del sistema.

### B. MariaDB 10.11 (Auditoría y Optimización)
* **Función**: Gestionar de forma desacoplada la bitácora de accesos y la auditoría detallada de cambios en campos críticos de la base de datos (por ejemplo, detectar cuándo y qué usuario modificó los datos de un paciente).
* **Mantenimiento**: Diseñado con índices orientados a búsquedas de texto y filtros de fechas, además de rutinas de mantenimiento como `OPTIMIZE TABLE` y `ANALYZE TABLE`.

### C. Microsoft SQL Server 2022 (Respaldos y Tolerancia a Fallos)
* **Función**: Gestión y simulación de políticas de respaldos de base de datos completa (`FULL`), diferencial (`DIFFERENTIAL`) y de logs de transacciones. 
* **Recuperación a un Punto en el Tiempo**: Configurado en modelo de recuperación `FULL` para simular desastres y restaurar la información a un segundo exacto antes de que ocurra una corrupción o eliminación accidental.

---

## 2. Matriz de Control de Acceso basado en Roles (RBAC)

La seguridad del sistema no se valida en la capa web, sino que se delega directamente a las cuentas de base de datos en PostgreSQL. El inicio de sesión en Express se realiza conectando directamente el pool al motor con las credenciales del usuario, heredando los privilegios de su rol correspondiente:

| Tabla / Privilegio | Administrador (`rol_admin`) | Médico (`rol_medico`) | Recepcionista (`rol_recepcion`) |
| :--- | :---: | :---: | :---: |
| **`pacientes`** | SELECT, INSERT, UPDATE, DELETE | SELECT, INSERT, UPDATE | SELECT, INSERT, UPDATE |
| **`consultas`** | SELECT, INSERT, UPDATE, DELETE | SELECT, INSERT, UPDATE | SELECT, INSERT, UPDATE |
| **`expedientes`** *(Clínico)* | SELECT, INSERT, UPDATE, DELETE | SELECT, INSERT, UPDATE | **DENEGADO** |
| **`recetas`** *(Clínico)* | SELECT, INSERT, UPDATE, DELETE | SELECT, INSERT, UPDATE | **DENEGADO** |
| **`hospitalizaciones`** | SELECT, INSERT, UPDATE, DELETE | SELECT, INSERT, UPDATE | **DENEGADO** |
| **`facturas`** *(Económico)* | SELECT, INSERT, UPDATE, DELETE | **DENEGADO** | SELECT, INSERT, UPDATE |
| **`pagos`** *(Económico)* | SELECT, INSERT, UPDATE, DELETE | **DENEGADO** | SELECT, INSERT, UPDATE |
| **`log_usuarios`** | SELECT, INSERT, UPDATE, DELETE | **DENEGADO** | **DENEGADO** |

---

## 3. Registro de Correcciones Realizadas

Durante el diagnóstico e inicio del proyecto, se aplicaron tres correcciones críticas:

1. **PostgreSQL Tablespace Permissions Wrapper**: 
   * **Problema**: Al levantar el Docker en Windows, las carpetas de los tablespaces (`ts_datos`, `ts_index`, `ts_logs`) se montaban como propiedad de `root`. El motor PostgreSQL, al cambiar de usuario a `postgres`, devolvía un error `Operation not permitted` al tratar de cambiar los permisos del directorio.
   * **Solución**: Se agregó una rutina de pre-arranque en [docker-compose.yml](file:///e:/Proyectos_Antigravity/docker-compose.yml) que cambia los permisos y propietarios de las carpetas como `root` antes de arrancar los servicios de base de datos.
2. **Sintaxis en Trigger de PostgreSQL**:
   * **Problema**: En el archivo [database/postgres_init.sql](file:///e:/Proyectos_Antigravity/database/postgres_init.sql), la función `fn_log_usuarios_cambios()` utilizaba la palabra reservada `ELIF` en lugar de `ELSIF`, deteniendo la inicialización del contenedor.
   * **Solución**: Se reemplazó por la sintaxis estándar de PL/pgSQL (`ELSIF`).
3. **Enlace en Vista de Pacientes**:
   * **Problema**: En [views/pacientes.ejs](file:///e:/Proyectos_Antigravity/views/pacientes.ejs), el botón de acciones "Historial Clínico" de la tabla de pacientes apuntaba a una ruta muerta (`/pacientes/expediente/:id`), causando un error 404 al presionarse.
   * **Solución**: Se cambió el enlace a `/consultas?buscar_paciente_id=<%= p.id_paciente %>`, lo cual redirige al usuario y despliega de inmediato el expediente correspondiente utilizando el motor clínico existente.

---

## 4. Guía de Ejecución Rápida

1. **Levantar Entorno**:
   ```bash
   docker compose up -d
   ```
2. **Instalar dependencias e iniciar app**:
   ```bash
   npm install
   npm run dev
   ```
3. **Acceder**: Navegar a `http://localhost:3000` con cualquiera de las siguientes credenciales:
   * **Admin**: `admin_db_user` / `admin123`
   * **Médico**: `medico_db_user` / `medico123`
   * **Recepción**: `recepcion_db_user` / `recepcion123`
