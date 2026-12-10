# IaC_Proyecto
Proyecto final del curso de Infraestructura como Código.

Aplicación web serverless en AWS (S3, CloudFront, WAF, API Gateway, Lambda, DynamoDB, Cognito, EventBridge, AWS Backup, CloudWatch).

Herramientas: Terraform (despliegue), Docker (entorno consistente), Ansible (configuración) y GitHub Actions (pipeline).

## ESTRUCTURA:
- `infra/modules/`: módulos de Terraform (database, authentication, api, frontend, security, monitoring)
- `infra/envs/dev/`: entorno de desarrollo
- `infra/bootstrap/`: preparación única del estado remoto
- `backend/lambdas/`: código de las funciones Lambda
- `frontend/`: archivos estáticos de la aplicación
- `ansible/`: playbooks de configuración
- `docker/`: imagen con todas las herramientas
- `.github/workflows/`: pipeline

## COMANDOS:

- Docker:
`docker compose build`
`docker compose run --rm toolbox terraform -version`
`docker compose run --rm toolbox ansible --version`
`docker compose run --rm toolbox aws --version`