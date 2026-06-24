aws_region = "ap-south-1"
app_name   = "resume-api"

# EDIT THIS before `terraform apply`: the repo allowed to deploy, as OWNER/REPO.
github_repo = "OWNER/REPO"

# Set to false if your AWS account already has a GitHub Actions OIDC provider
# (token.actions.githubusercontent.com). Leaving it true on an account that
# already has one will error -- flip to false in that case.
create_oidc_provider = true
