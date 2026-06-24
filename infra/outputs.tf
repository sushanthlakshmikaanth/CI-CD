output "ecr_repository_url" {
  description = "Push container images here."
  value       = aws_ecr_repository.app.repository_url
}

output "lambda_function_name" {
  description = "Lambda function name (used by the deploy workflow)."
  value       = aws_lambda_function.app.function_name
}

output "live_function_url" {
  description = "Public URL (live alias). Put this in the README."
  value       = aws_lambda_function_url.live.function_url
}

output "staging_function_url" {
  description = "Staging URL (smoke-test target, not for public use)."
  value       = aws_lambda_function_url.staging.function_url
}

output "github_actions_role_arn" {
  description = "Set this as the AWS_DEPLOY_ROLE_ARN repo variable in GitHub."
  value       = aws_iam_role.github_actions.arn
}
