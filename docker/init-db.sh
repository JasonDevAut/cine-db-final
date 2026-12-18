#!/bin/bash
# Ejecuta los scripts de bd-cine en orden contra el contenedor sqlserver.
set -euo pipefail

SQLCMD="/opt/mssql-tools18/bin/sqlcmd -C -S sqlserver -U sa -P ${MSSQL_SA_PASSWORD} -b -I"

existe=$($SQLCMD -h -1 -W -Q "SET NOCOUNT ON; SELECT CASE WHEN DB_ID('CineDB') IS NULL THEN 0 ELSE 1 END")

if [[ "$existe" == "1" && "${RESET_DB:-0}" != "1" ]]; then
  echo "CineDB ya existe. No se ejecutan los scripts (use RESET_DB=1 para recrearla)."
  exit 0
fi

# Primero los DDL y luego los DML, cada grupo en orden por número de archivo
for script in $(ls /scripts/DDL/*.sql | sort) $(ls /scripts/DML/*.sql | sort); do
  echo ">> Ejecutando $(basename "$script")"
  $SQLCMD -i "$script"
done

echo "CineDB lista."
