import json
import logging
import os
import re
from decimal import Decimal

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

TABLE_NAME = os.environ["TABLE_NAME"]
tabla = boto3.resource("dynamodb").Table(TABLE_NAME)

TODOS = ("gerente", "administrador", "empleado")
GESTION = ("gerente", "administrador")


class ApiError(Exception):
    def __init__(self, status, mensaje):
        super().__init__(mensaje)
        self.status = status
        self.mensaje = mensaje


def _json_default(valor):
    if isinstance(valor, Decimal):
        return int(valor) if valor == valor.to_integral_value() else float(valor)
    raise TypeError(f"No serializable: {type(valor)}")


def respuesta(status, cuerpo):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(cuerpo, default=_json_default, ensure_ascii=False),
    }


def _claims(event):
    ctx = (event.get("requestContext") or {}).get("authorizer") or {}
    return ctx.get("claims") or {}


def grupos_usuario(event):
    crudo = _claims(event).get("cognito:groups", "")
    return set(re.findall(r"[a-z]+", str(crudo).lower())) & set(TODOS)


def email_usuario(event):
    return _claims(event).get("email", "desconocido")


def exigir(event, permitidos):
    if not grupos_usuario(event) & set(permitidos):
        raise ApiError(403, "No tienes permisos para realizar esta operación")


def cuerpo_json(event):
    if not event.get("body"):
        raise ApiError(400, "Se requiere un cuerpo JSON")
    try:
        datos = json.loads(event["body"], parse_float=Decimal)
    except ValueError:
        raise ApiError(400, "El cuerpo no es un JSON válido")
    if not isinstance(datos, dict):
        raise ApiError(400, "El cuerpo debe ser un objeto JSON")
    return datos


def segmentos(event):
    partes = [p for p in (event.get("path") or "").split("/") if p]
    return partes[1:] if partes and partes[0] == "api" else partes


def parametro(event, nombre):
    return ((event.get("queryStringParameters") or {}).get(nombre) or "").strip()


def entero_positivo(valor, campo):
    if isinstance(valor, bool) or not isinstance(valor, int) or valor <= 0:
        raise ApiError(400, f"'{campo}' debe ser un entero positivo")
    return valor


def consultar(**kwargs):
    items = []
    while True:
        r = tabla.query(**kwargs)
        items.extend(r["Items"])
        if "LastEvaluatedKey" not in r or ("Limit" in kwargs and len(items) >= kwargs["Limit"]):
            return items
        kwargs["ExclusiveStartKey"] = r["LastEvaluatedKey"]


def limpiar(item):
    return {k: v for k, v in item.items() if k not in ("PK", "SK", "GSI1PK", "GSI1SK")}


def manejar(event, enrutador):
    try:
        return enrutador(event)
    except ApiError as e:
        return respuesta(e.status, {"error": e.mensaje})
    except Exception:
        logger.exception("Error no controlado")
        return respuesta(500, {"error": "Error interno del servidor"})