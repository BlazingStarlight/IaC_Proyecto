#!/usr/bin/env bash
set -euo pipefail

TF="terraform -chdir=infra/envs/dev"
CLIENT=$($TF output -raw user_pool_client_id)
POOL=$($TF output -raw user_pool_id)
API="${API_BASE:-$($TF output -raw api_url)}"
API="${API%/}"
FN="fargos-dev-informes"
PASS="Fargos2026"

token() { # correo -> ID token
  aws cognito-idp initiate-auth --auth-flow USER_PASSWORD_AUTH --client-id "$CLIENT" \
    --auth-parameters "USERNAME=$1,PASSWORD=$PASS" --query "AuthenticationResult.IdToken" --output text
}

llamar() { # token metodo ruta
  curl -s -w "\n-> HTTP %{http_code}\n" -X "$2" "$API$3" -H "Authorization: $1"
}

G=$(token gerente@fargos.test)
E=$(token empleado@fargos.test)
HOY=$(date -u +%F)

echo "== 1. Ejecución programada (simula a EventBridge)"
aws lambda invoke --function-name "$FN:live" --payload '{"source":"aws.events"}' \
  --cli-binary-format raw-in-base64-out /tmp/salida.json >/dev/null
cat /tmp/salida.json; echo

echo; echo "== 2. Gerente genera informe bajo demanda (201)"
llamar "$G" POST /api/informes

echo; echo "== 3. Lista de informes (200)"
llamar "$G" GET /api/informes

echo; echo "== 4. URL de descarga de hoy (200) y primeras filas del CSV"
URL=$(curl -s "$API/api/informes/$HOY" -H "Authorization: $G" | jq -r '.url')
curl -s "$URL" | head -n 5

echo; echo "== 5. Empleado intenta ver informes (esperado: 403)"
llamar "$E" GET /api/informes