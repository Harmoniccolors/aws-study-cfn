cat << 'EOF' > rds.tf
# DBサブネットグループ（2つのAZのプライベートサブネットを束ねる）
resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-db-subnet-group"
  subnet_ids = aws_subnet.private[*].id

  tags = {
    Name = "${var.project_name}-db-subnet-group"
  }
}

# RDSインスタンス（MySQL 8.0）
resource "aws_db_instance" "main" {
  identifier        = "${var.project_name}-mysql"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = "db.t3.micro"
  allocated_storage = 20
  storage_type      = "gp3"

  db_name  = var.db_name
  username = var.db_username

  # Credential参照のベストプラクティス:
  # - 本番運用: manage_master_user_password = true にすることで AWS Secrets Manager にパスワードを自動生成・保管（Terraform state への平文残存を防止）
  # - 学習/検証: manage_master_user_password = false とし、環境変数 TF_VAR_db_password（sensitive = true）経由で注入
  manage_master_user_password = var.manage_master_user_password ? true : null
  password                    = var.manage_master_user_password ? null : var.db_password

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  publicly_accessible = false
  multi_az            = false # 学習・検証コストを抑えるためシングルAZ（本番では true）

  # terraform destroy でスムーズに削除できるようにするための設定（本番では false / true に変更）
  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Name = "${var.project_name}-mysql"
  }
}
EOF
