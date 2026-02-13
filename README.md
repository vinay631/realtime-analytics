# Real-Time Analytics Platform - Docker Infrastructure

Complete Docker Compose setup for learning real-time data engineering concepts.

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                         SERVICES                                │
├─────────────────────────────────────────────────────────────────┤
│  Kafka (9092)          │  Message broker for event streaming   │
│  Kafka UI (8080)       │  Visual Kafka management              │
│  Redis (6379)          │  Hot storage / caching                │
│  RedisInsight (5540)   │  Redis management UI                  │
│  TimescaleDB (5432)    │  Time-series database                 │
│  MinIO (9000/9001)     │  S3-compatible object storage         │
│  Grafana (3000)        │  Dashboards and visualization         │
└─────────────────────────────────────────────────────────────────┘
```

## Quick Start

### Prerequisites

- Docker Desktop (4.0+) or Docker Engine (20.10+)
- Docker Compose V2
- At least 8GB RAM allocated to Docker
- 10GB free disk space

### 1. Start the Infrastructure

```bash
# Clone/navigate to project directory
cd realtime-analytics

# Start all services
docker compose up -d

# Watch logs (optional)
docker compose logs -f
```

### 2. Verify Services are Running

```bash
# Check all containers are healthy
docker compose ps
```

Expected output:
```
NAME            STATUS                   PORTS
grafana         running (healthy)        0.0.0.0:3000->3000/tcp
kafka           running (healthy)        0.0.0.0:9092->9092/tcp
kafka-ui        running                  0.0.0.0:8080->8080/tcp
minio           running (healthy)        0.0.0.0:9000-9001->9000-9001/tcp
redis           running (healthy)        0.0.0.0:6379->6379/tcp
redis-insight   running                  0.0.0.0:5540->5540/tcp
timescaledb     running (healthy)        0.0.0.0:5432->5432/tcp
```

### 3. Access the UIs

| Service | URL | Credentials |
|---------|-----|-------------|
| **Grafana** | http://localhost:3000 | admin / admin123 |
| **Kafka UI** | http://localhost:8080 | - |
| **MinIO Console** | http://localhost:9001 | minioadmin / minioadmin123 |
| **RedisInsight** | http://localhost:5540 | - |

## Service Details

### Kafka

Message broker using KRaft mode (no Zookeeper required).

**Pre-created Topics:**
- `clicks` - Clickstream events (6 partitions)
- `sales` - Sales transactions (3 partitions)
- `inventory` - Inventory updates (3 partitions)
- `dlq` - Dead letter queue for failed processing
- `metrics-realtime` - Aggregated metrics output

**Connection:**
```python
# From host machine
bootstrap_servers = "localhost:9092"

# From other Docker containers
bootstrap_servers = "kafka:9094"
```

### TimescaleDB

PostgreSQL with TimescaleDB extension for time-series data.

**Pre-configured:**
- Hypertables for clicks, sales, inventory
- Continuous aggregates for hourly/daily rollups
- Retention policies (auto-delete old data)
- Compression policies

**Connection:**
```python
# From host machine
host = "localhost"
port = 5432
database = "analytics"
user = "analytics"
password = "analytics_password"

# Connection string
postgresql://analytics:analytics_password@localhost:5432/analytics
```

### Redis

In-memory cache for real-time metrics.

**Configuration:**
- Max memory: 512MB
- Eviction policy: allkeys-lru
- Persistence: AOF enabled

**Connection:**
```python
# From host machine
redis://localhost:6379

# From other Docker containers
redis://redis:6379
```

### MinIO

S3-compatible object storage for data lake.

**Pre-created Buckets:**
- `analytics-raw` - Raw event data (Parquet)
- `analytics-processed` - Processed/transformed data
- `analytics-curated` - Final aggregated data
- `checkpoints` - Stream processor checkpoints

**Connection:**
```python
import boto3

s3 = boto3.client(
    's3',
    endpoint_url='http://localhost:9000',
    aws_access_key_id='minioadmin',
    aws_secret_access_key='minioadmin123'
)
```

### Grafana

Pre-configured with:
- TimescaleDB datasource
- Redis datasource
- Real-time analytics dashboard

## Useful Commands

### Docker Compose

```bash
# Start all services
docker compose up -d

