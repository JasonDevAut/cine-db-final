/* =========================================================================
   bd-cine | DDL 01 - Creación de la base de datos y de las tablas
   Sistema de Venta de Entradas de Cine
   Motor: SQL Server 2022
   Re-ejecutable: elimina las tablas existentes antes de crearlas.

   Azure SQL Database: conectarse directamente a la base CineDB (creada desde
   el portal). El CREATE DATABASE solo se ejecuta si la base no existe.
   ========================================================================= */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- SQL dinámico: Azure SQL Database no compila CREATE DATABASE fuera de master
IF DB_ID(N'CineDB') IS NULL
    EXEC (N'CREATE DATABASE CineDB COLLATE Modern_Spanish_CI_AS');
GO

USE CineDB;
GO

/* Eliminar en orden inverso a las dependencias */
DROP PROCEDURE IF EXISTS dbo.sp_RegistrarPago;
DROP PROCEDURE IF EXISTS dbo.sp_RegistrarReserva;
DROP TABLE IF EXISTS dbo.Pago;
DROP TABLE IF EXISTS dbo.DetalleReserva;
DROP TABLE IF EXISTS dbo.Reserva;
DROP TABLE IF EXISTS dbo.Cliente;
DROP TABLE IF EXISTS dbo.Funcion;
DROP TABLE IF EXISTS dbo.Butaca;
DROP TABLE IF EXISTS dbo.Sala;
DROP TABLE IF EXISTS dbo.Sede;
DROP TABLE IF EXISTS dbo.Pelicula;
DROP TABLE IF EXISTS dbo.Genero;
DROP FUNCTION IF EXISTS dbo.fn_AhoraLima;
GO

/* ------------------------------------------------- Hora de negocio (Perú)
   Azure SQL Database siempre trabaja en UTC (SYSDATETIME() devuelve la hora
   UTC). Toda fecha del negocio se calcula en hora de Lima (UTC-5) con esta
   función, así la base responde igual en cualquier servidor. */
CREATE FUNCTION dbo.fn_AhoraLima()
RETURNS DATETIME2(0)
AS
BEGIN
    RETURN CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'SA Pacific Standard Time' AS DATETIME2(0));
END;
GO

/* ------------------------------------------------------------------ Genero */
CREATE TABLE dbo.Genero (
    id      INT IDENTITY(1,1) NOT NULL,
    nombre  NVARCHAR(50)      NOT NULL,
    CONSTRAINT PK_Genero PRIMARY KEY (id),
    CONSTRAINT UQ_Genero_Nombre UNIQUE (nombre)
);
GO

/* ---------------------------------------------------------------- Pelicula */
CREATE TABLE dbo.Pelicula (
    id              INT IDENTITY(1,1) NOT NULL,
    titulo          NVARCHAR(150)     NOT NULL,
    sinopsis        NVARCHAR(1000)    NULL,
    duracion_min    INT               NOT NULL,
    clasificacion   VARCHAR(4)        NOT NULL,
    genero_id       INT               NOT NULL,
    poster_url      NVARCHAR(500)     NULL,
    activo          BIT               NOT NULL CONSTRAINT DF_Pelicula_Activo DEFAULT (1),
    fecha_creacion  DATETIME2(0)      NOT NULL CONSTRAINT DF_Pelicula_FechaCreacion DEFAULT (dbo.fn_AhoraLima()),
    CONSTRAINT PK_Pelicula PRIMARY KEY (id),
    CONSTRAINT FK_Pelicula_Genero FOREIGN KEY (genero_id) REFERENCES dbo.Genero (id),
    CONSTRAINT CK_Pelicula_Duracion CHECK (duracion_min BETWEEN 1 AND 400),
    CONSTRAINT CK_Pelicula_Clasificacion CHECK (clasificacion IN ('APT', '+14', '+18'))
);
GO

/* -------------------------------------------------------------------- Sede */
CREATE TABLE dbo.Sede (
    id          INT IDENTITY(1,1) NOT NULL,
    nombre      NVARCHAR(100)     NOT NULL,
    direccion   NVARCHAR(200)     NOT NULL,
    distrito    NVARCHAR(100)     NOT NULL,
    CONSTRAINT PK_Sede PRIMARY KEY (id),
    CONSTRAINT UQ_Sede_Nombre UNIQUE (nombre)
);
GO

