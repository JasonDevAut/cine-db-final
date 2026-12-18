/* =========================================================================
   bd-cine | DML 05 - Carga inicial de información
   - 5 géneros, 8 películas, 2 sedes, 4 salas
   - Butacas A–H × 10 por sala (filas G y H preferenciales, A1–A2 para discapacidad)
   - Funciones para 7 días a partir de la fecha de carga (15:00, 18:30 y 21:30)
   - 3 clientes de prueba y reservas de ejemplo en cada estado
   Re-ejecutable: limpia los datos antes de insertarlos.
   ========================================================================= */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
GO

USE CineDB;
GO

BEGIN TRANSACTION;

/* ------------------------------------------------------- Limpiar datos */
DELETE FROM dbo.Pago;
DELETE FROM dbo.DetalleReserva;
DELETE FROM dbo.Reserva;
DELETE FROM dbo.Cliente;
DELETE FROM dbo.Funcion;
DELETE FROM dbo.Butaca;
DELETE FROM dbo.Sala;
DELETE FROM dbo.Sede;
DELETE FROM dbo.Pelicula;
DELETE FROM dbo.Genero;

/* Reiniciar los IDENTITY a 1. Solo en tablas que ya tuvieron filas:
   en una tabla recién creada RESEED 0 haría que el primer id sea 0. */
DECLARE @Tabla SYSNAME, @Sql NVARCHAR(300);
DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT QUOTENAME(SCHEMA_NAME(t.schema_id)) + '.' + QUOTENAME(t.name)
    FROM sys.identity_columns ic
    JOIN sys.tables t ON t.object_id = ic.object_id
    WHERE ic.last_value IS NOT NULL
      AND t.name IN ('Pago','DetalleReserva','Reserva','Cliente','Funcion','Butaca','Sala','Sede','Pelicula','Genero');
