# Remote state backend configuration.
# Initialize with:
#   terraform init -backend-config=backend.hcl
# For local offline validation without an AWS backend, run:
#   terraform init -backend=false
terraform {
  backend "s3" {}
}
