import os
import json
import logging
import urllib.request
import urllib.error
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

logger = logging.getLogger()
logger.setLevel(logging.INFO)

s3 = boto3.client("s3")

def fetch_from_github(url: str) -> bytes:
    headers = {"User-Agent": "aws-lambda-github-to-s3"}
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read()


def object_exists(bucket: str, key: str) -> bool:
    try:
        s3.head_object(Bucket=bucket, Key=key)
        return True
    except ClientError as e:
        if e.response["Error"]["Code"] in ("404", "NoSuchKey", "NotFound"):
            return False
        raise


def lambda_handler(event, context):
    '''
    Sample input JSON payload
    {
        "GITHUB_FILE" : "default_rules.csv",        # Required: File to be pulled form Github repo
        "S3_BUCKET"   : "demo-pipeline-aws-02",     # Required: S3 bucket
        "S3_KEY"      : "attendance/raw/"           # Required: S3 folder
    }

    Output:
        s3://<S3_BUCKET>/attendance/raw/dt=YYYY-MM-DD/<GITHUB_FILE>
    If that object already exists, it is first copied to:
        s3://<S3_BUCKET>/attendance/raw/archive/dt=YYYY-MM-DD/<GITHUB_FILE>
    '''
    GITHUB_FILE = event.get("GITHUB_FILE")
    S3_BUCKET = event.get("S3_BUCKET")
    S3_KEY = event.get("S3_KEY")
    print(f'GitHub: {GITHUB_FILE}')
    print(f'S3_Bucket: {S3_BUCKET}')
    print(f'S3_KEY: {S3_KEY}')

    # Current date (UTC) used for the dt= partition
    dt = datetime.now(timezone.utc).strftime("%Y-%m-%d")

    S3_FOLDER = S3_KEY if S3_KEY.endswith("/") else S3_KEY + "/"
    S3_KEY = f"{S3_FOLDER}dt={dt}/{GITHUB_FILE}"
    S3_ARCHIVE_KEY = f"{S3_FOLDER}archive/dt={dt}/{GITHUB_FILE}"

    GITHUB_URL = "https://raw.githubusercontent.com/krohit-bkk/attendance_system/main/data_generator/output/" + GITHUB_FILE
    logger.info("Fetching %s", GITHUB_URL)

    try:
        content = fetch_from_github(GITHUB_URL)
    except urllib.error.HTTPError as e:
        logger.error("GitHub returned HTTP %s: %s", e.code, e.reason)
        raise
    except urllib.error.URLError as e:
        logger.error("Could not reach GitHub: %s", e.reason)
        raise

    # If the object already exists, archive it before overwriting
    archived_to = None
    if object_exists(S3_BUCKET, S3_KEY):
        logger.info("Existing object found. Archiving to s3://%s/%s", S3_BUCKET, S3_ARCHIVE_KEY)
        s3.copy_object(
            Bucket=S3_BUCKET,
            Key=S3_ARCHIVE_KEY,
            CopySource={"Bucket": S3_BUCKET, "Key": S3_KEY},
        )
        archived_to = f"s3://{S3_BUCKET}/{S3_ARCHIVE_KEY}"

    logger.info("Downloaded %d bytes. Uploading to s3://%s/%s", len(content), S3_BUCKET, S3_KEY)

    s3.put_object(
        Bucket=S3_BUCKET,
        Key=S3_KEY,
        Body=content,
        ContentType="text/csv",
    )

    return {
        "statusCode": 200,
        "body": json.dumps({
            "message": "File uploaded successfully",
            "source": GITHUB_URL,
            "destination": f"s3://{S3_BUCKET}/{S3_KEY}",
            "archived_previous_to": archived_to,
            "size_bytes": len(content),
        }),
    }