/* -------------------------------------------------------------------- Sala */
CREATE TABLE dbo.Sala (
    id          INT IDENTITY(1,1) NOT NULL,
    sede_id     INT               NOT NULL,
    nombre      NVARCHAR(50)      NOT NULL,
    tipo        VARCHAR(4)        NOT NULL,
    capacidad   INT               NOT NULL,
    CONSTRAINT PK_Sala PRIMARY KEY (id),
    CONSTRAINT FK_Sala_Sede FOREIGN KEY (sede_id) REFERENCES dbo.Sede (id),
    CONSTRAINT UQ_Sala_Sede_Nombre UNIQUE (sede_id, nombre),
    CONSTRAINT CK_Sala_Tipo CHECK (tipo IN ('2D', '3D', 'IMAX')),
    CONSTRAINT CK_Sala_Capacidad CHECK (capacidad > 0)
);
GO

/* ------------------------------------------------------------------ Butaca */
CREATE TABLE dbo.Butaca (
    id          INT IDENTITY(1,1) NOT NULL,
    sala_id     INT               NOT NULL,
    fila        CHAR(1)           NOT NULL,
    numero      INT               NOT NULL,
    tipo        VARCHAR(12)       NOT NULL CONSTRAINT DF_Butaca_Tipo DEFAULT ('normal'),
    CONSTRAINT PK_Butaca PRIMARY KEY (id),
    CONSTRAINT FK_Butaca_Sala FOREIGN KEY (sala_id) REFERENCES dbo.Sala (id),
    CONSTRAINT CK_Butaca_Fila CHECK (fila LIKE '[A-Z]'),
    CONSTRAINT CK_Butaca_Numero CHECK (numero BETWEEN 1 AND 50),
    CONSTRAINT CK_Butaca_Tipo CHECK (tipo IN ('normal', 'preferencial', 'discapacidad'))
);
GO

/* ----------------------------------------------------------------- Funcion */
CREATE TABLE dbo.Funcion (
    id                  INT IDENTITY(1,1) NOT NULL,
    pelicula_id         INT               NOT NULL,
    sala_id             INT               NOT NULL,
    fecha_hora_inicio   DATETIME2(0)      NOT NULL,
    idioma              VARCHAR(12)       NOT NULL,
    precio_base         DECIMAL(10,2)     NOT NULL,
    CONSTRAINT PK_Funcion PRIMARY KEY (id),
    CONSTRAINT FK_Funcion_Pelicula FOREIGN KEY (pelicula_id) REFERENCES dbo.Pelicula (id),
    CONSTRAINT FK_Funcion_Sala FOREIGN KEY (sala_id) REFERENCES dbo.Sala (id),
    CONSTRAINT CK_Funcion_Idioma CHECK (idioma IN ('doblada', 'subtitulada')),
    CONSTRAINT CK_Funcion_Precio CHECK (precio_base > 0)
);
GO

/* ----------------------------------------------------------------- Cliente */
CREATE TABLE dbo.Cliente (
    id              INT IDENTITY(1,1) NOT NULL,
    entra_oid       VARCHAR(64)       NOT NULL,   -- claim "oid" de Microsoft Entra ID
    nombres         NVARCHAR(150)     NOT NULL,
    email           NVARCHAR(150)     NOT NULL,
    dni             CHAR(8)           NULL,       -- NULL hasta que el cliente complete su perfil
    telefono        VARCHAR(9)        NULL,
    fecha_registro  DATETIME2(0)      NOT NULL CONSTRAINT DF_Cliente_FechaRegistro DEFAULT (dbo.fn_AhoraLima()),
    CONSTRAINT PK_Cliente PRIMARY KEY (id),
    CONSTRAINT CK_Cliente_Dni CHECK (dni IS NULL OR dni NOT LIKE '%[^0-9]%'),
    CONSTRAINT CK_Cliente_Telefono CHECK (telefono IS NULL OR (LEN(telefono) = 9 AND telefono NOT LIKE '%[^0-9]%'))
);
GO

