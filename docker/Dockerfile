FROM python:3.12-slim

ARG TERRAFORM_VERSION=1.11.4
ARG TARGETARCH

RUN apt-get update && apt-get install -y --no-install-recommends \
      curl unzip zip git jq ca-certificates less \
    && rm -rf /var/lib/apt/lists/*

# Terraform
RUN curl -fsSL "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${TARGETARCH}.zip" -o /tmp/tf.zip \
    && unzip /tmp/tf.zip -d /usr/local/bin \
    && rm /tmp/tf.zip

# AWS CLI v2
RUN curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o /tmp/awscli.zip \
    && unzip -q /tmp/awscli.zip -d /tmp \
    && /tmp/aws/install \
    && rm -rf /tmp/aws /tmp/awscli.zip

# Ansible + dependencias de AWS
RUN pip install --no-cache-dir "ansible-core==2.17.*" boto3 botocore \
    && ansible-galaxy collection install amazon.aws

WORKDIR /workspace