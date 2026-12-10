import csv
import io
import os
import re
from datetime import datetime, timedelta, timezone

import boto3
from boto3.dynamodb.conditions import Key
from botocore.config import Config
from botocore.exceptions import ClientError

import common as c

BUCKET = os.environ["REPORTS_BUCKET"]
s3 = boto3.client("s3", config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}))

DIAS = 30
FECHA = re.compile(r"^\d{4}-\d{2}-\d{2}$")
COLUMNAS = [
    "fecha", "pedido_id", "sucursal_id", "usuario",
    "producto_id", "producto", "cantidad", "precio", "subtotal", "total_pedido",
]


def handler(event, context):
    if "httpMethod" not in event:  # invocación programada de EventBridge
        return generar()
    return c.manejar(event, enrutar)


def seguro(valor):
    """Evita que Excel interprete un texto como fórmula."""
    texto = str(valor)
    return "'" + texto if texto[:1] in ("=", "+", "-", "@") else texto


def generar():
    ahora = datetime.now(timezone.utc)
    desde = (ahora - timedelta(days=DIAS)).isoformat(timespec="seconds")
    hasta = ahora.isoformat(timespec="seconds")

    pedidos = c.consultar(
        IndexName="GSI1",
        KeyConditionExpression=Key("GSI1PK").eq("PEDIDO") & Key("GSI1SK").between(desde, hasta + "~"),
    )

    salida = io.StringIO()
    escritor = csv.writer(salida)
    escritor.writerow(COLUMNAS)
    for p in pedidos:
        for it in p.get("items", []):
            escritor.writerow([
                p["fecha"], p["id"], p["sucursal_id"], seguro(p.get("usuario", "")),
                it["producto_id"], seguro(it["nombre"]), it["cantidad"],
                it["precio"], it["subtotal"], p["total"],
            ])

    clave = f"informes/pedidos-{ahora:%Y-%m-%d}.csv"
    s3.put_object(
        Bucket=BUCKET,
        Key=clave,
        Body=salida.getvalue().encode("utf-8-sig"),
        ContentType="text/csv; charset=utf-8",
    )
    return {"archivo": clave, "pedidos": len(pedidos), "desde": desde, "hasta": hasta}


def enrutar(event):
    c.exigir(event, c.GESTION)
    partes = c.segmentos(event)
    metodo = event["httpMethod"]
    if partes == ["informes"] and metodo == "POST":
        return c.respuesta(201, generar())
    if partes == ["informes"] and metodo == "GET":
        return listar()
    if len(partes) == 2 and partes[0] == "informes" and metodo == "GET":
        return descargar(partes[1])
    raise c.ApiError(404, "Ruta no encontrada")


def listar():
    r = s3.list_objects_v2(Bucket=BUCKET, Prefix="informes/")
    archivos = [
        {
            "archivo": o["Key"],
            "fecha": o["Key"][-14:-4],
            "tamano_bytes": o["Size"],
            "modificado": o["LastModified"].isoformat(),
        }
        for o in r.get("Contents", [])
    ]
    archivos.sort(key=lambda a: a["fecha"], reverse=True)
    return c.respuesta(200, archivos)


def descargar(fecha):
    if not FECHA.match(fecha):
        raise c.ApiError(400, "La fecha debe tener el formato AAAA-MM-DD")
    clave = f"informes/pedidos-{fecha}.csv"
    try:
        s3.head_object(Bucket=BUCKET, Key=clave)
    except ClientError as e:
        if e.response["Error"]["Code"] in ("404", "NoSuchKey", "NotFound"):
            raise c.ApiError(404, "No existe un informe para esa fecha")
        raise
    url = s3.generate_presigned_url(
        "get_object",
        Params={
            "Bucket": BUCKET,
            "Key": clave,
            "ResponseContentDisposition": f'attachment; filename="pedidos-{fecha}.csv"',
        },
        ExpiresIn=300,
    )
    return c.respuesta(200, {"url": url, "expira_en_segundos": 300})