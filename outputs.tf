output "alb_dns_name" {
  description = "ALBのアクセス用DNS名"
  value       = "http://${aws_lb.main.dns_name}"
}

output "rds_endpoint" {
  description = "RDSのエンドポイント"
  value       = aws_db_instance.main.endpoint
}

output "vpc_id" {
  description = "構築したVPCのID"
  value       = aws_vpc.main.id
}

output "ec2_instance_id" {
  description = "Webサーバー用EC2のインスタンスID（SSM接続用）"
  value       = aws_instance.web.id
}