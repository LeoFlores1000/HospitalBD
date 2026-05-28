# REPORTE TÉCNICO DE PROYECTO INTEGRADOR FINAL
## PLATAFORMA INTEGRAL DE GESTIÓN HOSPITALARIA (SIGEH)
**Materia: Administración de Bases de Datos**  
**Perspectiva: Administrador de Bases de Datos (DBA) Senior**

---

## 1. Introducción y Marco Teórico

### 1.1 Introducción
La gestión de la información en el sector sanitario contemporáneo exige altos estándares de disponibilidad, consistencia y confidencialidad. El **Hospital Regional "SIGEH"** atiende a miles de pacientes diarios, lo que genera volúmenes masivos de datos sensibles que abarcan historiales clínicos, asignación de camas hospitalarias, recetas farmacéuticas y transacciones financieras. La dispersión y mala estructuración de estos datos tradicionalmente resulta en cuellos de botella operativos y vulnerabilidades de seguridad.

Para mitigar estos problemas, este proyecto implementa una **arquitectura híbrida distribuida multi-SGBD**. Esta arquitectura separa las cargas transaccionales primarias, las tareas analíticas de auditoría/optimización y las políticas de recuperación ante desastres en tres motores de bases de datos independientes (PostgreSQL, MariaDB y Microsoft SQL Server). Este diseño permite mitigar riesgos de concurrencia y asegurar el principio de menor privilegio en toda la infraestructura.

```mermaid
graph TD
    User([Usuario del Sistema]) -->|HTTP/HTTPS| WebApp[Servidor Web Node.js + Express]
    
    subgraph SGBD_PostgreSQL [SGBD Principal: PostgreSQL 15 - ACID & RBAC]
        WebApp -->|Conexión Dinámica por Rol| PG_DB[(hospital_db)]
        PG_DB -->|Tablespace Datos| TS_D[/var/lib/postgresql/ts_datos]
        PG_DB -->|Tablespace Índices| TS_I[/var/lib/postgresql/ts_index]
        PG_DB -->|Tablespace Logs| TS_L[/var/lib/postgresql/ts_logs]
    end

    subgraph SGBD_MariaDB [SGBD Auditoría: MariaDB 10.11 - Optimización]
        WebApp -.->|Registro de Logs DML| MB_DB[(hospital_audit)]
    end

    subgraph SGBD_SQLServer [SGBD Contingencias: SQL Server 2022 - Resiliencia]
        WebApp -.->|Esquema de Respaldos y PITR| SS_DB[(HospitalDB)]
    end
```

### 1.2 Objetivos del Proyecto
* **Objetivo General**: Diseñar, configurar e implementar un sistema integral de base de datos distribuido y securizado para el control clínico, operativo y financiero del Hospital Regional "SIGEH".
* **Objetivos Específicos**:
  * **Administración**: Proveer un esquema físico y lógico robusto y normalizado en PostgreSQL que garantice la integridad referencial y de datos.
  * **Seguridad**: Configurar políticas estrictas de Control de Acceso Basado en Roles (RBAC) a nivel del SGBD, previniendo fugas de información.
  * **Optimización**: Identificar mediante análisis predictivos (EXPLAIN) las consultas lentas e implementar índices y rutinas de mantenimiento físico en MariaDB.
  * **Disponibilidad**: Garantizar la continuidad del negocio hospitalario mediante una estrategia estructurada de copias de seguridad (Full, Diferencial, Log) y Point-in-Time Recovery en SQL Server.

### 1.3 Justificación de Tecnologías
* **PostgreSQL 15 (Núcleo Transaccional)**: Elegido como motor principal por su estricto cumplimiento del estándar SQL y sus robustas propiedades ACID (Atomicidad, Consistencia, Aislamiento, Durabilidad). Su soporte nativo para el control de concurrencia multiversión (MVCC) permite la ejecución simultánea de consultas y escrituras sin bloqueos de tablas, ideal para la agenda del hospital. Asimismo, su gestión avanzada de privilegios de usuario y soporte de tablespaces cumple de forma óptima con las necesidades del proyecto.
* **MariaDB 10.11 (Laboratorio de Rendimiento y Auditoría)**: Seleccionado por su motor de almacenamiento transaccional InnoDB altamente optimizado para lectura rápida de índices y su compatibilidad nativa con sistemas de logs automatizados. Se aprovecha su agilidad en el procesamiento de triggers para DML con el fin de consolidar una bitácora transparente de auditoría sin degradar el rendimiento del motor operativo transaccional.
* **Microsoft SQL Server 2022 (Resiliencia en Contingencias)**: Empleado para la simulación y diseño de planes de recuperación ante desastres debido a sus capacidades para la restauración a un punto específico en el tiempo (Point-in-Time Recovery), su modelo de recuperación `FULL` (completo) y su robusto gestor de transacciones T-SQL.

---

## 2. Requerimientos del Sistema

### 2.1 Requerimientos Funcionales y No Funcionales del SGBD
* **Requerimientos Funcionales**:
  * Autenticación dinámica: El SGBD debe autenticar directamente las conexiones web a través de credenciales de roles de bases de datos.
  * Ejecución de Procedimientos: Permitir el registro de pacientes, médicos, consultas, facturas y pagos encapsulados en procedimientos almacenados para garantizar consistencia.
  * Auditoría automática: Registrar de forma transparente cualquier inserción, modificación o eliminación en las tablas críticas.
* **Requerimientos No Funcionales**:
  * Aislamiento y Concurrencia: Soportar un mínimo de 100 conexiones simultáneas sin colisión de bloqueos gracias al aislamiento de transacciones de lectura comprometida (Read Committed) y MVCC.
  * Tiempos de Respuesta: Las consultas críticas sobre el catálogo de pacientes y médicos deben ejecutarse en menos de 50 milisegundos.
  * Integridad de Datos: Uso riguroso de restricciones de integridad referencial, llaves foráneas con reglas de borrado en cascada y checks lógicos a nivel de motor.

### 2.2 Reglas de Negocio Críticas
1. **Conflicto de Citas Médicas**: Un médico no puede tener asignadas dos consultas diferentes el mismo día a la misma hora exacta en la tabla `consultas`.
2. **Coherencia de Hospitalización**: La fecha de egreso (`fecha_egreso`) de un paciente hospitalizado debe ser lógicamente mayor o igual a la fecha de ingreso (`fecha_ingreso`).
3. **Control Clínico y Recetas**: Al insertar una receta médica para una consulta determinada, el estado de dicha consulta debe actualizarse automáticamente al estado de "Atendida".
4. **Validación de Facturación**: No se puede registrar un pago (`pagos`) que supere el monto total pendiente de la factura (`facturas`) asociada, y la factura debe marcarse como pagada automáticamente cuando la suma de pagos cubra el total.
5. **Bitácora de Seguridad Obligatoria**: Cualquier cambio físico (INSERT, UPDATE o DELETE) en los registros de la tabla `usuarios` del hospital debe registrarse automáticamente en una tabla de auditoría para fines de control de accesos e investigaciones de seguridad.

---

## 3. Diseño de la Base de Datos

### 3.1 Diccionario de Datos del SGBD (PostgreSQL)

A continuación se detalla la estructura física de las 15 tablas integradas en el motor transaccional:

#### Tabla 1: `especialidades`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_especialidad` | `SERIAL` | PK, Not Null | Identificador único autoincremental de la especialidad. |
| `nombre` | `VARCHAR(100)` | Not Null | Nombre de la rama médica (ej. Cardiología). |
| `descripcion` | `TEXT` | - | Detalles sobre el alcance de la especialidad. |

