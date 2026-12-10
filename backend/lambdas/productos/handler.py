import re
import uuid
from decimal import Decimal

from boto3.dynamodb.conditions import Key
from botocore.exceptions import ClientError

import common as c

ID_SUCURSAL = re.compile(r"^[A-Za-z0-9_-]{2,20}$")
ESTADOS = ("HABILITADO", "DESHABILITADO")


def handler(event, context):
    return c.manejar(event, enrutar)


def enrutar(event):
    metodo = event["httpMethod"]
    c.exigir(event, c.TODOS if metodo == "GET" else c.GESTION)
    partes = c.segmentos(event)
    recurso, resto = (partes[0], partes[1:]) if partes else ("", [])
    if recurso == "productos":
        return productos(event, metodo, resto)
    if recurso == "sucursales":
        return sucursales(event, metodo, resto)
    if recurso == "inventario":
        return inventario(event, metodo, resto)
    raise c.ApiError(404, "Ruta no encontrada")


# ---------- Productos ----------
def valida_precio(precio):
    if isinstance(precio, bool) or not isinstance(precio, (int, Decimal)) or precio <= 0:
        raise c.ApiError(400, "'precio' debe ser un número positivo")
    return precio


def productos(event, metodo, resto):
    if metodo == "GET" and not resto:
        items = c.consultar(IndexName="GSI1", KeyConditionExpression=Key("GSI1PK").eq("PRODUCTO"))
        if c.parametro(event, "todos") != "1":
            items = [i for i in items if i.get("estado") == "HABILITADO"]
        return c.respuesta(200, [c.limpiar(i) for i in items])
    if metodo == "GET" and len(resto) == 1:
        item = c.tabla.get_item(Key={"PK": f"PRODUCTO#{resto[0]}", "SK": "META"}).get("Item")
        if not item:
            raise c.ApiError(404, "Producto no encontrado")
        return c.respuesta(200, c.limpiar(item))
    if metodo == "POST" and not resto:
        return crear_producto(c.cuerpo_json(event))
    if metodo in ("PUT", "PATCH") and len(resto) == 1:
        return actualizar_producto(resto[0], c.cuerpo_json(event))
    raise c.ApiError(405, "Operación no permitida")


def crear_producto(datos):
    nombre = str(datos.get("nombre", "")).strip()
    if not nombre:
        raise c.ApiError(400, "'nombre' es obligatorio")
    precio = valida_precio(datos.get("precio"))
    pid = str(uuid.uuid4())
    item = {
        "PK": f"PRODUCTO#{pid}",
        "SK": "META",
        "GSI1PK": "PRODUCTO",
        "GSI1SK": f"PRODUCTO#{pid}",
        "id": pid,
        "nombre": nombre,
        "precio": precio,
        "categoria": str(datos.get("categoria", "")).strip(),
        "estado": "HABILITADO",
    }
    c.tabla.put_item(Item=item, ConditionExpression="attribute_not_exists(PK)")
    return c.respuesta(201, c.limpiar(item))


def actualizar_producto(pid, datos):
    sets, valores = [], {}
    if "nombre" in datos:
        nombre = str(datos["nombre"]).strip()
        if not nombre:
            raise c.ApiError(400, "'nombre' no puede estar vacío")
        sets.append("nombre = :n")
        valores[":n"] = nombre
    if "precio" in datos:
        sets.append("precio = :p")
        valores[":p"] = valida_precio(datos["precio"])
    if "estado" in datos:
        if datos["estado"] not in ESTADOS:
            raise c.ApiError(400, "'estado' debe ser HABILITADO o DESHABILITADO")
        sets.append("estado = :e")
        valores[":e"] = datos["estado"]
    if not sets:
        raise c.ApiError(400, "No hay campos para actualizar (nombre, precio, estado)")
    try:
        r = c.tabla.update_item(
            Key={"PK": f"PRODUCTO#{pid}", "SK": "META"},
            UpdateExpression="SET " + ", ".join(sets),
            ConditionExpression="attribute_exists(PK)",
            ExpressionAttributeValues=valores,
            ReturnValues="ALL_NEW",
        )
    except ClientError as e:
        if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
            raise c.ApiError(404, "Producto no encontrado")
        raise
    return c.respuesta(200, c.limpiar(r["Attributes"]))


# ---------- Sucursales ----------
def sucursales(event, metodo, resto):
    if metodo == "GET" and not resto:
        items = c.consultar(IndexName="GSI1", KeyConditionExpression=Key("GSI1PK").eq("SUCURSAL"))
        return c.respuesta(200, [c.limpiar(i) for i in items])
    if metodo == "POST" and not resto:
        datos = c.cuerpo_json(event)
        sid = str(datos.get("id", "")).strip()
        nombre = str(datos.get("nombre", "")).strip()
        if not ID_SUCURSAL.match(sid):
            raise c.ApiError(400, "'id' debe tener 2-20 caracteres (letras, números, - o _)")
        if not nombre:
            raise c.ApiError(400, "'nombre' es obligatorio")
        item = {
            "PK": f"SUCURSAL#{sid}",
            "SK": "META",
            "GSI1PK": "SUCURSAL",
            "GSI1SK": f"SUCURSAL#{sid}",
            "id": sid,
            "nombre": nombre,
            "direccion": str(datos.get("direccion", "")).strip(),
        }
        try:
            c.tabla.put_item(Item=item, ConditionExpression="attribute_not_exists(PK)")
        except ClientError as e:
            if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
                raise c.ApiError(409, "La sucursal ya existe")
            raise
        return c.respuesta(201, c.limpiar(item))
    raise c.ApiError(405, "Operación no permitida")


# ---------- Inventario por sucursal ----------
def inventario(event, metodo, resto):
    if len(resto) != 1:
        raise c.ApiError(404, "Usa /api/inventario/{sucursal_id}")
    sid = resto[0]
    if metodo == "GET":
        items = c.consultar(
            KeyConditionExpression=Key("PK").eq(f"SUCURSAL#{sid}") & Key("SK").begins_with("STOCK#")
        )
        return c.respuesta(200, [c.limpiar(i) for i in items])
    if metodo == "POST":  # reposición: suma unidades al stock
        datos = c.cuerpo_json(event)
        pid = str(datos.get("producto_id", "")).strip()
        cantidad = c.entero_positivo(datos.get("cantidad"), "cantidad")
        if not c.tabla.get_item(Key={"PK": f"SUCURSAL#{sid}", "SK": "META"}).get("Item"):
            raise c.ApiError(404, "Sucursal no encontrada")
        if not c.tabla.get_item(Key={"PK": f"PRODUCTO#{pid}", "SK": "META"}).get("Item"):
            raise c.ApiError(404, "Producto no encontrado")
        r = c.tabla.update_item(
            Key={"PK": f"SUCURSAL#{sid}", "SK": f"STOCK#{pid}"},
            UpdateExpression="SET producto_id = :p, sucursal_id = :s ADD #st :c",
            ExpressionAttributeNames={"#st": "stock"},
            ExpressionAttributeValues={":p": pid, ":s": sid, ":c": cantidad},
            ReturnValues="ALL_NEW",
        )
        return c.respuesta(200, c.limpiar(r["Attributes"]))
    raise c.ApiError(405, "Operación no permitida")