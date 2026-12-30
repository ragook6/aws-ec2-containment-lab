# How fast can AWS isolate a compromised EC2 instance?

A small lab that runs the AWS-owned Systems Manager runbook `AWSSupport-ContainEC2Instance` against a throwaway server, then restores it.

**The main finding: isolation took about 27 seconds, but an SSH session that was already open kept working.**

> Use a sandbox account only. The scripts create billable resources, and the runbook changes security groups.

## Results

One run on December 30, 2026, on one `t3.micro` with Amazon Linux 2023 in us-east-1, using runbook version 10. Treat the times as an example, not a benchmark.

| Test | Result |
|---|---|
| Dry run | 16 seconds, no changes made |
| Isolation in place | About 27 seconds after start (full run 33 seconds) |
| New SSH connection while isolated | Failed |
| New outbound web request while isolated | Blocked |
| SSH session opened before isolation | Stayed connected and still ran commands |
| Restore | 24 seconds, then new SSH and outbound traffic worked again |

This is the session that was opened before isolation. At 19:28:27 UTC the server was isolated, and commands still ran while a new outbound request failed (`http=000`). The restore finished at 19:29:09:

![Clock still printing in the open SSH session during isolation](images/open-session-survives-isolation.png)

A new session after the restore, with outbound traffic working:

![New SSH session after restore, outbound request returns 200](images/after-restore.png)

Step times for the dry run, the isolation and the restore (UTC):

![Runbook step times](images/runbook-step-times.png)

## What to take from it

- **Isolated doesn't mean disconnected.** Swapping security groups blocked new traffic but didn't end the open session.
- **`ResetActiveConnections` is off by default.** It tries to close open TCP connections, but needs the server to be managed by Systems Manager. AWS's description says the result isn't confirmed and suggests a deny-all network ACL when existing flows must be blocked. A network ACL affects the whole subnet.
- **`CreateAMIBackup` is on by default.** It was off here, so these times don't include it.

## Run it yourself

You need AWS CLI v2, `jq`, a default VPC and permissions for EC2, S3 and Systems Manager Automation. AWS CloudShell works well.

```bash
bash scripts/setup.sh
bash scripts/run.sh dry-run
```

Open a browser SSH session to `contain-lab` with EC2 Instance Connect and start a clock:

```bash
while true; do date -u +%T; sleep 1; done
```

Leave it open, then isolate the server:

```bash
bash scripts/run.sh contain
```

Watch the clock, and try to open a second session. Then restore and clean up:

```bash
bash scripts/run.sh restore
bash scripts/cleanup.sh
```

If you sign in with an assumed role, set `BACKUP_ACCESS_ARN` to the IAM role's ARN before the dry run.

## Not tested

- `ResetActiveConnections`
- Blocking credentials with `AWSSupport-ContainIAMPrincipal` (this instance had no IAM role)
- Starting the runbook from GuardDuty and EventBridge
- Instances in an Auto Scaling group

## Reference

[AWSSupport-ContainEC2Instance documentation](https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-awssupport-containec2instance.html). The published page can lag behind the live runbook, so check the live version's parameters too.

These are my own views. AWS has not sponsored or endorsed this lab.
