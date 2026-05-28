require('dotenv').config();
const express = require('express');
const session = require('express-session');
const path = require('path');
const db = require('./db');

const app = express();
const PORT = process.env.PORT || 3000;

// Configuración de motor de vistas EJS y archivos estáticos
app.set('view engine', 'ejs');
app.set('views', path.join(__dirname, 'views'));
app.use(express.static(path.join(__dirname, 'public')));
app.use(express.urlencoded({ extended: true }));
app.use(express.json());

// Configuración de sesiones en memoria
app.use(session({
    secret: process.env.SESSION_SECRET || 'hospital_secret_key_123',
    resave: false,
    saveUninitialized: false,
    cookie: { maxAge: 1000 * 60 * 60 } // Sesión activa por 1 hora
}));

/**
 * Middleware para asegurar que la sesión tenga credenciales del SGBD
 */
function requireLogin(req, res, next) {
    if (!req.session.dbUser || !req.session.dbPassword) {
        return res.redirect('/login');
    }
    // Compartir datos de usuario con todas las vistas locales
    res.locals.user = {
        username: req.session.dbUser,
        roleName: req.session.roleName,
        flags: req.session.roleFlags
    };
    next();
}

// ==========================================
// RUTAS DE AUTENTICACIÓN (DYNAMIC LOGIN)
// ==========================================

app.get('/login', (req, res) => {
    if (req.session.dbUser) {
        return res.redirect('/dashboard');
    }
    res.render('login', { error: null });
});

app.post('/login', async (req, res) => {
    const { username, password } = req.body;

    try {
        // 1. Intentar obtener el pool y probar la conexión real contra PostgreSQL
        const pool = db.getPool(username, password);
        const client = await pool.connect();
        
        // 2. Si se conecta, liberar la conexión de prueba inmediatamente
        client.release();

        // 3. Consultar los roles heredados de base de datos para mapeo dinámico
        // Usamos pg_has_role para consultar el catálogo del sistema nativamente sin privilegios de tabla adicionales.
        const roleQuery = `
            SELECT 
                pg_has_role(CURRENT_USER, 'rol_admin', 'member') AS is_admin,
                pg_has_role(CURRENT_USER, 'rol_medico', 'member') AS is_medico,
                pg_has_role(CURRENT_USER, 'rol_recepcion', 'member') AS is_recepcion;
        `;
        const testRes = await pool.query(roleQuery);
        const { is_admin, is_medico, is_recepcion } = testRes.rows[0];

        // 4. Guardar credenciales y roles mapeados en la sesión del servidor
        req.session.dbUser = username;
        req.session.dbPassword = password;
        req.session.roleFlags = {
            isAdmin: is_admin,
            isMedico: is_medico,
            isRecepcion: is_recepcion
        };

        if (is_admin) req.session.roleName = 'Administrador';
        else if (is_medico) req.session.roleName = 'Médico Clínico';
        else if (is_recepcion) req.session.roleName = 'Recepcionista';
        else req.session.roleName = 'Usuario DB';

        console.log(`[SGBD Auth] Conexión exitosa para el usuario DB: ${username} con rol: ${req.session.roleName}`);
        res.redirect('/dashboard');

    } catch (err) {
        console.error('[SGBD Auth] Error de autenticación directa:', err.message);
        res.render('login', { 
            error: 'No se pudo conectar a PostgreSQL. Verifica que el usuario y la contraseña existan en el SGBD.' 
        });
    }
});

app.get('/logout', (req, res) => {
    req.session.destroy(() => {
        res.redirect('/login');
    });
});


// ==========================================
// DASHBOARD (VISTAS DEL MOTOR PRINCIPAL)
// ==========================================

