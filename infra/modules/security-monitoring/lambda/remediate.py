"""Automated remediation for risky network and S3 exposure changes.

Triggered by EventBridge on CloudTrail management events:

* ec2:AuthorizeSecurityGroupIngress
    Revokes any rule that opens an admin port (SSH 22, RDP 3389 by default)
    to the whole internet (0.0.0.0/0 or ::/0).
* s3:PutBucketPolicy, PutBucketAcl, PutBucketPublicAccessBlock,
  DeleteBucketPublicAccessBlock
    Re-enables all four S3 Block Public Access settings on the bucket.

Every remediation, and every failure to remediate, is reported to the
security SNS topic.
"""

import json
import logging
import os

import boto3
from botocore.exceptions import ClientError

LOG = logging.getLogger()
LOG.setLevel(logging.INFO)

EC2 = boto3.client("ec2")
S3 = boto3.client("s3")
SNS = boto3.client("sns")

TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
ADMIN_PORTS = [int(p) for p in os.environ.get("ADMIN_PORTS", "22,3389").split(",") if p]

WORLD_V4 = "0.0.0.0/0"
WORLD_V6 = "::/0"
FULL_BLOCK_PUBLIC_ACCESS = {
    "BlockPublicAcls": True,
    "IgnorePublicAcls": True,
    "BlockPublicPolicy": True,
    "RestrictPublicBuckets": True,
}
S3_EVENTS = {
    "PutBucketPolicy",
    "PutBucketAcl",
    "PutBucketPublicAccessBlock",
    "DeleteBucketPublicAccessBlock",
}


def _opens_admin_port(permission):
    protocol = str(permission.get("IpProtocol"))
    if protocol == "-1":
        return True
    if protocol not in ("tcp", "6"):
        return False
    from_port = permission.get("FromPort")
    to_port = permission.get("ToPort")
    if from_port is None or to_port is None:
        return True
    return any(from_port <= port <= to_port for port in ADMIN_PORTS)


def _group_id_from_event(detail):
    params = detail.get("requestParameters") or {}
    if params.get("groupId"):
        return params["groupId"]
    rules = ((detail.get("responseElements") or {}).get("securityGroupRuleSet") or {}).get("items") or []
    for rule in rules:
        if rule.get("groupId"):
            return rule["groupId"]
    return None


def remediate_security_group(detail):
    group_id = _group_id_from_event(detail)
    if not group_id:
        LOG.warning("No security group id in event, nothing to do")
        return None

    group = EC2.describe_security_groups(GroupIds=[group_id])["SecurityGroups"][0]

    to_revoke = []
    for permission in group.get("IpPermissions", []):
        if not _opens_admin_port(permission):
            continue
        open_v4 = any(r.get("CidrIp") == WORLD_V4 for r in permission.get("IpRanges", []))
        open_v6 = any(r.get("CidrIpv6") == WORLD_V6 for r in permission.get("Ipv6Ranges", []))
        if not (open_v4 or open_v6):
            continue

        rule = {"IpProtocol": permission["IpProtocol"]}
        if "FromPort" in permission:
            rule["FromPort"] = permission["FromPort"]
            rule["ToPort"] = permission["ToPort"]
        if open_v4:
            rule["IpRanges"] = [{"CidrIp": WORLD_V4}]
        if open_v6:
            rule["Ipv6Ranges"] = [{"CidrIpv6": WORLD_V6}]
        to_revoke.append(rule)

    if not to_revoke:
        LOG.info("Security group %s has no world-open admin ports", group_id)
        return None

    EC2.revoke_security_group_ingress(GroupId=group_id, IpPermissions=to_revoke)

    described = []
    for rule in to_revoke:
        ports = "all" if rule["IpProtocol"] == "-1" else f"{rule['FromPort']}-{rule['ToPort']}"
        sources = [r["CidrIp"] for r in rule.get("IpRanges", [])] + [r["CidrIpv6"] for r in rule.get("Ipv6Ranges", [])]
        described.append(f"{rule['IpProtocol']} ports {ports} from {', '.join(sources)}")

    return {
        "subject": f"Auto-remediated open admin port on {group_id}",
        "resource": f"Security group {group_id} ({group.get('GroupName')}) in {group.get('VpcId')}",
        "action": "Revoked ingress rules: " + "; ".join(described),
    }


def remediate_bucket(detail):
    bucket = (detail.get("requestParameters") or {}).get("bucketName")
    if not bucket:
        LOG.warning("No bucket name in event, nothing to do")
        return None

    try:
        current = S3.get_public_access_block(Bucket=bucket)["PublicAccessBlockConfiguration"]
    except ClientError as error:
        if error.response["Error"]["Code"] != "NoSuchPublicAccessBlockConfiguration":
            raise
        current = {}

    if all(current.get(setting) for setting in FULL_BLOCK_PUBLIC_ACCESS):
        # Also stops the loop: our own PutBucketPublicAccessBlock call triggers this function again.
        LOG.info("Bucket %s already has full Block Public Access", bucket)
        return None

    S3.put_public_access_block(Bucket=bucket, PublicAccessBlockConfiguration=FULL_BLOCK_PUBLIC_ACCESS)

    disabled = [setting for setting in FULL_BLOCK_PUBLIC_ACCESS if not current.get(setting)]
    return {
        "subject": f"Auto-remediated public access on S3 bucket {bucket}"[:100],
        "resource": f"S3 bucket {bucket}",
        "action": "Re-enabled S3 Block Public Access settings: " + ", ".join(disabled),
    }


def _publish(subject, lines):
    SNS.publish(
        TopicArn=TOPIC_ARN,
        Subject=f"[Bitwarden SECURITY] {subject}"[:100],
        Message="\n".join(lines),
    )


def handler(event, _context):
    detail = event.get("detail") or {}
    event_name = detail.get("eventName")
    actor = (detail.get("userIdentity") or {}).get("arn", "unknown")

    if detail.get("errorCode"):
        LOG.info("Skipping failed API call %s (%s)", event_name, detail["errorCode"])
        return {"status": "skipped"}

    try:
        if event_name == "AuthorizeSecurityGroupIngress":
            result = remediate_security_group(detail)
        elif event_name in S3_EVENTS:
            result = remediate_bucket(detail)
        else:
            LOG.info("Ignoring event %s", event_name)
            return {"status": "ignored"}
    except Exception as error:
        LOG.exception("Remediation failed")
        _publish(
            f"REMEDIATION FAILED for {event_name}",
            [
                "Automated remediation could not fix a risky change. Manual action is required.",
                f"Event:  {event_name}",
                f"Actor:  {actor}",
                f"Error:  {error}",
                "",
                "Raw event detail:",
                json.dumps(detail, default=str)[:3000],
            ],
        )
        raise

    if not result:
        return {"status": "compliant"}

    _publish(
        result["subject"],
        [
            "A risky change was detected and automatically rolled back.",
            "",
            f"Event:     {event_name}",
            f"Actor:     {actor}",
            f"Source IP: {detail.get('sourceIPAddress', 'unknown')}",
            f"Time:      {detail.get('eventTime', 'unknown')}",
            f"Region:    {detail.get('awsRegion', 'unknown')}",
            f"Resource:  {result['resource']}",
            f"Action:    {result['action']}",
            "",
            "Next steps: see docs/runbooks/incident-response-runbook.md",
        ],
    )
    LOG.info("Remediated: %s", result)
    return {"status": "remediated", **result}
