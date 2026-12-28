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

# E-mails the team when no healthy ECS task is left behind the load balancer.
resource "aws_cloudwatch_metric_alarm" "ecs_down" {
  alarm_name          = "petclinic-demo-customers-service-down"
  alarm_description   = "customers-service on ECS has no healthy task"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HealthyHostCount"
  statistic           = "Minimum"
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  period              = 60
  evaluation_periods  = 2
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  dimensions = {
    LoadBalancer = aws_lb.app.arn_suffix
    TargetGroup  = aws_lb_target_group.app.arn_suffix
  }
}
