-- Extracted from the formal project notebook for review and reproducibility.
-- Dialect: DuckDB SQL. Replace Python placeholders before standalone execution.

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 24, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE user_summary AS
SELECT
    user_id,

    COUNT(*) AS total_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS view_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS favorite_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS cart_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS purchase_count,

    COUNT(DISTINCT item_id) AS unique_items,

    COUNT(DISTINCT item_category)
        AS unique_categories,

    COUNT(DISTINCT CAST(time AS DATE))
        AS active_days,

    MIN(time) AS first_action_time,

    MAX(time) AS last_action_time,

    COUNT(DISTINCT CASE
        WHEN behavior_type = 4
        THEN item_id
    END) AS purchased_items,

    ROUND(
        100.0
        * COUNT(*) FILTER (
            WHERE behavior_type = 4
        )
        / COUNT(*),
        4
    ) AS purchase_action_pct

FROM read_parquet('{parquet_sql_path}')

GROUP BY user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 24, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE UNIQUE INDEX IF NOT EXISTS
idx_user_summary_user_id
ON user_summary(user_id)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 24, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_rows,
    SUM(total_actions) AS restored_actions,
    MIN(first_action_time) AS earliest_time,
    MAX(last_action_time) AS latest_time
FROM user_summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 24, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM user_summary
ORDER BY total_actions DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 25, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE item_summary AS
SELECT
    item_id,

    MIN(item_category) AS item_category,

    COUNT(DISTINCT item_category)
        AS category_count,

    COUNT(*) AS total_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS view_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS favorite_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS cart_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS purchase_count,

    COUNT(DISTINCT user_id)
        AS unique_users,

    COUNT(DISTINCT CASE
        WHEN behavior_type = 1
        THEN user_id
    END) AS unique_viewers,

    COUNT(DISTINCT CASE
        WHEN behavior_type = 2
        THEN user_id
    END) AS unique_favoriters,

    COUNT(DISTINCT CASE
        WHEN behavior_type = 3
        THEN user_id
    END) AS unique_cart_users,

    COUNT(DISTINCT CASE
        WHEN behavior_type = 4
        THEN user_id
    END) AS unique_buyers,

    MIN(time) AS first_action_time,

    MAX(time) AS last_action_time,

    ROUND(
        100.0
        * COUNT(*) FILTER (
            WHERE behavior_type = 4
        )
        / COUNT(*),
        4
    ) AS purchase_action_pct

FROM read_parquet('{parquet_sql_path}')

GROUP BY item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 25, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE UNIQUE INDEX IF NOT EXISTS
idx_item_summary_item_id
ON item_summary(item_id)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 25, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_rows,
    SUM(total_actions) AS restored_actions,
    COUNT(*) FILTER (
        WHERE category_count > 1
    ) AS items_with_multiple_categories
FROM item_summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 25, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM item_summary
ORDER BY total_actions DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 26, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE time_summary AS
SELECT
    time,

    CAST(time AS DATE) AS action_date,

    CAST(
        DATE_TRUNC('week', time)
        AS DATE
    ) AS week_start,

    EXTRACT(HOUR FROM time)
        AS hour_of_day,

    EXTRACT(DOW FROM time)
        AS day_of_week,

    CASE
        WHEN EXTRACT(DOW FROM time) IN (0, 6)
        THEN TRUE
        ELSE FALSE
    END AS is_weekend,

    COUNT(*) AS total_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS view_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS favorite_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS cart_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS purchase_count,

    COUNT(DISTINCT user_id)
        AS active_users,

    COUNT(DISTINCT item_id)
        AS active_items,

    ROUND(
        100.0
        * COUNT(*) FILTER (
            WHERE behavior_type = 4
        )
        / COUNT(*),
        4
    ) AS purchase_action_pct

FROM read_parquet('{parquet_sql_path}')

GROUP BY time
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 26, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE UNIQUE INDEX IF NOT EXISTS
idx_time_summary_time
ON time_summary(time)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 26, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS hourly_rows,
    SUM(total_actions) AS restored_actions,
    MIN(time) AS earliest_time,
    MAX(time) AS latest_time
FROM time_summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 26, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM time_summary
ORDER BY total_actions DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 27, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE daily_summary AS
SELECT
    CAST(time AS DATE) AS action_date,

    EXTRACT(DOW FROM time)
        AS day_of_week,

    CASE
        WHEN EXTRACT(DOW FROM time) IN (0, 6)
        THEN TRUE
        ELSE FALSE
    END AS is_weekend,

    COUNT(*) AS total_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS view_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS favorite_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS cart_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS purchase_count,

    COUNT(DISTINCT user_id)
        AS active_users,

    COUNT(DISTINCT item_id)
        AS active_items,

    ROUND(
        100.0
        * COUNT(*) FILTER (
            WHERE behavior_type = 4
        )
        / COUNT(*),
        4
    ) AS purchase_action_pct

