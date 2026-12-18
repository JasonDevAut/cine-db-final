/* =========================================================================
   bd-cine | DDL 02 - Creación de índices
   Los índices filtrados exigen SET QUOTED_IDENTIFIER ON y SET ANSI_NULLS ON
   en este script y en las conexiones que modifiquen esas tablas
   (el driver mssql de Node.js ya los activa).
   ========================================================================= */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

USE CineDB;
GO

/* Cartelera: funciones de una película ordenadas por fecha */
CREATE NONCLUSTERED INDEX IX_Funcion_Pelicula_Fecha
    ON dbo.Funcion (pelicula_id, fecha_hora_inicio)
    INCLUDE (sala_id, idioma, precio_base);
GO

/* Validar solapamientos y listar funciones por sala */
CREATE NONCLUSTERED INDEX IX_Funcion_Sala_Fecha
    ON dbo.Funcion (sala_id, fecha_hora_inicio);
GO

/* REGLA PRINCIPAL: una butaca no puede estar ocupada dos veces en la misma función.
   Filtrado por activa = 1: al cancelar o vencer una reserva sus detalles pasan a
   activa = 0, la butaca queda libre y el historial se conserva. */
CREATE UNIQUE NONCLUSTERED INDEX UX_DetalleReserva_Funcion_Butaca
    ON dbo.DetalleReserva (funcion_id, butaca_id)
    WHERE activa = 1;
GO

/* Detalles de una reserva */
CREATE NONCLUSTERED INDEX IX_DetalleReserva_Reserva
    ON dbo.DetalleReserva (reserva_id)
    INCLUDE (butaca_id, precio, activa);
GO

/* Encontrar rápido las reservas pendientes vencidas */
CREATE NONCLUSTERED INDEX IX_Reserva_Pendiente_Expira
    ON dbo.Reserva (estado, expira_en)
    INCLUDE (funcion_id);
GO

/* "Mis reservas" del cliente, más recientes primero */
CREATE NONCLUSTERED INDEX IX_Reserva_Cliente_Fecha
    ON dbo.Reserva (cliente_id, fecha_reserva DESC);
GO

/* Reporte de ventas por fecha */
CREATE NONCLUSTERED INDEX IX_Pago_Fecha
    ON dbo.Pago (fecha)
    INCLUDE (reserva_id, metodo, monto);
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_Cliente_Email
    ON dbo.Cliente (email);
GO

/* En SQL Server un índice único normal admite un solo NULL;
   el DNI llega después del primer login, así que se filtra. */
CREATE UNIQUE NONCLUSTERED INDEX UX_Cliente_Dni
    ON dbo.Cliente (dni)
    WHERE dni IS NOT NULL;
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_Cliente_EntraOid
    ON dbo.Cliente (entra_oid);
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_Butaca_Sala_Fila_Numero
    ON dbo.Butaca (sala_id, fila, numero);
GO

PRINT 'Índices de CineDB creados.';
GO
