-- ============================================================================
-- TASK 11: Basic Query Optimization with EXPLAIN ANALYZE
-- File: optimization_queries.sql
-- Contains: schema setup, original slow queries, index creation,
--           optimized rewrites, and pg_stat_statements analysis
-- Tested on: PostgreSQL 16.14
-- ============================================================================


-- ============================================================================
-- SECTION 1: SCHEMA + 500,000 ROW TEST DATA (generate_series)
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

DROP TABLE IF EXISTS interview_sessions;
DROP TABLE IF EXISTS candidates;

CREATE TABLE candidates (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    email VARCHAR(150) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE interview_sessions (
    id SERIAL PRIMARY KEY,
    candidate_id INTEGER NOT NULL REFERENCES candidates(id),
    status VARCHAR(20) NOT NULL,          -- scheduled / completed / cancelled
    started_at TIMESTAMP NOT NULL,
    duration_minutes INTEGER NOT NULL
);

-- 50,000 candidates
INSERT INTO candidates (name, email, created_at)
SELECT
    'Candidate_' || i,
    'candidate' || i || '@example.com',
    NOW() - (random() * 365 || ' days')::interval
FROM generate_series(1, 50000) AS i;

-- 500,000 interview sessions (1 : many against candidates)
INSERT INTO interview_sessions (candidate_id, status, started_at, duration_minutes)
SELECT
    (random() * 49999 + 1)::int,
    (ARRAY['scheduled','completed','cancelled'])[floor(random()*3 + 1)],
    NOW() - (random() * 120 || ' days')::interval,
    (15 + random() * 75)::int
FROM generate_series(1, 500000) AS i;


-- ============================================================================
-- SECTION 2: ORIGINAL SLOW QUERY (no index, multi-column filter)
-- ============================================================================
-- BEFORE: execution time 194.663 ms — Parallel Sequential Scan on
-- interview_sessions, discarding 152,727 rows per worker via Filter.

EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT c.name, s.started_at
FROM candidates c
JOIN interview_sessions s ON c.id = s.candidate_id
WHERE s.status = 'completed'
  AND s.started_at > NOW() - INTERVAL '30 days';


-- ============================================================================
-- SECTION 3: OPTIMIZATION - composite index on (status, started_at)
-- ============================================================================

CREATE INDEX idx_sessions_status_date
ON interview_sessions(status, started_at DESC);

ANALYZE interview_sessions;
ANALYZE candidates;

-- AFTER: execution time 40.205 ms — Bitmap Heap Scan using the new index.
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT c.name, s.started_at
FROM candidates c
JOIN interview_sessions s ON c.id = s.candidate_id
WHERE s.status = 'completed'
  AND s.started_at > NOW() - INTERVAL '30 days';


-- ============================================================================
-- SECTION 4: CORRELATED SUBQUERY vs JOIN REWRITE
-- ============================================================================
-- Goal: for each candidate (first 5,000), get the most recent COMPLETED
-- interview session.

-- ---- BEFORE: correlated subquery -- 97,562.968 ms ----
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
    c.name,
    (SELECT MAX(s.started_at)
     FROM interview_sessions s
     WHERE s.candidate_id = c.id
       AND s.status = 'completed') AS last_completed_interview
FROM candidates c
WHERE c.id <= 5000;

-- ---- AFTER: rewritten as LEFT JOIN + GROUP BY -- 71.637 ms ----
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
    c.name,
    MAX(s.started_at) AS last_completed_interview
FROM candidates c
LEFT JOIN interview_sessions s
    ON s.candidate_id = c.id
   AND s.status = 'completed'
WHERE c.id <= 5000
GROUP BY c.id, c.name;


-- ============================================================================
-- SECTION 5: pg_stat_statements - TOP 3 SLOWEST QUERIES BY TOTAL TIME
-- ============================================================================

SELECT
    LEFT(query, 80) AS query_snippet,
    calls,
    ROUND(total_exec_time::numeric, 2) AS total_time_ms,
    ROUND(mean_exec_time::numeric, 2) AS mean_time_ms,
    rows
FROM pg_stat_statements
WHERE query NOT ILIKE '%pg_stat_statements%'
ORDER BY total_exec_time DESC
LIMIT 3;
