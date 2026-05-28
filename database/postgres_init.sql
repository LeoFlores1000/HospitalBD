-- ==========================================
-- BLOQUE 1: PostgreSQL - NÚCLEO Y BASE DE LA APP
-- ==========================================

-- 1. CREACIÓN DE TABLESPACES (Rutas internas del contenedor Docker)
-- Nota: Estas carpetas se montan en el docker-compose para garantizar permisos del usuario postgres.
CREATE TABLESPACE ts_datos LOCATION '/var/lib/postgresql/ts_datos';
CREATE TABLESPACE ts_index LOCATION '/var/lib/postgresql/ts_index';
CREATE TABLESPACE ts_logs  LOCATION '/var/lib/postgresql/ts_logs';

-- 2. MODELO DE DATOS (15 Tablas Simplificadas)

-- --- CATÁLOGOS ---

CREATE TABLE especialidades (
    id_especialidad SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(100) NOT NULL,
    descripcion TEXT
) TABLESPACE ts_datos;

CREATE TABLE laboratorios (
    id_laboratorio SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(100) NOT NULL,
    pais VARCHAR(50)
) TABLESPACE ts_datos;

CREATE TABLE medicamentos (
    id_medicamento SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(100) NOT NULL,
    formula VARCHAR(150) NOT NULL,
    presentacion VARCHAR(50),
    id_laboratorio INT REFERENCES laboratorios(id_laboratorio) ON DELETE SET NULL
) TABLESPACE ts_datos;

CREATE TABLE tipos_sangre (
    id_tipo_sangre SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(5) NOT NULL
) TABLESPACE ts_datos;

CREATE TABLE estados_consulta (
    id_estado SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(50) NOT NULL
) TABLESPACE ts_datos;

-- --- OPERATIVAS Y USUARIOS ---

CREATE TABLE roles (
    id_rol SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(50) NOT NULL,
    descripcion VARCHAR(255)
) TABLESPACE ts_datos;

CREATE TABLE usuarios (
    id_usuario SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    username VARCHAR(50) UNIQUE NOT NULL,
    contrasena VARCHAR(100) NOT NULL,
    id_rol INT REFERENCES roles(id_rol)
) TABLESPACE ts_datos;

CREATE TABLE pacientes (
    id_paciente SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(150) NOT NULL,
    fecha_nacimiento DATE NOT NULL,
    id_tipo_sangre INT REFERENCES tipos_sangre(id_tipo_sangre),
    telefono VARCHAR(15)
) TABLESPACE ts_datos;

CREATE TABLE medicos (
    id_medico SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    nombre VARCHAR(150) NOT NULL,
    id_especialidad INT REFERENCES especialidades(id_especialidad),
    cedula VARCHAR(50) UNIQUE NOT NULL,
    telefono VARCHAR(15)
) TABLESPACE ts_datos;

CREATE TABLE consultas (
    id_consulta SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    id_paciente INT REFERENCES pacientes(id_paciente) ON DELETE CASCADE,
    id_medico INT REFERENCES medicos(id_medico) ON DELETE CASCADE,
    fecha TIMESTAMP NOT NULL,
    id_estado INT REFERENCES estados_consulta(id_estado),
    diagnostico TEXT
) TABLESPACE ts_datos;

CREATE TABLE expedientes (
    id_expediente SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    id_paciente INT UNIQUE REFERENCES pacientes(id_paciente) ON DELETE CASCADE,
    historial_alergias TEXT DEFAULT 'Ninguna',
    observaciones TEXT
) TABLESPACE ts_datos;

CREATE TABLE recetas (
    id_receta SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    id_consulta INT REFERENCES consultas(id_consulta) ON DELETE CASCADE,
    id_medicamento INT REFERENCES medicamentos(id_medicamento),
    dosis VARCHAR(100) NOT NULL,
    frecuencia VARCHAR(100) NOT NULL
) TABLESPACE ts_datos;

CREATE TABLE hospitalizaciones (
    id_hospitalizacion SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    id_paciente INT REFERENCES pacientes(id_paciente) ON DELETE CASCADE,
    cama VARCHAR(10) NOT NULL,
    fecha_ingreso TIMESTAMP NOT NULL DEFAULT NOW(),
    fecha_egreso TIMESTAMP
) TABLESPACE ts_datos;

CREATE TABLE facturas (
    id_factura SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    id_paciente INT REFERENCES pacientes(id_paciente) ON DELETE CASCADE,
    subtotal NUMERIC(10,2) NOT NULL,
    iva NUMERIC(10,2) NOT NULL,
    total NUMERIC(10,2) NOT NULL,
    pagada BOOLEAN DEFAULT FALSE
) TABLESPACE ts_datos;

