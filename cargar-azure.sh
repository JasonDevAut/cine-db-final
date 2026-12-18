#!/usr/bin/env bash
# =============================================================================
# Ejecuta los scripts de bd-cine en orden contra Azure SQL Database.
# Usa el sqlcmd de la imagen de SQL Server: solo necesita Docker.
#
#   AZ_SQL_SERVER=sql-cine-xx.database.windows.net \
#   AZ_SQL_USER=cineadmin \
#   AZ_SQL_PASSWORD='la-contraseña' \
#   ./cargar-azure.sh
#
# Requisitos: la base CineDB ya creada (desde el portal) y la IP de esta PC
# permitida en el firewall del servidor (Networking → Add your client IPv4).
# También se pueden poner en .env.azure (ver .env.azure.example).
# Variables opcionales: AZ_SQL_DB (CineDB), AZ_SQL_TRUST_CERT=1 (solo pruebas locales).
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

# Opcional: los datos pueden ir en .env.azure (no se versiona) en lugar de la línea de comandos
if [[ -f .env.azure ]]; then set -a; source .env.azure; set +a; fi

: "${AZ_SQL_SERVER:?Defina AZ_SQL_SERVER (p. ej. sql-cine-xx.database.windows.net)}"
: "${AZ_SQL_USER:?Defina AZ_SQL_USER}"
: "${AZ_SQL_PASSWORD:?Defina AZ_SQL_PASSWORD}"
BASE="${AZ_SQL_DB:-CineDB}"
IMAGEN="mcr.microsoft.com/mssql/server:2022-latest"

# -I: QUOTED_IDENTIFIER ON (índices filtrados) · -b: se detiene ante errores
# -l 60: la base gratuita puede estar en pausa y tardar en reanudarse
OPCIONES=(-S "tcp:${AZ_SQL_SERVER},1433" -d "$BASE" -U "$AZ_SQL_USER" -I -b -l 60)
[[ "${AZ_SQL_TRUST_CERT:-0}" == "1" ]] && OPCIONES+=(-C)

sqlcmd() {
  # La contraseña va por variable de entorno, no en la línea de comandos
  docker run --rm --network host -e SQLCMDPASSWORD="$AZ_SQL_PASSWORD" -v "$PWD:/bd:ro" \
    --entrypoint /opt/mssql-tools18/bin/sqlcmd "$IMAGEN" "${OPCIONES[@]}" "$@"
}

echo ">> Conectando a ${AZ_SQL_SERVER}/${BASE} (si la base está en pausa puede tardar ~1 minuto)..."
for intento in 1 2 3 4 5 6; do
  if sqlcmd -Q "SELECT 1" -h -1 > /dev/null 2>&1; then break; fi
  [[ $intento == 6 ]] && { echo "No se pudo conectar. Revise servidor, usuario, contraseña y firewall."; exit 1; }
  echo "   intento $intento sin respuesta, reintentando en 15 s..."
  sleep 15
done

# Primero los DDL y luego los DML, cada grupo en orden por número de archivo
for script in $(ls DDL/*.sql | sort) $(ls DML/*.sql | sort); do
  echo ">> Ejecutando ${script}"
  sqlcmd -i "/bd/${script}"
done

echo ">> ${BASE} lista en ${AZ_SQL_SERVER}."
