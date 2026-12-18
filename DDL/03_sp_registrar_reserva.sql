/* =========================================================================
   bd-cine | DDL 03 - Stored Procedure: registrar una reserva
   sp_RegistrarReserva

   Registra una reserva PENDIENTE de pago para una o más butacas de una
   función. Se graban todas las butacas o ninguna.

   Códigos de salida (@Codigo):
     0   Reserva registrada
     400 Lista de butacas inválida (vacía, repetida, > 10, no numérica) o
         minutos de vencimiento inválidos
     404 Cliente, función o butaca inexistente (o butaca de otra sala)
     409 Alguna butaca ya está ocupada en esa función
     422 La función ya empezó

   Ejemplo:
     DECLARE @Id INT, @Monto DECIMAL(10,2), @Expira DATETIME2(0), @Cod INT, @Msg NVARCHAR(200);
     EXEC dbo.sp_RegistrarReserva @ClienteId = 1, @FuncionId = 5, @Butacas = '12,13',
          @MinutosVencimiento = 10, @ReservaId = @Id OUTPUT, @MontoTotal = @Monto OUTPUT,
          @ExpiraEn = @Expira OUTPUT, @Codigo = @Cod OUTPUT, @Mensaje = @Msg OUTPUT;
     SELECT @Id, @Monto, @Expira, @Cod, @Msg;
   ========================================================================= */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

USE CineDB;
GO

