# AWS event-driven, fully local

A complete **S3 → SQS → Lambda → DynamoDB** pipeline running on your local
with [Floci](https://github.com/floci-io/floci), the MIT local AWS emulator.
Everything runs in Docker — the host only needs Docker.

```
   Browser  ─PUT (presigned)─►  S3  ──notification──►  SQS  ──ESM──►  Lambda  ──put_item──►  DynamoDB
                                              ▲                              │
                                              └──────── status poll ─────────┘
```

## Quick start

```bash
./scripts/setup.sh
```

Open <http://localhost:8000> and drop a file.

To tear it all down:

```bash
./scripts/teardown.sh
```

## What `setup.sh` does

1. Builds the FastAPI image and starts the two containers (`floci` + `web`).
2. Waits for Floci to open `:4566`.
3. Runs `terraform apply` (in its own container) to provision the bucket,
   queue, table, IAM role, Lambda, and event source mapping.

Rerun it any time — every step is idempotent.

## Layout

```
.
├── docker-compose.yml      # floci + web
├── web/                    # FastAPI UI (Dockerfile + server + static)
├── lambda/handler.py       # SQS → DynamoDB; stdlib + boto3 only
├── terraform/              # the 9 resources that make the pipeline real
└── scripts/
    ├── setup.sh            # one-shot bring-up
    ├── teardown.sh         # one-shot tear-down
    └── tf.sh               # dockerized terraform wrapper
```