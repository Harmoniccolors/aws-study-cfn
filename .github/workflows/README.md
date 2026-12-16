# GitHub Actions Workflows

このリポジトリのCI/CDワークフロー一覧です。

## ワークフロー一覧

| ファイル名 | 役割 | 実行タイミング |
| --- | --- | --- |
| `cfn-lint.yml` | CloudFormationの構文・仕様チェック | `main` への push / PR（YAML変更時） |
| `checkov.yml` | CloudFormationのセキュリティ静的解析 | `main` への push / PR（YAML変更時） |
| `terraform-cd.yaml` | Terraformの Plan（PR時） / Apply（mainマージ時） | Terraform関連の変更時 |

## 設計ポリシー・補足

- **最小権限の原則:** `cfn-lint.yml` および `checkov.yml` は `permissions: contents: read` に制限しています。
- **対象外ファイル:** `cfn-lint.yml` では `.github/**`、`ansible/**`、`**/packaged-template.yml` を検査対象から除外しています。
- **エラーと警告の扱い:**
  - `cfn-lint.yml`: エラー（`E`）のみ失敗扱いとし、警告（`W`）はログ出力に留めています（`--non-zero-exit-code error`）。
  - `checkov.yml`: 段階的な改善のため `soft_fail: true` を設定しています。指摘をすべて解消した段階で `false` へ切り替える予定です。