OPEN cur;
FETCH NEXT FROM cur INTO @Tabla;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @Sql = N'DBCC CHECKIDENT (''' + @Tabla + N''', RESEED, 0) WITH NO_INFOMSGS;';
    EXEC sp_executesql @Sql;
    FETCH NEXT FROM cur INTO @Tabla;
END;
CLOSE cur;
DEALLOCATE cur;

/* ------------------------------------------------------------ Géneros */
INSERT INTO dbo.Genero (nombre) VALUES
    (N'Acción'),
    (N'Animación'),
    (N'Comedia'),
    (N'Drama'),
    (N'Terror');

/* ---------------------------------------------------------- Películas */
INSERT INTO dbo.Pelicula (titulo, sinopsis, duracion_min, clasificacion, genero_id, poster_url) VALUES
    (N'Horizonte Rojo',        N'Una piloto de rescate debe cruzar una tormenta solar para salvar a su tripulación.', 128, '+14', 1, N'https://placehold.co/300x450?text=Horizonte+Rojo'),
    (N'El Último Guardián',    N'Un exagente protege a una testigo clave mientras toda la ciudad lo persigue.',        115, '+14', 1, N'https://placehold.co/300x450?text=El+Ultimo+Guardian'),
    (N'Pipo y la Isla Flotante', N'Un pingüino curioso descubre una isla que viaja entre las nubes.',                  95, 'APT', 2, N'https://placehold.co/300x450?text=Pipo'),
    (N'Robotina',              N'Una robot de limpieza sueña con convertirse en chef.',                                102, 'APT', 2, N'https://placehold.co/300x450?text=Robotina'),
    (N'Boda en Miraflores',    N'Dos familias rivales deben organizar juntas la boda de sus hijos.',                  110, 'APT', 3, N'https://placehold.co/300x450?text=Boda+en+Miraflores'),
    (N'Cartas al Andes',       N'Una maestra rural mantiene viva la esperanza de un pueblo a través de sus cartas.',  132, '+14', 4, N'https://placehold.co/300x450?text=Cartas+al+Andes'),
    (N'La Casa del Pantano',   N'Un grupo de amigos pasa la noche en una casa que nadie quiere visitar.',             98, '+18', 5, N'https://placehold.co/300x450?text=La+Casa+del+Pantano'),
    (N'Eco Silencioso',        N'Una ingeniera de sonido escucha voces en grabaciones antiguas.',                     107, '+18', 5, N'https://placehold.co/300x450?text=Eco+Silencioso');

/* -------------------------------------------------------------- Sedes */
INSERT INTO dbo.Sede (nombre, direccion, distrito) VALUES
    (N'Cine Centro',   N'Av. Arequipa 1250',     N'Lince'),
    (N'Cine Costa',    N'Malecón de la Reserva 610', N'Miraflores');

/* -------------------------------------------------------------- Salas */
INSERT INTO dbo.Sala (sede_id, nombre, tipo, capacidad) VALUES
    (1, N'Sala 1', '2D',   80),
    (1, N'Sala 2', '3D',   80),
    (2, N'Sala 1', '2D',   80),
    (2, N'Sala IMAX', 'IMAX', 80);

/* ------------------------------------------- Butacas: A–H × 1..10 por sala */
;WITH Filas AS (
    SELECT fila FROM (VALUES ('A'),('B'),('C'),('D'),('E'),('F'),('G'),('H')) AS f(fila)
), Numeros AS (
    SELECT TOP (10) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS numero
    FROM sys.all_objects
)
INSERT INTO dbo.Butaca (sala_id, fila, numero, tipo)
SELECT s.id, f.fila, n.numero,
       CASE
           WHEN f.fila IN ('G', 'H')               THEN 'preferencial'
           WHEN f.fila = 'A' AND n.numero IN (1, 2) THEN 'discapacidad'
           ELSE 'normal'
       END
FROM dbo.Sala s
CROSS JOIN Filas f
CROSS JOIN Numeros n
ORDER BY s.id, f.fila, n.numero;

/* ---------------------------- Funciones: 7 días × 3 horarios × 4 salas */
DECLARE @Hoy DATE = CAST(dbo.fn_AhoraLima() AS DATE);

;WITH Dias AS (
    SELECT d FROM (VALUES (0),(1),(2),(3),(4),(5),(6)) AS x(d)
), Horarios AS (
    -- minutos desde la medianoche: 15:00, 18:30 y 21:30
    SELECT slot, minutos FROM (VALUES (0, 900), (1, 1110), (2, 1290)) AS h(slot, minutos)
)
INSERT INTO dbo.Funcion (pelicula_id, sala_id, fecha_hora_inicio, idioma, precio_base)
SELECT ((s.id + h.slot + dd.d) % 8) + 1,
       s.id,
       DATEADD(MINUTE, h.minutos, DATEADD(DAY, dd.d, CAST(@Hoy AS DATETIME2(0)))),
       CASE WHEN (s.id + h.slot) % 2 = 0 THEN 'doblada' ELSE 'subtitulada' END,
       CASE s.tipo WHEN '2D' THEN 18.00 WHEN '3D' THEN 24.00 ELSE 32.00 END
FROM dbo.Sala s
CROSS JOIN Dias dd
CROSS JOIN Horarios h
ORDER BY dd.d, s.id, h.slot;

/* ----------------------------------------------- Clientes de prueba
   entra_oid ficticios: los usuarios reales de Entra ID se registran solos
   en su primer login (claim "oid"). */
INSERT INTO dbo.Cliente (entra_oid, nombres, email, dni, telefono) VALUES
    ('demo-oid-0000-0000-000000000001', N'Ana Torres Quispe',   N'ana.torres@demo.cine.pe',   '71234567', '987654321'),
    ('demo-oid-0000-0000-000000000002', N'Luis Ramos Huamán',   N'luis.ramos@demo.cine.pe',   '72345678', '912345678'),
    ('demo-oid-0000-0000-000000000003', N'Carla Díaz Mendoza',  N'carla.diaz@demo.cine.pe',   NULL,       NULL);

/* ------------------------------------- Reservas de ejemplo (una por estado)
   Todas sobre la función de mañana a las 18:30 en la Sala 1 de Cine Centro. */
DECLARE @Funcion INT, @Precio DECIMAL(10,2), @Ahora DATETIME2(0) = dbo.fn_AhoraLima();

SELECT @Funcion = id, @Precio = precio_base
FROM dbo.Funcion
WHERE sala_id = 1
  AND fecha_hora_inicio = DATEADD(MINUTE, 1110, DATEADD(DAY, 1, CAST(@Hoy AS DATETIME2(0))));

DECLARE @R INT;

/* 1) PENDIENTE ya vencida (sus butacas siguen activas: el SP o el job las liberan) */
INSERT INTO dbo.Reserva (cliente_id, funcion_id, fecha_reserva, expira_en, monto_total, estado)
VALUES (1, @Funcion, DATEADD(MINUTE, -30, @Ahora), DATEADD(MINUTE, -20, @Ahora), @Precio * 2, 'pendiente');
SET @R = CAST(SCOPE_IDENTITY() AS INT);

INSERT INTO dbo.DetalleReserva (reserva_id, funcion_id, butaca_id, precio, activa)
SELECT @R, @Funcion, b.id, @Precio, 1
FROM dbo.Butaca b
WHERE b.sala_id = 1 AND b.fila = 'C' AND b.numero IN (5, 6);

/* 2) PAGADA (con su pago simulado y código QR) */
INSERT INTO dbo.Reserva (cliente_id, funcion_id, fecha_reserva, expira_en, monto_total, estado, codigo_qr, fecha_actualizacion)
VALUES (2, @Funcion, DATEADD(MINUTE, -15, @Ahora), DATEADD(MINUTE, -5, @Ahora), @Precio * 2, 'pagada',
        'CINE-DEMO-PAGADA0001', DATEADD(MINUTE, -10, @Ahora));
SET @R = CAST(SCOPE_IDENTITY() AS INT);

INSERT INTO dbo.DetalleReserva (reserva_id, funcion_id, butaca_id, precio, activa)
SELECT @R, @Funcion, b.id, @Precio, 1
FROM dbo.Butaca b
WHERE b.sala_id = 1 AND b.fila = 'D' AND b.numero IN (5, 6);

INSERT INTO dbo.Pago (reserva_id, metodo, monto, codigo_operacion, fecha)
VALUES (@R, 'yape', @Precio * 2, 'YAPE-DEMO-0001', DATEADD(MINUTE, -10, @Ahora));

/* 3) CANCELADA (su butaca quedó libre: activa = 0) */
INSERT INTO dbo.Reserva (cliente_id, funcion_id, fecha_reserva, expira_en, monto_total, estado, fecha_actualizacion)
VALUES (3, @Funcion, DATEADD(MINUTE, -50, @Ahora), DATEADD(MINUTE, -40, @Ahora), @Precio, 'cancelada', DATEADD(MINUTE, -45, @Ahora));
SET @R = CAST(SCOPE_IDENTITY() AS INT);

INSERT INTO dbo.DetalleReserva (reserva_id, funcion_id, butaca_id, precio, activa)
SELECT @R, @Funcion, b.id, @Precio, 0
FROM dbo.Butaca b
WHERE b.sala_id = 1 AND b.fila = 'E' AND b.numero = 5;

COMMIT TRANSACTION;
GO

/* ------------------------------------------------------------ Resumen */
SELECT 'Genero' AS tabla, COUNT(*) AS filas FROM dbo.Genero
UNION ALL SELECT 'Pelicula', COUNT(*) FROM dbo.Pelicula
UNION ALL SELECT 'Sede', COUNT(*) FROM dbo.Sede
UNION ALL SELECT 'Sala', COUNT(*) FROM dbo.Sala
UNION ALL SELECT 'Butaca', COUNT(*) FROM dbo.Butaca
UNION ALL SELECT 'Funcion', COUNT(*) FROM dbo.Funcion
UNION ALL SELECT 'Cliente', COUNT(*) FROM dbo.Cliente
UNION ALL SELECT 'Reserva', COUNT(*) FROM dbo.Reserva
UNION ALL SELECT 'DetalleReserva', COUNT(*) FROM dbo.DetalleReserva
UNION ALL SELECT 'Pago', COUNT(*) FROM dbo.Pago;
GO
