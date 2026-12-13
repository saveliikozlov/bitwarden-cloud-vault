# Cost Estimation

## 1. Budget

The total project budget is $50.  
The AWS region is `us-east-1` (North Virginia).  
The following costs are estimates based on 30 days (720 hours) of operation.

## 2. Estimated Infrastructure Costs

| AWS Service | Configuration | Estimated cost |
| --- | --- | ---: |
| EC2 | t3.small (Bitwarden) | $14.98 |
| EC2 | t4g.nano (NAT instance) | $3.02 |
| EBS | 28 GiB gp3 storage | $2.24 |
| Application Load Balancer | 720 hours | $16.20 |
| Public IPv4 addresses | 3 addresses | $10.80 |
| ACM | Public certificate used with ALB | $0.00 |
| S3 Gateway Endpoint | 1 endpoint | $0.00 |
| **Base infrastructure total** | | **$47.24** |
| AWS KMS | 1 customer-managed key | $1.00 |
| AWS Config | Estimated usage | $1.00–2.00 |
| Amazon GuardDuty | 30-day free trial, if eligible | $0.00 |
| EBS Snapshots | Backup storage | $0.50–1.00 |
| Amazon S3 | Based on usage | Variable |
| Amazon CloudWatch | Based on usage | Variable |
| **Estimated total before other usage costs** | | **$49.74–51.24** |

Additional costs depend on network traffic, logs, backups, and service usage.

## 3. Cost Optimization

To stay within the $50 budget:

- Use small EC2 instances.
- Use SQLite instead of a separate database server.
- Use a NAT instance instead of a NAT Gateway.
- Remove the Application Load Balancer when it is not needed.
- Use AWS Free Tier benefits where available.
- Monitor AWS costs regularly.
- Delete unused resources after the final demonstration.

## 4. Final Estimation

| Scenario | Estimated base cost |
| --- | ---: |
| All infrastructure running for 30 days | $49.74–51.24 |
| ALB running for only 10 days | $34.14–35.64 |
| Max total project budget | $50.00 |

The second scenario leaves more budget for monitoring, security services, backups, and other usage costs.  
Actual costs must be checked in AWS during deployment.

## 5. References

- [AWS Pricing Calculator](https://calculator.aws/)
- [EC2 On-Demand Pricing](https://aws.amazon.com/ec2/pricing/on-demand/)
- [Amazon EBS Pricing](https://aws.amazon.com/ebs/pricing/)
- [Application Load Balancer Pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)
- [Public IPv4 and VPC Pricing](https://aws.amazon.com/vpc/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)
- [Amazon CloudWatch Pricing](https://aws.amazon.com/cloudwatch/pricing/)
- [Amazon GuardDuty Pricing](https://aws.amazon.com/guardduty/pricing/)
- [AWS Config Pricing](https://aws.amazon.com/config/pricing/)