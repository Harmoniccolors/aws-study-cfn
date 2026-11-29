variable "project_name" {
  description = "リソース名やタグに使うプロジェクト名"
  type        = string
  default     = "aws-study"
}

variable "vpc_cidr" {
  description = "VPCのCIDRブロック"
  type        = string
  default     = "10.0.0.0/16"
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
  description = "RDSのマスターパスワード（8文字以上の英数字・記号）"
  type        = string
  sensitive   = true
}

variable "alert_email" {
  description = "CloudWatchアラームの通知先メールアドレス"
  type        = string
}