CREATE OR ALTER PROCEDURE dbo.sp_RegistrarReserva
    @ClienteId          INT,
    @FuncionId          INT,
    @Butacas            VARCHAR(200),          -- IDs separados por coma, p. ej. '12,13,14'
    @MinutosVencimiento INT = 10,
    @ReservaId          INT            OUTPUT,
    @MontoTotal         DECIMAL(10,2)  OUTPUT,
    @ExpiraEn           DATETIME2(0)   OUTPUT,
    @Codigo             INT            OUTPUT,
    @Mensaje            NVARCHAR(200)  OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @MaxButacas      INT           = 10;
    DECLARE @RecargoPreferencial DECIMAL(4,2) = 1.20;   -- +20 % en butacas preferenciales

    SELECT @ReservaId = NULL, @MontoTotal = NULL, @ExpiraEn = NULL,
           @Codigo = 0, @Mensaje = NULL;

    /* ---------------------------------------------- 1. Validar la lista */
    DECLARE @Ids TABLE (butaca_id INT NULL);

    INSERT INTO @Ids (butaca_id)
    SELECT TRY_CAST(LTRIM(RTRIM(value)) AS INT)
    FROM STRING_SPLIT(ISNULL(@Butacas, ''), ',')
    WHERE LTRIM(RTRIM(value)) <> '';

    DECLARE @Total INT, @Distintas INT, @Invalidas INT;
    SELECT @Total     = COUNT(*),
           @Distintas = COUNT(DISTINCT butaca_id),
           @Invalidas = SUM(CASE WHEN butaca_id IS NULL OR butaca_id <= 0 THEN 1 ELSE 0 END)
    FROM @Ids;

    IF @Total = 0
    BEGIN
        SELECT @Codigo = 400, @Mensaje = N'Debe indicar al menos una butaca.';
        RETURN;
    END;
    IF @Invalidas > 0
    BEGIN
        SELECT @Codigo = 400, @Mensaje = N'La lista de butacas contiene valores no válidos.';
        RETURN;
    END;
    IF @Distintas <> @Total
    BEGIN
        SELECT @Codigo = 400, @Mensaje = N'La lista de butacas tiene IDs repetidos.';
        RETURN;
    END;
    IF @Total > @MaxButacas
    BEGIN
        SELECT @Codigo = 400, @Mensaje = CONCAT(N'Solo se pueden reservar hasta ', @MaxButacas, N' butacas.');
        RETURN;
    END;
    IF @MinutosVencimiento IS NULL OR @MinutosVencimiento NOT BETWEEN 1 AND 120
    BEGIN
        SELECT @Codigo = 400, @Mensaje = N'Los minutos de vencimiento deben estar entre 1 y 120.';
        RETURN;
    END;
    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE id = @ClienteId)
    BEGIN
        SELECT @Codigo = 404, @Mensaje = N'El cliente no existe.';
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        /* ---------- 2. Bloquear la función: serializa sus reservas */
        DECLARE @SalaId INT, @Inicio DATETIME2(0), @PrecioBase DECIMAL(10,2);

        SELECT @SalaId     = sala_id,
               @Inicio     = fecha_hora_inicio,
               @PrecioBase = precio_base
        FROM dbo.Funcion WITH (UPDLOCK, ROWLOCK)
        WHERE id = @FuncionId;

        /* ---------- 3. La función existe y no ha empezado */
        IF @SalaId IS NULL
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT @Codigo = 404, @Mensaje = N'La función no existe.';
            RETURN;
        END;

        DECLARE @Ahora DATETIME2(0) = dbo.fn_AhoraLima();

        IF @Inicio <= @Ahora
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT @Codigo = 422, @Mensaje = N'La función ya empezó.';
            RETURN;
        END;

        /* ---------- 4. Liberar las reservas vencidas de esta función */
        DECLARE @Vencidas TABLE (id INT PRIMARY KEY);

        UPDATE dbo.Reserva
           SET estado = 'vencida', fecha_actualizacion = @Ahora
        OUTPUT inserted.id INTO @Vencidas (id)
         WHERE funcion_id = @FuncionId
           AND estado = 'pendiente'
           AND expira_en < @Ahora;

        UPDATE d
           SET activa = 0
          FROM dbo.DetalleReserva d
          JOIN @Vencidas v ON v.id = d.reserva_id
         WHERE d.activa = 1;

        /* ---------- 5. Todas las butacas pertenecen a la sala de la función */
        DECLARE @NoValidas NVARCHAR(200);

        SELECT @NoValidas = STRING_AGG(CAST(i.butaca_id AS VARCHAR(10)), ',')
        FROM @Ids i
        LEFT JOIN dbo.Butaca b ON b.id = i.butaca_id AND b.sala_id = @SalaId
        WHERE b.id IS NULL;

        IF @NoValidas IS NOT NULL
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT @Codigo = 404, @Mensaje = CONCAT(N'Butacas inexistentes o de otra sala: ', @NoValidas, N'.');
            RETURN;
        END;

        /* ---------- 6. Ninguna butaca tiene un detalle activo en la función */
        DECLARE @Ocupadas NVARCHAR(200);

        SELECT @Ocupadas = STRING_AGG(CAST(d.butaca_id AS VARCHAR(10)), ',')
        FROM dbo.DetalleReserva d WITH (UPDLOCK, HOLDLOCK)
        JOIN @Ids i ON i.butaca_id = d.butaca_id
        WHERE d.funcion_id = @FuncionId
          AND d.activa = 1;

        IF @Ocupadas IS NOT NULL
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT @Codigo = 409, @Mensaje = CONCAT(N'Butacas ya ocupadas: ', @Ocupadas, N'.');
            RETURN;
        END;

        /* ---------- 7. Calcular el total (preferenciales con recargo) */
        DECLARE @Precios TABLE (butaca_id INT PRIMARY KEY, precio DECIMAL(10,2) NOT NULL);

        INSERT INTO @Precios (butaca_id, precio)
        SELECT b.id,
               CASE WHEN b.tipo = 'preferencial'
                    THEN ROUND(@PrecioBase * @RecargoPreferencial, 2)
                    ELSE @PrecioBase END
        FROM @Ids i
        JOIN dbo.Butaca b ON b.id = i.butaca_id;

        SELECT @MontoTotal = SUM(precio) FROM @Precios;

        /* La reserva vence a los N minutos, pero nunca después del inicio de la función */
        SET @ExpiraEn = DATEADD(MINUTE, @MinutosVencimiento, @Ahora);
        IF @ExpiraEn > @Inicio SET @ExpiraEn = @Inicio;

        /* ---------- 8. Registrar la reserva y sus detalles */
        INSERT INTO dbo.Reserva (cliente_id, funcion_id, fecha_reserva, expira_en, monto_total, estado)
        VALUES (@ClienteId, @FuncionId, @Ahora, @ExpiraEn, @MontoTotal, 'pendiente');

        SET @ReservaId = CAST(SCOPE_IDENTITY() AS INT);

        INSERT INTO dbo.DetalleReserva (reserva_id, funcion_id, butaca_id, precio, activa)
        SELECT @ReservaId, @FuncionId, butaca_id, precio, 1
        FROM @Precios;

        /* ---------- 9. Confirmar */
        COMMIT TRANSACTION;

        SELECT @Codigo = 0, @Mensaje = N'Reserva registrada.';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        SELECT @ReservaId = NULL, @MontoTotal = NULL, @ExpiraEn = NULL;

        /* Violación del índice único filtrado: otra transacción ocupó la butaca */
        IF ERROR_NUMBER() IN (2601, 2627)
        BEGIN
            SELECT @Codigo = 409, @Mensaje = N'Una o más butacas ya están ocupadas.';
            RETURN;
        END;

        THROW;
    END CATCH;
END;
GO

PRINT 'sp_RegistrarReserva creado.';
GO
