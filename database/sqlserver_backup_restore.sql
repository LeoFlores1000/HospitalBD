-- ============================================================================
-- BLOQUE 4: MICROSOFT SQL SERVER - SEGURIDAD, RESPALDOS Y RECUPERACIÓN (T-SQL)
-- ============================================================================

-- IMPORTANTE: Para realizar Point-in-Time Recovery y respaldar logs de transacciones,
-- la base de datos DEBE estar configurada bajo el modelo de recuperación COMPLETA (FULL).

USE master;
GO

-- Configurar la base de datos en modelo de recuperación FULL
ALTER DATABASE HospitalDB SET RECOVERY FULL;
GO

-- Asegurar que existan directorios físicos de backups de SQL Server (en Windows)
-- NOTA: Ajustar ruta física según el servidor ('C:\Backups\' es la ruta por defecto).
-- Si se ejecuta dentro de un contenedor Docker Linux, la ruta típica es '/var/opt/mssql/data/HospitalDB_Full.bak'.


-- ============================================================================
-- PARTE 1: SCRIPTS INDEPENDIENTES DE RESPALDO (BACKUPS)
-- ============================================================================

-- A) RESPALDO COMPLETO (FULL BACKUP)
-- Crea una instantánea completa de toda la base de datos en su estado actual.
BACKUP DATABASE HospitalDB
TO DISK = 'C:\Backups\HospitalDB_Full.bak'
WITH FORMAT,
     MEDIANAME = 'HospitalDB_Backups',
     NAME = 'Respaldo Completo de HospitalDB',
     STATS = 10;
GO


-- B) RESPALDO DIFERENCIAL (DIFFERENTIAL BACKUP)
-- Respalda únicamente los datos modificados desde el último respaldo completo.
BACKUP DATABASE HospitalDB
TO DISK = 'C:\Backups\HospitalDB_Diff.bak'
WITH DIFFERENTIAL,
     NAME = 'Respaldo Diferencial de HospitalDB',
     STATS = 10;
GO


-- C) RESPALDO DEL LOG DE TRANSACCIONES (TRANSACTION LOG BACKUP)
-- Respalda los registros de transacciones escritas, permitiendo vaciar el log de transacciones.
BACKUP LOG HospitalDB
TO DISK = 'C:\Backups\HospitalDB_Log.bak'
WITH NAME = 'Respaldo de Log de Transacciones de HospitalDB',
     STATS = 10;
GO


-- ============================================================================
-- PARTE 2: SIMULACIÓN DE ESCENARIO DE FALLO Y RECUPERACIÓN A UN PUNTO EN EL TIEMPO
-- ============================================================================

-- --- PASO 1: Simulación de Operaciones Clínicas ---
USE HospitalDB;
GO

-- Se registra un paciente inicial antes de la simulación
INSERT INTO Pacientes (Nombre, Telefono) VALUES ('Paciente Original', '555-1111');
GO

-- Hacemos un Backup Full en este momento
BACKUP DATABASE HospitalDB TO DISK = 'C:\Backups\HospitalDB_Restore_Full.bak' WITH FORMAT;
GO

-- Transacción A: El doctor escribe un registro clínico vital
WAITFOR DELAY '00:00:02'; -- Simula transcurso del tiempo
INSERT INTO Pacientes (Nombre, Telefono) VALUES ('Paciente Critico A Guardar', '555-2222');
GO

-- Guardamos la hora exacta de esta transacción estable (antes del desastre)
-- EJEMPLO: Supongamos que la hora actual del servidor en este instante es '2026-05-26 17:40:00'
-- SELECT GETDATE(); -- Guardamos este valor (ej. @HoraEstable = '2026-05-26 17:40:00')

-- Transacción B (DESASTRE): Un error administrativo o script erróneo borra datos críticos o inyecta datos corruptos
WAITFOR DELAY '00:00:02'; 
UPDATE Pacientes SET Nombre = 'DATO CORRUPTO GENERAL' WHERE Nombre IS NOT NULL; -- Desastre total
GO


-- --- PASO 2: SECUENCIA DE RESTAURACIÓN ANTE EL FALLO (Point-in-Time Recovery) ---

-- Para realizar la restauración, primero debemos desconectar a los usuarios y respaldar el Log Activo actual
-- (Tail-Log Backup) para no perder ninguna transacción de último minuto.
USE master;
GO

ALTER DATABASE HospitalDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
GO

-- Tail-Log Backup (Respaldo de la cola del log de transacciones)
BACKUP LOG HospitalDB
TO DISK = 'C:\Backups\HospitalDB_TailLog.bak'
WITH NO_TRUNCATE, 
     NOFORMAT,
     NAME = 'Respaldo Cola de Log ante Desastre';
GO

-- Secuencia de restauración cronológica:
-- 1. Restaurar el Respaldo Completo (Full) indicando NORECOVERY para permitir la aplicación de diferenciales/logs.
RESTORE DATABASE HospitalDB
FROM DISK = 'C:\Backups\HospitalDB_Restore_Full.bak'
WITH NORECOVERY, REPLACE;
GO

-- 2. Restaurar el Respaldo Diferencial (si existiese) con NORECOVERY.
-- RESTORE DATABASE HospitalDB
-- FROM DISK = 'C:\Backups\HospitalDB_Diff.bak'
-- WITH NORECOVERY;
-- GO

-- 3. Aplicar el Log de transacciones (o Tail-Log) deteniendo la recuperación en el punto de tiempo exacto 
-- justo antes del desastre ('2026-05-26 17:40:00') e indicando RECOVERY para abrir la base de datos de nuevo.
RESTORE LOG HospitalDB
FROM DISK = 'C:\Backups\HospitalDB_TailLog.bak'
WITH STOPAT = '2026-05-26 17:40:00', -- Especificar la hora exacta estable en formato YYYY-MM-DD HH:MM:SS
     RECOVERY;
GO

-- Regresar la base de datos a su modo multiusuario estándar
ALTER DATABASE HospitalDB SET MULTI_USER;
GO

-- Validar que la base de datos contiene 'Paciente Original' y 'Paciente Critico A Guardar' pero NO el desastre 'DATO CORRUPTO GENERAL'.
-- USE HospitalDB;
-- SELECT * FROM Pacientes;
