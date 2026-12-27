# customers-service on ECS Fargate, behind a load balancer.
# MySQL runs inside the same task to keep the demo small, so its data is lost
# on every deployment. A real environment would use Amazon RDS (Multi-AZ).

variable "app_image_tag" {
  type        = string
  default     = "customers-service-b1"
  description = "Image for the first deployment. Jenkins deploys the later ones."
}

data "aws_caller_identity" "current" {}

# ---------- Secret: the value never reaches the code or the Terraform state ----------

ephemeral "random_password" "db" {
  length  = 24
  special = false
}

resource "aws_secretsmanager_secret" "db" {
  name                    = "petclinic-demo/db-password"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id                = aws_secretsmanager_secret.db.id
  secret_string_wo         = ephemeral.random_password.db.result
  secret_string_wo_version = 1
}

# ---------- Network: my IP -> load balancer -> service ----------

resource "aws_security_group" "alb" {
  name        = "petclinic-demo-alb"
  description = "HTTP from one IP only"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "alb" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "${var.my_ip}/32"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.service.id
  from_port                    = 8081
  to_port                      = 8081
  ip_protocol                  = "tcp"
}

resource "aws_security_group" "service" {
  name        = "petclinic-demo-service"
  description = "Port 8081 from the load balancer only"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "service" {
  security_group_id            = aws_security_group.service.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 8081
  to_port                      = 8081
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "service" {
  security_group_id = aws_security_group.service.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_lb" "app" {
  name               = "petclinic-demo"
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = slice(sort(data.aws_subnets.default.ids), 0, 2)
}

resource "aws_lb_target_group" "app" {
  name                 = "petclinic-demo"
  port                 = 8081
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = data.aws_vpc.default.id
  deregistration_delay = 15
  health_check {
    path                = "/actuator/health"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 4
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

# ---------- Permissions ----------

data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

# Used by ECS itself: pull the image, write logs, read this one secret.
resource "aws_iam_role" "execution" {
  name               = "petclinic-demo-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

data "aws_iam_policy_document" "secret" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.db.arn]
  }
}

resource "aws_iam_role_policy" "secret" {
  name   = "read-db-password"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.secret.json
}

# Jenkins may deploy this one service, and still cannot read the secret.
data "aws_iam_policy_document" "deploy" {
  statement {
    actions   = ["ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition"]
    resources = ["*"]
  }
  statement {
    actions   = ["ecs:DescribeServices", "ecs:UpdateService"]
    resources = [aws_ecs_service.app.arn]
  }
  statement {
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.execution.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  name   = "deploy-demo-service"
  role   = aws_iam_role.jenkins.id
  policy = data.aws_iam_policy_document.deploy.json
}

# ---------- ECS ----------

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/petclinic-demo"
  retention_in_days = 1
}

resource "aws_ecs_cluster" "demo" {
  name = "petclinic-demo"
}

locals {
  log_options = {
    awslogs-group  = aws_cloudwatch_log_group.app.name
    awslogs-region = "us-east-1"
  }
}

resource "aws_ecs_task_definition" "app" {
  family                   = "petclinic-demo-customers"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 1024
  memory                   = 2048
  execution_role_arn       = aws_iam_role.execution.arn

  container_definitions = jsonencode([
    {
      name        = "mysql"
      image       = "public.ecr.aws/docker/library/mysql:5.7"
      essential   = true
      environment = [{ name = "MYSQL_DATABASE", value = "petclinic" }]
      secrets     = [{ name = "MYSQL_ROOT_PASSWORD", valueFrom = aws_secretsmanager_secret.db.arn }]
      healthCheck = {
        command     = ["CMD-SHELL", "mysql -h127.0.0.1 -uroot -p\"$MYSQL_ROOT_PASSWORD\" -e 'select 1' petclinic"]
        interval    = 5
        timeout     = 3
        retries     = 10
        startPeriod = 60
      }
      logConfiguration = {
        logDriver = "awslogs"
        options   = merge(local.log_options, { awslogs-stream-prefix = "mysql" })
      }
    },
    {
      name         = "customers-service"
      image        = "${aws_ecr_repository.app.repository_url}:${var.app_image_tag}"
      essential    = true
      dependsOn    = [{ containerName = "mysql", condition = "HEALTHY" }]
      portMappings = [{ containerPort = 8081 }]
      environment = [
        { name = "SERVER_PORT", value = "8081" },
        { name = "SPRING_CLOUD_CONFIG_ENABLED", value = "false" },
        { name = "EUREKA_CLIENT_ENABLED", value = "false" },
        { name = "SPRING_SLEUTH_SAMPLER_PROBABILITY", value = "0" },
        { name = "SPRING_JPA_HIBERNATE_DDL_AUTO", value = "none" },
        { name = "SPRING_DATASOURCE_URL", value = "jdbc:mysql://127.0.0.1:3306/petclinic?useSSL=false" },
        { name = "SPRING_DATASOURCE_USERNAME", value = "root" },
        { name = "SPRING_DATASOURCE_INITIALIZATION_MODE", value = "always" },
        { name = "SPRING_DATASOURCE_SCHEMA", value = "classpath*:db/mysql/schema.sql" },
        { name = "SPRING_DATASOURCE_DATA", value = "classpath*:db/mysql/data.sql" },
      ]
      secrets = [{ name = "SPRING_DATASOURCE_PASSWORD", valueFrom = aws_secretsmanager_secret.db.arn }]
      logConfiguration = {
        logDriver = "awslogs"
        options   = merge(local.log_options, { awslogs-stream-prefix = "app" })
      }
    }
  ])
}

resource "aws_ecs_service" "app" {
  name                              = "customers-service"
  cluster                           = aws_ecs_cluster.demo.id
  task_definition                   = aws_ecs_task_definition.app.arn
  desired_count                     = 1
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 240

  # A failed deployment goes back to the last working version by itself.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets          = slice(sort(data.aws_subnets.default.ids), 0, 2)
    security_groups  = [aws_security_group.service.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = "customers-service"
    container_port   = 8081
  }

  # Jenkins registers newer versions, so Terraform must not undo them.
  lifecycle {
    ignore_changes = [task_definition]
  }

  depends_on = [
    aws_lb_listener.http,
    aws_iam_role_policy.secret,
    aws_iam_role_policy_attachment.execution,
    aws_secretsmanager_secret_version.db,
    aws_vpc_security_group_egress_rule.service,
  ]
}

output "app_url" {
  value = "http://${aws_lb.app.dns_name}/owners"
}
