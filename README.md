# streamEra

A small video streaming platform.

## Overview

streamEra is a video streaming backend. It exposes a GraphQL API for uploading videos to S3-compatible storage via presigned URLs, processing them in the background, and fetching videos for playback together with categories, authentication, users, and watch history.

The project consists of two Spring Boot applications: the API (`src/`) and a worker (`worker/`) that transcodes uploaded MP4 files into HLS segments. They communicate through RabbitMQ. MinIO is used for local development, AWS S3 in production.

## Stack

- Java 25, Spring Boot 4
- PostgreSQL + Flyway
- GraphQL (Spring GraphQL)
- RabbitMQ
- S3 / MinIO
- JWT authentication

## Project layout

```text
src/                API service
worker/             Video processing worker
examples/           Sample video for manual testing
docker-compose.yml  Local infrastructure
```

## Getting started

Prerequisites: Java 25, Docker.

```bash
docker compose up -d
./mvnw spring-boot:run
```

Worker:

```bash
./mvnw -f worker/pom.xml spring-boot:run
```

## Configuration

| Variable | Default | Description |
| --- | --- | --- |
| `DB_URL` | `jdbc:postgresql://localhost:5454/streamera` | Database URL |
| `DB_USERNAME` | `postgres` | Database user |
| `DB_PASSWORD` | — | Database password |
| `JWT_SECRET` | dev secret | JWT signing secret |
| `AWS_REGION` | `eu-north-1` | S3 region |
| `AWS_S3_BUCKET` | `streamera-bucket` | S3 bucket |

Storage profiles: `minio` (local) and `aws`.

## API

GraphQL schema: [`src/main/resources/graphql/scheme.graphqls`](src/main/resources/graphql/scheme.graphqls)

TODO: link or describe the API, auth flow, and available operations.

## Testing

```bash
./mvnw test
```

## License

TODO
