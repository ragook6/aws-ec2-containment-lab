#!/usr/bin/env bash
# Usage: run.sh dry-run | contain | restore
set -euo pipefail
export AWS_PAGER=""
STATE="${STATE:-./lab.env}"
# shellcheck source=/dev/null
. "$STATE"; export AWS_REGION
case "${1:-}" in
  dry-run) ACTION=Contain; DRY=true ;;
  contain) ACTION=Contain; DRY=false ;;
  restore) ACTION=Restore; DRY=false ;;
  *) echo "Usage: $0 dry-run|contain|restore" >&2; exit 2 ;;
esac

# CreateAMIBackup defaults to true in the runbook, so turn it off explicitly.
PARAMS=$(jq -n --arg i "$INSTANCE" --arg a "$ACTION" --arg d "$DRY" --arg b "$BUCKET" \
  '{InstanceId:[$i],Action:[$a],DryRun:[$d],CreateAMIBackup:["false"],BackupS3BucketName:[$b]}')
if [ "$ACTION" = Contain ]; then
  # IAM user or role ARN allowed to use the backup bucket. For an assumed role,
  # set BACKUP_ACCESS_ARN to the IAM role ARN, not the sts assumed-role ARN.
  ME="${BACKUP_ACCESS_ARN:-$(aws sts get-caller-identity --query Arn --output text)}"
  PARAMS=$(jq --arg m "$ME" '. + {BackupS3BucketAccess:[$m]}' <<<"$PARAMS")
else
  KEY=$(aws s3api list-objects-v2 --bucket "$BUCKET" \
    --query 'sort_by(Contents,&LastModified)[-1].Key' --output text)
  PARAMS=$(jq --arg k "$KEY" '. + {BackupS3KeyName:[$k]}' <<<"$PARAMS")
fi

ID=$(aws ssm start-automation-execution --document-name AWSSupport-ContainEC2Instance \
  --parameters "$PARAMS" --query AutomationExecutionId --output text)
echo "Execution: $ID"
while :; do
  STATUS=$(aws ssm get-automation-execution --automation-execution-id "$ID" \
    --query AutomationExecution.AutomationExecutionStatus --output text)
  case "$STATUS" in Pending|InProgress) sleep 2 ;; *) break ;; esac
done
aws ssm get-automation-execution --automation-execution-id "$ID" --output json | jq -r '
  .AutomationExecution | "Runbook version \(.DocumentVersion): \(.AutomationExecutionStatus)",
  (.FailureMessage // empty),
  (.StepExecutions[] | select(.StepStatus != "Pending")
    | "  \(.StepName)  \(.ExecutionStartTime) -> \(.ExecutionEndTime)")'
[ "$STATUS" = Success ]
