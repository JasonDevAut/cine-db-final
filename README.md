# bd-cine — Base de datos del Sistema de Venta de Entradas de Cine

Scripts de **SQL Server 2022** para el backend [`api-cine`](../api-cine): creación de tablas, índices, stored procedures y carga inicial.

## Estructura

```
bd-cine/
├── DDL/
│   ├── 01_creacion_tablas.sql        ← base CineDB, 10 tablas, PK, FK y CHECK
│   ├── 02_creacion_indices.sql       ← índices (incluye los únicos filtrados)
│   ├── 03_sp_registrar_reserva.sql   ← sp_RegistrarReserva (registrar una reserva)
│   └── 04_sp_registrar_pago.sql      ← sp_RegistrarPago (pago simulado)
├── DML/
│   └── 05_carga_inicial.sql          ← INSERT de la carga inicial
├── diagrama/
│   └── diagrama_bd.png               ← diagrama de la base de datos
├── docker/
│   └── init-db.sh                    ← ejecuta los scripts en orden (Docker local)
├── cargar-azure.sh                   ← ejecuta los scripts en Azure SQL Database
├── docker-compose.yml                ← SQL Server + contenedor de inicialización
└── .env.example
```

## Levantar la base con Docker

```bash
cp .env.example .env          # opcional: cambia la contraseña de sa o el puerto
docker compose up -d          # levanta SQL Server y ejecuta los scripts en orden
docker logs -f cine-db-init   # ver el avance; termina con "CineDB lista."
```

