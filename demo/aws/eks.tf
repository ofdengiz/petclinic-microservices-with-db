# The whole application on Amazon EKS, installed by Jenkins with Helm.

resource "aws_iam_role" "eks_cluster" {
  name = "petclinic-demo-eks-cluster"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "eks.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "eks_cluster" {
  role       = aws_iam_role.eks_cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_iam_role" "eks_nodes" {
  name               = "petclinic-demo-eks-nodes"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

resource "aws_iam_role_policy_attachment" "eks_nodes" {
  for_each   = toset(["AmazonEKSWorkerNodePolicy", "AmazonEKS_CNI_Policy", "AmazonEC2ContainerRegistryReadOnly"])
  role       = aws_iam_role.eks_nodes.name
  policy_arn = "arn:aws:iam::aws:policy/${each.key}"
}

resource "aws_eks_cluster" "qa" {
  name     = "petclinic-demo"
  version  = "1.36"
  role_arn = aws_iam_role.eks_cluster.arn

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # Jenkins uses the private endpoint. From outside, only my IP gets in.
  vpc_config {
    subnet_ids              = slice(sort(data.aws_subnets.default.ids), 0, 2)
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = ["${var.my_ip}/32"]
  }

  upgrade_policy {
    support_type = "STANDARD"
  }

  depends_on = [aws_iam_role_policy_attachment.eks_cluster]
}

resource "aws_eks_node_group" "qa" {
  cluster_name    = aws_eks_cluster.qa.name
  node_group_name = "workers"
  node_role_arn   = aws_iam_role.eks_nodes.arn
  subnet_ids      = aws_eks_cluster.qa.vpc_config[0].subnet_ids
  instance_types  = ["t3a.large"]

  scaling_config {
    desired_size = 2
    min_size     = 2
    max_size     = 3
  }

  depends_on = [aws_iam_role_policy_attachment.eks_nodes]
}

# ---------- Jenkins may change the petclinic namespace and nothing else ----------

resource "aws_eks_access_entry" "jenkins" {
  cluster_name  = aws_eks_cluster.qa.name
  principal_arn = aws_iam_role.jenkins.arn
}

resource "aws_eks_access_policy_association" "jenkins" {
  cluster_name  = aws_eks_cluster.qa.name
  principal_arn = aws_eks_access_entry.jenkins.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
  access_scope {
    type       = "namespace"
    namespaces = ["petclinic", "petclinic-staging", "petclinic-prod"]
  }
}

resource "aws_iam_role_policy" "eks" {
  name = "find-demo-cluster"
  role = aws_iam_role.jenkins.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "eks:DescribeCluster"
      Resource = aws_eks_cluster.qa.arn
    }]
  })
}

resource "aws_vpc_security_group_ingress_rule" "eks_api" {
  security_group_id            = aws_eks_cluster.qa.vpc_config[0].cluster_security_group_id
  referenced_security_group_id = aws_security_group.jenkins.id
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
}

# ---------- Load balancer port -> Kubernetes NodePort ----------

locals {
  eks_sites = {
    app     = { listener = 8080, node_port = 30001, health = "/" }
    grafana = { listener = 3000, node_port = 30300, health = "/api/health" }
  }
}

resource "aws_vpc_security_group_ingress_rule" "eks_alb" {
  for_each          = local.eks_sites
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "${var.my_ip}/32"
  from_port         = each.value.listener
  to_port           = each.value.listener
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "eks_alb" {
  for_each                     = local.eks_sites
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_eks_cluster.qa.vpc_config[0].cluster_security_group_id
  from_port                    = each.value.node_port
  to_port                      = each.value.node_port
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "eks_nodes" {
  for_each                     = local.eks_sites
  security_group_id            = aws_eks_cluster.qa.vpc_config[0].cluster_security_group_id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = each.value.node_port
  to_port                      = each.value.node_port
  ip_protocol                  = "tcp"
}

resource "aws_lb_target_group" "eks" {
  for_each             = local.eks_sites
  name                 = "petclinic-demo-eks-${each.key}"
  port                 = each.value.node_port
  protocol             = "HTTP"
  vpc_id               = data.aws_vpc.default.id
  deregistration_delay = 15
  health_check {
    path              = each.value.health
    interval          = 15
    healthy_threshold = 2
  }
}

resource "aws_lb_listener" "eks" {
  for_each          = local.eks_sites
  load_balancer_arn = aws_lb.app.arn
  port              = each.value.listener
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.eks[each.key].arn
  }
}

resource "aws_autoscaling_attachment" "eks" {
  for_each               = local.eks_sites
  autoscaling_group_name = aws_eks_node_group.qa.resources[0].autoscaling_groups[0].name
  lb_target_group_arn    = aws_lb_target_group.eks[each.key].arn
}

output "full_app_url" {
  value = "http://${aws_lb.app.dns_name}:8080"
}

output "grafana_url" {
  value = "http://${aws_lb.app.dns_name}:3000/d/69JXeR0iw/spring-petclinic-metrics"
}
