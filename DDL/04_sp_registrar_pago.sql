/* =========================================================================
   bd-cine | DDL 04 - Stored Procedure: registrar el pago de una reserva
   sp_RegistrarPago  (pago SIMULADO: no se integra una pasarela real)

   Códigos de salida (@Codigo):
     0   Pago registrado: la reserva pasa a 'pagada' y se genera el código QR
     400 Método de pago inválido
     403 La reserva es de otro cliente
     404 La reserva no existe
     409 La reserva no está pendiente (pagada, cancelada o vencida)
     410 La reserva venció: se marca 'vencida' y se liberan sus butacas
   ========================================================================= */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

USE CineDB;
GO

CREATE OR ALTER PROCEDURE dbo.sp_RegistrarPago
    @ReservaId        INT,
    @ClienteId        INT,
    @Metodo           VARCHAR(10),
    @CodigoOperacion  VARCHAR(50),
    @CodigoQr         VARCHAR(40)    OUTPUT,
    @Monto            DECIMAL(10,2)  OUTPUT,
    @Codigo           INT            OUTPUT,
    @Mensaje          NVARCHAR(200)  OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SELECT @CodigoQr = NULL, @Monto = NULL, @Codigo = 0, @Mensaje = NULL;

    IF @Metodo IS NULL OR @Metodo NOT IN ('tarjeta', 'yape', 'plin')
    BEGIN
        SELECT @Codigo = 400, @Mensaje = N'Método de pago inválido.';
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        /* 1. Bloquear la reserva */
        DECLARE @Dueno INT, @Estado VARCHAR(10), @ExpiraEn DATETIME2(0), @Total DECIMAL(10,2);

        SELECT @Dueno    = cliente_id,
               @Estado   = estado,
               @ExpiraEn = expira_en,
               @Total    = monto_total
        FROM dbo.Reserva WITH (UPDLOCK, ROWLOCK)
        WHERE id = @ReservaId;

        IF @Dueno IS NULL
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT @Codigo = 404, @Mensaje = N'La reserva no existe.';
            RETURN;
        END;

        /* 2. Dueño y estado */
        IF @Dueno <> @ClienteId
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT @Codigo = 403, @Mensaje = N'La reserva pertenece a otro cliente.';
            RETURN;
        END;

        IF @Estado <> 'pendiente'
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT @Codigo = 409, @Mensaje = CONCAT(N'La reserva no está pendiente (estado: ', @Estado, N').');
            RETURN;
        END;

        DECLARE @Ahora DATETIME2(0) = dbo.fn_AhoraLima();

        /* 3. Vencida: marcarla y liberar sus butacas */
        IF @ExpiraEn < @Ahora
        BEGIN
            UPDATE dbo.Reserva
               SET estado = 'vencida', fecha_actualizacion = @Ahora
             WHERE id = @ReservaId;

            UPDATE dbo.DetalleReserva
               SET activa = 0
             WHERE reserva_id = @ReservaId
               AND activa = 1;

            COMMIT TRANSACTION;
            SELECT @Codigo = 410, @Mensaje = N'La reserva venció y sus butacas fueron liberadas.';
            RETURN;
        END;

        /* 4. Registrar el pago y generar el código QR */
        SET @CodigoQr = CONCAT('CINE-', @ReservaId, '-',
                               UPPER(LEFT(REPLACE(CONVERT(VARCHAR(36), NEWID()), '-', ''), 12)));
        SET @Monto = @Total;

        INSERT INTO dbo.Pago (reserva_id, metodo, monto, codigo_operacion, fecha)
        VALUES (@ReservaId, @Metodo, @Total, @CodigoOperacion, @Ahora);

        UPDATE dbo.Reserva
           SET estado = 'pagada', codigo_qr = @CodigoQr, fecha_actualizacion = @Ahora
         WHERE id = @ReservaId;

        COMMIT TRANSACTION;

        SELECT @Codigo = 0, @Mensaje = N'Pago registrado.';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @CodigoQr = NULL, @Monto = NULL;

        /* Pago duplicado (UQ_Pago_Reserva) */
        IF ERROR_NUMBER() IN (2601, 2627)
        BEGIN
            SELECT @Codigo = 409, @Mensaje = N'La reserva ya tiene un pago registrado.';
            RETURN;
        END;

        THROW;
    END CATCH;
END;
GO

PRINT 'sp_RegistrarPago creado.';
GO