app.get('/dashboard', requireLogin, async (req, res) => {
    let citas = [], camas = [], ingresos = null;
    let errorCitas = null, errorCamas = null, errorFacturas = null;
    let citasCount = 0, camasCount = 0, facturasCount = 0;

    // Ejecutar consultas de forma segura con try-catch para capturar restricciones de roles (GRANT/REVOKE)
    
    // Vista 1: Citas del día (Acceso: Admin, Médico, Recepción)
    try {
        const resCitas = await db.query(req.session, 'SELECT * FROM vista_citas_del_dia LIMIT 10');
        citas = resCitas.rows;
        citasCount = citas.length;
    } catch (err) {
        errorCitas = `Acceso denegado: ${err.message}`;
        citasCount = null;
    }

    // Vista 2: Camas ocupadas (Acceso: Admin, Médico. Bloqueado para Recepción)
    try {
        const resCamas = await db.query(req.session, 'SELECT * FROM vista_ocupacion_camas');
        camas = resCamas.rows;
        camasCount = camas.length;
    } catch (err) {
        errorCamas = `Acceso denegado por el SGBD: ${err.message}`;
        camasCount = null;
    }

    // Vista 5: Ingresos de facturación (Acceso: Admin, Recepción. Bloqueado para Médicos)
    try {
        const resFacturas = await db.query(req.session, 'SELECT * FROM vista_ingresos_facturacion');
        if (resFacturas.rows.length > 0) {
            ingresos = resFacturas.rows[0];
            facturasCount = ingresos.total_facturas;
        }
    } catch (err) {
        errorFacturas = `Acceso denegado por el SGBD: ${err.message}`;
        facturasCount = null;
    }

    res.render('dashboard', {
        activePage: 'dashboard',
        citas,
        camas,
        ingresos,
        stats: {
            citasDelDia: citasCount,
            camasOcupadas: camasCount,
            facturasTotal: facturasCount
        },
        errorCitas,
        errorCamas,
        errorFacturas
    });
});


// ==========================================
// GESTIÓN DE PACIENTES (CRUD CON PROCEDIMIENTO ALMACENADO)
// ==========================================

app.get('/pacientes', requireLogin, async (req, res) => {
    try {
        const resPacientes = await db.query(req.session, 'SELECT * FROM pacientes ORDER BY id_paciente DESC');
        const resTipos = await db.query(req.session, 'SELECT * FROM tipos_sangre ORDER BY id_tipo_sangre');
        
        res.render('pacientes', {
            activePage: 'pacientes',
            pacientes: resPacientes.rows,
            tiposSangre: resTipos.rows,
            success: req.query.success || null,
            error: req.query.error || null
        });
    } catch (err) {
        res.render('pacientes', {
            activePage: 'pacientes',
            pacientes: [],
            tiposSangre: [],
            success: null,
            error: `Error al leer pacientes del gestor: ${err.message}`
        });
    }
});

app.post('/pacientes/crear', requireLogin, async (req, res) => {
    const { nombre, fecha_nacimiento, id_tipo_sangre, telefono } = req.body;
    
    try {
        // Ejecución segura de procedimiento almacenado
        await db.query(
            req.session, 
            'CALL registrar_paciente($1, $2, $3, $4)', 
            [nombre, fecha_nacimiento, parseInt(id_tipo_sangre), telefono]
        );
        res.redirect('/pacientes?success=' + encodeURIComponent('Paciente registrado exitosamente. ¡Expediente inicializado por trigger/SP!'));
    } catch (err) {
        console.error('[SGBD Error] Error ejecutando registrar_paciente:', err.message);
        res.redirect('/pacientes?error=' + encodeURIComponent(err.message));
    }
});


// ==========================================
// GESTIÓN DE MÉDICOS (CRUD CON PROCEDIMIENTO ALMACENADO)
// ==========================================

app.get('/medicos', requireLogin, async (req, res) => {
    try {
        const resMedicos = await db.query(
            req.session, 
            `SELECT m.id_medico, m.nombre, m.cedula, m.telefono, e.nombre AS especialidad 
             FROM medicos m 
             LEFT JOIN especialidades e ON m.id_especialidad = e.id_especialidad 
             ORDER BY m.id_medico DESC`
        );
        const resEsp = await db.query(req.session, 'SELECT * FROM especialidades ORDER BY nombre');

        res.render('medicos', {
            activePage: 'medicos',
            medicos: resMedicos.rows,
            especialidades: resEsp.rows,
            success: req.query.success || null,
            error: req.query.error || null
        });
    } catch (err) {
        res.render('medicos', {
            activePage: 'medicos',
            medicos: [],
            especialidades: [],
            success: null,
            error: `Error al leer médicos del gestor: ${err.message}`
        });
    }
});

app.post('/medicos/crear', requireLogin, async (req, res) => {
    const { nombre, id_especialidad, cedula, telefono } = req.body;

    try {
        // Ejecución de procedimiento almacenado para registrar médico
        await db.query(
            req.session, 
            'CALL registrar_medico($1, $2, $3, $4)', 
            [nombre, parseInt(id_especialidad), cedula, telefono]
        );
        res.redirect('/medicos?success=' + encodeURIComponent('Médico registrado exitosamente.'));
    } catch (err) {
        console.error('[SGBD Error] Error ejecutando registrar_medico:', err.message);
        res.redirect('/medicos?error=' + encodeURIComponent(err.message));
    }
});