CREATE TABLE pagos (
    id_pago SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    id_factura INT REFERENCES facturas(id_factura) ON DELETE CASCADE,
    fecha_pago TIMESTAMP NOT NULL DEFAULT NOW(),
    monto NUMERIC(10,2) NOT NULL,
    metodo_pago VARCHAR(50) NOT NULL
) TABLESPACE ts_datos;

-- --- BITÁCORA DEL SISTEMA ---
CREATE TABLE log_usuarios (
    id_log SERIAL PRIMARY KEY USING INDEX TABLESPACE ts_index,
    id_usuario INT,
    username VARCHAR(50),
    accion VARCHAR(10),
    fecha TIMESTAMP DEFAULT NOW()
) TABLESPACE ts_logs;


-- 3. OBJETOS PROGRAMADOS REQUERIDOS

-- --- 5 Vistas ---

-- V1: Citas agendadas para el día de hoy
CREATE VIEW vista_citas_del_dia AS
SELECT c.id_consulta, p.nombre AS paciente, m.nombre AS medico, c.fecha, e.nombre AS estado
FROM consultas c
JOIN pacientes p ON c.id_paciente = p.id_paciente
JOIN medicos m ON c.id_medico = m.id_medico
JOIN estados_consulta e ON c.id_estado = e.id_estado
WHERE c.fecha::DATE = CURRENT_DATE;

-- V2: Ocupación de camas actual (pacientes hospitalizados sin egresar)
CREATE VIEW vista_ocupacion_camas AS
SELECT h.id_hospitalizacion, p.nombre AS paciente, h.cama, h.fecha_ingreso
FROM hospitalizaciones h
JOIN pacientes p ON h.id_paciente = p.id_paciente
WHERE h.fecha_egreso IS NULL OR h.fecha_egreso > NOW();

-- V3: Reporte de recetas médicas emitidas
CREATE VIEW vista_recetas_detalladas AS
SELECT r.id_receta, p.nombre AS paciente, m.nombre AS medico, med.nombre AS medicamento, r.dosis, r.frecuencia
FROM recetas r
JOIN consultas c ON r.id_consulta = c.id_consulta
JOIN pacientes p ON c.id_paciente = p.id_paciente
JOIN medicos m ON c.id_medico = m.id_medico
JOIN medicamentos med ON r.id_medicamento = med.id_medicamento;

-- V4: Expedientes completos de pacientes
CREATE VIEW vista_expedientes_completos AS
SELECT p.id_paciente, p.nombre, p.fecha_nacimiento, ts.nombre AS tipo_sangre, e.historial_alergias, e.observaciones
FROM pacientes p
LEFT JOIN expedientes e ON p.id_paciente = e.id_paciente
LEFT JOIN tipos_sangre ts ON p.id_tipo_sangre = ts.id_tipo_sangre;

-- V5: Estado de facturación e ingresos globales
CREATE VIEW vista_ingresos_facturacion AS
SELECT 
    COALESCE(SUM(CASE WHEN pagada = TRUE THEN total ELSE 0 END), 0) AS total_recaudado,
    COALESCE(SUM(CASE WHEN pagada = FALSE THEN total ELSE 0 END), 0) AS total_pendiente,
    COUNT(id_factura) AS total_facturas
FROM facturas;


-- --- 5 Procedimientos Almacenados ---

-- P1: Registrar un paciente con expediente inicializado de forma automática
CREATE OR REPLACE PROCEDURE registrar_paciente(
    p_nombre VARCHAR, 
    p_fecha_nacimiento DATE, 
    p_id_tipo_sangre INT, 
    p_telefono VARCHAR
)
LANGUAGE plpgsql AS $$
DECLARE
    v_paciente_id INT;
BEGIN
    INSERT INTO pacientes (nombre, fecha_nacimiento, id_tipo_sangre, telefono)
    VALUES (p_nombre, p_fecha_nacimiento, p_id_tipo_sangre, p_telefono)
    RETURNING id_paciente INTO v_paciente_id;
    
    INSERT INTO expedientes (id_paciente, historial_alergias, observaciones)
    VALUES (v_paciente_id, 'Ninguna declarada', 'Expediente clínico inicializado mediante procedimiento.');
END;
$$;

