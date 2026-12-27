# Failed pipelines send a message here. People subscribe with their e-mail
# address, so no address or mail password is stored in the code or in Jenkins.
resource "aws_sns_topic" "alerts" {
  name = "petclinic-demo-alerts"
}

resource "aws_iam_role_policy" "alerts" {
  name = "send-alerts"
  role = aws_iam_role.jenkins.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sns:Publish"
      Resource = aws_sns_topic.alerts.arn
    }]
  })
}

output "alerts_topic" {
  value = aws_sns_topic.alerts.arn
}
