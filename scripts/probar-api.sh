#!/usr/bin/env bash
set -euo pipefail

TF="terraform -chdir=infra/envs/dev"
POOL=$($TF output -raw user_pool_id)
CLIENT=$($TF output -raw user_pool_client_id)
API="${API_BASE:-$($TF output -raw api_url)}"
PASS=Fargos2026

crear_usuario() { # correo grupo
  aws cognito-idp admin-create-user --user-pool-id "$POOL" --username "$1" \
    --user-attributes Name=email,Value="$1" Name=email_verified,Value=true \
    --message-action SUPPRESS >/dev/null 2>&1 || true
  aws cognito-idp admin-set-user-password --user-pool-id "$POOL" --username "$1" --password "$PASS" --permanent
  aws cognito-idp admin-add-user-to-group --user-pool-id "$POOL" --username "$1" --group-name "$2"
}

token() { # correo -> ID token (el autorizador de Cognito exige el ID token)
  aws cognito-idp initiate-auth --auth-flow USER_PASSWORD_AUTH --client-id "$CLIENT" \
    --auth-parameters "USERNAME=$1,PASSWORD=$PASS" --query "AuthenticationResult.IdToken" --output text
}

llamar() { # token metodo ruta [cuerpo]
  local t="$1" m="$2" r="$3" b="${4:-}"
  if [ -n "$b" ]; then
    curl -s -w "\n-> HTTP %{http_code}\n" -X "$m" "$API$r" -H "Authorization: $t" -H "Content-Type: application/json" -d "$b"
  else
    curl -s -w "\n-> HTTP %{http_code}\n" -X "$m" "$API$r" -H "Authorization: $t"
  fi
}

echo "== API: $API"
echo "== Creando usuarios de prueba"
crear_usuario gerente@fargos.test gerente
crear_usuario empleado@fargos.test empleado
G=$(token gerente@fargos.test)
E=$(token empleado@fargos.test)

echo; echo "== 1. Sin token (esperado: 401)"
curl -s -o /dev/null -w "-> HTTP %{http_code}\n" "$API/api/productos"

echo; echo "== 2. Gerente crea sucursal (201)"
llamar "$G" POST /api/sucursales '{"id":"S01","nombre":"Sucursal Trujillo"}'

echo; echo "== 3. Gerente crea producto (201)"
RESP=$(llamar "$G" POST /api/productos '{"nombre":"Arroz 1kg","precio":4.5}')
echo "$RESP"
PID=$(echo "$RESP" | head -n1 | jq -r '.id')

echo; echo "== 4. Reposicion de 10 unidades (200)"
llamar "$G" POST /api/inventario/S01 "{\"producto_id\":\"$PID\",\"cantidad\":10}"

echo; echo "== 5. Empleado registra pedido de 3 (201)"
llamar "$E" POST /api/pedidos "{\"sucursal_id\":\"S01\",\"items\":[{\"producto_id\":\"$PID\",\"cantidad\":3}]}"

echo; echo "== 6. Inventario (stock = 7)"
llamar "$E" GET /api/inventario/S01

echo; echo "== 7. Pedido de 8 (esperado: 409 stock insuficiente)"
llamar "$E" POST /api/pedidos "{\"sucursal_id\":\"S01\",\"items\":[{\"producto_id\":\"$PID\",\"cantidad\":8}]}"

echo; echo "== 8. Empleado intenta crear producto (esperado: 403)"
llamar "$E" POST /api/productos '{"nombre":"X","precio":1}'

echo; echo "== 9. Listado de pedidos de S01 (1 pedido)"
llamar "$E" GET "/api/pedidos?sucursal_id=S01"