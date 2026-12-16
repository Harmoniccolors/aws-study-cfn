# S3 Event-Driven Serverless Pipeline (arm64 Lambda / DynamoDB Idempotency / KMS SQS DLQ)

S3へのファイルアップロードをトリガーに、**arm64 (Graviton2) Lambda** でイベントを非同期処理するサーバーレスパイプラインの CloudFormation テンプレートおよび Python 実装です。  
実務運用を想定し、**最小権限の原則（Least Privilege）・通信および保存時の暗号化・冪等性（二重実行防止）・障害時の自動リトライと通知・コスト最適化**をすべて IaC（Infrastructure as Code）で統合構築しています。

---

## 1. アーキテクチャ概要

```mermaid
flowchart LR
    S3["Input S3 Bucket<br/>(prefix: input/ / TLS強制)"] -->|ObjectCreated:*| Lambda["Lambda Function<br/>(Python 3.12 / arm64)"]
    Lambda -->|条件付き書き込み / TTL| DDB["DynamoDB<br/>(冪等性管理テーブル)"]
    Lambda -->|構造化JSONログ| Logs["CloudWatch Logs<br/>(保持期間14日)"]
    Lambda -.->|リトライ上限超過時<br/>(OnFailure)| DLQ["SQS DLQ<br/>(KMS CMK暗号化 / TLS強制)"]
    KMS["AWS KMS<br/>(CMK / 自動ローテーション)"] --- DLQ
    DLQ -->|ApproximateNumberOfMessagesVisible > 0| Alarm["CloudWatch Alarm"]
    Alarm -->|Publish| SNS["SNS Topic<br/>(暗号化 / Email通知)"]
```

### ディレクトリ構成

```text
lambda-pipeline/
├── README.md        # 本ドキュメント（設計意図・デプロイ・検証記録）
├── template.yml     # 全リソースを統合したCloudFormationテンプレート
└── src/
    └── app.py       # 冪等性制御・構造化ロギング実装済みPythonハンドラー
```

---

## 2. 設計意図・技術選定のポイント

### セキュリティ・最小権限（Least Privilege）
* **リソースARN単位のIAMポリシー:** `LambdaExecutionRole` の権限は `logs:*` や `s3:*` のようなワイルドカードを避け、対象の LogGroup、入力バケットの `input/*` プレフィックス、冪等性テーブル、DLQ、KMSキーのARNのみに限定しています。
* **暗号化とTLS（HTTPS）の強制:**
  * S3バケット（AES256）およびSQS DLQ（KMSカスタマーマネージドキー・自動キーローテーション有効）で保存データを暗号化しています。
  * S3バケットポリシー・SQSキューポリシー双方に `aws:SecureTransport: false` を拒否するステートメントを配置し、平文通信を遮断しています。
  * S3パブリックアクセスブロック（4項目すべて）を有効化しています。

### 信頼性・冪等性（Idempotency）と障害ハンドリング
* **DynamoDBによる二重実行防止:** S3イベント通知は「少なくとも1回（At-Least-Once）」配信される仕様のため、`bucket/key#eTag` を一意キー（`event_id`）として DynamoDB の条件付き書き込み（`attribute_not_exists(event_id) OR expires_at < :now`）で実行ロックを取得します。
* **ステータス遷移とリトライの両立:** 処理開始時に `IN_PROGRESS` を記録し、正常完了時のみ `COMPLETED` へ更新して24時間（TTL）重複をブロックします。処理途中で例外が発生した場合はロックを削除（`delete_item`）して例外を再送出することで、AWSの非同期自動リトライ（最大2回）を阻害しません。
* **S3無限ループ防止:** イベント通知のフィルターを `prefix: input/` に限定し、将来的に同一バケットへ処理結果を出力する構成へ拡張しても再帰トリガーが起きない設計としています。
* **KMS暗号化DLQ ＋ CloudWatch Alarm 通知:** 自動リトライ上限を超過した失敗イベントは `EventInvokeConfig` の `OnFailure` 経由で SQS DLQ へ退避し、メッセージ数が 1 件以上になった時点で CloudWatch Alarm が発火して暗号化 SNS トピック経由でメール通知します。

