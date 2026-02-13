-- =============================================================================
-- TimescaleDB Initialization Script
-- Real-Time Analytics Platform
-- =============================================================================

-- Enable TimescaleDB extension
CREATE EXTENSION IF NOT EXISTS timescaledb;

-- =============================================================================
-- RAW EVENT TABLES (for recent data queries)
-- =============================================================================

-- Clickstream events
CREATE TABLE IF NOT EXISTS clicks (
    time            TIMESTAMPTZ NOT NULL,
    event_id        UUID NOT NULL,
    user_id         VARCHAR(50),
    session_id      VARCHAR(50) NOT NULL,
    event_type      VARCHAR(30) NOT NULL,  -- page_view, add_to_cart, checkout_start, etc.
    product_id      VARCHAR(50),
    category        VARCHAR(100),
    page_url        TEXT,
    referrer        TEXT,
    device_type     VARCHAR(20),           -- mobile, desktop, tablet
    browser         VARCHAR(50),
    country         VARCHAR(50),
    city            VARCHAR(100),
    properties      JSONB                   -- flexible additional properties
);

-- Convert to hypertable (time-series optimized)
SELECT create_hypertable('clicks', 'time', 
    chunk_time_interval => INTERVAL '1 hour',
    if_not_exists => TRUE
);

-- Sales events
CREATE TABLE IF NOT EXISTS sales (
    time            TIMESTAMPTZ NOT NULL,
    order_id        VARCHAR(50) NOT NULL,
    user_id         VARCHAR(50),
    session_id      VARCHAR(50),
    product_id      VARCHAR(50) NOT NULL,
    product_name    VARCHAR(255),
    category        VARCHAR(100),
    quantity        INTEGER NOT NULL,
    unit_price      DECIMAL(10, 2) NOT NULL,
    total_amount    DECIMAL(10, 2) NOT NULL,
    currency        VARCHAR(3) DEFAULT 'USD',
    payment_method  VARCHAR(30),
    country         VARCHAR(50),
    properties      JSONB
);

SELECT create_hypertable('sales', 'time',
    chunk_time_interval => INTERVAL '1 day',
    if_not_exists => TRUE
);

-- Inventory events
CREATE TABLE IF NOT EXISTS inventory (
    time            TIMESTAMPTZ NOT NULL,
    event_id        UUID NOT NULL,
    product_id      VARCHAR(50) NOT NULL,
    warehouse_id    VARCHAR(50) NOT NULL,
    quantity_change INTEGER NOT NULL,       -- positive for restock, negative for sale
    quantity_after  INTEGER NOT NULL,
    reason          VARCHAR(30) NOT NULL,   -- sale, restock, return, adjustment
    properties      JSONB
);

SELECT create_hypertable('inventory', 'time',
    chunk_time_interval => INTERVAL '1 day',
    if_not_exists => TRUE
);

-- =============================================================================
-- AGGREGATED METRICS TABLES
-- =============================================================================

-- Real-time metrics (updated by stream processor)
CREATE TABLE IF NOT EXISTS metrics_realtime (
    time            TIMESTAMPTZ NOT NULL,
    metric_name     VARCHAR(100) NOT NULL,
    dimensions      JSONB,                  -- {device: 'mobile', country: 'US'}
    value_count     BIGINT DEFAULT 0,
    value_sum       DECIMAL(15, 2) DEFAULT 0,
    value_min       DECIMAL(15, 2),
    value_max       DECIMAL(15, 2),
    value_avg       DECIMAL(15, 2),
    unique_users    BIGINT DEFAULT 0,       -- HyperLogLog approximation stored
    PRIMARY KEY (time, metric_name, dimensions)
);

SELECT create_hypertable('metrics_realtime', 'time',
    chunk_time_interval => INTERVAL '1 hour',
    if_not_exists => TRUE
);

-- Hourly aggregates (populated by batch or continuous aggregates)
CREATE TABLE IF NOT EXISTS metrics_hourly (
    time            TIMESTAMPTZ NOT NULL,
    metric_name     VARCHAR(100) NOT NULL,
    dimensions      JSONB,
    value_count     BIGINT DEFAULT 0,
    value_sum       DECIMAL(15, 2) DEFAULT 0,
    value_min       DECIMAL(15, 2),
    value_max       DECIMAL(15, 2),
    value_avg       DECIMAL(15, 2),
    unique_users    BIGINT DEFAULT 0,
    PRIMARY KEY (time, metric_name, dimensions)
);

SELECT create_hypertable('metrics_hourly', 'time',
    chunk_time_interval => INTERVAL '1 day',
    if_not_exists => TRUE
);

