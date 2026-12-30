#!/usr/bin/env bash
# Permanently deletes ONLY the resources recorded by setup.sh.
# Run "run.sh restore" first so the runbook removes its own security group.
set -euo pipefail
export AWS_PAGER=""
STATE="${STATE:-./lab.env}"
# shellcheck source=/dev/null
. "$STATE"; export AWS_REGION
echo "Will permanently delete: ${INSTANCE:-no instance}, ${SG:-no security group}, ${BUCKET:-no bucket}"
read -r -p "Type delete to continue: " OK
[ "$OK" = delete ] || { echo "Nothing deleted."; exit 1; }
if [ -n "${INSTANCE:-}" ]; then
  aws ec2 terminate-instances --instance-ids "$INSTANCE" >/dev/null
  aws ec2 wait instance-terminated --instance-ids "$INSTANCE"
fi
if [ -n "${SG:-}" ]; then aws ec2 delete-security-group --group-id "$SG" >/dev/null; fi
if [ -n "${BUCKET:-}" ]; then
  # Remove every version, in case versioning was turned on for the bucket.
  aws s3api list-object-versions --bucket "$BUCKET" --output json \
    | jq -r '((.Versions // []) + (.DeleteMarkers // []))[] | [.Key,.VersionId] | @tsv' \
    | while IFS=$'\t' read -r K V; do
        aws s3api delete-object --bucket "$BUCKET" --key "$K" --version-id "$V" >/dev/null
      done
  aws s3api delete-bucket --bucket "$BUCKET"
fi
rm -- "$STATE"
echo "Done."