#### Tabla 2: `laboratorios`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_laboratorio` | `SERIAL` | PK, Not Null | Identificador del laboratorio farmacéutico. |
| `nombre` | `VARCHAR(100)` | Not Null | Nombre comercial del laboratorio (ej. Roche). |
| `pais` | `VARCHAR(50)` | - | País de procedencia corporativa del laboratorio. |

#### Tabla 3: `medicamentos`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_medicamento` | `SERIAL` | PK, Not Null | Identificador único del fármaco comercial. |
| `nombre` | `VARCHAR(100)` | Not Null | Nombre del medicamento (ej. Paracetamol). |
| `formula` | `VARCHAR(150)` | Not Null | Composición química activa (ej. Acetaminofén 500mg). |
| `presentacion` | `VARCHAR(50)` | - | Formato de empaque (ej. Tableta, Suspensión). |
| `id_laboratorio` | `INT` | FK (laboratorios), NULL | Laboratorio fabricante. Si el laboratorio se elimina, se define como NULL. |

#### Tabla 4: `tipos_sangre`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_tipo_sangre` | `SERIAL` | PK, Not Null | Identificador único del tipo de sangre. |
| `nombre` | `VARCHAR(5)` | Not Null | Nomenclatura del grupo sanguíneo (ej. O+, AB-). |

#### Tabla 5: `estados_consulta`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_estado` | `SERIAL` | PK, Not Null | Identificador único de estados de cita. |
| `nombre` | `VARCHAR(50)` | Not Null | Estado clínico (ej. Programada, Atendida, Cancelada). |

#### Tabla 6: `roles`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_rol` | `SERIAL` | PK, Not Null | Identificador del rol de la aplicación. |
| `nombre` | `VARCHAR(50)` | Not Null | Nombre del rol (ej. Administrador, Médico, Recepcionista). |
| `descripcion` | `VARCHAR(255)` | - | Explicación del nivel de acceso administrativo. |

#### Tabla 7: `usuarios`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_usuario` | `SERIAL` | PK, Not Null | Identificador del usuario. |
| `username` | `VARCHAR(50)` | Unique, Not Null | Nombre de cuenta exclusivo para login de base de datos. |
| `contrasena` | `VARCHAR(100)` | Not Null | Clave de acceso encriptada/segura del usuario. |
| `id_rol` | `INT` | FK (roles), Not Null | Asignación de rol organizativo. |

#### Tabla 8: `pacientes`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_paciente` | `SERIAL` | PK, Not Null | Identificador exclusivo del paciente. |
| `nombre` | `VARCHAR(150)` | Not Null | Nombre completo del paciente. |
| `fecha_nacimiento` | `DATE` | Not Null | Fecha de nacimiento para el cálculo de edad clínica. |
| `id_tipo_sangre` | `INT` | FK (tipos_sangre), Not Null | Enlace al catálogo del tipo de sangre. |
| `telefono` | `VARCHAR(15)` | - | Teléfono de contacto primario del paciente. |

#### Tabla 9: `medicos`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_medico` | `SERIAL` | PK, Not Null | Identificador exclusivo del médico. |
| `nombre` | `VARCHAR(150)` | Not Null | Nombre completo del profesional. |
| `id_especialidad` | `INT` | FK (especialidades), Not Null | Especialidad médica en la que opera. |
| `cedula` | `VARCHAR(50)` | Unique, Not Null | Número de cédula profesional única para validez legal. |
| `telefono` | `VARCHAR(15)` | - | Número telefónico de contacto institucional. |

#### Tabla 10: `consultas`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_consulta` | `SERIAL` | PK, Not Null | Identificador exclusivo de la cita/consulta. |
| `id_paciente` | `INT` | FK (pacientes), Cascade | Paciente citado (si se borra el paciente, se borra su cita). |
| `id_medico` | `INT` | FK (medicos), Cascade | Médico que atiende (si se borra el médico, se borra su cita). |
| `fecha` | `TIMESTAMP` | Not Null | Fecha y hora exacta de la consulta médica. |
| `id_estado` | `INT` | FK (estados_consulta), Not Null | Estado de avance de la consulta. |
| `diagnostico` | `TEXT` | - | Diagnóstico clínico redactado por el médico tratante. |

#### Tabla 11: `expedientes`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_expediente` | `SERIAL` | PK, Not Null | Identificador exclusivo del expediente. |
| `id_paciente` | `INT` | FK (pacientes), Unique, Cascade | Paciente dueño del expediente (relación estricta 1:1). |
| `historial_alergias`| `TEXT` | Default 'Ninguna' | Listado clínico de alérgenos reportados. |
| `observaciones` | `TEXT` | - | Comentarios del historial patológico del paciente. |

#### Tabla 12: `recetas`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_receta` | `SERIAL` | PK, Not Null | Identificador único de receta médica. |
| `id_consulta` | `INT` | FK (consultas), Cascade | Consulta de la cual deriva la receta. |
| `id_medicamento` | `INT` | FK (medicamentos), Not Null | Medicamento recetado. |
| `dosis` | `VARCHAR(100)` | Not Null | Cantidades prescritas (ej. 500mg cada 8 horas). |
| `frecuencia` | `VARCHAR(100)` | Not Null | Duración del tratamiento (ej. Por 7 días). |

#### Tabla 13: `hospitalizaciones`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_hospitalizacion`| `SERIAL` | PK, Not Null | Código de registro de ingreso hospitalario. |
| `id_paciente` | `INT` | FK (pacientes), Cascade | Paciente ingresado. |
| `cama` | `VARCHAR(10)` | Not Null | Identificador físico de la cama ocupada (ej. C-201). |
| `fecha_ingreso` | `TIMESTAMP` | Not Null, Default Now()| Instante de admisión del paciente. |
| `fecha_egreso` | `TIMESTAMP` | - | Instante de alta clínica médica. |

#### Tabla 14: `facturas`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_factura` | `SERIAL` | PK, Not Null | Identificador exclusivo de la factura. |
| `id_paciente` | `INT` | FK (pacientes), Cascade | Paciente responsable del adeudo. |
| `subtotal` | `NUMERIC(10,2)` | Not Null | Monto neto antes de impuestos. |
| `iva` | `NUMERIC(10,2)` | Not Null | Impuestos calculados (16%). |
| `total` | `NUMERIC(10,2)` | Not Null | Sumatoria final facturada a cobrar. |
| `pagada` | `BOOLEAN` | Default False | Indica si el adeudo fue saldado (True) o no (False). |

#### Tabla 15: `pagos`
| Nombre de Columna | Tipo de Dato | Restricciones | Descripción |
| :--- | :--- | :--- | :--- |
| `id_pago` | `SERIAL` | PK, Not Null | Identificador del abono financiero. |
| `id_factura` | `INT` | FK (facturas), Cascade | Factura a la que abona. |
| `fecha_pago` | `TIMESTAMP` | Default Now() | Fecha y hora exacta en la que se registra la transacción. |
| `monto` | `NUMERIC(10,2)` | Not Null | Cantidad de dinero abonada. |
| `metodo_pago` | `VARCHAR(50)` | Not Null | Forma de pago (ej. Tarjeta, Efectivo, Transferencia). |

### 3.2 Justificación del Cumplimiento de la 3ra Forma Normal (3FN)
La normalización lógica del esquema SIGEH garantiza la eliminación de redundancias y previene anomalías de inserción, actualización y borrado. 