-- Daily aggregates
CREATE TABLE IF NOT EXISTS metrics_daily (
    time            DATE NOT NULL,
    metric_name     VARCHAR(100) NOT NULL,
    dimensions      JSONB,
    value_count     BIGINT DEFAULT 0,
    value_sum       DECIMAL(15, 2) DEFAULT 0,
    value_min       DECIMAL(15, 2),
    value_max       DECIMAL(15, 2),
    value_avg       DECIMAL(15, 2),
    unique_users    BIGINT DEFAULT 0,
    PRIMARY KEY (time, metric_name, dimensions)
);

-- =============================================================================
-- CONTINUOUS AGGREGATES (Materialized Views)
-- =============================================================================

-- Hourly click aggregates
CREATE MATERIALIZED VIEW IF NOT EXISTS clicks_hourly
WITH (timescaledb.continuous) AS
SELECT
    time_bucket('1 hour', time) AS bucket,
    event_type,
    device_type,
    country,
    COUNT(*) AS event_count,
    COUNT(DISTINCT user_id) AS unique_users,
    COUNT(DISTINCT session_id) AS unique_sessions
FROM clicks
GROUP BY bucket, event_type, device_type, country
WITH NO DATA;

-- Refresh policy: refresh every 30 minutes for data older than 1 hour
SELECT add_continuous_aggregate_policy('clicks_hourly',
    start_offset => INTERVAL '3 hours',
    end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '30 minutes',
    if_not_exists => TRUE
);

-- Hourly sales aggregates
CREATE MATERIALIZED VIEW IF NOT EXISTS sales_hourly
WITH (timescaledb.continuous) AS
SELECT
    time_bucket('1 hour', time) AS bucket,
    category,
    country,
    payment_method,
    COUNT(*) AS order_count,
    COUNT(DISTINCT order_id) AS unique_orders,
    COUNT(DISTINCT user_id) AS unique_buyers,
    SUM(quantity) AS items_sold,
    SUM(total_amount) AS revenue,
    AVG(total_amount) AS avg_order_value
FROM sales
GROUP BY bucket, category, country, payment_method
WITH NO DATA;

SELECT add_continuous_aggregate_policy('sales_hourly',
    start_offset => INTERVAL '3 hours',
    end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '30 minutes',
    if_not_exists => TRUE
);

-- Daily sales summary
CREATE MATERIALIZED VIEW IF NOT EXISTS sales_daily
WITH (timescaledb.continuous) AS
SELECT
    time_bucket('1 day', time) AS bucket,
    category,
    country,
    COUNT(DISTINCT order_id) AS unique_orders,
    COUNT(DISTINCT user_id) AS unique_buyers,
    SUM(quantity) AS items_sold,
    SUM(total_amount) AS revenue,
    AVG(total_amount) AS avg_order_value,
    MIN(total_amount) AS min_order_value,
    MAX(total_amount) AS max_order_value
FROM sales
GROUP BY bucket, category, country
WITH NO DATA;

SELECT add_continuous_aggregate_policy('sales_daily',
    start_offset => INTERVAL '3 days',
    end_offset => INTERVAL '1 day',
    schedule_interval => INTERVAL '1 hour',
    if_not_exists => TRUE
);

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Clicks indexes
CREATE INDEX IF NOT EXISTS idx_clicks_user_id ON clicks (user_id, time DESC);
CREATE INDEX IF NOT EXISTS idx_clicks_session_id ON clicks (session_id, time DESC);
CREATE INDEX IF NOT EXISTS idx_clicks_event_type ON clicks (event_type, time DESC);
CREATE INDEX IF NOT EXISTS idx_clicks_product_id ON clicks (product_id, time DESC) WHERE product_id IS NOT NULL;

-- Sales indexes
CREATE INDEX IF NOT EXISTS idx_sales_user_id ON sales (user_id, time DESC);
CREATE INDEX IF NOT EXISTS idx_sales_order_id ON sales (order_id, time DESC);
CREATE INDEX IF NOT EXISTS idx_sales_product_id ON sales (product_id, time DESC);
CREATE INDEX IF NOT EXISTS idx_sales_category ON sales (category, time DESC);

-- Inventory indexes
CREATE INDEX IF NOT EXISTS idx_inventory_product_id ON inventory (product_id, time DESC);
CREATE INDEX IF NOT EXISTS idx_inventory_warehouse_id ON inventory (warehouse_id, time DESC);

-- Metrics indexes
CREATE INDEX IF NOT EXISTS idx_metrics_realtime_name ON metrics_realtime (metric_name, time DESC);
CREATE INDEX IF NOT EXISTS idx_metrics_hourly_name ON metrics_hourly (metric_name, time DESC);
CREATE INDEX IF NOT EXISTS idx_metrics_daily_name ON metrics_daily (metric_name, time DESC);

-- =============================================================================
-- DATA RETENTION POLICIES
-- =============================================================================

-- Keep raw clicks for 7 days
SELECT add_retention_policy('clicks', INTERVAL '7 days', if_not_exists => TRUE);

-- Keep raw sales for 90 days
SELECT add_retention_policy('sales', INTERVAL '90 days', if_not_exists => TRUE);

