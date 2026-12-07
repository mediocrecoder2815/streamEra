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

## Demo

[![streamEra demo](https://img.youtube.com/vi/tTKLj584QJ4/hqdefault.jpg)](https://youtu.be/tTKLj584QJ4)

Short walkthrough: uploading a video, background HLS processing, and playback. The video is unlisted on YouTube.

## Getting started

Prerequisites: Java 25, Docker, and `ffmpeg` on the worker's `PATH`.

Start the shared infrastructure (PostgreSQL and RabbitMQ):

```bash
docker compose up -d db RabbitMQ
```

### Storage option A: local MinIO

Start MinIO and create the bucket:

```bash
docker compose up -d minio minio-init
```

Then run the API and worker in separate terminals:

```bash
SPRING_PROFILES_ACTIVE=minio ./mvnw spring-boot:run
```

```bash
SPRING_PROFILES_ACTIVE=minio ./mvnw -f worker/pom.xml spring-boot:run
```

### Storage option B: AWS S3

The S3 client uses the AWS SDK default credential chain, so a credential manager, a named profile, environment variables, or an instance role all work. Both processes must see the same credentials, bucket, and region.

Using a profile:

```bash
export AWS_PROFILE=my-profile
export AWS_REGION=eu-north-1
export AWS_S3_BUCKET=streamera-bucket
```

Or export credentials directly:

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export AWS_SESSION_TOKEN=...          # only for temporary credentials
export AWS_REGION=eu-north-1
export AWS_S3_BUCKET=streamera-bucket
```

If the profile uses SSO, log in first:

```bash
aws sso login --profile my-profile
```

The bucket must already exist and be configured for browser uploads and public playback:

- CORS on the bucket for `PUT`, `GET`, and `HEAD` from `http://localhost:8080`, with `ETag` exposed.
- Public `GetObject` access under `hls/*` only; keep `raw/*` private.
- A public access block that does not reject the bucket policy.

Run the API and worker in separate terminals with the same environment:

```bash
SPRING_PROFILES_ACTIVE=aws ./mvnw spring-boot:run
```

```bash
SPRING_PROFILES_ACTIVE=aws ./mvnw -f worker/pom.xml spring-boot:run
```

<details>
<summary>Example AWS bucket setup</summary>

Create the bucket if needed:

```bash
aws s3 mb s3://streamera-bucket --region eu-north-1
```

Save as `cors.json`:

```json
[
  {
    "AllowedOrigins": ["http://localhost:8080"],
    "AllowedMethods": ["PUT", "GET", "HEAD"],
    "AllowedHeaders": ["*"],
    "ExposeHeaders": ["ETag"],
    "MaxAgeSeconds": 3000
  }
]
```

Save as `hls-policy.json`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "PublicHlsRead",
      "Effect": "Allow",
      "Principal": "*",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::streamera-bucket/hls/*"
    }
  ]
}
```

Allow a public bucket policy, then apply the CORS rules and policy:

```bash
aws s3api put-public-access-block \
  --bucket streamera-bucket \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=false,RestrictPublicBuckets=false

aws s3api put-bucket-cors --bucket streamera-bucket --cors-configuration file://cors.json
aws s3api put-bucket-policy --bucket streamera-bucket --policy file://hls-policy.json
```

Replace `streamera-bucket` in the commands and in the policy's `Resource` if you use a different bucket name. If the policy is still rejected, check the account-level Block Public Access setting as well.

</details>

In both setups, keep the worker running while uploading; a video stays `PENDING` until the worker finishes processing it.

Open `http://localhost:8080` after both processes are up. The API serves the UI, GraphQL, and GraphiQL.

## How it works

1. The browser asks the API for an upload ticket (`add_video`).
2. The API creates a `PENDING` video and returns a short-lived presigned `PUT` URL.
3. The browser uploads the MP4 directly to the `raw/` prefix in storage.
4. The browser calls `confirm`; the API checks the stored object and publishes an `upload` event.
5. The worker consumes the event, transcodes the file to HLS, uploads it under `hls/`, and publishes `processed` or `failed`.
6. The API updates the video status and URL; the browser polls until the video is ready to play.

## Project layout

```text
src/                API service
worker/             Video processing worker
examples/           Sample video for manual testing
docker-compose.yml  Local infrastructure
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
| `AWS_PROFILE` | — | Named profile for the SDK default credential chain |
| `AWS_ACCESS_KEY_ID` | — | Explicit access key (alternative to a profile) |
| `AWS_SECRET_ACCESS_KEY` | — | Explicit secret key (alternative to a profile) |
| `AWS_SESSION_TOKEN` | — | Session token for temporary credentials |

Storage profiles: `minio` (local) and `aws`.

## API

The API is a single GraphQL endpoint at `POST /graphql`, with GraphiQL enabled at `/graphiql` for interactive exploration. The schema is the source of truth: [`src/main/resources/graphql/scheme.graphqls`](src/main/resources/graphql/scheme.graphqls).

Authentication uses a JWT bearer token. `register` and `login` return the token; operations that act on the current user read it from the `Authorization: Bearer <token>` header.

### Queries

| Operation | Arguments | Returns | Description |
| --- | --- | --- | --- |
| `users` | — | `[User!]!` | List users |
| `user` | `userId: ID!` | `User` | Find a user by ID |
| `videos` | — | `[VideoAll!]!` | Catalog of visible videos |
| `video_byId` | `videoId: Long!` | `Video!` | Find a video by ID |
| `video_byName` | `name: String` | `Video` | Find a video by name |
| `video_status` | `videoId: Long!` | `String` | Processing status, used for polling |
| `categories` | — | `[Category!]!` | List categories |
| `watchHistory` | — | `[WatchHistory]` | Current user's watch history |
| `watchHistoryByVideo` | `videoId: Long!` | `WatchHistory` | Current user's history for one video |

### Mutations

| Operation | Arguments | Returns | Description |
| --- | --- | --- | --- |
| `register` | `requestDto: AuthInput!` | `AuthResponse!` | Create an account and return a token |
| `login` | `requestDto: AuthInput!` | `AuthResponse!` | Authenticate and return a token |
| `updateUser` | `user: UserUpdate!` | `User` | Update the current user |
| `deleteUser` | `userId: ID!` | `String` | Delete a user |
| `add_video` | `video: VideoInput` | `UploadTicket!` | Create a `PENDING` video and return a presigned upload ticket |
| `update_video` | `video: VideoUpdateInput` | `Video` | Update video metadata, URL, or status |
| `delete_video` | `videoId: Long` | `String` | Mark a video as `DELETED` |
| `confirm` | `videoId: Long` | `String` | Verify an upload and queue it for processing |
| `update_watch_historyProgress` | `updateInput: WatchHistoryProgressInput` | `WatchHistory` | Update playback position |
| `create_watch_history` | `watchHistoryInput: WatchHistoryCreateInput` | `WatchHistory` | Create a watch-history entry |

## Testing

```bash
./mvnw test
```

## Why these choices

**Presigned uploads.** Videos are large, and streaming them through the API would tie up request threads and bandwidth. The API only signs a short-lived URL; the browser talks to storage directly. The API verifies the object exists and has the expected type and size before processing starts.

**A separate worker.** Transcoding is CPU- and memory-bound and can take minutes. Keeping it out of the API means slow jobs do not consume web request threads, and the worker can be restarted or scaled independently.

**RabbitMQ.** The API and worker should not share a call stack. Events let the API return immediately while the worker runs at its own pace. The queue is durable, and publishers wait for a broker confirmation instead of assuming the message was accepted.

**HLS instead of serving the raw MP4.** HLS splits the video into short segments with a playlist, which is the standard way browsers stream longer media and is friendlier to CDNs and range-based delivery. The current pipeline produces a single variant; adaptive bitrate is a later step.

**S3-compatible storage.** The same code runs against MinIO locally and AWS S3 in production; only the endpoint, credentials, and path-style setting change. Browser uploads and playback depend on the bucket's CORS rules and, for the public HLS output, a read policy.

**PostgreSQL and Flyway.** Video metadata, users, and watch history are the source of truth; the object bytes stay in storage. Flyway keeps schema changes versioned and repeatable.

**GraphQL.** One schema covers authentication, the catalog, uploads, and watch history, and the frontend requests only the fields it needs. The tradeoff is that caching and query complexity are harder than with REST, but for this single client it keeps the API surface small.

**An explicit status state machine.** `PENDING → PROCESSING → OK / ERROR → DELETED` makes invalid transitions fail loudly, so a video cannot be treated as playable before processing has finished.