# Stop all services
docker compose down

# Stop and remove volumes (fresh start)
docker compose down -v

# View logs for specific service
docker compose logs -f kafka

# Restart a specific service
docker compose restart timescaledb

# Scale a service (if needed)
docker compose up -d --scale kafka=3
```

### Kafka

```bash
# List topics
docker exec kafka kafka-topics.sh --bootstrap-server localhost:9092 --list

# Describe a topic
docker exec kafka kafka-topics.sh --bootstrap-server localhost:9092 --describe --topic clicks

# Consume messages from topic
docker exec kafka kafka-console-consumer.sh --bootstrap-server localhost:9092 --topic clicks --from-beginning

# Produce test message
echo '{"test": "message"}' | docker exec -i kafka kafka-console-producer.sh --bootstrap-server localhost:9092 --topic clicks

# Check consumer group lag
docker exec kafka kafka-consumer-groups.sh --bootstrap-server localhost:9092 --describe --group my-consumer-group
```

### TimescaleDB

```bash
# Connect via psql
docker exec -it timescaledb psql -U analytics -d analytics

# Run SQL file
docker exec -i timescaledb psql -U analytics -d analytics < my_script.sql

# Backup database
docker exec timescaledb pg_dump -U analytics analytics > backup.sql
```

### Redis

```bash
# Connect via redis-cli
docker exec -it redis redis-cli

# Monitor all commands
docker exec -it redis redis-cli MONITOR

# Get memory stats
docker exec -it redis redis-cli INFO memory
```

### MinIO

```bash
# Using mc (MinIO Client) inside container
docker exec minio-init mc ls myminio/

# Copy file to bucket
docker exec minio-init mc cp /path/to/file myminio/analytics-raw/
```

## Python Dependencies

Install these packages to interact with the infrastructure:

```bash
pip install \
    confluent-kafka \
    aiokafka \
    redis \
    psycopg2-binary \
    asyncpg \
    sqlalchemy \
    boto3 \
    pyarrow \
    pandas \
    faker
```

Or use the requirements file:

```bash
pip install -r requirements.txt
```

## Troubleshooting

### Kafka won't start
```bash
# Check logs
docker compose logs kafka

# Common fix: remove old data
docker compose down -v
docker compose up -d
```

### TimescaleDB connection refused
```bash
# Wait for healthy status
docker compose ps timescaledb

# Check if initialization completed
docker compose logs timescaledb | grep "initialization completed"
```

### Port already in use
```bash
# Find process using port
lsof -i :9092

# Or change port in docker-compose.yml
ports:
  - "9093:9092"  # Use 9093 instead
```

### Out of memory
```bash
# Check Docker resource usage
docker stats

# Increase Docker memory in Docker Desktop settings
# Recommended: 8GB minimum
```

### Grafana datasource error
```bash
# Restart Grafana after TimescaleDB is healthy
docker compose restart grafana
```

## Resource Requirements

| Service | CPU | Memory | Disk |
|---------|-----|--------|------|
| Kafka | 1 core | 1GB | 2GB |
| TimescaleDB | 1 core | 1GB | 2GB |
| Redis | 0.5 core | 512MB | 100MB |
| MinIO | 0.5 core | 512MB | 2GB |
| Grafana | 0.5 core | 256MB | 100MB |
| **Total** | **~4 cores** | **~4GB** | **~7GB** |

## Next Steps

1. **Generate Test Data**: Create Python scripts to produce events to Kafka
2. **Build Stream Processor**: Use Bytewax or Flink to process events
3. **Implement Batch Jobs**: Use DuckDB/Spark for daily aggregations
4. **Create Custom Dashboards**: Add more Grafana panels

See the main project README for implementation guides.

## File Structure

```
realtime-analytics/
├── docker-compose.yml          # Main compose file
├── .env                        # Environment variables
├── README.md                   # This file
├── init-scripts/
│   └── timescaledb/
│       └── 01-init-schema.sql  # Database schema
└── grafana/
    ├── provisioning/
    │   ├── datasources/
    │   │   └── datasources.yml # Auto-configure datasources
    │   └── dashboards/
    │       └── dashboards.yml  # Dashboard provisioning
    └── dashboards/
        └── realtime-analytics.json  # Pre-built dashboard
```
