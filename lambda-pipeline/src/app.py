import json
import logging
import os
import time
import urllib.parse
import boto3
from botocore.exceptions import ClientError

# 構造化ロギング設定
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# クライアントの初期化（ウォームスタート時の再利用）
s3_client = boto3.client("s3")
dynamodb = boto3.resource("dynamodb")
table = dynamodb.Table(os.environ["IDEMPOTENCY_TABLE"])
TTL_SECONDS = int(os.environ.get("IDEMPOTENCY_TTL_SECONDS", "86400"))


def acquire_idempotency_lock(event_id: str, request_id: str) -> bool:
    """
    DynamoDBの条件付き書き込みで実行ロックを取得する。
    - 初回実行、または前回のロックがTTL期限切れの場合は書き込み成功 -> True
    - 既に処理中または完了済みの場合は ConditionalCheckFailedException -> False
    """
    now = int(time.time())
    expires_at = now + TTL_SECONDS

    try:
        table.put_item(
            Item={
                "event_id": event_id,
                "status": "IN_PROGRESS",
                "request_id": request_id,
                "updated_at": now,
                "expires_at": expires_at,
            },
            ConditionExpression="attribute_not_exists(event_id) OR expires_at < :now",
            ExpressionAttributeValues={":now": now},
        )
        return True
    except ClientError as e:
        if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return False
        raise


def mark_completed(event_id: str) -> None:
    """処理正常完了時にステータスを更新する"""
    table.update_item(
        Key={"event_id": event_id},
        UpdateExpression="SET #st = :completed, updated_at = :now",
        ExpressionAttributeNames={"#st": "status"},
        ExpressionAttributeValues={
            ":completed": "COMPLETED",
            ":now": int(time.time()),
        },
    )


def release_lock(event_id: str) -> None:
    """処理失敗時にロックを削除し、後続のAWS自動リトライが再実行できるようにする"""
    try:
        table.delete_item(Key={"event_id": event_id})
    except Exception as cleanup_err:
        logger.warning("Failed to release lock for %s: %s", event_id, cleanup_err)


def process_s3_object(bucket: str, key: str) -> None:
    """
    実際のビジネスロジック（S3オブジェクトの検証・加工など）
    ※ 意図的にエラー挙動（DLQ転送）をテストしたい場合は、ファイル名に 'force-error' を含める
    """
    if "force-error" in key:
        raise RuntimeError(f"Simulated processing failure for testing DLQ: {key}")

    response = s3_client.get_object(Bucket=bucket, Key=key)
    content_length = response["ContentLength"]
    content_type = response.get("ContentType", "unknown")

    logger.info(
        json.dumps({
            "message": "Successfully processed S3 object",
            "bucket": bucket,
            "key": key,
            "size_bytes": content_length,
            "content_type": content_type,
        })
    )


def lambda_handler(event, context):
    for record in event.get("Records", []):
        bucket = record["s3"]["bucket"]["name"]
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])
        etag = record["s3"]["object"].get("eTag", "no-etag")

        # バケット名 + キー + ファイル内容ハッシュ(eTag) で一意性を判定
        event_id = f"{bucket}/{key}#{etag}"

        if not acquire_idempotency_lock(event_id, context.aws_request_id):
            logger.info(
                json.dumps({
                    "message": "Duplicate or in-progress event skipped",
                    "event_id": event_id,
                    "request_id": context.aws_request_id,
                })
            )
            continue

        try:
            process_s3_object(bucket, key)
            mark_completed(event_id)
        except Exception as e:
            logger.error(
                json.dumps({
                    "message": "Error processing record, releasing lock for retry",
                    "event_id": event_id,
                    "error": str(e),
                })
            )
            release_lock(event_id)
            # 例外を再送出してLambdaを失敗させ、リトライ -> 上限超過後にDLQへ送る
            raise

    return {"statusCode": 200, "body": json.dumps({"status": "ok"})}