FROM read_parquet('{parquet_sql_path}')

GROUP BY
    CAST(time AS DATE),
    EXTRACT(DOW FROM time)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 27, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE weekly_summary AS
SELECT
    CAST(
        DATE_TRUNC('week', time)
        AS DATE
    ) AS week_start,

    MIN(CAST(time AS DATE))
        AS observed_start_date,

    MAX(CAST(time AS DATE))
        AS observed_end_date,

    COUNT(DISTINCT CAST(time AS DATE))
        AS covered_days,

    COUNT(*) AS total_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS view_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS favorite_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS cart_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS purchase_count,

    COUNT(DISTINCT user_id)
        AS active_users,

    COUNT(DISTINCT item_id)
        AS active_items,

    ROUND(
        100.0
        * COUNT(*) FILTER (
            WHERE behavior_type = 4
        )
        / COUNT(*),
        4
    ) AS purchase_action_pct

FROM read_parquet('{parquet_sql_path}')

GROUP BY
    DATE_TRUNC('week', time)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 27, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE UNIQUE INDEX IF NOT EXISTS
idx_daily_summary_date
ON daily_summary(action_date)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 27, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE UNIQUE INDEX IF NOT EXISTS
idx_weekly_summary_week
ON weekly_summary(week_start)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 27, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    (SELECT COUNT(*) FROM time_summary)
        AS hourly_rows,

    (SELECT COUNT(*) FROM daily_summary)
        AS daily_rows,

    (SELECT COUNT(*) FROM weekly_summary)
        AS weekly_rows,

    (SELECT SUM(total_actions)
     FROM daily_summary)
        AS daily_restored_actions,

    (SELECT SUM(total_actions)
     FROM weekly_summary)
        AS weekly_restored_actions
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 27, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM daily_summary
ORDER BY total_actions DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 27, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM weekly_summary
ORDER BY week_start
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 28, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY {table_name}
TO '{sql_output_path}'
(FORMAT PARQUET, COMPRESSION SNAPPY)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 29, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE category_summary AS
SELECT
    item_category,

    COUNT(*) AS total_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS view_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS favorite_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS cart_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS purchase_count,

    COUNT(DISTINCT user_id)
        AS unique_users,

    COUNT(DISTINCT item_id)
        AS unique_items,

    COUNT(DISTINCT CASE
        WHEN behavior_type = 4
        THEN user_id
    END) AS unique_buyers,

    COUNT(DISTINCT CASE
        WHEN behavior_type = 4
        THEN item_id
    END) AS purchased_items,

    MIN(time) AS first_action_time,

    MAX(time) AS last_action_time,

    ROUND(
        100.0
        * COUNT(*) FILTER (
            WHERE behavior_type = 4
        )
        / COUNT(*),
        4
    ) AS purchase_action_pct

FROM read_parquet('{parquet_sql_path}')

GROUP BY item_category
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 29, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE UNIQUE INDEX IF NOT EXISTS
idx_category_summary_category
ON category_summary(item_category)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 29, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS category_rows,
    SUM(total_actions) AS restored_actions,
    SUM(unique_items) AS restored_items,
    MIN(first_action_time) AS earliest_time,
    MAX(last_action_time) AS latest_time
FROM category_summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 29, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM category_summary
ORDER BY total_actions DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 29, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY category_summary
TO '../data/processed/category_summary_v1.parquet'
(FORMAT PARQUET, COMPRESSION SNAPPY)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 30, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE user_item_summary AS

WITH observation_data AS (
    SELECT *
    FROM read_parquet('{parquet_sql_path}')
    WHERE time < TIMESTAMP '{CUTOFF_TIME}'
),

base_features AS (
    SELECT
        user_id,
        item_id,

        MIN(item_category)
            AS item_category,

        COUNT(*)
            AS total_actions,

        COUNT(*) FILTER (
            WHERE behavior_type = 1
        ) AS view_count,

        COUNT(*) FILTER (
            WHERE behavior_type = 2
        ) AS favorite_count,

        COUNT(*) FILTER (
            WHERE behavior_type = 3
        ) AS cart_count,

        COUNT(*) FILTER (
            WHERE behavior_type = 4
        ) AS purchase_count,

        MIN(time)
            AS first_interaction_time,

        MAX(time)
            AS last_interaction_time,

        COUNT(
            DISTINCT CAST(time AS DATE)
        ) AS interaction_days,

        COUNT(DISTINCT time)
            AS active_hours

    FROM observation_data

    GROUP BY
        user_id,
        item_id
),