### コスト効率（Cost Optimization）
* **arm64（Graviton2）アーキテクチャ採用:** x86_64 と比較して同等の処理性能をより低い実行単価で実現しています。
* **サーバーレス・オンデマンド課金:** DynamoDB に `PAY_PER_REQUEST` を採用し、アイドル時の固定費をゼロに抑えています。
* **ログ保持期間とTTLの自動管理:** CloudWatch Logs の保持期間を 14 日に設定し、DynamoDB の冪等性レコードも TTL（24時間）で自動削除されるため、ストレージコストの肥大化を防ぎます。

---

## 3. デプロイ手順

### 前提条件
* AWS CLI v2 が設定済みであること（IAM Identity Center 等の一時認証情報を推奨）
* パッケージング用のアーティファクト S3 バケットが存在すること

### 1. パッケージング（`./src` のZIP化とS3アップロード）
`template.yml` 内の `Code: ./src` を S3 参照形式へ変換します。

```bash
cd lambda-pipeline

aws cloudformation package \
  --template-file template.yml \
  --s3-bucket <アーティファクト用S3バケット名> \
  --s3-prefix lambda-pipeline \
  --output-template-file packaged-template.yml
```

### 2. スタックのデプロイ
```bash
aws cloudformation deploy \
  --template-file packaged-template.yml \
  --stack-name prod-s3-pipeline \
  --parameter-overrides ProjectName=prod-s3-pipeline-v2 AlertEmail=<通知先メールアドレス> \
  --capabilities CAPABILITY_NAMED_IAM
```

デプロイ完了後、指定したメールアドレス宛に届く **AWS Notification - Subscription Confirmation** メール内の `Confirm subscription` リンクをクリックして通知を有効化します。

---

## 4. 検証結果

デプロイ後、以下の全シナリオについて実機（AWS `ap-northeast-1`）で結合テストを実施し、期待通りの挙動を確認しました。

| テスト項目 | 実施内容 | 確認された挙動・結果 |
| :--- | :--- | :--- |
| **正常系（S3トリガー）** | `input/sample.txt` をアップロード | Lambda が起動し、CloudWatch Logs に構造化JSON（`Successfully processed S3 object`）を出力。DynamoDB に `status: COMPLETED` が記録された。 |
| **冪等性（二重実行防止）** | 同一内容（同一eTag）の `sample.txt` を再アップロード | DynamoDB の条件付き書き込みでロック重複を検知し、`Duplicate or in-progress event skipped` を出力して本処理を安全にスキップ。 |
| **異常系（自動リトライ）** | テスト用フックを含む `input/force-error.txt` をアップロード | 失敗時に DynamoDB ロックを自動解除（`releasing lock for retry`）し、初回＋リトライ2回（計3回）の実行を確認。 |
| **DLQ退避・復号・通知** | リトライ上限超過後（約3〜4分後）のSQSとAlarmを確認 | `ApproximateNumberOfMessages: "1"` を確認。`receive-message` でKMS復号されたエラー詳細JSONを取得し、CloudWatch Alarm の `ALARM` 遷移とSNSメール通知を確認。 |

### 検証を通じて得られた実務知見（トラブルシューティング記録）
1. **`package` 省略による `AWS::EarlyValidation::PropertyValidation`:**
   `Code: ./src` を含むテンプレートを直接 `aws cloudformation deploy` に渡すと、CloudFormation の早期バリデーションでプロパティ型エラーとなる。必ず `aws cloudformation package` で S3 アーティファクト参照へ変換したテンプレートをデプロイする必要がある。
2. **アカウントの同時実行数上限と `ReservedConcurrentExecutions`:**
   検証用アカウント（同時実行上限10）において関数単体に `ReservedConcurrentExecutions: 10` を指定すると、アカウントの未予約枠の最低保証値（10）を下回るため `CREATE_FAILED` となる。アカウント上限に応じた設定判断が必要であることを確認し、検証環境向けにテンプレートを調整した。

---

## 5. クリーンアップ手順（課金防止）

検証終了後、KMSキー等の継続課金を防ぐため、S3バケットを空にしてからスタックを削除します。

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET="prod-s3-pipeline-v2-input-${ACCOUNT_ID}"

aws s3 rm "s3://${BUCKET}" --recursive
aws cloudformation delete-stack --stack-name prod-s3-pipeline
aws cloudformation wait stack-delete-complete --stack-name prod-s3-pipeline
```