/* ----------------------------------------------------------------- Reserva */
CREATE TABLE dbo.Reserva (
    id                  INT IDENTITY(1,1) NOT NULL,
    cliente_id          INT               NOT NULL,
    funcion_id          INT               NOT NULL,
    fecha_reserva       DATETIME2(0)      NOT NULL CONSTRAINT DF_Reserva_FechaReserva DEFAULT (dbo.fn_AhoraLima()),
    expira_en           DATETIME2(0)      NOT NULL,
    monto_total         DECIMAL(10,2)     NOT NULL,
    estado              VARCHAR(10)       NOT NULL CONSTRAINT DF_Reserva_Estado DEFAULT ('pendiente'),
    codigo_qr           VARCHAR(40)       NULL,       -- NULL hasta que se paga
    fecha_actualizacion DATETIME2(0)      NULL,
    CONSTRAINT PK_Reserva PRIMARY KEY (id),
    -- Permite la FK compuesta desde DetalleReserva (reserva_id, funcion_id)
    CONSTRAINT UQ_Reserva_Id_Funcion UNIQUE (id, funcion_id),
    CONSTRAINT FK_Reserva_Cliente FOREIGN KEY (cliente_id) REFERENCES dbo.Cliente (id),
    CONSTRAINT FK_Reserva_Funcion FOREIGN KEY (funcion_id) REFERENCES dbo.Funcion (id),
    CONSTRAINT CK_Reserva_Estado CHECK (estado IN ('pendiente', 'pagada', 'cancelada', 'vencida')),
    CONSTRAINT CK_Reserva_CodigoQr CHECK (codigo_qr IS NULL OR estado = 'pagada'),
    CONSTRAINT CK_Reserva_ExpiraEn CHECK (expira_en > fecha_reserva),
    CONSTRAINT CK_Reserva_Monto CHECK (monto_total >= 0)
);
GO

/* ---------------------------------------------------------- DetalleReserva */
CREATE TABLE dbo.DetalleReserva (
    id          INT IDENTITY(1,1) NOT NULL,
    reserva_id  INT               NOT NULL,
    funcion_id  INT               NOT NULL,   -- redundante a propósito: permite el índice único (funcion_id, butaca_id)
    butaca_id   INT               NOT NULL,
    precio      DECIMAL(10,2)     NOT NULL,
    activa      BIT               NOT NULL CONSTRAINT DF_DetalleReserva_Activa DEFAULT (1),
    CONSTRAINT PK_DetalleReserva PRIMARY KEY (id),
    -- FK compuesta: el detalle no puede apuntar a una función distinta a la de su reserva
    CONSTRAINT FK_DetalleReserva_Reserva FOREIGN KEY (reserva_id, funcion_id) REFERENCES dbo.Reserva (id, funcion_id),
    CONSTRAINT FK_DetalleReserva_Butaca FOREIGN KEY (butaca_id) REFERENCES dbo.Butaca (id),
    CONSTRAINT CK_DetalleReserva_Precio CHECK (precio >= 0)
);
GO

/* -------------------------------------------------------------------- Pago */
CREATE TABLE dbo.Pago (
    id                  INT IDENTITY(1,1) NOT NULL,
    reserva_id          INT               NOT NULL,
    metodo              VARCHAR(10)       NOT NULL,   -- pago SIMULADO: no hay pasarela real
    monto               DECIMAL(10,2)     NOT NULL,
    codigo_operacion    VARCHAR(50)       NOT NULL,
    fecha               DATETIME2(0)      NOT NULL CONSTRAINT DF_Pago_Fecha DEFAULT (dbo.fn_AhoraLima()),
    CONSTRAINT PK_Pago PRIMARY KEY (id),
    CONSTRAINT FK_Pago_Reserva FOREIGN KEY (reserva_id) REFERENCES dbo.Reserva (id),
    CONSTRAINT UQ_Pago_Reserva UNIQUE (reserva_id),
    CONSTRAINT CK_Pago_Metodo CHECK (metodo IN ('tarjeta', 'yape', 'plin')),
    CONSTRAINT CK_Pago_Monto CHECK (monto > 0)
);
GO

PRINT 'Tablas de CineDB creadas.';
GO
