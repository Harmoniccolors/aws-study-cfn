# AWS Study Infrastructure (CloudFormation)

VPC、ALB、EC2（Amazon Linux 2023）、RDS（MySQL 8.0）で構成される3層Webアプリケーション基盤のCloudFormationテンプレートです。

## 前提条件 (Prerequisites)

スタックをデプロイする前に、対象リージョン（`ap-northeast-1`）で以下のリソースが作成済みである必要があります。

1. **EC2 キーペアの作成**
   - EC2コンソール ＞「キーペア」から事前に作成してください（例: `awsstudyv2`）。
   - **注意:** 存在しないキーペア名を指定すると、CloudFormationのスタック作成は `ROLLBACK`（失敗）します。

## パラメータ一覧

| パラメータ名 | デフォルト値 | 説明 |
| :--- | :--- | :--- |
| `KeyName` | *(必須選択)* | 事前作成したEC2キーペア名。コンソール上ではプルダウンから選択可能。 |
| `EC2InstanceType` | `t2.micro` | EC2のインスタンスタイプ（`t2.micro` / `t3.micro` / `t3.small`）。 |
| `DBMasterUsername` | `admin` | RDS MySQLのマスターユーザー名。 |
| `DBMasterUserPassword` | *(必須入力)* | RDS MySQLのマスターパスワード（8〜41文字）。 |

## 出力値 (Outputs)

デプロイ完了後、CloudFormationの「出力」タブから以下の値を取得できます。次課題のアプリケーション設定や動作確認に使用します。

- **`ALBEndpointURL`**: ブラウザからアプリへアクセスするためのURL（`http://<ALB-DNS>`）
- **`ALBDNSName`**: ALBのDNS名（Route 53のエイリアスレコード設定等に利用）
- **`RDSEndpointAddress`**: アプリからDBへ接続するためのホスト名
- **`RDSEndpointPort`**: DBの接続ポート番号（`3306`）
- **`EC2PublicIP`**: サーバー作業用のEC2パブリックIP

## デプロイ後の確認手順

1. **スタック完了の確認**: ステータスが `CREATE_COMPLETE` になることを確認（RDS構築のため約5〜10分かかります）。
2. **EC2へのログインとアプリ起動**: `EC2PublicIP` へ接続し、8080番ポートでWebアプリケーションを起動します。（※セキュリティグループで22番ポートを閉じているため、作業時は一時的に自分のグローバルIPのみ22番を許可するか、SSM Session Managerを利用してください）
3. **ヘルスチェック確認**: EC2ターゲットグループのステータスが `Healthy` に変わった後、`ALBEndpointURL` にアクセスして画面表示を確認します。
# AWS High-Availability 3-Tier Infrastructure (IaC & CI/CD)

手作業による環境構築の属人化・ヒューマンエラーを排除し、本番運用を見据えた高可用性・堅牢なセキュリティをコードで再現するAWSインフラ構築プロジェクトです。
前職の物流・製造現場で培った「作業の標準化・ボトルネック解消」の視点をインフラ構築へ応用し、**「誰がいつ実行しても100%同じ環境を数分で再現・破棄できる状態」を目指して設計・実装しました。**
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


### 使用技術・AWSサービス一覧
| カテゴリ | サービス / ツール | 用途 |
| :--- | :--- | :--- |
| **IaC / 自動化** | AWS CloudFormation / Terraform (v1.17.2) | インフラリソースのコード化・状態管理（S3バックエンド） |
| **CI/CD** | GitHub Actions | 静的解析（`cfn-lint` / `terraform validate`）およびデプロイ自動化 |
| **ネットワーク** | VPC, Subnet (Multi-AZ), IGW, NAT Gateway, Route 53 | 冗長化およびパブリック/プライベート層の通信分離 |
| **コンピューティング** | ALB, EC2 (Amazon Linux 2023 / Nginx) | 負荷分散およびWeb/APサーバー構築 |
| **データベース** | Amazon RDS (MySQL 8.0 / Multi-AZ) | データの永続化および自動フェイルオーバー構成 |
| **セキュリティ / 認証** | IAM, Security Group, ACM, SSM Session Manager | 最小権限管理、SSL/TLS終端、踏み台レスSSH接続 |
| **監視 / ログ・ストレージ** | Amazon S3, CloudWatch Alarms, Amazon SNS | ALBアクセスログ保管、リソース監視・障害通知 |
## 2. 設計意図・技術選定の理由（こだわったポイント）