purchase_labels AS (
    SELECT
        user_id,
        item_id,
        CAST(1 AS UTINYINT)
            AS purchase_next_horizon_label

    FROM read_parquet('{parquet_sql_path}')

    WHERE
        time >= TIMESTAMP '{CUTOFF_TIME}'
        AND time < TIMESTAMP '{LABEL_END}'
        AND behavior_type = 4

    GROUP BY
        user_id,
        item_id
)

SELECT
    base.user_id,
    base.item_id,
    base.item_category,
    base.total_actions,
    base.view_count,
    base.favorite_count,
    base.cart_count,
    base.purchase_count,
    base.first_interaction_time,
    base.last_interaction_time,
    base.interaction_days,
    base.active_hours,

    GREATEST(
        base.view_count - 1,
        0
    ) AS repeat_view_count,

    DATE_DIFF(
        'hour',
        base.last_interaction_time,
        TIMESTAMP '{CUTOFF_TIME}'
    ) AS recency_hours,

    COALESCE(
        labels.purchase_next_horizon_label,
        0
    ) AS purchase_next_horizon_label

FROM base_features AS base

LEFT JOIN purchase_labels AS labels
    ON base.user_id = labels.user_id
    AND base.item_id = labels.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 31, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_item_rows,

    SUM(total_actions)
        AS restored_observation_actions,

    (
        SELECT COUNT(*)
        FROM read_parquet('{parquet_sql_path}')
        WHERE time < TIMESTAMP '{CUTOFF_TIME}'
    ) AS expected_observation_actions,

    SUM(purchase_next_horizon_label)
        AS positive_labels,

    ROUND(
        100.0
        * SUM(purchase_next_horizon_label)
        / COUNT(*),
        6
    ) AS positive_rate_pct,

    MIN(recency_hours)
        AS min_recency_hours,

    MAX(recency_hours)
        AS max_recency_hours

FROM user_item_summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 31, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH prediction_day_purchases AS (
    SELECT DISTINCT
        user_id,
        item_id

    FROM read_parquet('{parquet_sql_path}')

    WHERE
        time >= TIMESTAMP '{CUTOFF_TIME}'
        AND time < TIMESTAMP '{LABEL_END}'
        AND behavior_type = 4
)

SELECT
    COUNT(*) AS prediction_purchase_pairs,

    COUNT(summary.user_id)
        AS covered_purchase_pairs,

    ROUND(
        100.0
        * COUNT(summary.user_id)
        / COUNT(*),
        4
    ) AS candidate_coverage_pct

FROM prediction_day_purchases AS purchases

LEFT JOIN user_item_summary AS summary
    ON purchases.user_id = summary.user_id
    AND purchases.item_id = summary.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 31, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM user_item_summary
WHERE purchase_next_horizon_label = 1
ORDER BY total_actions DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 32, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH prediction_purchases AS (
    SELECT DISTINCT
        user_id,
        item_id,
        item_category

    FROM read_parquet('{parquet_sql_path}')

    WHERE
        time >= TIMESTAMP '{CUTOFF_TIME}'
        AND time < TIMESTAMP '{LABEL_END}'
        AND behavior_type = 4
),

historical_pairs AS (
    SELECT DISTINCT
        user_id,
        item_id

    FROM read_parquet('{parquet_sql_path}')

    WHERE time < TIMESTAMP '{CUTOFF_TIME}'
),

historical_items AS (
    SELECT DISTINCT
        item_id

    FROM read_parquet('{parquet_sql_path}')

    WHERE time < TIMESTAMP '{CUTOFF_TIME}'
),

historical_user_categories AS (
    SELECT DISTINCT
        user_id,
        item_category

    FROM read_parquet('{parquet_sql_path}')

    WHERE time < TIMESTAMP '{CUTOFF_TIME}'
),

recent_pairs AS (
    SELECT DISTINCT
        user_id,
        item_id

    FROM read_parquet('{parquet_sql_path}')

    WHERE
        time >= TIMESTAMP '{CUTOFF_TIME}'
               - INTERVAL 7 DAY
        AND time < TIMESTAMP '{CUTOFF_TIME}'
),

recent_user_categories AS (
    SELECT DISTINCT
        user_id,
        item_category

    FROM read_parquet('{parquet_sql_path}')

    WHERE
        time >= TIMESTAMP '{CUTOFF_TIME}'
               - INTERVAL 7 DAY
        AND time < TIMESTAMP '{CUTOFF_TIME}'
),

