###############################################################################
# ECR repository (immutable tags = every deploy is a distinct, traceable image)
###############################################################################

resource "aws_ecr_repository" "app" {
  name                 = var.app_name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

###############################################################################
# Execution role for the Lambda function itself (just basic logging)
###############################################################################

resource "aws_iam_role" "lambda_exec" {
  name = "${var.app_name}-lambda-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_logs" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

###############################################################################
# Lambda function (container image)
#
# Bootstrap chicken-and-egg: a container Lambda needs an image to exist before
# it can be created. The documented flow (README) is:
#   1. terraform apply -target=aws_ecr_repository.app
#   2. build + push an image tagged "bootstrap"
#   3. terraform apply   (creates the function from :bootstrap)
# After that, CI owns the image via `aws lambda update-function-code`, so we
# ignore_changes on image_uri to avoid Terraform fighting the pipeline.
###############################################################################

resource "aws_lambda_function" "app" {
  function_name = var.app_name
  role          = aws_iam_role.lambda_exec.arn
  package_type  = "Image"
  image_uri     = "${aws_ecr_repository.app.repository_url}:bootstrap"

  memory_size = 256
  timeout     = 30

  ephemeral_storage {
    size = 512
  }

  # Publish version 1 on create so the aliases below have a numbered target.
  publish = true

  environment {
    variables = {
      COMMIT_SHA = "bootstrap"
    }
  }

  lifecycle {
    # CI updates the image (and republishes versions) after bootstrap.
    ignore_changes = [image_uri]
  }
}

###############################################################################
# Aliases: staging (smoke-test target) and live (public)
# Both start at version 1; CI advances them. live only moves after the smoke
# test against staging passes -> alias-gated rollback.
###############################################################################

resource "aws_lambda_alias" "staging" {
  name             = "staging"
  function_name    = aws_lambda_function.app.function_name
  function_version = aws_lambda_function.app.version

  lifecycle {
    ignore_changes = [function_version]
  }
}

resource "aws_lambda_alias" "live" {
  name             = "live"
  function_name    = aws_lambda_function.app.function_name
  function_version = aws_lambda_function.app.version

  lifecycle {
    ignore_changes = [function_version]
  }
}

###############################################################################
# Function URLs (one per alias). No API Gateway needed.
###############################################################################

resource "aws_lambda_function_url" "staging" {
  function_name      = aws_lambda_function.app.function_name
  qualifier          = aws_lambda_alias.staging.name
  authorization_type = "NONE"

  cors {
    allow_origins = ["*"]
    allow_methods = ["GET"]
  }
}

resource "aws_lambda_function_url" "live" {
  function_name      = aws_lambda_function.app.function_name
  qualifier          = aws_lambda_alias.live.name
  authorization_type = "NONE"

  cors {
    allow_origins = ["*"]
    allow_methods = ["GET"]
  }
}

###############################################################################
# Public-invoke permissions for the Function URLs.
#
# authorization_type = "NONE" only waives SigV4 request signing; the URL still
# needs a resource-based policy granting lambda:InvokeFunctionUrl to "*". The
# AWS console adds this automatically, but Terraform's aws_lambda_function_url
# does NOT -- without these, every request (incl. the smoke-test curl) is 403.
# Qualified to each alias so the grant matches the alias-scoped URL.
###############################################################################

resource "aws_lambda_permission" "staging_url" {
  statement_id           = "AllowPublicInvokeStagingUrl"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.app.function_name
  qualifier              = aws_lambda_alias.staging.name
  principal              = "*"
  function_url_auth_type = "NONE"
}

resource "aws_lambda_permission" "live_url" {
  statement_id           = "AllowPublicInvokeLiveUrl"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.app.function_name
  qualifier              = aws_lambda_alias.live.name
  principal              = "*"
  function_url_auth_type = "NONE"
}
