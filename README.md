# Fargo's Minimarkets: Proyecto final de Infraestructura como Código

Se trata de una aplicación web 'serverless' en AWS para gestionar productos, inventario por sucursal, pedidos e informes de una cadena de minimarkets. Toda la infraestructura se definió con Terraform, se configuró con Ansible y se ejecutó desde un contenedor Docker para que todo el grupo de desarrollo usara las mismas versiones.

Ubicación Física en la región: **us-east-2**.

## Componentes

| Capa | Servicio | Función |
|---   |---|---|
| Entrada | Amazon CloudFront | Único punto de entrada (HTTPS). `/*` va a S3 y `/api/*` a API Gateway |
| Seguridad | AWS WAF | Reglas administradas contra ataques web e inyecciones |
| Frontend | Amazon S3 (privado) | Archivos estáticos, accesibles solo desde CloudFront |
| API | Amazon API Gateway | API REST bajo `/api/*` con autorizador de Cognito |
| Autenticación | Amazon Cognito | Usuarios y tres grupos: `gerente`, `administrador`, `empleado` |
| Backend | AWS Lambda (Python 3.12) | Tres funciones: productos (catálogo, sucursales e inventario), pedidos e informes |
| Datos | Amazon DynamoDB | Una tabla en modo bajo demanda |
| Informes | EventBridge + S3 (privado) | Informe CSV diario de los últimos 30 días (00:30 hora de Lima) |
| Respaldo | AWS Backup | Respaldo diario de DynamoDB, retención de 30 días |
| Monitoreo | CloudWatch + SNS | Alarmas de Lambda, API Gateway y DynamoDB; logs a 14 días |
| Permisos | IAM | Un rol de mínimo privilegio por función |

Herramientas: **Terraform** (Para el despliegue), **Docker** (Como entorno), **Ansible** (Para los usuarios, sucursales y publicación del frontend) y **Git/GitHub** (control de versionado).

## Permisos por rol

| Rol | Consultar | Registrar pedidos | Gestionar productos, inventario y sucursales | Informes |
|---|---|---|---|---|
| gerente | Sí | Sí | Sí | Sí |
| administrador | Sí | Sí | Sí | Sí |
| empleado | Sí | Sí | No | No |

## Estructura

```
.
├── ansible/            Playbooks (datos iniciales, usuarios y frontend)
├── backend/lambdas/    Código de las funciones Lambda (productos, pedidos, informes)
├── docker/             Imagen con Terraform, AWS CLI y Ansible
├── frontend/           Página estática (index.html)
├── infra/
│   ├── bootstrap/      Creación única del bucket de estado de Terraform
│   ├── envs/dev/       Entorno de desarrollo
│   └── modules/        database, authentication, api, frontend, security, monitoring
├── scripts/            Pruebas de la API y de los informes
└── docker-compose.yml
```

## Requisitos

- Git y Docker Desktop (abierto y en ejecución).
- Una cuenta de AWS con un usuario IAM con permisos de administrador (no sirve AWS Academy / Learner Lab: se crean roles IAM, Cognito y WAF).
- Terminal PowerShell, desde la raíz del repositorio.

## Preparación (una sola vez)

```powershell
git clone https://github.com/BlazingStarlight/IaC_Proyecto.git fargos-iac
cd fargos-iac

docker compose build
docker compose run --rm toolbox aws configure          # región: us-east-2
docker compose run --rm toolbox aws sts get-caller-identity
```

El estado de Terraform vive en un bucket S3. Solo se crea una vez por cuenta (si no existe todavía):

```powershell
docker compose run --rm toolbox bash infra/bootstrap/create-state-bucket.sh
```

## Arrancar todo

```powershell
# 1. Inicializar Terraform
docker compose run --rm toolbox terraform -chdir=infra/envs/dev init "-backend-config=backend.hcl"

# 2. Crear la infraestructura (CloudFront tarda unos 5 a 10 minutos)
docker compose run --rm toolbox terraform -chdir=infra/envs/dev apply

# 3. Cargar sucursales, usuarios y publicar el frontend con Ansible
$env:FARGOS_PASSWORD = "<CLAVE_INICIAL>"
docker compose run --rm -e FARGOS_PASSWORD toolbox ansible-playbook -i ansible/inventory.ini ansible/site.yml

# 4. Obtener la dirección de la aplicación
docker compose run --rm toolbox terraform -chdir=infra/envs/dev output cloudfront_url
```

`<CLAVE_INICIAL>` debe tener mínimo 8 caracteres, con mayúscula, minúscula y número. No se guarda en el repositorio. Los usuarios que crea Ansible son `gerente@fargos.test`, `administrador@fargos.test` y `empleado@fargos.test`.

Pruebas opcionales de la API y de los informes (crean usuarios y datos de prueba):

```powershell
docker compose run --rm toolbox bash scripts/probar-api.sh
docker compose run --rm toolbox bash scripts/probar-informes.sh
```

## Destruir todo

```powershell
docker compose run --rm toolbox terraform -chdir=infra/envs/dev destroy
```