diagnosis AS (
    SELECT
        purchases.*,

        CASE WHEN historical_pairs.user_id
                  IS NOT NULL
             THEN 1 ELSE 0
        END AS pair_seen_before,

        CASE WHEN historical_items.item_id
                  IS NOT NULL
             THEN 1 ELSE 0
        END AS item_seen_before,

        CASE WHEN historical_user_categories.user_id
                  IS NOT NULL
             THEN 1 ELSE 0
        END AS category_seen_by_user,

        CASE WHEN recent_pairs.user_id
                  IS NOT NULL
             THEN 1 ELSE 0
        END AS pair_seen_last_7d,

        CASE WHEN recent_user_categories.user_id
                  IS NOT NULL
             THEN 1 ELSE 0
        END AS category_seen_last_7d

    FROM prediction_purchases AS purchases

    LEFT JOIN historical_pairs
        ON purchases.user_id
           = historical_pairs.user_id
        AND purchases.item_id
           = historical_pairs.item_id

    LEFT JOIN historical_items
        ON purchases.item_id
           = historical_items.item_id

    LEFT JOIN historical_user_categories
        ON purchases.user_id
           = historical_user_categories.user_id
        AND purchases.item_category
           = historical_user_categories.item_category

    LEFT JOIN recent_pairs
        ON purchases.user_id
           = recent_pairs.user_id
        AND purchases.item_id
           = recent_pairs.item_id

    LEFT JOIN recent_user_categories
        ON purchases.user_id
           = recent_user_categories.user_id
        AND purchases.item_category
           = recent_user_categories.item_category
)

SELECT
    COUNT(*) AS total_purchase_pairs,

    SUM(pair_seen_before)
        AS pair_seen_before,

    ROUND(
        100.0 * SUM(pair_seen_before) / COUNT(*),
        4
    ) AS pair_seen_pct,

    SUM(item_seen_before)
        AS item_seen_before,

    ROUND(
        100.0 * SUM(item_seen_before) / COUNT(*),
        4
    ) AS item_seen_pct,

    SUM(category_seen_by_user)
        AS category_seen_by_user,

    ROUND(
        100.0
        * SUM(category_seen_by_user)
        / COUNT(*),
        4
    ) AS category_seen_pct,

    SUM(pair_seen_last_7d)
        AS pair_seen_last_7d,

    SUM(category_seen_last_7d)
        AS category_seen_last_7d

FROM diagnosis
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 33, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH prediction_purchases AS (
    SELECT DISTINCT
        user_id,
        item_id,
        item_category

    FROM read_parquet('{parquet_sql_path}')

    WHERE
        time >= TIMESTAMP '{CUTOFF_TIME}'
        AND time < TIMESTAMP '{LABEL_END}'
        AND behavior_type = 4
),

observation_data AS (
    SELECT *
    FROM read_parquet('{parquet_sql_path}')
    WHERE time < TIMESTAMP '{CUTOFF_TIME}'
),

historical_pairs AS (
    SELECT DISTINCT
        user_id,
        item_id

    FROM observation_data
),

historical_user_categories AS (
    SELECT DISTINCT
        user_id,
        item_category

    FROM observation_data
),

recent_category_stats AS (
    SELECT
        user_id,
        item_category,
        COUNT(*) AS category_actions

    FROM observation_data

    WHERE
        time >= TIMESTAMP '{CUTOFF_TIME}'
               - INTERVAL 7 DAY

    GROUP BY
        user_id,
        item_category
),

recent_category_rank AS (
    SELECT
        user_id,
        item_category,

        ROW_NUMBER() OVER (
            PARTITION BY user_id
            ORDER BY
                category_actions DESC,
                item_category
        ) AS user_category_rank

    FROM recent_category_stats
),

item_stats AS (
    SELECT
        item_id,
        MIN(item_category) AS item_category,

        COUNT(*) AS total_actions,

        COUNT(*) FILTER (
            WHERE behavior_type = 3
        ) AS cart_count,

        COUNT(*) FILTER (
            WHERE behavior_type = 4
        ) AS purchase_count

    FROM observation_data

    GROUP BY item_id
),

item_rank AS (
    SELECT
        item_id,
        item_category,

        ROW_NUMBER() OVER (
            PARTITION BY item_category
            ORDER BY
                purchase_count DESC,
                cart_count DESC,
                total_actions DESC,
                item_id
        ) AS category_item_rank,

        ROW_NUMBER() OVER (
            ORDER BY
                purchase_count DESC,
                cart_count DESC,
                total_actions DESC,
                item_id
        ) AS global_item_rank

    FROM item_stats
),