単なるリソース作成ではなく、**「可用性」「セキュリティ」「運用保守性」**の3軸で設計判断を行っています。

### ① 可用性（High Availability）
* **マルチAZ 3層アーキテクチャの採用:**
  単一障害点（SPOF）を排除するため、2つのアベイラビリティゾーン（AZ）にまたがるVPC設計を採用。ALBによる負荷分散と、RDSのMulti-AZ配置により、片系AZ障害時でもサービス継続・自動フェイルオーバーが可能な構成としました。

### ② セキュリティ（Security）
* **踏み台サーバー（Bastion）とSSHポート開放の廃止:**
  パブリックからの不正アクセスリスクを極小化するため、EC2へのインターネットからのSSH（22番ポート）を完全に遮断。管理接続には **AWS Systems Manager (Session Manager)** を採用し、IAM権限とCloudTrailによる操作証跡管理を実現しました。
* **多層防御と最小権限の原則:**
  ALB・EC2・RDSのそれぞれに専用のSecurity Groupを割り当て、前段のSecurity Group IDのみをソースとして許可（多段参照）することで不要な通信を遮断。IAMロールも用途ごとに最小権限で設計しています。
* **通信の暗号化と証跡保管:**
  Route 53とACM（AWS Certificate Manager）を連携させ、ALBでのHTTPS（SSL/TLS）終端を実施。また、ALBのアクセスログは専用のS3バケットへ出力し、バケットポリシーで暗号化とアクセス制限を強制しています。

### ③ 運用保守性・IaC（Maintainability & IaC）
* **CloudFormation と Terraform の両実装による比較検証:**
  AWSネイティブなスタック管理（ロールバックの安全性）と、マルチクラウド対応・差分確認（`terraform plan`）の視認性の双方を実務レベルで習得するため、同一アーキテクチャを両ツールでコード化しました。
* **CI/CDパイプラインによる品質担保:**
  GitHub Actionsを導入し、プッシュ時に `cfn-lint` やフォーマットチェック・構文検証を自動実行。構文ミスによるデプロイ失敗を事前に防止する仕組みを構築しました。
* **プロアクティブな監視・通知:**
  CloudWatch AlarmsでCPU使用率やステータスチェック異常を検知し、Amazon SNS経由で即時メール通知が飛ぶ運用フローを整備しています。

---
## 3. ディレクトリ構成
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

```
## 4. トラブルシューティング・検証で得た知見

構築および破壊・再構築テストの中で直面した課題と解決プロセスです。

1. **依存関係によるスタック削除（ロールバック）エラーの解消**
   * **事象:** S3バケットにALBアクセスログが残っている状態や、Security Groupの循環参照により、`delete-stack` が失敗するケースが発生。
   * **対応:** リソース間の依存関係（`DependsOn`）の整理と、ログ出力先S3バケットのライフサイクル・削除ポリシーの設計を見直し、クリーンな構築〜破棄のサイクルを確立しました。
2. **プライベートサブネット内EC2からのパッケージ更新・SSM接続**
   * **事象:** プライベート配置したEC2から外部リポジトリ（dnf）やSSMエンドポイントへ通信できず、初期プロビジョニングがタイムアウト。
   * **対応:** ルートテーブルのルーティング設計（NAT Gateway経由のアウトバウンド経路、またはVPCエンドポイントの配置）とSecurity Groupのアウトバウンドルールを精査し解決しました。

---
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
## 5. 今後の改善予定（Next Steps）
* **Auto Scaling の導入:** トラフィック増減に応じたEC2インスタンスの自動スケールアウト・イン対応。
* **コンテナ化（ECS / Fargate）への移行検証:** サーバー管理コストのさらなる削減とデプロイ高速化に向けたアーキテクチャ発展。
