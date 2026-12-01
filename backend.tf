terraform {
  required_version = ">= 1.17.0"

  backend "s3" {
    bucket       = "harmoniccolors-terraform-tfstate-20261201" # Step 1で作成したバケット名
    key          = "aws-study-cfn/terraform.tfstate"          # バケット内の保存パス
    region       = "ap-northeast-1"
    encrypt      = true                                       # 保存時の暗号化（SSE-S3）を有効化
    use_lockfile = true                                       # S3ネイティブのStateロック機能（DynamoDB不要）
  }
}