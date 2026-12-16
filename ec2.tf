# 最新の Amazon Linux 2023 AMI を自動取得
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# EC2インスタンス（プライベートサブネットに配置）
resource "aws_instance" "web" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.private[0].id
  vpc_security_group_ids = [aws_security_group.ec2.id]

  # IAMロール（SSM接続用など）を紐づける場合は以下を有効化
  iam_instance_profile = aws_iam_instance_profile.ec2.name
  # 起動時にNginxをインストールしてテストページを表示（NAT Gateway経由でパッケージ取得）
  user_data = <<-EOF
              #!/bin/bash
              dnf update -y
              dnf install -y nginx
              systemctl start nginx
              systemctl enable nginx
              echo "<h1>Hello from Terraform EC2!</h1>" > /usr/share/nginx/html/index.html
              EOF

  tags = {
    Name = "${var.project_name}-web-ec2"
  }
}