- Servidor: `localhost,1433` · usuario `sa` · contraseña `Cine_Passw0rd!` (o la de tu `.env`) · base `CineDB`.
- El contenedor corre en **UTC**, igual que Azure SQL Database. La base no depende de eso: ver [Hora de negocio](#hora-de-negocio-perú).
- Si `CineDB` ya existe, los scripts no se vuelven a ejecutar. Para **recrearla desde cero** (por ejemplo, para que las funciones vuelvan a ser de los próximos 7 días):

```bash
RESET_DB=1 docker compose up db-init
```

## Ejecutarlos a mano (SSMS / Azure Data Studio / sqlcmd)

Ejecutar en este orden, con `QUOTED_IDENTIFIER ON` y `ANSI_NULLS ON` (obligatorio por los índices filtrados; en `sqlcmd` usar `-I`):

| # | Archivo | Tipo | Qué hace |
| --- | --- | --- | --- |
| 1 | `DDL/01_creacion_tablas.sql` | DDL | Crea `CineDB` y las tablas (re-ejecutable) |
| 2 | `DDL/02_creacion_indices.sql` | DDL | Crea los índices |
| 3 | `DDL/03_sp_registrar_reserva.sql` | DDL | Crea `sp_RegistrarReserva` |
| 4 | `DDL/04_sp_registrar_pago.sql` | DDL | Crea `sp_RegistrarPago` |
| 5 | `DML/05_carga_inicial.sql` | DML | Carga los datos iniciales (re-ejecutable) |

```bash
sqlcmd -C -I -S localhost -U sa -P 'Cine_Passw0rd!' -i DDL/01_creacion_tablas.sql
# ... y así con los demás, en orden
```

## Hora de negocio (Perú)

Azure SQL Database **siempre trabaja en UTC** (`SYSDATETIME()` devuelve la hora UTC y no se puede cambiar). Por eso ningún script usa `SYSDATETIME()`: toda fecha del negocio (fecha de reserva, vencimiento, inicio de función, pago y carga inicial) se calcula con

```sql
dbo.fn_AhoraLima()   -- CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'SA Pacific Standard Time' AS DATETIME2(0))
```

Las funciones se guardan en hora de Lima, y la base responde igual en el Docker local (UTC) y en Azure. La función se crea en `01_creacion_tablas.sql` antes que las tablas, porque la usan sus valores por defecto.

## Cargar la base en Azure SQL Database

1. **Crear la base** en el portal: *Azure SQL → SQL databases → Create* → banner *"Want to try Azure SQL Database for free?" → Apply offer*.
   - Base: `CineDB`. Servidor nuevo `sql-cine-<iniciales>` con autenticación **"Uso de la autenticación de SQL y Microsoft Entra"** (o solo SQL) y login `cineadmin`.
   - *Behavior when free limit reached*: **Auto-pause the database until next month** (nunca cobra).
   - *Networking*: **Public endpoint**, **Allow Azure services and resources to access this server = Yes** y **Add current client IP address = Yes**.
   - *Additional settings → Database collation*: `Modern_Spanish_CI_AS`.
2. **Ejecutar los scripts** conectados directamente a `CineDB` (en Azure no se puede cambiar de base con `USE`, y el `CREATE DATABASE` del script se salta porque la base ya existe). Hay dos opciones:
   - **Con el script** (solo necesita Docker):

     ```bash
     AZ_SQL_SERVER=sql-cine-<iniciales>.database.windows.net \
     AZ_SQL_USER=cineadmin AZ_SQL_PASSWORD='<contraseña>' ./cargar-azure.sh
     ```

   - **Con SSMS**: conectarse a `sql-cine-<iniciales>.database.windows.net` (*SQL Server Authentication*), elegir **CineDB** en el selector de base y ejecutar los scripts 01 → 05 en orden.
3. Ahí mismo, en SSMS, se puede armar el diagrama (*Database Diagrams → New Database Diagram*) para la captura del informe.

> La base gratuita se **pausa** cuando no se usa. La primera conexión después de una pausa puede tardar alrededor de un minuto; el script reintenta y la API también.

## Modelo de datos

![Diagrama de la base de datos](diagrama/diagrama_bd.png)

> El enunciado pide la captura del diagrama en **SSMS** (Windows): conectarse a `localhost,1433`, abrir `CineDB → Database Diagrams → New Database Diagram`, agregar las 10 tablas y reemplazar `diagrama/diagrama_bd.png` por esa captura. La imagen actual se generó desde el esquema real de la base.

```mermaid
erDiagram
    Genero ||--o{ Pelicula : clasifica
    Pelicula ||--o{ Funcion : "se proyecta en"
    Sede ||--o{ Sala : tiene
    Sala ||--o{ Butaca : contiene
    Sala ||--o{ Funcion : programa
    Cliente ||--o{ Reserva : realiza
    Funcion ||--o{ Reserva : recibe
    Reserva ||--|{ DetalleReserva : "incluye (FK compuesta reserva_id, funcion_id)"
    Butaca ||--o{ DetalleReserva : ocupa
    Reserva ||--o| Pago : "se paga con"
```

| Tabla | Descripción |
| --- | --- |
| `Genero` | Géneros de películas |
| `Pelicula` | Cartelera (`clasificacion` APT, +14, +18; `activo` para baja lógica) |
| `Sede` | Locales de la cadena |
| `Sala` | Salas de cada sede (`tipo` 2D, 3D, IMAX) |
| `Butaca` | Butacas por sala (`fila` A–H, `numero`, `tipo` normal/preferencial/discapacidad) |
| `Funcion` | Proyección de una película en una sala y horario |
| `Cliente` | Usuario de Microsoft Entra ID (`entra_oid`); `dni` llega después del primer login |
| `Reserva` | Estado `pendiente` → `pagada` / `cancelada` / `vencida`; `expira_en` y `codigo_qr` |
| `DetalleReserva` | Butacas de la reserva; `activa = 0` libera la butaca sin borrar historial |
| `Pago` | Pago **simulado** (tarjeta, yape, plin), uno por reserva |

### Regla principal: una butaca no se vende dos veces

1. **Redis** (en la API): bloqueo temporal de la butaca mientras el cliente elige.
2. **`sp_RegistrarReserva`**: valida dentro de una transacción (con `UPDLOCK` sobre la función) que ninguna butaca esté ocupada.
3. **`UX_DetalleReserva_Funcion_Butaca`**: índice único filtrado `(funcion_id, butaca_id) WHERE activa = 1`, la última barrera física.

### Índices

| Índice | Columnas | Para qué |
| --- | --- | --- |
| `IX_Funcion_Pelicula_Fecha` | `Funcion(pelicula_id, fecha_hora_inicio)` | Cartelera |
| `IX_Funcion_Sala_Fecha` | `Funcion(sala_id, fecha_hora_inicio)` | Solapamientos y funciones por sala |
| `UX_DetalleReserva_Funcion_Butaca` | `DetalleReserva(funcion_id, butaca_id) WHERE activa = 1` | Butaca única por función |
| `IX_DetalleReserva_Reserva` | `DetalleReserva(reserva_id)` | Detalle de una reserva |
| `IX_Reserva_Pendiente_Expira` | `Reserva(estado, expira_en)` | Encontrar reservas vencidas |
| `IX_Reserva_Cliente_Fecha` | `Reserva(cliente_id, fecha_reserva DESC)` | "Mis reservas" |
| `IX_Pago_Fecha` | `Pago(fecha)` | Reporte de ventas |
| `UX_Cliente_Email` | `Cliente(email)` | Email único |
| `UX_Cliente_Dni` | `Cliente(dni) WHERE dni IS NOT NULL` | DNI único, admite varios NULL |
| `UX_Cliente_EntraOid` | `Cliente(entra_oid)` | Un cliente por usuario de Entra ID |
| `UX_Butaca_Sala_Fila_Numero` | `Butaca(sala_id, fila, numero)` | Sin butacas duplicadas |

## Stored procedures

### `sp_RegistrarReserva`

Entradas: `@ClienteId`, `@FuncionId`, `@Butacas` (IDs separados por coma, máx. 10), `@MinutosVencimiento`.
Salidas: `@ReservaId`, `@MontoTotal`, `@ExpiraEn`, `@Codigo`, `@Mensaje`.

Pasos: valida la lista → `BEGIN TRANSACTION` y bloquea la función (`UPDLOCK, ROWLOCK`) → valida que exista y no haya empezado → **vence las reservas pendientes expiradas de esa función y libera sus butacas** → valida que las butacas sean de la sala → verifica que ninguna esté ocupada (`UPDLOCK, HOLDLOCK`) → calcula el total (preferencial +20 %) → inserta `Reserva` (`pendiente`) y `DetalleReserva` (`activa = 1`) → `COMMIT`. Ante cualquier error, `ROLLBACK`: se graban todas las butacas o ninguna.

| `@Codigo` | Significado |
| --- | --- |
| 0 | Reserva registrada |
| 400 | Lista vacía, repetida, no numérica o con más de 10 butacas |
| 404 | Cliente, función o butaca inexistente (o butaca de otra sala) |
| 409 | Alguna butaca ya está ocupada |
| 422 | La función ya empezó |

```sql
DECLARE @Id INT, @Monto DECIMAL(10,2), @Expira DATETIME2(0), @Cod INT, @Msg NVARCHAR(200);
EXEC dbo.sp_RegistrarReserva @ClienteId = 1, @FuncionId = 14, @Butacas = '12,13', @MinutosVencimiento = 10,
     @ReservaId = @Id OUTPUT, @MontoTotal = @Monto OUTPUT, @ExpiraEn = @Expira OUTPUT,
     @Codigo = @Cod OUTPUT, @Mensaje = @Msg OUTPUT;
SELECT @Id AS reserva_id, @Monto AS monto, @Expira AS expira_en, @Cod AS codigo, @Msg AS mensaje;
```

### `sp_RegistrarPago`

Entradas: `@ReservaId`, `@ClienteId`, `@Metodo` (`tarjeta`, `yape`, `plin`), `@CodigoOperacion`.
Salidas: `@CodigoQr`, `@Monto`, `@Codigo`, `@Mensaje`.

| `@Codigo` | Significado |
| --- | --- |
| 0 | Pago registrado, reserva `pagada` con `codigo_qr` |
| 400 | Método inválido |
| 403 | La reserva es de otro cliente |
| 404 | La reserva no existe |
| 409 | La reserva no está pendiente |
| 410 | La reserva venció: queda `vencida` y libera sus butacas |

## Carga inicial

- 5 géneros, 8 películas, 2 sedes (Cine Centro – Lince, Cine Costa – Miraflores), 4 salas (2D, 3D, 2D, IMAX).
- 320 butacas: filas A–H × 10 por sala; filas G–H preferenciales (+20 %), A1–A2 para personas con discapacidad.
- 84 funciones: 7 días desde la fecha de carga × 3 horarios (15:00, 18:30, 21:30) × 4 salas. Precio base: 2D S/ 18, 3D S/ 24, IMAX S/ 32.
- 3 clientes de prueba (los usuarios reales de Entra ID se registran solos en su primer login).
- 3 reservas de ejemplo en la función de **mañana 18:30, Sala 1 de Cine Centro**: una `pendiente` ya vencida (C5, C6), una `pagada` con pago yape (D5, D6) y una `cancelada` (E5).
