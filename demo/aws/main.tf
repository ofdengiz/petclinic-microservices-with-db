# Demo Jenkins server and ECR repository. Remove everything with: terraform destroy
terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}

variable "aws_profile" {
  type    = string
  default = "petclinic"
}

variable "my_ip" {
  type        = string
  description = "Your public IP address. Only this address can open Jenkins."
  validation {
    condition     = can(cidrhost("${var.my_ip}/32", 0)) && var.my_ip != "0.0.0.0"
    error_message = "Give one IPv4 address, for example 203.0.113.10."
  }
}

provider "aws" {
  region  = "us-east-1"
  profile = var.aws_profile
  default_tags {
    tags = {
      Project   = "petclinic-demo"
      ManagedBy = "terraform"
    }
  }
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
  filter {
    name   = "availability-zone"
    values = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d"]
  }
}

resource "aws_ecr_repository" "app" {
  name         = "petclinic/petclinic-app-demo"
  force_delete = true
  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_security_group" "jenkins" {
  name        = "petclinic-demo-jenkins"
  description = "Jenkins UI from one IP only"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "ui" {
  security_group_id = aws_security_group.jenkins.id
  cidr_ipv4         = "${var.my_ip}/32"
  from_port         = 8080
  to_port           = 8080
  ip_protocol       = "tcp"
}

# GitHub's webhook servers ("hooks" in https://api.github.com/meta).
resource "aws_vpc_security_group_ingress_rule" "github_webhook" {
  for_each = toset([
    "9.234.106.48/28", "9.234.98.160/28", "9.234.98.176/28", "192.30.252.0/22",
    "185.199.108.0/22", "140.82.112.0/20", "143.55.64.0/20",
  ])
  security_group_id = aws_security_group.jenkins.id
  description       = "GitHub webhook"
  cidr_ipv4         = each.value
  from_port         = 8080
  to_port           = 8080
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.jenkins.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# Least privilege: push to one repository, nothing else in ECR.
data "aws_iam_policy_document" "ecr" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:DescribeImageScanFindings",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [aws_ecr_repository.app.arn]
  }
}

resource "aws_iam_role" "jenkins" {
  name               = "petclinic-demo-jenkins"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

resource "aws_iam_role_policy" "ecr" {
  name   = "push-to-demo-repository"
  role   = aws_iam_role.jenkins.id
  policy = data.aws_iam_policy_document.ecr.json
}

# Session Manager gives a shell without opening port 22.
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.jenkins.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "jenkins" {
  name = "petclinic-demo-jenkins"
  role = aws_iam_role.jenkins.name
}

resource "aws_instance" "jenkins" {
  ami                         = nonsensitive(data.aws_ssm_parameter.al2023.value)
  instance_type               = "t3a.large"
  subnet_id                   = sort(data.aws_subnets.default.ids)[0]
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.jenkins.id]
  iam_instance_profile        = aws_iam_instance_profile.jenkins.name
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/setup.sh.tftpl", {
    jenkinsfile = file("${path.module}/Jenkinsfile")
    repo_url    = aws_ecr_repository.app.repository_url
  })

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "petclinic-demo-jenkins" }

  # A new Jenkinsfile must not replace the running server and its users.
  lifecycle {
    ignore_changes = [ami, user_data]
  }

  depends_on = [aws_vpc_security_group_egress_rule.all]
}

output "jenkins_url" {
  value = "http://${aws_instance.jenkins.public_ip}:8080"
}

output "instance_id" {
  value = aws_instance.jenkins.id
}

output "ecr_repository" {
  value = aws_ecr_repository.app.repository_url
}
