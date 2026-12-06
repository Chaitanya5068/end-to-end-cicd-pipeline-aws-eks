#!/bin/bash
set -euo pipefail
# Run on the authorized private-cluster bootstrap host, not locally.
: "${AWS_REGION:?}" "${LOGS_BUCKET:?}" "${FLUENT_BIT_ROLE_ARN:?}" "${APPLICATION_LOG_GROUP:?}"
: "${FLUENT_BIT_CHART_VERSION:?Set a tested chart version}"
values=$(mktemp)
trap 'rm -f "$values"' EXIT
cat > "$values" <<EOF
serviceAccount:
  create: true
  name: fluent-bit
  annotations:
    eks.amazonaws.com/role-arn: "$FLUENT_BIT_ROLE_ARN"
rbac:
  create: true
  eventsAccess: true
resources:
  requests:
    cpu: 50m
    memory: 64Mi
  limits:
    memory: 256Mi
config:
  inputs: |
    [INPUT]
        Name tail
        Path /var/log/containers/*_devops_*.log
        Tag app.*
        multiline.parser docker, cri
        Mem_Buf_Limit 10MB
        Skip_Long_Lines On
    [INPUT]
        Name kubernetes_events
        Tag app.events
        Kube_URL https://kubernetes.default.svc
        Interval_Sec 30
  filters: ""
  outputs: |
    [OUTPUT]
        Name cloudwatch_logs
        Match app.*
        region $AWS_REGION
        log_group_name $APPLICATION_LOG_GROUP
        log_stream_prefix app-
        auto_create_group false
    [OUTPUT]
        Name s3
        Match app.*
        region $AWS_REGION
        bucket $LOGS_BUCKET
        total_file_size 5M
        upload_timeout 5m
        use_put_object On
        store_dir /tmp/fluent-bit-s3
        store_dir_limit_size 100M
        s3_key_format /application/%Y/%m/%d/\$UUID.gz
        compression gzip
EOF
helm repo add fluent https://fluent.github.io/helm-charts --force-update
helm upgrade --install fluent-bit fluent/fluent-bit --version "$FLUENT_BIT_CHART_VERSION" --namespace logging --create-namespace --values "$values" --wait --timeout 5m