-- Keep raw inventory for 30 days
SELECT add_retention_policy('inventory', INTERVAL '30 days', if_not_exists => TRUE);

-- Keep realtime metrics for 24 hours
SELECT add_retention_policy('metrics_realtime', INTERVAL '24 hours', if_not_exists => TRUE);

-- Keep hourly metrics for 30 days
SELECT add_retention_policy('metrics_hourly', INTERVAL '30 days', if_not_exists => TRUE);

-- =============================================================================
-- COMPRESSION POLICIES
-- =============================================================================

-- Enable compression on clicks after 1 day
ALTER TABLE clicks SET (
    timescaledb.compress,
    timescaledb.compress_segmentby = 'event_type, device_type'
);
SELECT add_compression_policy('clicks', INTERVAL '1 day', if_not_exists => TRUE);

-- Enable compression on sales after 7 days
ALTER TABLE sales SET (
    timescaledb.compress,
    timescaledb.compress_segmentby = 'category, country'
);
SELECT add_compression_policy('sales', INTERVAL '7 days', if_not_exists => TRUE);

-- =============================================================================
-- HELPER FUNCTIONS
-- =============================================================================

-- Function to get funnel conversion rates
CREATE OR REPLACE FUNCTION get_funnel_metrics(
    start_time TIMESTAMPTZ,
    end_time TIMESTAMPTZ
)
RETURNS TABLE (
    step_name VARCHAR,
    user_count BIGINT,
    conversion_rate DECIMAL
) AS $$
WITH funnel_steps AS (
    SELECT 
        event_type,
        COUNT(DISTINCT user_id) as users
    FROM clicks
    WHERE time BETWEEN start_time AND end_time
        AND event_type IN ('page_view', 'add_to_cart', 'checkout_start', 'purchase')
    GROUP BY event_type
),
ordered_funnel AS (
    SELECT 
        event_type,
        users,
        FIRST_VALUE(users) OVER (ORDER BY 
            CASE event_type 
                WHEN 'page_view' THEN 1
                WHEN 'add_to_cart' THEN 2
                WHEN 'checkout_start' THEN 3
                WHEN 'purchase' THEN 4
            END
        ) as first_step_users
    FROM funnel_steps
)
SELECT 
    event_type as step_name,
    users as user_count,
    ROUND((users::DECIMAL / NULLIF(first_step_users, 0)) * 100, 2) as conversion_rate
FROM ordered_funnel
ORDER BY 
    CASE event_type 
        WHEN 'page_view' THEN 1
        WHEN 'add_to_cart' THEN 2
        WHEN 'checkout_start' THEN 3
        WHEN 'purchase' THEN 4
    END;
$$ LANGUAGE SQL;

-- Function to get real-time dashboard metrics
CREATE OR REPLACE FUNCTION get_realtime_dashboard()
RETURNS TABLE (
    metric_name VARCHAR,
    current_value DECIMAL,
    previous_value DECIMAL,
    change_percent DECIMAL
) AS $$
WITH current_period AS (
    SELECT 
        'revenue' as metric,
        COALESCE(SUM(total_amount), 0) as value
    FROM sales
    WHERE time > NOW() - INTERVAL '1 hour'
    UNION ALL
    SELECT 
        'orders' as metric,
        COUNT(DISTINCT order_id) as value
    FROM sales
    WHERE time > NOW() - INTERVAL '1 hour'
    UNION ALL
    SELECT 
        'active_users' as metric,
        COUNT(DISTINCT user_id) as value
    FROM clicks
    WHERE time > NOW() - INTERVAL '5 minutes'
),
previous_period AS (
    SELECT 
        'revenue' as metric,
        COALESCE(SUM(total_amount), 0) as value
    FROM sales
    WHERE time BETWEEN NOW() - INTERVAL '2 hours' AND NOW() - INTERVAL '1 hour'
    UNION ALL
    SELECT 
        'orders' as metric,
        COUNT(DISTINCT order_id) as value
    FROM sales
    WHERE time BETWEEN NOW() - INTERVAL '2 hours' AND NOW() - INTERVAL '1 hour'
    UNION ALL
    SELECT 
        'active_users' as metric,
        COUNT(DISTINCT user_id) as value
    FROM clicks
    WHERE time BETWEEN NOW() - INTERVAL '10 minutes' AND NOW() - INTERVAL '5 minutes'
)
SELECT 
    c.metric as metric_name,
    c.value as current_value,
    p.value as previous_value,
    CASE 
        WHEN p.value = 0 THEN NULL
        ELSE ROUND(((c.value - p.value) / p.value) * 100, 2)
    END as change_percent
FROM current_period c
JOIN previous_period p ON c.metric = p.metric;
$$ LANGUAGE SQL;

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO analytics;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO analytics;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO analytics;

-- Log successful initialization
DO $$
BEGIN
    RAISE NOTICE 'TimescaleDB initialization completed successfully!';
END $$;
