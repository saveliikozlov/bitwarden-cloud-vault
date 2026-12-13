# Public TLS certificate via AWS Certificate Manager using DNS validation (0 USD, lecture 12).
# Because the team's domain is hosted at an external DNS registrar (Namecheap Student Pack or deSEC),
# the required DNS CNAME record is exported as an output so it can be added without paying for Route 53.

resource "aws_acm_certificate" "this" {
  count = var.create_acm_certificate && var.acm_certificate_arn == null ? 1 : 0

  domain_name       = var.domain_name
  validation_method = "DNS"

  tags = {
    Name = "${var.name_prefix}-acm-cert"
  }

  lifecycle {
    create_before_destroy = true

    precondition {
      condition     = !can(regex("(^|\\.)example\\.(com|net|org|me)$", lower(var.domain_name)))
      error_message = "domain_name uses a placeholder example.* domain. Set bitwarden_domain to a real subdomain such as vault.<your-domain> in terraform.tfvars before requesting an ACM certificate."
    }
  }
}

resource "aws_acm_certificate_validation" "this" {
  count = var.enable_alb && var.enable_https_listener && var.create_acm_certificate && var.acm_certificate_arn == null ? 1 : 0

  certificate_arn = aws_acm_certificate.this[0].arn
}

locals {
  effective_certificate_arn = var.acm_certificate_arn != null ? var.acm_certificate_arn : (
    var.enable_alb && var.enable_https_listener
    ? try(aws_acm_certificate_validation.this[0].certificate_arn, null)
    : try(aws_acm_certificate.this[0].arn, null)
  )
}
