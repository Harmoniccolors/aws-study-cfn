# AWS 3-Tier Web Architecture with Terraform

Terraformを用いて構築した、AWS上の3層Webインフラストラクチャ（プレゼンテーション層・アプリケーション層・データ層）のコード（IaC）リポジトリです。  
CloudFormationで設計・構築したMulti-AZ構成をベースに、Terraformによる宣言的なリソース管理・モジュール化しやすいファイル分割・セキュアなネットワーク分離を実装しています。

---

## 1. アーキテクチャ概要

```text
[Internet]
    │
    ▼ (HTTP:80)
┌──────────────────────────────────────────────────────────┐
│ VPC (10.0.0.0/16)                                        │
│                                                          │
│  ┌────────────────────────┐   ┌────────────────────────┐ │
│  │ Public Subnet (AZ-a/c) │   │ Public Subnet (AZ-a/c) │ │
│  │  - ALB                 │   │  - NAT Gateway / EIP   │ │
│  └───────────┬────────────┘   └───────────▲────────────┘ │
│              │ (HTTP:80)                  │ (Outbound)   │
│              ▼                            │              │
│  ┌────────────────────────────────────────┴────────────┐ │
│  │ Private Subnet (AZ-a/c)                             │ │
│  │  - EC2 (Amazon Linux 2023 / Nginx)                  │ │
│  │  - IAM Role (SSM Session Manager)                   │ │
│  └───────────┬─────────────────────────────────────────┘ │
│              │ (MySQL:3306)                              │
│              ▼                                           │
│  ┌─────────────────────────────────────────────────────┐ │
│  │ Private Subnet (AZ-a/c)                             │ │
│  │  - RDS (MySQL 8.0 / DB Subnet Group)                │ │
│  └─────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────┘
       │
       ▼ (Metrics / Status Check)
[CloudWatch Alarms] ──▶ [SNS Topic] ──▶ [Email Notification]

.
├── .gitignore                 # .terraform/, *.tfstate, *.tfvars 等の除外設定
├── README.md                  # 本ドキュメント
├── variables.tf               # プロジェクト名・CIDR・DB認証情報・通知先等の変数定義
├── outputs.tf                 # ALBのDNS名・RDSエンドポイントの出力定義
├── vpc.tf                     # VPC, Public/Private Subnet (2AZ), IGW, NAT Gateway, Route Table
├── security_group.tf          # ALB用・EC2用・RDS用のセキュリティグループ定義
├── iam.tf                     # EC2用IAMロール（SSM Session Manager用）とインスタンスプロファイル
├── ec2.tf                     # Amazon Linux 2023 EC2インスタンスと初期セットアップ（Nginx）
├── alb.tf                     # ALB, ターゲットグループ, リスナー, ターゲットアタッチメント
├── rds.tf                     # DBサブネットグループ, RDS (MySQL 8.0) インスタンス
├── monitoring.tf              # SNSトピック, メールサブスクリプション, CloudWatchアラーム
└── terraform.tfvars.example   # 変数設定用のサンプルファイル

## GitHub Actions ワークフローのトリガー設計（`paths` 指定の有無）

本リポジトリの GitHub Actions ワークフローでは、`pull_request` および `push`（`main` ブランチ）のトリガーに `paths` フィルタを設定しています。

### 採用している構成（`paths` あり）
インフラ定義ファイル（Terraform コード）、テストコード、およびワークフロー定義ファイルが変更された場合のみジョブを実行します。

```yaml
on:
  pull_request:
    branches: [ main ]
    paths:
      - 'tf/**.tf'
      - 'tf/tests/**.tftest.hcl'
      - '.github/workflows/*.yaml'
  push:
    branches: [ main ]
    paths:
      - 'tf/**.tf'
      - 'tf/tests/**.tftest.hcl'
      - '.github/workflows/*.yaml'
## Ansible 実行手順

本構成ではセキュリティ確保のため、インベントリに固定IPや秘密鍵パスをハードコーディングせず、**SSHエージェント**・**環境変数**・**追加変数（`-e`）** を使用して実行します。

### 1. エントリーポイント（Playbook）
- `site.yml`: `web` ロールを呼び出して Nginx のインストール・コンテンツ配置（`template` / `handler`）・サービス起動を行うメイン Playbook です（※旧 `playbook.yml` は `site.yml` へ統合・削除済み）。

### 2. SSHエージェントへの秘密鍵登録
ローカル端末で SSH エージェントを起動し、EC2 接続用の秘密鍵を登録します。

```bash
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/<秘密鍵ファイル名>.pem
ssh-add -l  # 鍵が登録されていることを確認
# ドライラン（Checkモード）での事前確認
ansible-playbook -i inventory/hosts.yml site.yml -e "target_ip=${EC2_PUBLIC_IP}" --check

# 本番適用（1回目：環境構築 / 2回目：changed=0 の冪等性確認）
ansible-playbook -i inventory/hosts.yml site.yml -e "target_ip=${EC2_PUBLIC_IP}"