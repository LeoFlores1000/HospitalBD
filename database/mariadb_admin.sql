-- ==========================================
-- BLOQUE 3: MariaDB - OPTIMIZACIÓN, AUDITORÍA Y MANTENIMIENTO
-- ==========================================

-- 1. AUDITORÍA (Creación de las 2 Tablas de Auditoría)

-- Tabla A: Bitácora de accesos del sistema
CREATE TABLE bitacora_accesos (
    id_acceso INT AUTO_INCREMENT PRIMARY KEY,
    usuario VARCHAR(100) NOT NULL,
    fecha_acceso TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    ip_cliente VARCHAR(45) NOT NULL,
    evento_resultado VARCHAR(20) NOT NULL -- 'EXITOSO', 'FALLIDO'
) ENGINE=InnoDB;

-- Tabla B: Historial detallado de cambios en tablas críticas
CREATE TABLE auditoria_cambios (
    id_auditoria INT AUTO_INCREMENT PRIMARY KEY,
    tabla_afectada VARCHAR(100) NOT NULL,
    accion VARCHAR(10) NOT NULL, -- 'INSERT', 'UPDATE', 'DELETE'
    registro_id INT NOT NULL,
    valor_anterior TEXT DEFAULT NULL,
    valor_nuevo TEXT DEFAULT NULL,
    usuario_db VARCHAR(100) NOT NULL,
    fecha_cambio TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;


-- --- 5 Triggers de Auditoría (Tablas Críticas: pacientes, consultas, facturas) ---

DELIMITER $$

-- Trigger 1: Auditoría de Inserciones en Pacientes
CREATE TRIGGER trg_audit_paciente_insert
AFTER INSERT ON pacientes
FOR EACH ROW
BEGIN
    INSERT INTO auditoria_cambios (tabla_afectada, accion, registro_id, valor_anterior, valor_nuevo, usuario_db)
    VALUES (
        'pacientes', 
        'INSERT', 
        NEW.id_paciente, 
        NULL, 
        CONCAT('Nombre: ', NEW.nombre, ', Tel: ', COALESCE(NEW.telefono, 'N/D')),
        USER()
    );
END$$

-- Trigger 2: Auditoría de Modificaciones en Pacientes
CREATE TRIGGER trg_audit_paciente_update
AFTER UPDATE ON pacientes
FOR EACH ROW
BEGIN
    INSERT INTO auditoria_cambios (tabla_afectada, accion, registro_id, valor_anterior, valor_nuevo, usuario_db)
    VALUES (
        'pacientes', 
        'UPDATE', 
        NEW.id_paciente, 
        CONCAT('Nombre: ', OLD.nombre, ', Tel: ', COALESCE(OLD.telefono, 'N/D')),
        CONCAT('Nombre: ', NEW.nombre, ', Tel: ', COALESCE(NEW.telefono, 'N/D')),
        USER()
    );
END$$

-- Trigger 3: Auditoría de Eliminaciones en Pacientes
CREATE TRIGGER trg_audit_paciente_delete
AFTER DELETE ON pacientes
FOR EACH ROW
BEGIN
    INSERT INTO auditoria_cambios (tabla_afectada, accion, registro_id, valor_anterior, valor_nuevo, usuario_db)
    VALUES (
        'pacientes', 
        'DELETE', 
        OLD.id_paciente, 
        CONCAT('Nombre: ', OLD.nombre, ', Tel: ', COALESCE(OLD.telefono, 'N/D')),
        NULL,
        USER()
    );
END$$

-- Trigger 4: Auditoría de Modificaciones de Citas/Consultas (Fechas o Estados)
CREATE TRIGGER trg_audit_consulta_update
AFTER UPDATE ON consultas
FOR EACH ROW
BEGIN
    IF (OLD.fecha != NEW.fecha OR OLD.id_estado != NEW.id_estado) THEN
        INSERT INTO auditoria_cambios (tabla_afectada, accion, registro_id, valor_anterior, valor_nuevo, usuario_db)
        VALUES (
            'consultas', 
            'UPDATE', 
            NEW.id_consulta, 
            CONCAT('Fecha: ', OLD.fecha, ', Estado: ', OLD.id_estado),
            CONCAT('Fecha: ', NEW.fecha, ', Estado: ', NEW.id_estado),
            USER()
        );
    END IF;
END$$

-- Trigger 5: Auditoría de Cambios en Facturación (Cobro y cambio de Estado a Pagada)
CREATE TRIGGER trg_audit_facturas_update
AFTER UPDATE ON facturas
FOR EACH ROW
BEGIN
    IF (OLD.pagada != NEW.pagada) THEN
        INSERT INTO auditoria_cambios (tabla_afectada, accion, registro_id, valor_anterior, valor_nuevo, usuario_db)
        VALUES (
            'facturas', 
            'UPDATE', 
            NEW.id_factura, 
            CONCAT('Total: ', OLD.total, ', Pagada: ', OLD.pagada),
            CONCAT('Total: ', NEW.total, ', Pagada: ', NEW.pagada),
            USER()
        );
    END IF;
END$$

DELIMITER ;


-- 2. OPTIMIZACIÓN (10 Índices Requeridos)
-- Se aplican sobre llaves foráneas, fechas y campos de búsqueda de texto frecuentes.

CREATE INDEX idx_pacientes_nombre ON pacientes(nombre);
CREATE INDEX idx_medicos_especialidad ON medicos(id_especialidad);
CREATE INDEX idx_consultas_fecha ON consultas(fecha);
CREATE INDEX idx_consultas_paciente ON consultas(id_paciente);
CREATE INDEX idx_consultas_medico ON consultas(id_medico);
CREATE INDEX idx_recetas_consulta ON recetas(id_consulta);
CREATE INDEX idx_recetas_medicamento ON recetas(id_medicamento);
CREATE INDEX idx_hospitalizaciones_paciente ON hospitalizaciones(id_paciente);
CREATE INDEX idx_facturas_paciente ON facturas(id_paciente);
CREATE INDEX idx_pagos_factura ON pagos(id_factura);


-- 3. MANTENIMIENTO Y DIAGNÓSTICO (Ejemplos SQL)

-- A) Uso de EXPLAIN para analizar el plan de ejecución de una consulta lenta
-- Este comando analiza la búsqueda de consultas agendadas filtradas por médico y fecha
EXPLAIN SELECT c.id_consulta, p.nombre AS paciente, m.nombre AS medico, c.fecha 
FROM consultas c 
JOIN pacientes p ON c.id_paciente = p.id_paciente
JOIN medicos m ON c.id_medico = m.id_medico
WHERE m.nombre LIKE '%Carlos%' AND c.fecha BETWEEN '2026-05-01' AND '2026-05-31';

