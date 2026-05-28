const { Pool } = require('pg');

// Caché de pools para evitar recrear conexiones constantemente
const pools = new Map();

/**
 * Obtiene o crea un pool de conexiones específico para un usuario de la base de datos.
 * @param {string} username Usuario del SGBD
 * @param {string} password Contraseña del SGBD
 * @returns {Pool} Instancia del pool pg
 */
function getPool(username, password) {
    if (!username || !password) {
        throw new Error('Se requieren credenciales de base de datos.');
    }

    const cacheKey = username;
    if (pools.has(cacheKey)) {
        return pools.get(cacheKey);
    }

    const config = {
        host: process.env.DB_HOST || 'localhost',
        port: process.env.DB_PORT || 5432,
        database: process.env.DB_NAME || 'hospital_db',
        user: username,
        password: password,
        max: 10, // Límite de conexiones simultáneas por pool de usuario
        idleTimeoutMillis: 30000,
        connectionTimeoutMillis: 2000,
    };

    const newPool = new Pool(config);

    // Capturar errores en el pool para evitar que la app se caiga
    newPool.on('error', (err) => {
        console.error(`Error inesperado en el Pool de ${username}:`, err);
        pools.delete(cacheKey); // Eliminar del caché si falla
    });

    pools.set(cacheKey, newPool);
    return newPool;
}

/**
 * Ejecuta una consulta utilizando las credenciales del usuario de la sesión.
 * @param {object} session Objeto session de express
 * @param {string} text Consulta SQL
 * @param {array} params Parámetros de la consulta
 * @returns {Promise<object>} Resultado de la consulta
 */
async function query(session, text, params) {
    if (!session || !session.dbUser || !session.dbPassword) {
        throw new Error('Usuario no autenticado en la base de datos.');
    }
    const pool = getPool(session.dbUser, session.dbPassword);
    return pool.query(text, params);
}

module.exports = {
    getPool,
    query,
    pools
};
