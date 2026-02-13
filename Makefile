# =============================================================================
# Real-Time Analytics Platform - Makefile
# =============================================================================

.PHONY: help up down restart logs status clean ps kafka-topics kafka-consume \
        db-connect db-shell redis-cli minio-ls test

# Default target
help:
	@echo "Real-Time Analytics Platform - Available Commands"
	@echo ""
	@echo "Infrastructure:"
	@echo "  make up           - Start all services"
	@echo "  make down         - Stop all services"
	@echo "  make restart      - Restart all services"
	@echo "  make clean        - Stop services and remove volumes"
	@echo "  make status       - Show service status"
	@echo "  make logs         - Tail logs for all services"
	@echo "  make logs-kafka   - Tail Kafka logs"
	@echo "  make logs-db      - Tail TimescaleDB logs"
	@echo ""
	@echo "Kafka:"
	@echo "  make kafka-topics - List all Kafka topics"
	@echo "  make kafka-clicks - Consume from clicks topic"
	@echo "  make kafka-sales  - Consume from sales topic"
	@echo ""
	@echo "Database:"
	@echo "  make db-connect   - Connect to TimescaleDB via psql"
	@echo "  make db-tables    - List all tables"
	@echo ""
	@echo "Redis:"
	@echo "  make redis-cli    - Open Redis CLI"
	@echo "  make redis-info   - Show Redis info"
	@echo ""
	@echo "MinIO:"
	@echo "  make minio-ls     - List all buckets"
	@echo ""
	@echo "Development:"
	@echo "  make install      - Install Python dependencies"
	@echo "  make test         - Run tests"

# =============================================================================
# Infrastructure Commands
# =============================================================================

up:
	docker compose up -d
	@echo "Waiting for services to be healthy..."
	@sleep 10
	@docker compose ps

down:
	docker compose down

restart:
	docker compose restart

clean:
	docker compose down -v
	@echo "All containers stopped and volumes removed"

status:
	docker compose ps

ps: status

logs:
	docker compose logs -f

logs-kafka:
	docker compose logs -f kafka

logs-db:
	docker compose logs -f timescaledb

logs-grafana:
	docker compose logs -f grafana

# =============================================================================
# Kafka Commands
# =============================================================================

kafka-topics:
	docker exec kafka kafka-topics.sh --bootstrap-server localhost:9092 --list

kafka-describe:
	@read -p "Topic name: " topic; \
	docker exec kafka kafka-topics.sh --bootstrap-server localhost:9092 --describe --topic $$topic

kafka-clicks:
	docker exec kafka kafka-console-consumer.sh --bootstrap-server localhost:9092 --topic clicks --from-beginning

kafka-sales:
	docker exec kafka kafka-console-consumer.sh --bootstrap-server localhost:9092 --topic sales --from-beginning

kafka-inventory:
	docker exec kafka kafka-console-consumer.sh --bootstrap-server localhost:9092 --topic inventory --from-beginning

kafka-metrics:
	docker exec kafka kafka-console-consumer.sh --bootstrap-server localhost:9092 --topic metrics-realtime --from-beginning

# =============================================================================
# Database Commands
# =============================================================================

db-connect:
	docker exec -it timescaledb psql -U analytics -d analytics

db-tables:
	docker exec timescaledb psql -U analytics -d analytics -c "\dt"

db-hypertables:
	docker exec timescaledb psql -U analytics -d analytics -c "SELECT hypertable_name, num_chunks FROM timescaledb_information.hypertables;"

db-chunks:
	docker exec timescaledb psql -U analytics -d analytics -c "SELECT hypertable_name, chunk_name, range_start, range_end FROM timescaledb_information.chunks ORDER BY range_start DESC LIMIT 20;"

# =============================================================================
# Redis Commands
# =============================================================================

redis-cli:
	docker exec -it redis redis-cli

redis-info:
	docker exec redis redis-cli INFO

redis-monitor:
	docker exec -it redis redis-cli MONITOR

redis-keys:
	docker exec redis redis-cli KEYS '*'

# =============================================================================
# MinIO Commands
# =============================================================================

minio-ls:
	docker exec minio-init mc ls myminio/

minio-raw:
	docker exec minio-init mc ls myminio/analytics-raw/

minio-processed:
	docker exec minio-init mc ls myminio/analytics-processed/

# =============================================================================
# Development Commands
# =============================================================================

install:
	pip install -r requirements.txt

install-dev:
	pip install -r requirements.txt
	pip install black isort mypy ruff

test:
	pytest tests/ -v

format:
	black src/ tests/
	isort src/ tests/

lint:
	ruff check src/ tests/
	mypy src/

# =============================================================================
# Quick Health Check
# =============================================================================

health:
	@echo "Checking service health..."
	@echo ""
	@echo "Kafka:"
	@docker exec kafka kafka-topics.sh --bootstrap-server localhost:9092 --list > /dev/null 2>&1 && echo "  ✓ Kafka is healthy" || echo "  ✗ Kafka is not responding"
	@echo ""
	@echo "TimescaleDB:"
	@docker exec timescaledb pg_isready -U analytics > /dev/null 2>&1 && echo "  ✓ TimescaleDB is healthy" || echo "  ✗ TimescaleDB is not responding"
	@echo ""
	@echo "Redis:"
	@docker exec redis redis-cli ping > /dev/null 2>&1 && echo "  ✓ Redis is healthy" || echo "  ✗ Redis is not responding"
	@echo ""
	@echo "MinIO:"
	@curl -s http://localhost:9000/minio/health/live > /dev/null 2>&1 && echo "  ✓ MinIO is healthy" || echo "  ✗ MinIO is not responding"
	@echo ""
	@echo "Grafana:"
	@curl -s http://localhost:3000/api/health > /dev/null 2>&1 && echo "  ✓ Grafana is healthy" || echo "  ✗ Grafana is not responding"