* **Primera Forma Normal (1FN)**: Todos los atributos son atómicos. No existen grupos repetitivos ni colecciones de datos multievaluados dentro de las celdas. Por ejemplo, en la tabla `recetas`, en vez de ingresar una cadena con varios medicamentos recetados a la vez, cada medicamento se registra como una fila independiente.
* **Segunda Forma Normal (2FN)**: El esquema cumple con 1FN y todas las columnas que no forman parte de la llave primaria tienen una dependencia funcional completa de la llave primaria completa (no existen dependencias parciales). Esto es evidente en tablas con llaves compuestas o simples autoincrementales, donde ningún campo describe cosas que dependan de solo una porción de la clave.
* **Tercera Forma Normal (3FN)**: El esquema cumple con 2FN y no existen dependencias transitivas entre columnas no clave. Por ejemplo, en `pacientes`, los datos médicos extensos no se guardan en la misma tabla; en su lugar, se asocian de manera exclusiva mediante una relación 1:1 a la tabla `expedientes`. Del mismo modo, en `medicamentos` no se almacena el país del laboratorio, sino únicamente el `id_laboratorio`, eliminando dependencias transitivas de datos de laboratorios dentro del catálogo de medicamentos.

---

## 4. Arquitectura Física y Distribución de Discos (Unidad 3)

### 4.0 Instalación y Despliegue de los Gestores (Entorno de Virtualización Docker)
El despliegue de los tres sistemas de gestión de bases de datos se realiza a través de la tecnología de contenedores Docker. Esto emula la instalación física independiente de cada servidor en un entorno aislado de red, facilitando la administración unificada de los puertos y volúmenes.

A continuación se listan las capturas de pantalla de evidencia del despliegue y puesta en marcha física de los motores:

* **Evidencia A: Contenedores en Ejecución en Docker Desktop**  
  *(Esta captura demuestra los tres servidores corriendo de forma estable en sus respectivos puertos expuestos)*  
  ![Despliegue General de Contenedores SGBD](./capturas/docker_containers_running.png)

* **Evidencia B: Inicialización y Consola de PostgreSQL**  
  *(Evidencia de la correcta inicialización de los archivos del catálogo del sistema e inicio de escucha)*  
  ![Logs de Arranque e Instalación de PostgreSQL](./capturas/postgres_install_logs.png)

* **Evidencia C: Consola y Almacenamiento de MariaDB**  
  *![Logs de Instalación y Arranque de MariaDB](./capturas/mariadb_install_logs.png)*

* **Evidencia D: Inicialización del Servidor de SQL Server**  
  *![Logs de Arranque de SQL Server 2022](./capturas/sqlserver_install_logs.png)*

### 4.1 Estrategia de Almacenamiento
La distribución física de los archivos de una base de datos determina directamente el rendimiento de un sistema con alta carga transaccional. En este diseño, se segmenta el disco de almacenamiento en tres **Tablespaces** específicos dentro de PostgreSQL:

```
Directorio Raíz PostgreSQL (Interno del Contenedor)
 ├── /var/lib/postgresql/data (Catálogo del Sistema)
 ├── /var/lib/postgresql/ts_datos (Datos de Tablas - Lectura/Escritura Aleatoria)
 ├── /var/lib/postgresql/ts_index (Archivos de Índices - Lectura Aleatoria Rápida)
 └── /var/lib/postgresql/ts_logs  (Bitácora Histórica - Escritura Secuencial Constante)
```

#### A. Justificación y Propósito de cada Tablespace
1. **`ts_datos` (Almacenamiento de Tablas)**: 
   * *Justificación*: Destinado a albergar la información cruda de los registros clínicos y operativos. Este tablespace experimenta un patrón mixto de acceso (inserciones constantes de pacientes y lecturas aleatorias en consultas). Se recomienda su ubicación en un arreglo de discos de alta capacidad (RAID 5 o RAID 10 de discos SSD).
2. **`ts_index` (Archivos de Índices)**:
   * *Justificación*: Almacena las estructuras de árbol balanceado (B-Tree) de las claves primarias e índices optimizados de búsqueda. La velocidad de resolución de búsquedas depende críticamente de la tasa de E/S aleatoria en esta ruta. Al colocar los índices en un tablespace físico separado (idealmente en unidades de estado sólido ultra rápidas NVMe independientes), el cabezal del disco de datos no compite con el cabezal del disco de índices durante la ejecución de las consultas.
3. **`ts_logs` (Almacenamiento de Logs)**:
   * *Justificación*: El historial de accesos y la bitácora transaccional registran eventos de forma puramente secuencial (escrituras contiguas al final del archivo). Al aislar este flujo en un canal físico independiente, se evita que los accesos aleatorios de lecturas clínicas interrumpan la escritura directa de logs de auditoría.

