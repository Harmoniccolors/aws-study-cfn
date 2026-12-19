cat << 'EOF' > variables.tf
variable "aws_region" {
  description = "デプロイ先のAWSリージョン"
  type        = string
  default     = "ap-northeast-1"
}

variable "project_name" {
  description = "リソース名やタグに使うプロジェクト名"
  type        = string
  default     = "aws-study"
}

variable "vpc_cidr" {
  description = "VPCのCIDRブロック"
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr は有効なIPv4 CIDR表記（例: 10.0.0.0/16）で指定してください。"
  }
}

variable "public_subnet_cidrs" {
  description = "パブリックサブネットのCIDR一覧（2AZ分）"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cidrs" {
  description = "プライベートサブネットのCIDR一覧（2AZ分）"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

variable "db_name" {
  description = "初期作成するデータベース名"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "RDSのマスターユーザー名"
  type        = string
  default     = "admin"
}

variable "db_password" {
  description = "RDSのマスターパスワード（8文字以上の英数字・記号。環境変数 TF_VAR_db_password または terraform.tfvars で注入）"
  type        = string
  sensitive   = true
  default     = null
}

variable "manage_master_user_password" {
  description = "true にすると AWS Secrets Manager で RDS マスターパスワードを自動生成・ローテーション管理する（本番推奨）"
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "CloudWatchアラームの通知先メールアドレス"
  type        = string
}
EOF