purchase_flags AS (
    SELECT
        purchases.user_id,
        purchases.item_id,
        purchases.item_category,

        CASE
            WHEN historical_pairs.user_id
                 IS NOT NULL
            THEN 1 ELSE 0
        END AS historical_pair,

        CASE
            WHEN historical_user_categories.user_id
                 IS NOT NULL
            THEN 1 ELSE 0
        END AS historical_category,

        recent_category_rank.user_category_rank,

        item_rank.category_item_rank,
        item_rank.global_item_rank

    FROM prediction_purchases AS purchases

    LEFT JOIN historical_pairs
        ON purchases.user_id
           = historical_pairs.user_id
        AND purchases.item_id
           = historical_pairs.item_id

    LEFT JOIN historical_user_categories
        ON purchases.user_id
           = historical_user_categories.user_id
        AND purchases.item_category
           = historical_user_categories.item_category

    LEFT JOIN recent_category_rank
        ON purchases.user_id
           = recent_category_rank.user_id
        AND purchases.item_category
           = recent_category_rank.item_category

    LEFT JOIN item_rank
        ON purchases.item_id
           = item_rank.item_id
),

strategy_results AS (
    SELECT
        '仅历史用户—商品组合'
            AS strategy,

        COUNT(*) FILTER (
            WHERE historical_pair = 1
        ) AS covered_pairs

    FROM purchase_flags

    UNION ALL

    SELECT
        '历史组合＋近期Top5品类×品类Top20商品',

        COUNT(*) FILTER (
            WHERE
                historical_pair = 1
                OR (
                    user_category_rank <= 5
                    AND category_item_rank <= 20
                )
        )

    FROM purchase_flags

    UNION ALL

    SELECT
        '历史组合＋近期Top5品类×品类Top50商品',

        COUNT(*) FILTER (
            WHERE
                historical_pair = 1
                OR (
                    user_category_rank <= 5
                    AND category_item_rank <= 50
                )
        )

    FROM purchase_flags

    UNION ALL

    SELECT
        '历史组合＋近期Top10品类×品类Top50商品',

        COUNT(*) FILTER (
            WHERE
                historical_pair = 1
                OR (
                    user_category_rank <= 10
                    AND category_item_rank <= 50
                )
        )

    FROM purchase_flags

    UNION ALL

    SELECT
        '历史组合＋近期Top10品类×品类Top100商品',

        COUNT(*) FILTER (
            WHERE
                historical_pair = 1
                OR (
                    user_category_rank <= 10
                    AND category_item_rank <= 100
                )
        )

    FROM purchase_flags

    UNION ALL

    SELECT
        '历史组合＋近期Top10×Top100＋全局Top500',

        COUNT(*) FILTER (
            WHERE
                historical_pair = 1
                OR (
                    user_category_rank <= 10
                    AND category_item_rank <= 100
                )
                OR global_item_rank <= 500
        )

    FROM purchase_flags

    UNION ALL

    SELECT
        '理论上限：历史出现商品＋用户历史接触品类',

        COUNT(*) FILTER (
            WHERE
                historical_pair = 1
                OR (
                    historical_category = 1
                    AND category_item_rank IS NOT NULL
                )
        )

    FROM purchase_flags
)

SELECT
    strategy,
    covered_pairs,

    3151 - covered_pairs
        AS uncovered_pairs,

    ROUND(
        100.0 * covered_pairs / 3151,
        4
    ) AS coverage_pct

FROM strategy_results

ORDER BY coverage_pct
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 34, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE user_item_features AS
SELECT
    user_id,
    item_id,
    item_category,
    total_actions,
    view_count,
    favorite_count,
    cart_count,
    purchase_count,
    first_interaction_time,
    last_interaction_time,
    interaction_days,
    active_hours,
    repeat_view_count,
    recency_hours
FROM user_item_summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 34, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TABLE user_item_labels AS
SELECT
    user_id,
    item_id,
    purchase_next_horizon_label
FROM user_item_summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 34, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    (SELECT COUNT(*)
     FROM user_item_features)
        AS feature_rows,

    (SELECT COUNT(*)
     FROM user_item_labels)
        AS label_rows,

    (SELECT SUM(total_actions)
     FROM user_item_features)
        AS restored_actions,

    (SELECT SUM(
        purchase_next_horizon_label
     )
     FROM user_item_labels)
        AS positive_labels
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 34, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY user_item_features
TO '../data/processed/user_item_features_v1.parquet'
(FORMAT PARQUET, COMPRESSION ZSTD)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 34, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY user_item_labels
TO '../data/processed/user_item_labels_v1.parquet'
(FORMAT PARQUET, COMPRESSION ZSTD)
;