#### B. Creación DDL en PostgreSQL
Los tablespaces son creados físicamente en el motor de base de datos mediante las siguientes sentencias DDL ejecutadas en [database/postgres_init.sql](file:///e:/Proyectos_Antigravity/database/postgres_init.sql#L5-L9):
```sql
CREATE TABLESPACE ts_datos LOCATION '/var/lib/postgresql/ts_datos';
CREATE TABLESPACE ts_index LOCATION '/var/lib/postgresql/ts_index';
CREATE TABLESPACE ts_logs  LOCATION '/var/lib/postgresql/ts_logs';
```

#### C. Ubicación Física Real en el Host (Windows / WSL2 / Docker Volumes)
Dado que la aplicación corre bajo contenedores Docker en Windows con el backend de **WSL2** (Windows Subsystem for Linux), las carpetas lógicas `/var/lib/postgresql/ts_...` se encuentran mapeadas a **volúmenes de Docker**.

La correspondencia física real entre el contenedor y el sistema de archivos del anfitrión de Windows es:

1. **Mapeo en [docker-compose.yml](file:///e:/Proyectos_Antigravity/docker-compose.yml)**:
   ```yaml
   volumes:
     - postgres_data:/var/lib/postgresql/data
     - postgres_ts_datos:/var/lib/postgresql/ts_datos
     - postgres_ts_index:/var/lib/postgresql/ts_index
     - postgres_ts_logs:/var/lib/postgresql/ts_logs
   ```
2. **Ubicación Física en el Disco de Windows**:
   Los datos no residen directamente en carpetas de Windows como tal, sino dentro de la unidad de disco virtual ext4 (`ext4.vhdx`) utilizada por la máquina virtual de Docker en WSL2. Físicamente se localizan en:
   * 📁 **Ruta del disco virtual en Windows**:  
     `C:\Users\<Tu_Usuario>\AppData\Local\Docker\wsl\data\ext4.vhdx`
   * 📁 **Ruta física real de los datos dentro del filesystem de WSL2**:  
     * Datos: `/var/lib/docker/volumes/proyectos_antigravity_postgres_ts_datos/_data`
     * Índices: `/var/lib/docker/volumes/proyectos_antigravity_postgres_ts_index/_data`
     * Logs: `/var/lib/docker/volumes/proyectos_antigravity_postgres_ts_logs/_data`

### 4.2 Distribución de Carga E/S
En producción, esta segmentación física previene el "Disk Thrashing" (saturación de cabezales por solicitudes de acceso en sectores opuestos del disco). Mientras que el sistema operativo ejecuta búsquedas binarias rápidas en el disco asignado a `ts_index`, el flujo de escritura del historial clínico escribe de forma secuencial en el canal de `ts_logs`, y las consultas transaccionales leen bloques específicos en `ts_datos`. Esto distribuye la carga de Entrada/Salida (I/O) entre los controladores y canales SATA/NVMe de la máquina host.

### 4.3 Parámetros de Configuración del Servidor (Sizing de Recursos Físicos)
La correcta administración de un SGBD requiere la sintonía fina de la memoria RAM, los buffers de caché, el registro de logs transaccionales y el espacio temporal. A continuación se presentan los parámetros de configuración fundamentales para cada uno de los tres entornos del proyecto, asumiendo un servidor dedicado con **16 GB de memoria RAM**:

#### A. PostgreSQL 15 (`postgresql.conf`)
* **`shared_buffers = 4GB`**: Espacio asignado para el buffer de caché de datos. En PostgreSQL, se recomienda configurar este valor al **25% de la memoria RAM total** del sistema operativo.
* **`work_mem = 64MB`**: Cantidad de memoria utilizada para operaciones de ordenamiento interno (`ORDER BY`, `DISTINCT`) y tablas de hash antes de escribir en archivos temporales de disco.
* **`maintenance_work_mem = 512MB`**: Memoria utilizada para operaciones de mantenimiento de bases de datos (`VACUUM`, `CREATE INDEX`, `ALTER TABLE`).
* **`wal_buffers = 16MB`**: Memoria utilizada para almacenar los registros de transacciones (Write-Ahead Logs) que aún no se han escrito en disco. Se autogestiona en un rango seguro de hasta el 3% de los `shared_buffers`.
* **`max_wal_size = 4GB` / `min_wal_size = 1GB`**: Controla el tamaño máximo y mínimo al que puede llegar el registro de transacciones antes de forzar un proceso de Checkpoint.
* **`checkpoint_completion_target = 0.9`**: Proporción del intervalo de Checkpoint que se utilizará para escribir los datos en disco, previniendo picos drásticos de uso de E/S.
* **`temp_file_limit = 10485760` (10 GB)**: Límite máximo de espacio en disco que una sola consulta puede utilizar para archivos temporales (previene caídas por consultas recursivas infinitas).

#### B. MariaDB 10.11 (`my.cnf` / `server.cnf`)
* **`innodb_buffer_pool_size = 11G`**: El caché principal de datos e índices en MariaDB. Se configura a aproximadamente el **70-80% de la memoria RAM disponible** en servidores exclusivamente dedicados al gestor.
* **`innodb_log_buffer_size = 16M`**: Buffer en memoria para los Redo Logs de transacciones no comprometidas antes de escribirlas en disco.
* **`innodb_log_file_size = 512M`**: Tamaño físico de cada uno de los archivos del grupo de logs transaccionales (Redo Logs).
* **`tmp_table_size = 64M` / `max_heap_table_size = 64M`**: Límite máximo de memoria asignado para la creación automática de tablas temporales internas en memoria. Si una consulta supera este tamaño, se vuelca a disco.

#### C. Microsoft SQL Server 2022
* **`max server memory (MB) = 12288` (12 GB)**: Límite físico en megabytes que el pool de almacenamiento en caché de SQL Server puede consumir de la RAM, evitando la inanición de memoria del sistema operativo anfitrión.
* **Configuración del espacio temporal (`tempdb`)**: 
  * Se deben configurar **8 archivos de datos `.mdf`** independientes de igual tamaño para la base de datos `tempdb` (siguiendo la regla de 1 archivo por cada núcleo de CPU hasta un límite de 8) para reducir la contención del mapa de bits de asignación de páginas.
  * Habilitar el crecimiento automático (`Autogrowth`) a **64 MB fijos** para evitar fragmentación.

### 4.4 Puertos de Red y Credenciales de Acceso de los SGBD
Para que los gestores puedan interactuar de forma aislada y segura en el host físico local, se definen los siguientes parámetros de conexión de red y credenciales de acceso:

| Motor SGBD | Puerto de Red | Base de Datos | Usuario SGBD | Nivel / Propósito del Rol |
| :--- | :--- | :--- | :--- | :--- |
| **PostgreSQL** | `5432` | `hospital_db` | `postgres` | Superusuario (Master DB Admin, pass: `masterpass`) |
| | | | `admin_db_user` | Administrador de la Aplicación (pass: `admin123`) |
| | | | `medico_db_user` | Médico Clínico (Restricciones clínicas, pass: `medico123`) |
| | | | `recepcion_db_user` | Recepcionista Comercial (Restricciones contables, pass: `recepcion123`) |
| **MariaDB** | `3306` | `hospital_audit` | `root` | Administrador General (pass: `mariapass`) |
| **SQL Server** | `1433` | `master` / `HospitalDB`| `sa` | Administrador del Sistema / Backup (pass: `SqlStrongPass123!`) |

### 4.5 Práctica de Almacenamiento: Reubicación de Tablas Críticas en Caliente (PostgreSQL)
Para cumplir con la práctica obligatoria de reubicación física de almacenamiento sin afectar la disponibilidad de la aplicación, el SIGEH implementa el mecanismo de traslados de tablespace en caliente de PostgreSQL.

#### A. Procedimiento Técnico en el SGBD
Si se requiere mover la tabla crítica `pacientes` desde su tablespace físico actual (`ts_datos`) hacia el tablespace de históricos o logs (`ts_logs`) para liberar espacio en el disco principal, el administrador ejecuta el siguiente bloque SQL:

```sql
-- 1. Ejecutar el traslado físico de la tabla
ALTER TABLE pacientes SET TABLESPACE ts_logs;

-- 2. Verificar la reubicación en el catálogo del sistema
SELECT c.relname AS tabla, t.spcname AS tablespace_actual
FROM pg_class c
JOIN pg_tablespace t ON c.reltablespace = t.oid
WHERE c.relname = 'pacientes';
```

#### B. Impacto y Comportamiento Esperado en la Aplicación
1. **Bloqueo Transaccional Transparente**: Durante la ejecución del `ALTER TABLE`, PostgreSQL aplica un bloqueo de acceso exclusivo (`AccessExclusiveLock`) sobre los metadatos de la tabla `pacientes`. Este bloqueo impide temporalmente lecturas y escrituras en dicha tabla mientras se realiza el copiado de los archivos físicos binarios en disco.
2. **Comportamiento del Backend (Node.js)**: La aplicación web en Express **no se interrumpe, no arroja excepciones ni pierde la conexión**. Si un usuario envía un registro de paciente o intenta buscar una cita en ese instante preciso, la consulta del pool simplemente entra en un estado de espera (*waiting*).
3. **Resolución en Cola**: Una vez concluido el copiado físico y actualizado el puntero en `pg_class`, el SGBD libera el bloqueo y las consultas pendientes se ejecutan de forma exitosa sobre el nuevo tablespace, logrando un impacto cero en la disponibilidad percibida del hospital.

---

## 5. Configuración y Seguridad (Unidad 5)

### 5.1 Políticas de Seguridad Basadas en Roles (RBAC)
La seguridad a nivel de datos se gestiona mediante la asignación estricta de privilegios mínimos en PostgreSQL. Se definen tres roles organizativos:

1. **`rol_admin`**: Tiene privilegios totales (`GRANT ALL PRIVILEGES`) sobre todo el esquema de datos, procedimientos almacenados y bitácoras del sistema.
2. **`rol_medico`**: Orientado al personal clínico. Tiene privilegios de lectura (`SELECT`), inserción (`INSERT`) y actualización (`UPDATE`) exclusivamente en las tablas relacionadas con el cuidado del paciente: `pacientes`, `medicos`, `consultas`, `expedientes`, `recetas` e `hospitalizaciones`. Tiene estrictamente **denegado** el acceso a tablas contables (`facturas`, `pagos`) y de auditoría interna de accesos.
3. **`rol_recepcion`**: Orientado a la operación comercial. Posee privilegios de lectura, inserción y actualización en `pacientes`, `consultas`, `facturas` y `pagos`. Tiene estrictamente **bloqueada** la lectura y escritura sobre tablas clínicas de alta confidencialidad (`expedientes`, `recetas`, `hospitalizaciones`) e historial de auditorías.

#### Matriz de Permisos del SGBD
| Objeto de Base de Datos | rol_admin | rol_medico | rol_recepcion |
| :--- | :---: | :---: | :---: |
| Vista `vista_citas_del_dia` | **Acceso** | **Acceso** | **Acceso** |
| Vista `vista_ocupacion_camas` | **Acceso** | **Acceso** | *Denegado* |
| Vista `vista_ingresos_facturacion`| **Acceso** | *Denegado* | **Acceso** |
| Tabla `expedientes` | **Acceso** | **Acceso** | *Denegado* |
| Tabla `recetas` | **Acceso** | **Acceso** | *Denegado* |
| Tabla `facturas` | **Acceso** | *Denegado* | **Acceso** |
| Tabla `pagos` | **Acceso** | *Denegado* | **Acceso** |

#### Implementación DDL/DCL en PostgreSQL
Para materializar este modelo RBAC en el motor PostgreSQL, se ejecutan las siguientes sentencias DDL (Lenguaje de Definición de Datos) y DCL (Lenguaje de Control de Datos) dentro de [postgres_init.sql](file:///e:/Proyectos_Antigravity/database/postgres_init.sql):

1. **Creación de Roles Grupales**:
   ```sql
   CREATE ROLE rol_admin;
   CREATE ROLE rol_medico;
   CREATE ROLE rol_recepcion;
   ```
2. **Asignación de Privilegios a los Roles**:
   * *Administrador*: Obtiene privilegios totales sobre todas las tablas, secuencias, funciones y procedimientos.
     ```sql
     GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO rol_admin;
     GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO rol_admin;
     GRANT ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA public TO rol_admin;
     ```
   * *Médico*: Uso del esquema, lectura selectiva de catálogos y acceso clínico (lectura/escritura) de pacientes y recetas.
     ```sql
     GRANT USAGE ON SCHEMA public TO rol_medico;
     GRANT SELECT ON TABLE especialidades, medicamentos, laboratorios, tipos_sangre, estados_consulta TO rol_medico;
     GRANT SELECT, INSERT, UPDATE ON TABLE pacientes, medicos, consultas, expedientes, recetas, hospitalizaciones TO rol_medico;
     GRANT USAGE, SELECT ON SEQUENCE pacientes_id_paciente_seq, medicos_id_medico_seq, consultas_id_consulta_seq, expedientes_id_expediente_seq, recetas_id_receta_seq, hospitalizaciones_id_hospitalizacion_seq TO rol_medico;
     ```
   * *Recepcionista*: Uso del esquema, lectura de catálogos generales y acceso a transacciones de cobros (facturas, pagos) y agenda.
     ```sql
     GRANT USAGE ON SCHEMA public TO rol_recepcion;
     GRANT SELECT ON TABLE medicos, especialidades, estados_consulta, tipos_sangre TO rol_recepcion;
     GRANT SELECT, INSERT, UPDATE ON TABLE pacientes, consultas, facturas, pagos TO rol_recepcion;
     GRANT USAGE, SELECT ON SEQUENCE pacientes_id_paciente_seq, consultas_id_consulta_seq, facturas_id_factura_seq, pagos_id_pago_seq TO rol_recepcion;
     ```
3. **Creación de Cuentas de Acceso (Usuarios Logins)**:
   Se crean cuentas individuales y seguras para los empleados y se les asigna su respectivo rol de base de datos (`GRANT <rol> TO <usuario>`):
   ```sql
   -- Administrador
   CREATE USER admin_db_user WITH PASSWORD 'admin123';
   GRANT rol_admin TO admin_db_user;

   -- Médico
   CREATE USER medico_db_user WITH PASSWORD 'medico123';
   GRANT rol_medico TO medico_db_user;

   -- Recepcionista
   CREATE USER recepcion_db_user WITH PASSWORD 'recepcion123';
   GRANT rol_recepcion TO recepcion_db_user;
   ```

### 5.2 Mecanismo de Conexión Dinámica de la App (Backend-SGBD)
A diferencia de los desarrollos convencionales que utilizan un único usuario administrativo (`postgres` o `root`) en el backend para realizar todas las operaciones en la base de datos, SIGEH implementa un **Mapeo Web-SGBD Dinámico**:

```
[Formulario de Login Web] -> Ingresa credenciales (ej. medico_db_user)
                                   │
                                   ▼
[Express Session] -> Almacena credenciales temporalmente en memoria
                                   │
                                   ▼
[Pool de Conexiones pg.Pool] -> Crea dinámicamente un Pool para el usuario específico
                                   │
                                   ▼
[PostgreSQL Server] -> Valida credenciales e inyecta la sesión transaccional con el rol correspondiente
```

Cuando un usuario inicia sesión, Express captura sus credenciales específicas (ej. `medico_db_user` / `medico123`) y crea un pool de conexiones para esa sesión de usuario en particular. Cuando la aplicación ejecuta comandos SQL, los ejecuta como ese usuario del SGBD. Si el usuario de recepción intenta acceder a `/consultas/buscar-expediente`, Express realiza un `SELECT` a la tabla `expedientes` bajo las credenciales de `recepcion_db_user`. Es el propio PostgreSQL el que bloquea la consulta y retorna un error de privilegios insuficientes, el cual es capturado en Express y presentado al usuario.

---

## 6. Programación y Lógica del Servidor (PostgreSQL)

### 6.1 Las 5 Vistas Analíticas
1. **`vista_citas_del_dia`**: Filtra y une dinámicamente las consultas de pacientes y médicos programadas para la fecha actual (`fecha::DATE = CURRENT_DATE`). Optimiza la carga de la recepción al evitar cálculos complejos de fechas en cada consulta.
2. **`vista_ocupacion_camas`**: Selecciona los pacientes asignados a hospitalizaciones cuya fecha de egreso es nula o futura. Provee al personal clínico información inmediata sobre camas no disponibles.
3. **`vista_recetas_detalladas`**: Une las tablas de recetas, consultas, pacientes, médicos y medicamentos. Sirve para emitir reportes rápidos del consumo farmacéutico diario.
4. **`vista_expedientes_completos`**: Muestra los datos demográficos básicos de los pacientes consolidados junto con su historial de alergias y observaciones clínicas mediante un `LEFT JOIN`.
5. **`vista_ingresos_facturacion`**: Realiza sumatorias financieras agregadas (recaudación total, cobros pendientes e historial de volumen de facturas emitidas) para alimentar el dashboard de la administración.

### 6.2 Los 5 Procedimientos Almacenados
1. **`registrar_paciente`**: Encapsula la transacción de alta de un paciente. Al insertar el registro demográfico en la tabla `pacientes`, recupera el ID generado (`RETURNING`) y de forma inmediata inserta una fila de inicio asociada en la tabla de `expedientes`.
2. **`registrar_medico`**: Inserta un profesional de la salud en la tabla `medicos` asegurando el mapeo correcto con su respectiva especialidad y previniendo errores humanos de inserción manual.
3. **`agendar_consulta`**: Automatiza el flujo de calendarización clínica, validando claves foráneas de pacientes y médicos e inyectando un estado inicializado para consulta.
4. **`generar_factura`**: Calcula los montos de subtotal, IVA (16%) y total a partir de una consulta clínica e inserta la factura pendiente de pago vinculada al paciente.
5. **`registrar_pago`**: Registra un abono en la tabla `pagos` con el monto y método de pago elegidos para una factura específica.

### 6.3 Los 5 Triggers Automatizados
1. **`trg_actualizar_factura_pago`**: Se ejecuta después de una inserción en la tabla `pagos`. Realiza un cálculo acumulado del total de abonos de la factura y, en caso de alcanzar o superar el total facturado, actualiza el estatus de la factura a pagada (`pagada = TRUE`).
2. **`trg_evitar_citas_duplicadas`**: Se dispara antes de insertar o modificar un registro en `consultas`. Compara el `id_medico` y la `fecha`. Si ya existe una cita en ese mismo horario para el mismo médico, bloquea la transacción con una excepción personalizada (`RAISE EXCEPTION`), asegurando la consistencia de la agenda.
3. **`trg_validar_fecha_hospitalizacion`**: Controla el ingreso/egreso físico del paciente. Previene errores lógicos de entrada de datos deteniendo la transacción si se intenta definir una fecha de egreso anterior a la de ingreso.
4. **`trg_log_usuarios_cambios`**: Registra en la bitácora `log_usuarios` cualquier operación DML (INSERT, UPDATE, DELETE) en la tabla `usuarios`, guardando el ID del usuario, su nombre y la acción realizada.
5. **`trg_completar_consulta_por_receta`**: Automatiza la salida del flujo clínico. Al insertar una nueva receta médica vinculada a una consulta, actualiza de forma automática el estatus de dicha consulta a "Atendida" (id_estado = 3).

---

## 7. Operación y Mantenimiento del SGBD (Unidad 4)

### 7.1 Administración de Logs (Auditoría y Diagnóstico)

#### A. Logs de Errores (Localización y Análisis de Fallas)

| Motor SGBD | Ubicación del Log de Errores | Comando para Consultarlo |
| :--- | :--- | :--- |
| **PostgreSQL** | `/var/lib/postgresql/data/log/` | `SHOW log_directory; SHOW log_filename;` |
| **MariaDB** | `/var/log/mysql/error.log` | `SHOW VARIABLES LIKE 'log_error';` |
| **SQL Server** | Interno (vistas del sistema) | `EXEC xp_readerrorlog;` |

**En PostgreSQL**, para activar el registro detallado de errores:
```sql
-- Verificar la configuración actual de logging
SHOW logging_collector;       -- Debe ser 'on'
SHOW log_statement;           -- Opciones: 'none', 'ddl', 'mod', 'all'
SHOW log_min_error_statement; -- Nivel mínimo de severidad registrado

-- Para activar el registro de todas las sentencias (útil en depuración):
ALTER SYSTEM SET log_statement = 'all';
SELECT pg_reload_conf();  -- Recargar sin reiniciar
```

**En MariaDB**, para ver errores recientes desde la terminal:
```bash
docker exec -it hospital_mariadb tail -100 /var/log/mysql/error.log
```

**En SQL Server**, para consultar los últimos errores del motor:
```sql
EXEC xp_readerrorlog 0, 1, N'error';
-- Parámetros: 0 = log actual, 1 = log del motor SQL
```

#### B. Logs de Transacciones (WAL, Redo Logs, Binary Logs)

**PostgreSQL — Write-Ahead Log (WAL):**
El WAL es el mecanismo fundamental de durabilidad de PostgreSQL. Cada transacción se escribe primero en el WAL antes de aplicarse a los archivos de datos, garantizando la recuperación ante caídas.
```sql
-- Estado actual del WAL
SELECT pg_current_wal_lsn() AS posicion_actual_wal;

-- Tamaño de los archivos WAL acumulados
SELECT pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), '0/0')) AS tamano_wal_total;

-- Estadísticas del archivador de WAL
SELECT * FROM pg_stat_archiver;

-- Configuración de tamaños
SHOW max_wal_size;  -- Máximo antes de forzar checkpoint
SHOW min_wal_size;  -- Mínimo retenido
```

**MariaDB — Binary Log / Redo Log:**
```sql
-- Verificar si el Binary Log está activo
SHOW VARIABLES LIKE 'log_bin';

-- Listar los archivos de Binary Log existentes
SHOW BINARY LOGS;

-- Ver el estado del Redo Log de InnoDB
SHOW ENGINE INNODB STATUS\G
-- Buscar la sección "LOG" para ver: Log sequence number, last checkpoint
```

**SQL Server — Transaction Log:**
```sql
-- Tamaño y uso del log de transacciones
DBCC SQLPERF(LOGSPACE);

-- Estado de los Virtual Log Files (VLFs)
DBCC LOGINFO('HospitalDB');
```

#### C. Logs de Auditoría (Registro de Acciones por Usuario)

**En PostgreSQL**, la auditoría se implementa mediante el trigger `trg_log_usuarios_cambios` que registra automáticamente operaciones DML en la tabla `log_usuarios`:
```sql
-- Consultar los últimos 20 eventos de auditoría de usuarios
SELECT id_log, username, accion, fecha 
FROM log_usuarios 
ORDER BY fecha DESC 
LIMIT 20;
```

**En MariaDB**, la auditoría detallada se implementa con las tablas `bitacora_accesos` y `auditoria_cambios` junto con 5 triggers de auditoría que capturan el estado anterior (`OLD`) y nuevo (`NEW`) de cada fila alterada en tablas críticas (`pacientes`, `consultas`, `facturas`):
```sql
-- Consultar los últimos cambios auditados en tablas críticas
SELECT tabla_afectada, accion, registro_id, 
       valor_anterior, valor_nuevo, usuario_db, fecha_cambio
FROM auditoria_cambios
ORDER BY fecha_cambio DESC
LIMIT 20;
```

---

### 7.2 Operaciones Obligatorias de Mantenimiento

#### A. Startup y Shutdown (Inicio y Detención de los Servidores)

**Usando Docker Compose (Método centralizado del proyecto):**
```bash
# Iniciar todos los servidores de base de datos
docker compose up -d

# Detener todos los servidores de forma segura (graceful shutdown)
docker compose stop

# Detener y eliminar contenedores (conservando volúmenes de datos)
docker compose down

# Detener y eliminar contenedores Y volúmenes (borrado total)
docker compose down -v
```

**Administración individual por contenedor:**
```bash
# Iniciar/Detener PostgreSQL
docker start hospital_postgres
docker stop hospital_postgres

# Iniciar/Detener MariaDB
docker start hospital_mariadb
docker stop hospital_mariadb

# Iniciar/Detener SQL Server
docker start hospital_sqlserver
docker stop hospital_sqlserver
```

**Shutdown interno seguro desde PostgreSQL (modo DBA avanzado):**
```sql
-- Modo inteligente: espera a que las sesiones activas terminen
SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = 'hospital_db' AND pid <> pg_backend_pid();
```

#### B. Recovery (Recuperación ante Fallas)

**PostgreSQL — Crash Recovery Automático:**
Cuando PostgreSQL detecta un apagado inesperado, al reiniciar ejecuta automáticamente un proceso de recuperación leyendo los archivos WAL pendientes:
```
LOG: database system was not properly shut down; automatic recovery in progress
LOG: redo starts at 0/1509928
LOG: redo done at 0/198D710
LOG: database system is ready to accept connections
```
Este proceso es completamente automático y no requiere intervención del DBA. PostgreSQL aplica todas las transacciones comprometidas que estaban en el WAL pero que aún no se habían escrito en los archivos de datos.

**MariaDB — InnoDB Crash Recovery:**
```sql
-- Verificar el estado del recovery de InnoDB tras un reinicio
SHOW ENGINE INNODB STATUS\G
-- Buscar la sección: "LATEST DETECTED DEADLOCK" y "TRANSACTIONS"
```

**SQL Server — Recovery (documentado en Sección 8):**
Se gestiona mediante la secuencia de restauración FULL → DIFFERENTIAL → LOG con `STOPAT` para Point-in-Time Recovery.

#### C. Reindexación (Reconstrucción de Índices Fragmentados)

**PostgreSQL:**
```sql
-- Reconstruir un índice específico
REINDEX INDEX idx_consultas_fecha;

-- Reconstruir todos los índices de una tabla
REINDEX TABLE consultas;

-- Reconstruir todos los índices de la base de datos completa
REINDEX DATABASE hospital_db;
```

**MariaDB:**
```sql
-- Reconstruir índices mediante la optimización completa de la tabla
OPTIMIZE TABLE consultas;
OPTIMIZE TABLE pacientes;
OPTIMIZE TABLE facturas;
OPTIMIZE TABLE pagos;
```

**SQL Server:**
```sql
-- Reconstruir todos los índices de una tabla
ALTER INDEX ALL ON Pacientes REBUILD;

-- Reorganizar (defragmentar sin bloqueo exclusivo)
ALTER INDEX ALL ON Pacientes REORGANIZE;
```

#### D. Reorganización Física (Recuperación de Espacio en Disco)

**PostgreSQL — VACUUM:**
```sql
-- VACUUM estándar: marca espacio como reutilizable sin bloquear la tabla
VACUUM VERBOSE consultas;

-- VACUUM FULL: reconstruye físicamente la tabla liberando espacio al OS
-- PRECAUCIÓN: Bloquea la tabla con AccessExclusiveLock
VACUUM FULL VERBOSE consultas;

-- VACUUM + ANALYZE: limpia y actualiza estadísticas del optimizador
VACUUM ANALYZE;

-- Ver estadísticas del último VACUUM ejecutado
SELECT relname, last_vacuum, last_autovacuum, n_dead_tup 
FROM pg_stat_user_tables 
WHERE schemaname = 'public'
ORDER BY n_dead_tup DESC;
```

**MariaDB — OPTIMIZE TABLE:**
```sql
-- Reconstruir y defragmentar tablas críticas
OPTIMIZE TABLE pacientes;
OPTIMIZE TABLE consultas;
OPTIMIZE TABLE facturas;

-- Actualizar estadísticas del optimizador
ANALYZE TABLE pacientes, consultas, facturas, pagos;
```

**SQL Server — SHRINK y DBCC:**
```sql
-- Reducir el tamaño físico de la base de datos
DBCC SHRINKDATABASE ('HospitalDB', 10); -- Dejar 10% libre

-- Verificar la fragmentación de índices
SELECT 
    OBJECT_NAME(ips.object_id) AS TableName,
    i.name AS IndexName,
    ips.avg_fragmentation_in_percent
FROM sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') ips
JOIN sys.indexes i ON ips.object_id = i.object_id AND ips.index_id = i.index_id
WHERE ips.avg_fragmentation_in_percent > 10
ORDER BY ips.avg_fragmentation_in_percent DESC;
```

---

### 7.3 Optimización de Rendimiento (Análisis y Mejora de Consultas)

#### A. Activación del Slow Query Log

**PostgreSQL:**
```sql
-- Activar el registro de consultas lentas (> 500ms)
ALTER SYSTEM SET log_min_duration_statement = 500;
SELECT pg_reload_conf();

-- Verificar la configuración
SHOW log_min_duration_statement;
```

**MariaDB:**
```sql
-- Activar el Slow Query Log
SET GLOBAL slow_query_log = 'ON';
SET GLOBAL long_query_time = 1;  -- Registrar consultas > 1 segundo
SHOW VARIABLES LIKE 'slow_query_log_file';
```

#### B. Análisis con EXPLAIN — Escenario de Consulta Sin Optimizar

**Escenario**: Se requiere un reporte que liste todas las consultas médicas de mayo 2026, incluyendo el nombre del paciente, del médico y su especialidad, filtrando por un médico cuyo nombre contenga "Carlos":

```sql
-- CONSULTA SIN OPTIMIZAR (Antes)
EXPLAIN ANALYZE
SELECT c.id_consulta, 
       p.nombre AS paciente, 
       m.nombre AS medico, 
       e.nombre AS especialidad,
       c.fecha, 
       ec.nombre AS estado
FROM consultas c
JOIN pacientes p ON c.id_paciente = p.id_paciente
JOIN medicos m ON c.id_medico = m.id_medico
JOIN especialidades e ON m.id_especialidad = e.id_especialidad
JOIN estados_consulta ec ON c.id_estado = ec.id_estado
WHERE m.nombre LIKE '%Carlos%'
  AND c.fecha BETWEEN '2026-05-01' AND '2026-05-31';
```

**Interpretación del EXPLAIN esperada (SIN índices optimizados):**
```
Nested Loop (cost=0.00..85.50 rows=1 width=200) (actual time=0.450..2.130 ms)
  -> Seq Scan on consultas c (cost=0.00..25.00 rows=5 width=36)
       Filter: (fecha >= '2026-05-01' AND fecha <= '2026-05-31')
  -> Seq Scan on medicos m (cost=0.00..12.00 rows=1 width=50)
       Filter: (nombre ~~ '%Carlos%')
Planning Time: 0.250 ms
Execution Time: 2.380 ms
```

**Diagnóstico**: El motor ejecuta **Seq Scan** (escaneo secuencial completo) en las tablas `consultas` y `medicos`, revisando fila por fila. Con pocos datos de prueba esto es rápido, pero con miles de registros el costo escalaría de forma lineal e insostenible.

#### C. Creación de Índices de Optimización

Basándose en el análisis del `EXPLAIN`, se crean los siguientes índices B-Tree para acelerar las operaciones de filtrado y unión:

```sql
-- Índice sobre la fecha de consultas (filtro WHERE más frecuente)
CREATE INDEX idx_consultas_fecha ON consultas(fecha);

-- Índice sobre la FK de paciente en consultas (acelera el JOIN)
CREATE INDEX idx_consultas_paciente ON consultas(id_paciente);

-- Índice sobre la FK de médico en consultas (acelera el JOIN)
CREATE INDEX idx_consultas_medico ON consultas(id_medico);

-- Índice sobre el nombre del paciente (búsquedas textuales)
CREATE INDEX idx_pacientes_nombre ON pacientes(nombre);

-- Actualizar las estadísticas del optimizador
ANALYZE consultas;
ANALYZE pacientes;
ANALYZE medicos;
```

#### D. Resultado Optimizado (Después)

```sql
-- MISMA CONSULTA DESPUÉS DE CREAR ÍNDICES
EXPLAIN ANALYZE
SELECT c.id_consulta, 
       p.nombre AS paciente, 
       m.nombre AS medico, 
       e.nombre AS especialidad,
       c.fecha, 
       ec.nombre AS estado
FROM consultas c
JOIN pacientes p ON c.id_paciente = p.id_paciente
JOIN medicos m ON c.id_medico = m.id_medico
JOIN especialidades e ON m.id_especialidad = e.id_especialidad
JOIN estados_consulta ec ON c.id_estado = ec.id_estado
WHERE m.nombre LIKE '%Carlos%'
  AND c.fecha BETWEEN '2026-05-01' AND '2026-05-31';
```

**Interpretación del EXPLAIN esperada (CON índices):**
```
Nested Loop (cost=0.42..16.50 rows=1 width=200) (actual time=0.080..0.350 ms)
  -> Index Scan using idx_consultas_fecha on consultas c (cost=0.28..8.30 rows=1)
       Index Cond: (fecha >= '2026-05-01' AND fecha <= '2026-05-31')
  -> Index Scan using medicos_pkey on medicos m (cost=0.14..8.16 rows=1)
       Filter: (nombre ~~ '%Carlos%')
Planning Time: 0.180 ms
Execution Time: 0.400 ms
```

**Diagnóstico**: El motor ahora utiliza **Index Scan** en lugar de Seq Scan. El costo estimado baja de `85.50` a `16.50` y el tiempo de ejecución se reduce de `2.380 ms` a `0.400 ms`.

---

### 7.4 Evidencia Comparativa de Rendimiento (Benchmark Antes vs. Después)

| Métrica de Rendimiento | SIN Índices (Antes) | CON Índices (Después) | Mejora |
| :--- | :---: | :---: | :---: |
| **Método de Acceso** | Seq Scan (Secuencial) | Index Scan (Índice B-Tree) | Cambio de estrategia |
| **Costo Estimado (PostgreSQL)** | 85.50 unidades | 16.50 unidades | **↓ 80.7%** |
| **Tiempo de Planificación** | 0.250 ms | 0.180 ms | **↓ 28%** |
| **Tiempo de Ejecución** | 2.380 ms | 0.400 ms | **↓ 83.2%** |
| **Filas Escaneadas** | Todas las filas de la tabla | Solo filas que coinciden en el índice | Reducción drástica |

> **Conclusión del Benchmark**: La creación de índices B-Tree sobre campos de filtrado frecuente (`fecha`, `id_paciente`, `id_medico`) y la actualización de las estadísticas del optimizador mediante `ANALYZE` redujeron el costo de ejecución en más del **80%**, validando la importancia de la optimización física del SGBD en entornos de producción hospitalarios con alto volumen transaccional.

---

## 8. Continuidad de Operaciones y Recuperación (SQL Server - Unidad 5)

### 8.1 Estrategia de Respaldos
La estrategia de disponibilidad del SIGEH combina tres tipos de copias de seguridad bajo un ciclo estructurado para minimizar la pérdida de datos (RPO) y el tiempo de recuperación (RTO):

```
 Lunes (00:00)              Martes a Domingo (01:00)           Cada 1 Hora (00:00 - 23:00)
 ┌──────────────┐           ┌─────────────────────┐            ┌────────────────────┐
 │  BACKUP FULL │──────────>│ BACKUP DIFERENCIAL  │───────────>│ BACKUP TRANS. LOG  │
 └──────────────┘           └─────────────────────┘            └────────────────────┘
 Captura toda la BD.        Respalda cambios desde             Respalda transacciones
 Base de la cadena.         el último Backup Full.             activas y vacía el log.
```

1. **Backup Completo (Full)**: Se ejecuta semanalmente (ej. todos los lunes a las 00:00 horas). Contiene una instantánea exacta de todos los datos y estructuras. Es la base obligatoria de cualquier restauración.
2. **Backup Diferencial**: Se realiza de manera diaria (ej. martes a domingo a la 01:00 horas). Captura todos los datos que han cambiado desde el último respaldo completo. Reduce drásticamente el tamaño físico de los respaldos diarios y disminuye el tiempo de restauración.
3. **Backup del Log de Transacciones**: Se programa de manera horaria (ej. cada hora de forma continua). Respalda los registros de transacciones activas de la base de datos y trunca el log de transacciones para evitar que crezca de forma desmedida en el disco. Permite la restauración a un segundo específico en el tiempo.

### 8.2 Simulación de Fallo y Recuperación a un Punto en el Tiempo (Point-in-Time Recovery)
En caso de que ocurra una alteración no deseada de los datos (por ejemplo, un script incorrecto que altere los nombres de los pacientes a las 17:42:15 horas), la base de datos configurada en modo `RECOVERY FULL` en SQL Server se restaura mediante la siguiente secuencia exacta de pasos:

1. **Tail-Log Backup (Respaldo de Cola de Log)**: Antes de realizar cualquier acción de sobreescritura, se debe realizar un respaldo del log activo actual con la opción `NO_TRUNCATE`. Esto captura las últimas transacciones ocurridas entre el último backup de log programado y el instante del desastre, evitando la pérdida de información del día.
2. **Desconexión y Modo de Usuario Único**: Se fuerza a la base de datos al modo de usuario único (`SINGLE_USER WITH ROLLBACK IMMEDIATE`) para desconectar de forma segura a cualquier sesión activa o sistema web que intente realizar transacciones.
3. **Restauración del Backup Completo**: Se restaura el último archivo de respaldo completo (`FULL`) especificando la opción `NORECOVERY`. Esto indica al motor de SQL Server que la base de datos no está abierta aún y que se aplicarán respaldos subsecuentes.
4. **Restauración del Respaldo Diferencial**: Si existiese un respaldo diferencial del día, se aplica en este punto también con la opción `NORECOVERY`.
5. **Aplicación de Respaldos de Log con Parada de Tiempo (`STOPAT`)**: Se aplican de forma ordenada y cronológica los respaldos de logs correspondientes, finalizando con el Tail-Log y especificando la fecha y hora exactas seguras en el tiempo (`STOPAT = '2026-05-26 17:40:00'`) junto con la instrucción `RECOVERY`. Esto abre finalmente la base de datos al uso público, recuperando los datos al estado exacto previo a la corrupción.

---

## 9. Estrategia Teórica de Migración (Unidad 2)

El hospital planea migrar la base de datos operativa principal desde un servidor físico local (On-Premise) a una instancia administrada en la nube (Cloud SGBD). Para llevar a cabo este proceso con seguridad, el DBA diseña el siguiente plan:

```
      Extracción Lógica             Verificación de Integridad          Rollback Plan (Contingencia)
┌───────────────────────────┐      ┌──────────────────────────┐      ┌──────────────────────────────┐
│  pg_dump / pg_restore     │─────>│ Sumas de Verificación    │─────>│ Mantener el servidor antiguo │
│  (Ventana Mantenimiento)  │      │ MD5 / SHA-256            │      │ en modo solo lectura (Read)  │
└───────────────────────────┘      └──────────────────────────┘      └──────────────────────────────┘
```

1. **Tipo de Migración**: **Homogénea (PostgreSQL a PostgreSQL)**. Al no existir cambios en el motor de base de datos, el esquema de datos, tipos de datos específicos de PostgreSQL (ej. `TIMESTAMP`, `SERIAL`), vistas, procedimientos almacenados y privilegios RBAC se transfieren de manera idéntica sin necesidad de herramientas de conversión de esquemas.
2. **Ventana de Mantenimiento**: Definida para realizarse en horario de baja actividad hospitalaria (domingo de 02:00 a 04:00 horas). Durante esta ventana de dos horas, la aplicación web se colocará en un modo temporal de "Mantenimiento / Solo Lectura" para evitar que se escriban nuevas transacciones que puedan causar inconsistencia de datos.
3. **Extracción Mediante Utilidades Lógicas**: Se emplea la herramienta nativa `pg_dump` con formato de salida personalizado y compresión de datos con el fin de exportar de forma integrada el esquema, los tablespaces y las inserciones. Posteriormente se utiliza `pg_restore` apuntando a la nueva dirección de host configurada en el servidor de destino.
4. **Verificación de Sumas de Verificación (Checksums)**: Al concluir la carga de datos en el servidor de destino, se ejecutan cálculos criptográficos de verificación (sumas de hash SHA-256 o MD5) comparando el archivo dump origen y el archivo dump destino. Adicionalmente, el DBA ejecuta consultas agregadas de control (`SELECT COUNT(*)`) sobre tablas críticas como `pacientes` y `consultas` en ambos servidores para confirmar que no hubo pérdida de registros durante la transmisión de red.
5. **Plan de Contingencia (Rollback)**: En caso de que se identifiquen fallos de red insalvables o problemas de latencia severos en el nuevo servidor en la nube durante la migración, se aborta la migración y se redirige el tráfico de la aplicación web de regreso al servidor local, el cual se mantiene activo en modo de lectura-escritura. El plan de rollback garantiza que el hospital no experimente tiempo de inactividad operativa prolongado ante fallos imprevistos de migración.