-- B) Comandos para reorganizar índices, liberar espacio en disco y optimizar tablas
OPTIMIZE TABLE pacientes;
OPTIMIZE TABLE consultas;
OPTIMIZE TABLE facturas;
OPTIMIZE TABLE pagos;

-- Nota complementaria de MariaDB para reconstrucción/análisis
ANALYZE TABLE pacientes, consultas, facturas, pagos;


-- 4. PRÁCTICA DE ALMACENAMIENTO OBLIGATORIA (Mover una tabla a otro Tablespace de manera física en InnoDB)

-- Método A: Uso directo del comando InnoDB Tablespace en MariaDB
-- 1. Primero se debe crear el tablespace dentro del motor indicando su archivo de datos físicamente:
CREATE TABLESPACE ts_archivo_historico ADD DATAFILE 'ts_archivo_historico.ibd' ENGINE=InnoDB;

-- 2. Mover la tabla crítica (ejemplo: auditoria_cambios) al nuevo Tablespace de forma directa sin interrumpir su disponibilidad de consulta
ALTER TABLE auditoria_cambios TABLESPACE = ts_archivo_historico;


-- Método B: Desasociar e importar archivo físico (.ibd) - Procedimiento DBA Avanzado
-- Se usa cuando queremos mover físicamente los archivos del sistema operativo entre discos duros.

-- 1. Detener escrituras en la tabla de origen para preparar la copia:
-- FLUSH TABLES auditoria_cambios FOR EXPORT;
-- [En este punto, el administrador copia físicamente el archivo 'auditoria_cambios.ibd' al nuevo disco]

-- 2. Liberar el bloqueo:
-- UNLOCK TABLES;

-- 3. En la base de datos destino (o al reinstanciar), desasociar el tablespace actual de la tabla vacía existente:
-- ALTER TABLE auditoria_cambios DISCARD TABLESPACE;
-- [El administrador pega el archivo 'auditoria_cambios.ibd' dentro de la carpeta física de la base de datos correspondiente]

-- 4. Importar y validar el nuevo archivo del tablespace:
-- ALTER TABLE auditoria_cambios IMPORT TABLESPACE;
