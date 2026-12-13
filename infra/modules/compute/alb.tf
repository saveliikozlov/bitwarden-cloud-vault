# Internet-facing Application Load Balancer in the two public subnets.
# Access is restricted at sg-alb and nacl-public to approved client CIDRs (allowed_cidrs).
# HTTP port 80 performs only a permanent 301 redirect to HTTPS port 443 with TLS 1.3 policy.
# Toggle enable_alb = false between work or demo days to avoid ongoing ALB + 2 public IPv4 charges (~0.79 USD/day).

# ALB is intentionally internet-facing in public subnets and restricted to allowed_cidrs by sg-alb and nacl-public.
# trivy:ignore:AVD-AWS-0053
resource "aws_lb" "this" {
  #checkov:skip=CKV_AWS_150:Deletion protection is disabled so the temporary course account can be destroyed cleanly.
  #checkov:skip=CKV2_AWS_28:AWS WAF exceeds the hard 50 USD course budget; sg-alb and nacl-public restrict access to allowed_cidrs.
  count = var.enable_alb ? 1 : 0

  name                       = "${var.name_prefix}-alb"
  internal                   = false
  load_balancer_type         = "application"
  ip_address_type            = "ipv4"
  security_groups            = [var.alb_security_group_id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = true
  enable_deletion_protection = false
  desync_mitigation_mode     = "defensive"

  access_logs {
    bucket  = local.alb_logs_bucket_id
    prefix  = local.alb_logs_prefix
    enabled = true
  }

  tags = {
    Name = "${var.name_prefix}-alb"
  }

  depends_on = [aws_s3_bucket_policy.alb_logs]
}

resource "aws_lb_target_group" "bitwarden" {
  #checkov:skip=CKV_AWS_378:TLS terminates at the ALB with ACM; backend traffic stays inside the private VPC subnet and is restricted by SG-to-SG rules.
  count = var.enable_alb ? 1 : 0

  name                 = "${var.name_prefix}-tg"
  port                 = var.app_port
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = var.vpc_id
  deregistration_delay = 30

  health_check {
    enabled             = true
    protocol            = "HTTP"
    port                = "traffic-port"
    path                = var.health_check_path
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  tags = {
    Name = "${var.name_prefix}-tg"
  }
}

resource "aws_lb_target_group_attachment" "bitwarden" {
  count = var.enable_alb ? 1 : 0

  target_group_arn = aws_lb_target_group.bitwarden[0].arn
  target_id        = aws_instance.bitwarden.id
  port             = var.app_port
}

resource "aws_lb_listener" "http" {
  count = var.enable_alb ? 1 : 0

  load_balancer_arn = aws_lb.this[0].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = {
    Name = "${var.name_prefix}-http-redirect"
  }
}

resource "aws_lb_listener" "https" {
  count = var.enable_alb && var.enable_https_listener ? 1 : 0

  load_balancer_arn = aws_lb.this[0].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = var.alb_ssl_policy
  certificate_arn   = local.effective_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.bitwarden[0].arn
  }

  tags = {
    Name = "${var.name_prefix}-https-listener"
  }

  lifecycle {
    precondition {
      condition     = local.effective_certificate_arn != null
      error_message = "HTTPS listener requires either create_acm_certificate = true or a pre-validated acm_certificate_arn."
    }
  }
}
