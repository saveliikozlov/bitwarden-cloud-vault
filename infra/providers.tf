provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      application = var.project_name
      owner       = var.owner_tag
      environment = var.environment
      costcenter  = var.cost_center
      managed_by  = "terraform"
    }
  }
}
