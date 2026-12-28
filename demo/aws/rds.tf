# MySQL for customers-service: a standby copy in a second zone, encryption and
# daily backups. If the main database fails, RDS switches to the standby itself.

ephemeral "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret_version.db.secret_id
}

resource "aws_security_group" "db" {
  name        = "petclinic-demo-db"
  description = "MySQL from the ECS service only"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "db" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.service.id
  from_port                    = 3306
  to_port                      = 3306
  ip_protocol                  = "tcp"
}

resource "aws_db_subnet_group" "db" {
  name       = "petclinic-demo"
  subnet_ids = data.aws_subnets.default.ids
}

resource "aws_db_instance" "db" {
  identifier     = "petclinic-demo"
  engine         = "mysql"
  engine_version = "8.4"
  instance_class = "db.t4g.micro"
  db_name        = "petclinic"

  username            = "petclinic"
  password_wo         = ephemeral.aws_secretsmanager_secret_version.db.secret_string
  password_wo_version = 1

  storage_type      = "gp3"
  allocated_storage = 20
  storage_encrypted = true

  multi_az                = true
  backup_retention_period = 7

  db_subnet_group_name   = aws_db_subnet_group.db.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false

  # Demo only: a real database keeps a last snapshot and is protected from deletion.
  skip_final_snapshot = true
}