-- P2: Registrar un médico
CREATE OR REPLACE PROCEDURE registrar_medico(
    p_nombre VARCHAR, 
    p_id_especialidad INT, 
    p_cedula VARCHAR, 
    p_telefono VARCHAR
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO medicos (nombre, id_especialidad, cedula, telefono)
    VALUES (p_nombre, p_id_especialidad, p_cedula, p_telefono);
END;
$$;

-- P3: Agendar una nueva consulta médica
CREATE OR REPLACE PROCEDURE agendar_consulta(
    p_id_paciente INT, 
    p_id_medico INT, 
    p_fecha TIMESTAMP, 
    p_id_estado INT
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO consultas (id_paciente, id_medico, fecha, id_estado, diagnostico)
    VALUES (p_id_paciente, p_id_medico, p_fecha, p_id_estado, 'Pendiente de revisión');
END;
$$;

-- P4: Generar una factura para un paciente
CREATE OR REPLACE PROCEDURE generar_factura(
    p_id_paciente INT, 
    p_subtotal NUMERIC, 
    p_iva NUMERIC, 
    p_total NUMERIC
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO facturas (id_paciente, subtotal, iva, total, pagada)
    VALUES (p_id_paciente, p_subtotal, p_iva, p_total, FALSE);
END;
$$;

-- P5: Registrar un pago de factura
CREATE OR REPLACE PROCEDURE registrar_pago(
    p_id_factura INT, 
    p_monto NUMERIC, 
    p_metodo_pago VARCHAR
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO pagos (id_factura, monto, metodo_pago)
    VALUES (p_id_factura, p_monto, p_metodo_pago);
END;
$$;


-- --- 5 Triggers ---

-- T1: Actualizar de forma automática el estado de la factura (pagada) al registrar pagos
CREATE OR REPLACE FUNCTION fn_actualizar_factura_pago()
RETURNS TRIGGER AS $$
DECLARE
    v_total_pagos NUMERIC;
    v_total_factura NUMERIC;
BEGIN
    SELECT COALESCE(SUM(monto), 0) INTO v_total_pagos FROM pagos WHERE id_factura = NEW.id_factura;
    SELECT total INTO v_total_factura FROM facturas WHERE id_factura = NEW.id_factura;
    
    IF v_total_pagos >= v_total_factura THEN
        UPDATE facturas SET pagada = TRUE WHERE id_factura = NEW.id_factura;
    ELSE
        UPDATE facturas SET pagada = FALSE WHERE id_factura = NEW.id_factura;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_actualizar_factura_pago
AFTER INSERT OR UPDATE ON pagos
FOR EACH ROW EXECUTE FUNCTION fn_actualizar_factura_pago();

-- T2: Evitar que el mismo médico sea asignado a dos citas en la misma fecha y hora exacta
CREATE OR REPLACE FUNCTION fn_evitar_citas_duplicadas()
RETURNS TRIGGER AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM consultas 
        WHERE id_medico = NEW.id_medico 
          AND fecha = NEW.fecha 
          AND id_consulta <> COALESCE(NEW.id_consulta, -1)
    ) THEN
        RAISE EXCEPTION 'El médico ya tiene una consulta programada para este día y hora.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_evitar_citas_duplicadas
BEFORE INSERT OR UPDATE ON consultas
FOR EACH ROW EXECUTE FUNCTION fn_evitar_citas_duplicadas();

-- T3: Validar que la fecha de egreso sea mayor o igual que la de ingreso
CREATE OR REPLACE FUNCTION fn_validar_fecha_hospitalizacion()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.fecha_egreso IS NOT NULL AND NEW.fecha_egreso < NEW.fecha_ingreso THEN
        RAISE EXCEPTION 'Error lógico: La fecha de egreso no puede ser menor a la fecha de ingreso.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_validar_fecha_hospitalizacion
BEFORE INSERT OR UPDATE ON hospitalizaciones
FOR EACH ROW EXECUTE FUNCTION fn_validar_fecha_hospitalizacion();

-- T4: Auditoría de cambios sobre la tabla de usuarios (logs a tablespace ts_logs)
CREATE OR REPLACE FUNCTION fn_log_usuarios_cambios()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO log_usuarios (id_usuario, username, accion)
        VALUES (NEW.id_usuario, NEW.username, 'CREATE');
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO log_usuarios (id_usuario, username, accion)
        VALUES (NEW.id_usuario, NEW.username, 'UPDATE');
    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO log_usuarios (id_usuario, username, accion)
        VALUES (OLD.id_usuario, OLD.username, 'DELETE');
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_log_usuarios_cambios
AFTER INSERT OR UPDATE OR DELETE ON usuarios
FOR EACH ROW EXECUTE FUNCTION fn_log_usuarios_cambios();

-- T5: Completar automáticamente el estado de una consulta (marcar como Atendida = Estado 3) al emitir su receta
CREATE OR REPLACE FUNCTION fn_completar_consulta_por_receta()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE consultas SET id_estado = 3 WHERE id_consulta = NEW.id_consulta;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_completar_consulta_por_receta
AFTER INSERT ON recetas
FOR EACH ROW EXECUTE FUNCTION fn_completar_consulta_por_receta();


-- 4. SEGURIDAD Y PRIVILEGIOS DE ROLES DE BASE DE DATOS

-- Crear los roles con niveles diferenciados
CREATE ROLE rol_admin;
CREATE ROLE rol_medico;
CREATE ROLE rol_recepcion;

-- Otorgar accesos globales al Administrador
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO rol_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO rol_admin;
GRANT ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA public TO rol_admin;
GRANT ALL PRIVILEGES ON ALL PROCEDURES IN SCHEMA public TO rol_admin;

-- Otorgar accesos al Médico (Acceso clínico, lectura de catálogos, sin acceso a cobros o bitácoras)
GRANT USAGE ON SCHEMA public TO rol_medico;
GRANT SELECT ON TABLE especialidades, medicamentos, laboratorios, tipos_sangre, estados_consulta TO rol_medico;
GRANT SELECT, INSERT, UPDATE ON TABLE pacientes, medicos, consultas, expedientes, recetas, hospitalizaciones TO rol_medico;
GRANT USAGE, SELECT ON SEQUENCE pacientes_id_paciente_seq, medicos_id_medico_seq, consultas_id_consulta_seq, expedientes_id_expediente_seq, recetas_id_receta_seq, hospitalizaciones_id_hospitalizacion_seq TO rol_medico;
GRANT EXECUTE ON PROCEDURE agendar_consulta TO rol_medico;

-- Otorgar accesos a Recepción (Acceso administrativo, facturas, cobros, sin acceso a expedientes o recetas por confidencialidad)
GRANT USAGE ON SCHEMA public TO rol_recepcion;
GRANT SELECT ON TABLE medicos, especialidades, estados_consulta, tipos_sangre TO rol_recepcion;
GRANT SELECT, INSERT, UPDATE ON TABLE pacientes, consultas, facturas, pagos TO rol_recepcion;
GRANT USAGE, SELECT ON SEQUENCE pacientes_id_paciente_seq, consultas_id_consulta_seq, facturas_id_factura_seq, pagos_id_pago_seq TO rol_recepcion;
GRANT EXECUTE ON PROCEDURE registrar_paciente, agendar_consulta, generar_factura, registrar_pago TO rol_recepcion;

-- Crear usuarios/roles con permisos de login y contraseñas seguras para asociar a los roles grupales
CREATE USER admin_db_user WITH PASSWORD 'admin123';
GRANT rol_admin TO admin_db_user;

CREATE USER medico_db_user WITH PASSWORD 'medico123';
GRANT rol_medico TO medico_db_user;

CREATE USER recepcion_db_user WITH PASSWORD 'recepcion123';
GRANT rol_recepcion TO recepcion_db_user;

-- --- INSERCIÓN DE DATOS INICIALES ---

-- Llenar roles de aplicación (para el mapeo interno de la interfaz)
INSERT INTO roles (id_rol, nombre, descripcion) VALUES
(1, 'Administrador', 'Acceso total de infraestructura'),
(2, 'Médico', 'Acceso clínico y diagnósticos'),
(3, 'Recepcionista', 'Gestión de cobro y asignación de citas');

-- Llenar usuarios de base de datos
INSERT INTO usuarios (username, contrasena, id_rol) VALUES
('admin_db_user', 'admin123', 1),
('medico_db_user', 'medico123', 2),
('recepcion_db_user', 'recepcion123', 3);

-- Catálogos iniciales
INSERT INTO tipos_sangre (nombre) VALUES ('O+'), ('O-'), ('A+'), ('A-'), ('B+'), ('AB+');
INSERT INTO estados_consulta (nombre) VALUES ('Programada'), ('En Espera'), ('Atendida'), ('Cancelada');
INSERT INTO especialidades (nombre, descripcion) VALUES 
('Cardiología', 'Tratamiento del corazón'), 
('Pediatría', 'Atención infantil'), 
('Ginecología', 'Salud reproductiva femenina'),
('Medicina General', 'Atención primaria');

INSERT INTO laboratorios (nombre, pais) VALUES 
('Pfizer', 'EEUU'), 
('Roche', 'Suiza'), 
('Bayer', 'Alemania');

INSERT INTO medicamentos (nombre, formula, presentacion, id_laboratorio) VALUES 
('Paracetamol', 'Acetaminofén 500mg', 'Tableta', 3),
('Ibuprofeno', 'Ibuprofeno 400mg', 'Cápsula', 1),
('Amoxicilina', 'Amoxicilina 500mg', 'Suspensión', 2);

-- Médicos de prueba
INSERT INTO medicos (nombre, id_especialidad, cedula, telefono) VALUES
('Dr. Carlos Mendoza', 1, 'MED-1029', '555-0123'),
('Dra. Sofía Martínez', 4, 'MED-5544', '555-0456');

-- Pacientes iniciales
-- (Al insertar estos pacientes por INSERT convencional, el trigger no crea expediente por ser INSERT simple.
-- Los registraremos llamando al procedimiento almacenado para validar el correcto funcionamiento).
CALL registrar_paciente('Juan Pérez', '1990-05-15', 1, '555-9876');
CALL registrar_paciente('María Gómez', '1985-11-22', 3, '555-4321');