// ==========================================
// AGENDA Y EXPEDIENTES (CONFIDENCIALIDAD DEL SGBD)
// ==========================================

app.get('/consultas', requireLogin, async (req, res) => {
    const selectedPacienteId = req.query.buscar_paciente_id || null;
    let expediente = null;
    let errorExpediente = null;

    try {
        // Cargar listas operativas para formularios
        const resPacientes = await db.query(req.session, 'SELECT id_paciente, nombre FROM pacientes ORDER BY nombre');
        const resMedicos = await db.query(
            req.session, 
            `SELECT m.id_medico, m.nombre, e.nombre as especialidad 
             FROM medicos m 
             JOIN especialidades e ON m.id_especialidad = e.id_especialidad 
             ORDER BY m.nombre`
        );
        const resEstados = await db.query(req.session, 'SELECT id_estado, nombre FROM estados_consulta ORDER BY id_estado');
        
        // Historial completo de citas
        const resConsultas = await db.query(
            req.session,
            `SELECT c.id_consulta, p.nombre AS paciente_nombre, m.nombre AS medico_nombre, 
                    c.fecha, c.diagnostico, e.nombre AS estado_nombre 
             FROM consultas c 
             JOIN pacientes p ON c.id_paciente = p.id_paciente 
             JOIN medicos m ON c.id_medico = m.id_medico 
             JOIN estados_consulta e ON c.id_estado = e.id_estado 
             ORDER BY c.fecha DESC`
        );

        // Si se solicitó ver un expediente, realizar consulta con protección de rol del SGBD
        if (selectedPacienteId) {
            try {
                const resExp = await db.query(
                    req.session,
                    `SELECT e.id_expediente, p.nombre AS paciente_nombre, e.historial_alergias, e.observaciones 
                     FROM expedientes e 
                     JOIN pacientes p ON e.id_paciente = p.id_paciente 
                     WHERE e.id_paciente = $1`,
                    [parseInt(selectedPacienteId)]
                );
                if (resExp.rows.length > 0) {
                    expediente = resExp.rows[0];
                }
            } catch (err) {
                // Capturar denegación de privilegios (SGBD intercepta la lectura de la tabla expedientes)
                errorExpediente = err.message;
            }
        }

        res.render('consultas', {
            activePage: 'consultas',
            pacientes: resPacientes.rows,
            medicos: resMedicos.rows,
            estados: resEstados.rows,
            consultas: resConsultas.rows,
            selectedPacienteId,
            expediente,
            errorExpediente,
            success: req.query.success || null,
            error: req.query.error || null
        });

    } catch (err) {
        res.render('consultas', {
            activePage: 'consultas',
            pacientes: [],
            medicos: [],
            estados: [],
            consultas: [],
            selectedPacienteId: null,
            expediente: null,
            errorExpediente: null,
            success: null,
            error: `Error general en el módulo clínico: ${err.message}`
        });
    }
});

app.post('/consultas/crear', requireLogin, async (req, res) => {
    const { id_paciente, id_medico, fecha, id_estado } = req.body;

    try {
        // Ejecutar procedimiento almacenado de agendado de cita
        await db.query(
            req.session, 
            'CALL agendar_consulta($1, $2, $3, $4)', 
            [parseInt(id_paciente), parseInt(id_medico), fecha, parseInt(id_estado)]
        );
        res.redirect('/consultas?success=' + encodeURIComponent('Consulta agendada exitosamente en la base de datos.'));
    } catch (err) {
        console.error('[SGBD Error] Error agendando consulta:', err.message);
        res.redirect('/consultas?error=' + encodeURIComponent(err.message));
    }
});

app.get('/consultas/buscar-expediente', requireLogin, (req, res) => {
    res.redirect(`/consultas?buscar_paciente_id=${req.query.buscar_paciente_id}`);
});

// Redireccionar raíz
app.get('/', (req, res) => {
    res.redirect('/login');
});

// Inicialización del Servidor Express
app.listen(PORT, () => {
    console.log(`=============================================================`);
    console.log(`[Express Server] Corriendo localmente en http://localhost:${PORT}`);
    console.log(`[Database Target] Apuntando a PostgreSQL en ${process.env.DB_HOST || 'localhost'}:${process.env.DB_PORT || 5432}`);
    console.log(`=============================================================`);
});
