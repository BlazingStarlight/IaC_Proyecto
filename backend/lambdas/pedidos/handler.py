import re
import uuid
from datetime import datetime, timezone
from decimal import Decimal

import boto3
from boto3.dynamodb.conditions import Key
from boto3.dynamodb.types import TypeSerializer

import common as c

cliente = boto3.client("dynamodb")
serializador = TypeSerializer()
MAX_ITEMS = 20
ID_SOLICITUD = re.compile(r"^[A-Za-z0-9-]{8,64}$")


def handler(event, context):
    return c.manejar(event, enrutar)


def enrutar(event):
    c.exigir(event, c.TODOS)
    partes = c.segmentos(event)
    metodo = event["httpMethod"]
    if partes != ["pedidos"]:
        raise c.ApiError(404, "Ruta no encontrada")
    if metodo == "POST":
        return registrar(event)
    if metodo == "GET":
        return listar(event)
    raise c.ApiError(405, "Operación no permitida")


def _ser(item):
    return {k: serializador.serialize(v) for k, v in item.items()}


def registrar(event):
    datos = c.cuerpo_json(event)
    sid = str(datos.get("sucursal_id", "")).strip()
    items = datos.get("items")
    if not sid or not isinstance(items, list) or not 1 <= len(items) <= MAX_ITEMS:
        raise c.ApiError(400, f"Indica 'sucursal_id' y entre 1 y {MAX_ITEMS} 'items'")

    request_id = str(datos.get("request_id") or uuid.uuid4())
    if not ID_SOLICITUD.match(request_id):
        raise c.ApiError(400, "'request_id' debe tener 8-64 caracteres (letras, números y -)")

    cantidades = {}
    for it in items:
        if not isinstance(it, dict):
            raise c.ApiError(400, "Cada item debe ser un objeto")
        pid = str(it.get("producto_id", "")).strip()
        if not pid:
            raise c.ApiError(400, "Cada item requiere 'producto_id'")
        cantidades[pid] = cantidades.get(pid, 0) + c.entero_positivo(it.get("cantidad"), "cantidad")

    if not c.tabla.get_item(Key={"PK": f"SUCURSAL#{sid}", "SK": "META"}).get("Item"):
        raise c.ApiError(404, "Sucursal no encontrada")

    detalle, total = [], Decimal(0)
    for pid, cant in cantidades.items():
        prod = c.tabla.get_item(Key={"PK": f"PRODUCTO#{pid}", "SK": "META"}).get("Item")
        if not prod or prod.get("estado") != "HABILITADO":
            raise c.ApiError(400, f"Producto no disponible: {pid}")
        subtotal = prod["precio"] * cant
        total += subtotal
        detalle.append({
            "producto_id": pid,
            "nombre": prod["nombre"],
            "precio": prod["precio"],
            "cantidad": cant,
            "subtotal": subtotal,
        })

    ahora = datetime.now(timezone.utc).isoformat(timespec="seconds")
    pedido = {
        "PK": f"SUCURSAL#{sid}",
        "SK": f"PEDIDO#{ahora}#{request_id}",
        "GSI1PK": "PEDIDO",
        "GSI1SK": f"{ahora}#{request_id}",
        "id": request_id,
        "sucursal_id": sid,
        "estado": "REGISTRADO",
        "fecha": ahora,
        "usuario": c.email_usuario(event),
        "items": detalle,
        "total": total,
    }

    operaciones = [
        {  # marcador de idempotencia: evita registrar dos veces el mismo request_id
            "Put": {
                "TableName": c.TABLE_NAME,
                "Item": _ser({"PK": f"IDEM#{request_id}", "SK": "IDEM", "creado": ahora}),
                "ConditionExpression": "attribute_not_exists(PK)",
            }
        },
        {"Put": {"TableName": c.TABLE_NAME, "Item": _ser(pedido)}},
    ]
    for pid, cant in cantidades.items():
        operaciones.append({
            "Update": {
                "TableName": c.TABLE_NAME,
                "Key": {"PK": {"S": f"SUCURSAL#{sid}"}, "SK": {"S": f"STOCK#{pid}"}},
                "UpdateExpression": "SET #st = #st - :c",
                "ConditionExpression": "attribute_exists(PK) AND #st >= :c",
                "ExpressionAttributeNames": {"#st": "stock"},
                "ExpressionAttributeValues": {":c": {"N": str(cant)}},
            }
        })

    try:
        cliente.transact_write_items(TransactItems=operaciones)
    except cliente.exceptions.TransactionCanceledException as e:
        razones = e.response.get("CancellationReasons", [])
        if razones and razones[0].get("Code") == "ConditionalCheckFailed":
            raise c.ApiError(409, "Pedido duplicado: ese request_id ya fue registrado")
        if any(r.get("Code") == "ConditionalCheckFailed" for r in razones):
            raise c.ApiError(409, "Stock insuficiente en la sucursal para uno o más productos")
        raise
    return c.respuesta(201, c.limpiar(pedido))


def listar(event):
    sid = c.parametro(event, "sucursal_id")
    if not sid:
        raise c.ApiError(400, "Indica ?sucursal_id=")
    items = c.consultar(
        KeyConditionExpression=Key("PK").eq(f"SUCURSAL#{sid}") & Key("SK").begins_with("PEDIDO#"),
        ScanIndexForward=False,
        Limit=50,
    )
    return c.respuesta(200, [c.limpiar(i) for i in items[:50]])