#!/usr/bin/env bash
# Creates one throwaway EC2 instance, a security group and a private S3 bucket.
# SANDBOX ACCOUNTS ONLY. Needs AWS CLI v2 and a default VPC in the Region.
set -euo pipefail
export AWS_PAGER=""
export AWS_REGION="${AWS_REGION:-us-east-1}"
STATE="${STATE:-./lab.env}"
[ ! -e "$STATE" ] || { echo "$STATE already exists. Run cleanup.sh first." >&2; exit 1; }

ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
VPC=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
[ "$VPC" != "None" ] || { echo "No default VPC in $AWS_REGION." >&2; exit 1; }
# Limit to zones that offer t3.micro.
AZS=$(aws ec2 describe-instance-type-offerings --location-type availability-zone \
  --filters Name=instance-type,Values=t3.micro --query 'InstanceTypeOfferings[].Location' --output text | tr -s '[:space:]' ',' | sed 's/,$//')
SUBNET=$(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC" Name=default-for-az,Values=true \
  "Name=availability-zone,Values=$AZS" --query 'Subnets[0].SubnetId' --output text)
# Browser SSH (EC2 Instance Connect) comes from this AWS-managed range.
PL=$(aws ec2 describe-managed-prefix-lists \
  --filters "Name=prefix-list-name,Values=com.amazonaws.$AWS_REGION.ec2-instance-connect" \
  --query 'PrefixLists[0].PrefixListId' --output text)
AMI=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)

echo "AWS_REGION=$AWS_REGION" > "$STATE"
SG=$(aws ec2 create-security-group --group-name contain-lab-sg --vpc-id "$VPC" \
  --description "Contain lab SSH from EC2 Instance Connect only" --query GroupId --output text)
echo "SG=$SG" >> "$STATE"
aws ec2 authorize-security-group-ingress --group-id "$SG" \
  --ip-permissions "IpProtocol=tcp,FromPort=22,ToPort=22,PrefixListIds=[{PrefixListId=$PL}]" >/dev/null

BUCKET="contain-lab-$ACCOUNT-$(date +%s)"
if [ "$AWS_REGION" = us-east-1 ]; then
  aws s3api create-bucket --bucket "$BUCKET" >/dev/null
else
  aws s3api create-bucket --bucket "$BUCKET" --create-bucket-configuration "LocationConstraint=$AWS_REGION" >/dev/null
fi
echo "BUCKET=$BUCKET" >> "$STATE"
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

INSTANCE=$(aws ec2 run-instances --image-id "$AMI" --instance-type t3.micro --subnet-id "$SUBNET" \
  --security-group-ids "$SG" --metadata-options HttpTokens=required \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=contain-lab}]' \
  --query 'Instances[0].InstanceId' --output text)
echo "INSTANCE=$INSTANCE" >> "$STATE"
echo "Waiting for status checks on $INSTANCE..."
aws ec2 wait instance-status-ok --instance-ids "$INSTANCE"
echo "Ready. Resource IDs are in $STATE (do not commit it)."
