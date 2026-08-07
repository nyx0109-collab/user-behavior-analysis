-- Extracted from the formal project notebook for review and reproducibility.
-- Dialect: DuckDB SQL. Replace Python placeholders before standalone execution.

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 36, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS total_rows,

    COUNT(*) FILTER (
        WHERE time < TIMESTAMP '{cutoff_text}'
    ) AS observation_rows,

    COUNT(*) FILTER (
        WHERE time >= TIMESTAMP '{cutoff_text}'
          AND time < TIMESTAMP '{label_end_text}'
    ) AS label_rows,

    COUNT(*) FILTER (
        WHERE time >= TIMESTAMP '{cutoff_text}'
          AND time < TIMESTAMP '{label_end_text}'
          AND behavior_type = 4
    ) AS label_purchase_actions

FROM read_parquet('{source_sql_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 36, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS label_purchase_pairs
FROM (
    SELECT DISTINCT
        user_id,
        item_id
    FROM read_parquet('{source_sql_path}')
    WHERE time >= TIMESTAMP '{cutoff_text}'
      AND time < TIMESTAMP '{label_end_text}'
      AND behavior_type = 4
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 37, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW observation_events AS
SELECT
    time,
    user_id,
    item_id,
    item_category,
    behavior_type
FROM read_parquet('{source_sql_path}')
WHERE time >= TIMESTAMP '2025-11-18 00:00:00'
  AND time < TIMESTAMP '{cutoff_text}'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 37, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW label_purchases AS
SELECT
    user_id,
    item_id,
    MIN(item_category) AS item_category,
    COUNT(*) AS label_purchase_actions,
    1 AS purchase_label
FROM read_parquet('{source_sql_path}')
WHERE time >= TIMESTAMP '{cutoff_text}'
  AND time < TIMESTAMP '{label_end_text}'
  AND behavior_type = 4
GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 37, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS observation_rows,
    COUNT(DISTINCT user_id) AS observation_users,
    COUNT(DISTINCT item_id) AS observation_items,
    MIN(time) AS earliest_time,
    MAX(time) AS latest_time
FROM observation_events
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 37, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS label_purchase_pairs,
    COUNT(DISTINCT user_id) AS label_purchase_users,
    COUNT(DISTINCT item_id) AS label_purchase_items,
    SUM(label_purchase_actions) AS label_purchase_actions,
    SUM(label_purchase_actions - 1) AS repeated_purchase_actions
FROM label_purchases
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 38, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_time_features AS
SELECT
    user_id,

    MIN(time) AS user_first_action_time,
    MAX(time) AS user_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{cutoff_text}'
    ) AS user_recency_hours,

    {user_feature_sql}

FROM observation_events
GROUP BY user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 38, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_feature_rows,

    SUM(user_total_actions_30d)
        AS restored_observation_actions,

    MIN(user_recency_hours)
        AS min_user_recency_hours,

    MAX(user_recency_hours)
        AS max_user_recency_hours,

    SUM(
        CASE
            WHEN user_total_actions_1d > user_total_actions_3d
              OR user_total_actions_3d > user_total_actions_7d
              OR user_total_actions_7d > user_total_actions_14d
              OR user_total_actions_14d > user_total_actions_30d
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN user_total_actions_30d !=
                 user_view_count_30d
               + user_favorite_count_30d
               + user_cart_count_30d
               + user_purchase_count_30d
            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations

FROM user_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 38, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE user_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 38, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM user_time_features
ORDER BY user_total_actions_30d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 39, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE item_time_features AS
SELECT
    item_id,

    MIN(item_category) AS item_category,
    COUNT(DISTINCT item_category) AS item_category_count,

    MIN(time) AS item_first_action_time,
    MAX(time) AS item_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{cutoff_text}'
    ) AS item_recency_hours,

    {item_feature_sql}

FROM observation_events
GROUP BY item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 39, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_feature_rows,

    SUM(item_total_actions_30d)
        AS restored_observation_actions,

    MIN(item_recency_hours)
        AS min_item_recency_hours,

    MAX(item_recency_hours)
        AS max_item_recency_hours,

    SUM(
        CASE
            WHEN item_category_count != 1
            THEN 1
            ELSE 0
        END
    ) AS multiple_category_items,

    SUM(
        CASE
            WHEN item_total_actions_1d > item_total_actions_7d
              OR item_total_actions_7d > item_total_actions_30d
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN item_total_actions_30d !=
                 item_view_count_30d
               + item_favorite_count_30d
               + item_cart_count_30d
               + item_purchase_count_30d
            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations

FROM item_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 39, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE item_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 39, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    item_id,
    item_category,
    item_recency_hours,
    item_total_actions_1d,
    item_total_actions_7d,
    item_total_actions_30d,
    item_view_count_30d,
    item_favorite_count_30d,
    item_cart_count_30d,
    item_purchase_count_30d,
    item_unique_users_30d,
    item_unique_buyers_30d,
    item_purchase_action_pct_30d
FROM item_time_features
ORDER BY item_total_actions_30d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 40, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE category_time_features AS
SELECT
    item_category,

    MIN(time) AS category_first_action_time,
    MAX(time) AS category_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{cutoff_text}'
    ) AS category_recency_hours,

    {category_feature_sql}

FROM observation_events
GROUP BY item_category
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 40, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(DISTINCT item_category)
FROM observation_events
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 40, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS category_feature_rows,

    SUM(category_total_actions_30d)
        AS restored_observation_actions,

    SUM(category_unique_items_30d)
        AS restored_observation_items,

    MIN(category_recency_hours)
        AS min_category_recency_hours,

    MAX(category_recency_hours)
        AS max_category_recency_hours,

    SUM(
        CASE
            WHEN category_total_actions_1d >
                 category_total_actions_3d
              OR category_total_actions_3d >
                 category_total_actions_7d
              OR category_total_actions_7d >
                 category_total_actions_14d
              OR category_total_actions_14d >
                 category_total_actions_30d
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN category_total_actions_30d !=
                 category_view_count_30d
               + category_favorite_count_30d
               + category_cart_count_30d
               + category_purchase_count_30d
            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations

FROM category_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 40, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE category_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 40, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    item_category,
    category_recency_hours,
    category_total_actions_1d,
    category_total_actions_3d,
    category_total_actions_7d,
    category_total_actions_14d,
    category_total_actions_30d,
    category_view_count_30d,
    category_favorite_count_30d,
    category_cart_count_30d,
    category_purchase_count_30d,
    category_unique_users_30d,
    category_unique_items_30d,
    category_unique_buyers_30d,
    category_purchase_action_pct_30d
FROM category_time_features
ORDER BY category_total_actions_30d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 41, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH observation_categories AS (
    SELECT DISTINCT item_category
    FROM observation_events
)

SELECT
    label_data.item_category,

    COUNT(*) AS label_total_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS label_view_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS label_favorite_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS label_cart_count,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS label_purchase_count,

    COUNT(DISTINCT user_id) AS label_unique_users,
    COUNT(DISTINCT item_id) AS label_unique_items,

    MIN(time) AS first_appearance_time,
    MAX(time) AS last_appearance_time

FROM read_parquet('{source_sql_path}') AS label_data

WHERE time >= TIMESTAMP '{cutoff_text}'
  AND time < TIMESTAMP '{label_end_text}'

  AND item_category NOT IN (
      SELECT item_category
      FROM observation_categories
  )

GROUP BY label_data.item_category
ORDER BY label_total_actions DESC
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 41, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH observation_categories AS (
    SELECT DISTINCT item_category
    FROM observation_events
),

cold_start_events AS (
    SELECT *
    FROM read_parquet('{source_sql_path}')
    WHERE time >= TIMESTAMP '{cutoff_text}'
      AND time < TIMESTAMP '{label_end_text}'
      AND item_category NOT IN (
          SELECT item_category
          FROM observation_categories
      )
)

SELECT
    COUNT(DISTINCT item_category)
        AS cold_start_categories,

    COUNT(*) AS cold_start_actions,

    COUNT(DISTINCT user_id)
        AS cold_start_users,

    COUNT(DISTINCT item_id)
        AS cold_start_items,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS cold_start_purchase_actions,

    COUNT(DISTINCT item_category) FILTER (
        WHERE behavior_type = 4
    ) AS purchased_cold_start_categories

FROM cold_start_events
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 42, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_category_features_base AS
SELECT
    user_id,
    item_category,

    MIN(time) AS user_category_first_action_time,
    MAX(time) AS user_category_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{cutoff_text}'
    ) AS user_category_recency_hours,

    {user_category_sql}

FROM observation_events

GROUP BY
    user_id,
    item_category
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 42, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_category_features AS
SELECT
    uc.*,

    COALESCE(
        100.0 * uc.user_category_total_actions_1d
        / NULLIF(u.user_total_actions_1d, 0),
        0
    ) AS user_category_action_share_1d,

    COALESCE(
        100.0 * uc.user_category_total_actions_7d
        / NULLIF(u.user_total_actions_7d, 0),
        0
    ) AS user_category_action_share_7d,

    COALESCE(
        100.0 * uc.user_category_total_actions_30d
        / NULLIF(u.user_total_actions_30d, 0),
        0
    ) AS user_category_action_share_30d,

    ROW_NUMBER() OVER (
        PARTITION BY uc.user_id
        ORDER BY
            uc.user_category_total_actions_7d DESC,
            uc.user_category_total_actions_30d DESC,
            uc.user_category_recency_hours ASC,
            uc.item_category
    ) AS user_category_preference_rank

FROM user_category_features_base AS uc

LEFT JOIN user_time_features AS u
    ON uc.user_id = u.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 42, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*)
FROM (
    SELECT DISTINCT
        user_id,
        item_category
    FROM observation_events
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 42, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_category_rows,

    COUNT(DISTINCT user_id)
        AS covered_users,

    COUNT(DISTINCT item_category)
        AS covered_categories,

    SUM(user_category_total_actions_30d)
        AS restored_observation_actions,

    MIN(user_category_recency_hours)
        AS min_recency_hours,

    MAX(user_category_recency_hours)
        AS max_recency_hours,

    SUM(
        CASE
            WHEN user_category_total_actions_1d >
                 user_category_total_actions_7d
              OR user_category_total_actions_7d >
                 user_category_total_actions_30d
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN user_category_total_actions_30d !=
                 user_category_view_count_30d
               + user_category_favorite_count_30d
               + user_category_cart_count_30d
               + user_category_purchase_count_30d
            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations

FROM user_category_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 42, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE user_category_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 42, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_category,
    user_category_preference_rank,
    user_category_recency_hours,
    user_category_total_actions_1d,
    user_category_total_actions_7d,
    user_category_total_actions_30d,
    user_category_view_count_30d,
    user_category_favorite_count_30d,
    user_category_cart_count_30d,
    user_category_purchase_count_30d,
    user_category_unique_items_30d,
    user_category_action_share_30d
FROM user_category_features
ORDER BY user_category_total_actions_30d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 43, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM {table_name}
)
TO '{output_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 43, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*)
FROM read_parquet('{output_sql_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 44, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_item_time_features AS
SELECT
    user_id,
    item_id,
    MIN(item_category) AS item_category,

    MIN(time) AS pair_first_action_time,
    MAX(time) AS pair_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{cutoff_text}'
    ) AS pair_recency_hours,

    {user_item_sql},

    COUNT(DISTINCT CAST(time AS DATE)) FILTER (
        WHERE time >= TIMESTAMP '{cutoff_text}'
                         - INTERVAL '7 days'
    ) AS pair_active_days_7d,

    COUNT(DISTINCT CAST(time AS DATE)) AS pair_active_days_30d,

    COUNT(DISTINCT DATE_TRUNC('hour', time)) FILTER (
        WHERE time >= TIMESTAMP '{cutoff_text}'
                         - INTERVAL '7 days'
    ) AS pair_active_hours_7d,

    COUNT(DISTINCT DATE_TRUNC('hour', time))
        AS pair_active_hours_30d,

    GREATEST(
        COUNT(*) FILTER (
            WHERE behavior_type = 1
        ) - 1,
        0
    ) AS pair_repeat_view_count_30d,

    COALESCE(
        100.0 * COUNT(*) FILTER (
            WHERE time >= TIMESTAMP '{cutoff_text}'
                             - INTERVAL '7 days'
              AND behavior_type IN (2, 3, 4)
        )
        / NULLIF(
            COUNT(*) FILTER (
                WHERE time >= TIMESTAMP '{cutoff_text}'
                                 - INTERVAL '7 days'
            ),
            0
        ),
        0
    ) AS pair_high_intent_action_pct_7d,

    COALESCE(
        100.0 * COUNT(*) FILTER (
            WHERE behavior_type IN (2, 3, 4)
        )
        / NULLIF(COUNT(*), 0),
        0
    ) AS pair_high_intent_action_pct_30d

FROM observation_events

GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 44, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS candidate_pairs,

    SUM(pair_total_actions_30d)
        AS restored_observation_actions,

    MIN(pair_recency_hours)
        AS min_pair_recency_hours,

    MAX(pair_recency_hours)
        AS max_pair_recency_hours,

    SUM(
        CASE
            WHEN pair_total_actions_1d >
                 pair_total_actions_3d
              OR pair_total_actions_3d >
                 pair_total_actions_7d
              OR pair_total_actions_7d >
                 pair_total_actions_14d
              OR pair_total_actions_14d >
                 pair_total_actions_30d
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN pair_total_actions_30d !=
                 pair_view_count_30d
               + pair_favorite_count_30d
               + pair_cart_count_30d
               + pair_purchase_count_30d
            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations

FROM user_item_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 44, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS candidate_pairs,

    SUM(
        CASE
            WHEN lp.purchase_label = 1
            THEN 1
            ELSE 0
        END
    ) AS positive_labels,

    100.0 * SUM(
        CASE
            WHEN lp.purchase_label = 1
            THEN 1
            ELSE 0
        END
    ) / COUNT(*) AS positive_rate_pct,

    100.0 * SUM(
        CASE
            WHEN lp.purchase_label = 1
            THEN 1
            ELSE 0
        END
    ) / (
        SELECT COUNT(*)
        FROM label_purchases
    ) AS candidate_purchase_coverage_pct

FROM user_item_time_features AS pair

LEFT JOIN label_purchases AS lp
    ON pair.user_id = lp.user_id
   AND pair.item_id = lp.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 44, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE user_item_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 45, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM user_item_time_features
)
TO '{pair_feature_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 45, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT
        pair.user_id,
        pair.item_id,

        CAST(
            COALESCE(lp.purchase_label, 0)
            AS UTINYINT
        ) AS purchase_label

    FROM user_item_time_features AS pair

    LEFT JOIN label_purchases AS lp
        ON pair.user_id = lp.user_id
       AND pair.item_id = lp.item_id
)
TO '{candidate_label_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 45, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,
    COUNT(*) - COUNT(DISTINCT (user_id, item_id))
        AS duplicate_keys
FROM read_parquet('{pair_feature_sql_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 45, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS label_rows,

    SUM(purchase_label)
        AS positive_labels,

    COUNT(*) FILTER (
        WHERE purchase_label = 0
    ) AS negative_labels,

    100.0 * SUM(purchase_label) / COUNT(*)
        AS positive_rate_pct,

    COUNT(*) - COUNT(DISTINCT (user_id, item_id))
        AS duplicate_keys

FROM read_parquet('{candidate_label_sql_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 46, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS candidate_pairs,

    SUM(
        CASE WHEN u.user_id IS NULL
        THEN 1 ELSE 0 END
    ) AS missing_user_features,

    SUM(
        CASE WHEN i.item_id IS NULL
        THEN 1 ELSE 0 END
    ) AS missing_item_features,

    SUM(
        CASE WHEN c.item_category IS NULL
        THEN 1 ELSE 0 END
    ) AS missing_category_features,

    SUM(
        CASE WHEN uc.user_id IS NULL
        THEN 1 ELSE 0 END
    ) AS missing_user_category_features

FROM user_item_time_features AS pair

LEFT JOIN user_time_features AS u
    ON pair.user_id = u.user_id

LEFT JOIN item_time_features AS i
    ON pair.item_id = i.item_id

LEFT JOIN category_time_features AS c
    ON pair.item_category = c.item_category

LEFT JOIN user_category_features AS uc
    ON pair.user_id = uc.user_id
   AND pair.item_category = uc.item_category
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 47, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS row_count,

    ({null_expression})
        AS null_cells,

    ({nonfinite_expression})
        AS nonfinite_cells,

    ({negative_expression})
        AS negative_numeric_cells,

    MAX("{last_time_column}")
        AS latest_feature_time

FROM {table_name}
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 50, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_lifecycle_features AS

WITH user_active_dates AS (
    SELECT DISTINCT
        user_id,
        CAST(time AS DATE) AS action_date
    FROM observation_events
),

numbered_dates AS (
    SELECT
        user_id,
        action_date,

        ROW_NUMBER() OVER (
            PARTITION BY user_id
            ORDER BY action_date
        ) AS day_number

    FROM user_active_dates
),

streak_groups AS (
    SELECT
        user_id,
        action_date,

        action_date
        - CAST(day_number AS INTEGER)
            AS streak_group

    FROM numbered_dates
),

user_streaks AS (
    SELECT
        user_id,
        MIN(action_date) AS streak_start_date,
        MAX(action_date) AS streak_end_date,
        COUNT(*) AS streak_days

    FROM streak_groups

    GROUP BY
        user_id,
        streak_group
),

streak_summary AS (
    SELECT
        user_id,

        MAX(streak_days)
            AS user_max_consecutive_active_days_30d,

        MAX(
            CASE
                WHEN streak_end_date =
                     DATE '{LAST_OBSERVATION_DATE}'
                THEN streak_days
                ELSE 0
            END
        ) AS user_current_consecutive_active_days,

        COUNT(*)
            AS user_active_streak_count_30d,

        ROUND(
            AVG(streak_days),
            4
        ) AS user_avg_active_streak_days_30d

    FROM user_streaks

    GROUP BY user_id
)

SELECT
    u.user_id,

    COALESCE(
        s.user_max_consecutive_active_days_30d,
        0
    ) AS user_max_consecutive_active_days_30d,

    COALESCE(
        s.user_current_consecutive_active_days,
        0
    ) AS user_current_consecutive_active_days,

    COALESCE(
        s.user_active_streak_count_30d,
        0
    ) AS user_active_streak_count_30d,

    COALESCE(
        s.user_avg_active_streak_days_30d,
        0
    ) AS user_avg_active_streak_days_30d

FROM user_time_features AS u

LEFT JOIN streak_summary AS s
    ON u.user_id = s.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 50, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_rows,

    MIN(user_max_consecutive_active_days_30d)
        AS min_max_streak_days,

    MAX(user_max_consecutive_active_days_30d)
        AS max_max_streak_days,

    MIN(user_current_consecutive_active_days)
        AS min_current_streak_days,

    MAX(user_current_consecutive_active_days)
        AS max_current_streak_days,

    SUM(
        CASE
            WHEN user_current_consecutive_active_days >
                 user_max_consecutive_active_days_30d
            THEN 1
            ELSE 0
        END
    ) AS streak_relation_violations,

    SUM(
        CASE
            WHEN CAST(u.user_last_action_time AS DATE)
                 < DATE '{LAST_OBSERVATION_DATE}'
             AND l.user_current_consecutive_active_days != 0
            THEN 1
            ELSE 0
        END
    ) AS stale_user_current_streak_violations

FROM user_lifecycle_features AS l

INNER JOIN user_time_features AS u
    ON l.user_id = u.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 50, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    l.user_id,
    u.user_last_action_time,
    l.user_max_consecutive_active_days_30d,
    l.user_current_consecutive_active_days,
    l.user_active_streak_count_30d,
    l.user_avg_active_streak_days_30d
FROM user_lifecycle_features AS l

INNER JOIN user_time_features AS u
    ON l.user_id = u.user_id

ORDER BY
    l.user_max_consecutive_active_days_30d DESC,
    l.user_current_consecutive_active_days DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 51, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE item_lifecycle_features AS
WITH weighted_events AS (
    SELECT
        item_id,
        time,
        CASE behavior_type
            WHEN 1 THEN 1.0
            WHEN 2 THEN 2.0
            WHEN 3 THEN 3.0
            WHEN 4 THEN 5.0
        END AS behavior_weight
    FROM observation_events
),

item_heat_base AS (
    SELECT
        item_id,

        MIN(time) AS item_first_action_time,
        MAX(time) AS item_last_action_time,

        SUM(behavior_weight) AS item_weighted_heat_30d,

        SUM(
            CASE
                WHEN time >= TIMESTAMP '2025-12-18 00:00:00'
                            - INTERVAL '7 days'
                THEN behavior_weight
                ELSE 0
            END
        ) AS item_weighted_heat_7d,

        SUM(
            CASE
                WHEN time < TIMESTAMP '2025-12-18 00:00:00'
                           - INTERVAL '7 days'
                THEN behavior_weight
                ELSE 0
            END
        ) AS item_weighted_heat_prior_23d,

        SUM(
            behavior_weight
            * POWER(
                0.5,
                DATE_DIFF(
                    'hour',
                    time,
                    TIMESTAMP '2025-12-18 00:00:00'
                ) / 168.0
            )
        ) AS item_decayed_heat_score_7d

    FROM weighted_events
    GROUP BY item_id
)

SELECT
    item_id,
    item_first_action_time,
    item_last_action_time,

    DATE_DIFF(
        'day',
        CAST(item_first_action_time AS DATE),
        CAST(item_last_action_time AS DATE)
    ) + 1 AS item_active_span_days_30d,

    item_weighted_heat_30d,
    item_weighted_heat_7d,
    item_weighted_heat_prior_23d,

    ROUND(
        item_decayed_heat_score_7d,
        6
    ) AS item_decayed_heat_score_7d,

    ROUND(
        item_decayed_heat_score_7d
        / item_weighted_heat_30d,
        6
    ) AS item_heat_decay_coefficient_7d,

    ROUND(
        item_weighted_heat_7d
        / item_weighted_heat_30d * 100,
        6
    ) AS item_recent_heat_share_pct_7d,

    ROUND(
        ((item_weighted_heat_7d + 1.0) / 7.0)
        /
        ((item_weighted_heat_prior_23d + 1.0) / 23.0),
        6
    ) AS item_heat_trend_ratio_7d_vs_prior_23d

FROM item_heat_base
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 51, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_rows,

    MIN(item_heat_decay_coefficient_7d)
        AS min_heat_decay_coefficient,

    MAX(item_heat_decay_coefficient_7d)
        AS max_heat_decay_coefficient,

    MIN(item_active_span_days_30d)
        AS min_active_span_days,

    MAX(item_active_span_days_30d)
        AS max_active_span_days,

    SUM(
        CASE
            WHEN item_heat_decay_coefficient_7d <= 0
              OR item_heat_decay_coefficient_7d > 1
            THEN 1 ELSE 0
        END
    ) AS decay_coefficient_range_violations,

    SUM(
        CASE
            WHEN item_decayed_heat_score_7d
                 > item_weighted_heat_30d + 0.000001
            THEN 1 ELSE 0
        END
    ) AS decayed_score_violations,

    SUM(
        CASE
            WHEN ABS(
                item_weighted_heat_7d
                + item_weighted_heat_prior_23d
                - item_weighted_heat_30d
            ) > 0.000001
            THEN 1 ELSE 0
        END
    ) AS heat_reconciliation_violations

FROM item_lifecycle_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 51, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    item_id,
    item_last_action_time,
    item_active_span_days_30d,
    item_weighted_heat_30d,
    item_weighted_heat_7d,
    item_decayed_heat_score_7d,
    item_heat_decay_coefficient_7d,
    item_recent_heat_share_pct_7d,
    item_heat_trend_ratio_7d_vs_prior_23d
FROM item_lifecycle_features
ORDER BY item_decayed_heat_score_7d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 52, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_item_sequence_features AS

WITH pair_hourly_state AS (
    SELECT
        user_id,
        item_id,
        time,

        -- 同一小时的原始行为记录数
        COUNT(*) AS hourly_raw_action_count,

        -- 同一小时采用最高意向行为作为时序状态
        MAX(behavior_type) AS hourly_behavior_stage

    FROM observation_events
    GROUP BY
        user_id,
        item_id,
        time
),

ordered_sequence AS (
    SELECT
        user_id,
        item_id,
        time,
        hourly_raw_action_count,
        hourly_behavior_stage,

        LAG(time) OVER (
            PARTITION BY user_id, item_id
            ORDER BY time
        ) AS previous_time,

        LAG(hourly_behavior_stage) OVER (
            PARTITION BY user_id, item_id
            ORDER BY time
        ) AS previous_behavior_stage

    FROM pair_hourly_state
)

SELECT
    user_id,
    item_id,

    SUM(hourly_raw_action_count)
        AS pair_raw_action_count,

    COUNT(*)
        AS pair_distinct_active_hours,

    MIN(time)
        AS pair_sequence_first_time,

    MAX(time)
        AS pair_sequence_last_time,

    DATE_DIFF(
        'hour',
        MIN(time),
        MAX(time)
    ) AS pair_first_to_last_span_hours,

    ARG_MIN(hourly_behavior_stage, time)
        AS pair_first_behavior_stage,

    ARG_MAX(hourly_behavior_stage, time)
        AS pair_last_behavior_stage,

    COALESCE(
        ROUND(
            AVG(
                CASE
                    WHEN previous_time IS NOT NULL
                    THEN DATE_DIFF('hour', previous_time, time)
                END
            ),
            6
        ),
        0
    ) AS pair_avg_gap_hours,

    COALESCE(
        ROUND(
            MEDIAN(
                CASE
                    WHEN previous_time IS NOT NULL
                    THEN DATE_DIFF('hour', previous_time, time)
                END
            ),
            6
        ),
        0
    ) AS pair_median_gap_hours,

    COALESCE(
        MIN(
            CASE
                WHEN previous_time IS NOT NULL
                THEN DATE_DIFF('hour', previous_time, time)
            END
        ),
        0
    ) AS pair_min_gap_hours,

    COALESCE(
        MAX(
            CASE
                WHEN previous_time IS NOT NULL
                THEN DATE_DIFF('hour', previous_time, time)
            END
        ),
        0
    ) AS pair_max_gap_hours,

    COALESCE(
        ARG_MAX(
            CASE
                WHEN previous_time IS NOT NULL
                THEN DATE_DIFF('hour', previous_time, time)
            END,
            time
        ),
        0
    ) AS pair_last_gap_hours,

    -- 行为阶段没有变化，例如浏览→浏览
    SUM(
        CASE
            WHEN previous_behavior_stage = hourly_behavior_stage
            THEN 1 ELSE 0
        END
    ) AS pair_same_stage_transition_count,

    -- 正向跳转，例如浏览→收藏、收藏→加购
    SUM(
        CASE
            WHEN hourly_behavior_stage > previous_behavior_stage
            THEN 1 ELSE 0
        END
    ) AS pair_forward_stage_transition_count,

    -- 反向跳转，例如加购后又回到浏览
    SUM(
        CASE
            WHEN hourly_behavior_stage < previous_behavior_stage
            THEN 1 ELSE 0
        END
    ) AS pair_reverse_stage_transition_count,

    -- 六种主要正向跳转
    SUM(
        CASE
            WHEN previous_behavior_stage = 1
             AND hourly_behavior_stage = 2
            THEN 1 ELSE 0
        END
    ) AS pair_view_to_favorite_count,

    SUM(
        CASE
            WHEN previous_behavior_stage = 1
             AND hourly_behavior_stage = 3
            THEN 1 ELSE 0
        END
    ) AS pair_view_to_cart_count,

    SUM(
        CASE
            WHEN previous_behavior_stage = 1
             AND hourly_behavior_stage = 4
            THEN 1 ELSE 0
        END
    ) AS pair_view_to_purchase_count,

    SUM(
        CASE
            WHEN previous_behavior_stage = 2
             AND hourly_behavior_stage = 3
            THEN 1 ELSE 0
        END
    ) AS pair_favorite_to_cart_count,

    SUM(
        CASE
            WHEN previous_behavior_stage = 2
             AND hourly_behavior_stage = 4
            THEN 1 ELSE 0
        END
    ) AS pair_favorite_to_purchase_count,

    SUM(
        CASE
            WHEN previous_behavior_stage = 3
             AND hourly_behavior_stage = 4
            THEN 1 ELSE 0
        END
    ) AS pair_cart_to_purchase_count

FROM ordered_sequence

GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 52, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS pair_rows,

    SUM(pair_raw_action_count)
        AS restored_observation_actions,

    MIN(pair_distinct_active_hours)
        AS min_distinct_active_hours,

    MAX(pair_distinct_active_hours)
        AS max_distinct_active_hours,

    MIN(pair_min_gap_hours)
        AS min_pair_gap_hours,

    MAX(pair_max_gap_hours)
        AS max_pair_gap_hours,

    SUM(
        CASE
            WHEN pair_avg_gap_hours < 0
              OR pair_median_gap_hours < 0
              OR pair_min_gap_hours < 0
              OR pair_max_gap_hours < 0
              OR pair_last_gap_hours < 0
            THEN 1 ELSE 0
        END
    ) AS negative_gap_violations,

    SUM(
        CASE
            WHEN pair_same_stage_transition_count
               + pair_forward_stage_transition_count
               + pair_reverse_stage_transition_count
               != pair_distinct_active_hours - 1
            THEN 1 ELSE 0
        END
    ) AS transition_reconciliation_violations,

    SUM(
        CASE
            WHEN pair_distinct_active_hours = 1
             AND (
                    pair_avg_gap_hours != 0
                 OR pair_median_gap_hours != 0
                 OR pair_min_gap_hours != 0
                 OR pair_max_gap_hours != 0
                 OR pair_last_gap_hours != 0
             )
            THEN 1 ELSE 0
        END
    ) AS single_hour_gap_violations

FROM user_item_sequence_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 52, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,
    pair_raw_action_count,
    pair_distinct_active_hours,
    pair_first_to_last_span_hours,
    pair_avg_gap_hours,
    pair_median_gap_hours,
    pair_last_gap_hours,
    pair_first_behavior_stage,
    pair_last_behavior_stage,
    pair_same_stage_transition_count,
    pair_forward_stage_transition_count,
    pair_reverse_stage_transition_count,
    pair_view_to_favorite_count,
    pair_view_to_cart_count,
    pair_cart_to_purchase_count
FROM user_item_sequence_features
ORDER BY
    pair_distinct_active_hours DESC,
    pair_raw_action_count DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 53, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_item_stage_flags AS
SELECT
    user_id,
    item_id,

    MAX(
        CASE WHEN behavior_type = 1 THEN 1 ELSE 0 END
    ) AS has_view,

    MAX(
        CASE WHEN behavior_type = 2 THEN 1 ELSE 0 END
    ) AS has_favorite,

    MAX(
        CASE WHEN behavior_type = 3 THEN 1 ELSE 0 END
    ) AS has_cart,

    MAX(
        CASE WHEN behavior_type = 4 THEN 1 ELSE 0 END
    ) AS has_purchase

FROM observation_events
GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 53, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_funnel_features AS
SELECT
    user_id,

    COUNT(*) AS user_item_pair_count_30d,

    SUM(has_view)
        AS user_viewed_item_pairs_30d,

    SUM(has_favorite)
        AS user_favorited_item_pairs_30d,

    SUM(has_cart)
        AS user_carted_item_pairs_30d,

    SUM(has_purchase)
        AS user_purchased_item_pairs_30d,

    SUM(
        CASE
            WHEN has_view = 1
             AND has_favorite = 1
            THEN 1 ELSE 0
        END
    ) AS user_view_favorite_pairs_30d,

    SUM(
        CASE
            WHEN has_favorite = 1
             AND has_cart = 1
            THEN 1 ELSE 0
        END
    ) AS user_favorite_cart_pairs_30d,

    SUM(
        CASE
            WHEN has_cart = 1
             AND has_purchase = 1
            THEN 1 ELSE 0
        END
    ) AS user_cart_purchase_pairs_30d,

    SUM(
        CASE
            WHEN has_view = 1
             AND has_purchase = 1
            THEN 1 ELSE 0
        END
    ) AS user_view_purchase_pairs_30d,

    COALESCE(
        ROUND(
            100.0 * SUM(
                CASE
                    WHEN has_view = 1
                     AND has_favorite = 1
                    THEN 1 ELSE 0
                END
            ) / NULLIF(SUM(has_view), 0),
            6
        ),
        0
    ) AS user_view_to_favorite_rate_pct_30d,

    COALESCE(
        ROUND(
            100.0 * SUM(
                CASE
                    WHEN has_favorite = 1
                     AND has_cart = 1
                    THEN 1 ELSE 0
                END
            ) / NULLIF(SUM(has_favorite), 0),
            6
        ),
        0
    ) AS user_favorite_to_cart_rate_pct_30d,

    COALESCE(
        ROUND(
            100.0 * SUM(
                CASE
                    WHEN has_cart = 1
                     AND has_purchase = 1
                    THEN 1 ELSE 0
                END
            ) / NULLIF(SUM(has_cart), 0),
            6
        ),
        0
    ) AS user_cart_to_purchase_rate_pct_30d,

    COALESCE(
        ROUND(
            100.0 * SUM(
                CASE
                    WHEN has_view = 1
                     AND has_purchase = 1
                    THEN 1 ELSE 0
                END
            ) / NULLIF(SUM(has_view), 0),
            6
        ),
        0
    ) AS user_view_to_purchase_rate_pct_30d

FROM user_item_stage_flags
GROUP BY user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 53, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_business_features AS

WITH purchase_proxy_scores AS (
    SELECT
        user_id,

        NTILE(4) OVER (
            ORDER BY
                user_purchase_count_30d,
                user_id
        ) + 1 AS user_m_purchase_proxy_score

    FROM user_time_features
    WHERE user_purchase_count_30d > 0
),

rf_components AS (
    SELECT
        u.user_id,
        u.user_recency_hours,
        u.user_total_actions_30d,
        u.user_active_days_30d,
        u.user_purchase_count_30d,

        CASE
            WHEN u.user_recency_hours <= 24  THEN 5
            WHEN u.user_recency_hours <= 72  THEN 4
            WHEN u.user_recency_hours <= 168 THEN 3
            WHEN u.user_recency_hours <= 336 THEN 2
            ELSE 1
        END AS user_r_score,

        NTILE(5) OVER (
            ORDER BY
                u.user_total_actions_30d,
                u.user_id
        ) AS user_f_score,

        COALESCE(
            p.user_m_purchase_proxy_score,
            1
        ) AS user_m_purchase_proxy_score

    FROM user_time_features AS u

    LEFT JOIN purchase_proxy_scores AS p
        ON u.user_id = p.user_id
),

rf_total AS (
    SELECT
        *,

        user_r_score
        + user_f_score
        + user_m_purchase_proxy_score
            AS user_rfm_proxy_score

    FROM rf_components
)

SELECT
    r.user_id,
    r.user_recency_hours,
    r.user_total_actions_30d,
    r.user_active_days_30d,
    r.user_purchase_count_30d,

    r.user_r_score,
    r.user_f_score,
    r.user_m_purchase_proxy_score,
    r.user_rfm_proxy_score,

    CASE
        WHEN r.user_rfm_proxy_score >= 13
            THEN '核心活跃购买用户'
        WHEN r.user_rfm_proxy_score >= 10
            THEN '潜力用户'
        WHEN r.user_rfm_proxy_score >= 7
            THEN '一般用户'
        ELSE '低活跃用户'
    END AS user_rfm_proxy_segment,

    f.user_item_pair_count_30d,
    f.user_viewed_item_pairs_30d,
    f.user_favorited_item_pairs_30d,
    f.user_carted_item_pairs_30d,
    f.user_purchased_item_pairs_30d,

    f.user_view_favorite_pairs_30d,
    f.user_favorite_cart_pairs_30d,
    f.user_cart_purchase_pairs_30d,
    f.user_view_purchase_pairs_30d,

    f.user_view_to_favorite_rate_pct_30d,
    f.user_favorite_to_cart_rate_pct_30d,
    f.user_cart_to_purchase_rate_pct_30d,
    f.user_view_to_purchase_rate_pct_30d

FROM rf_total AS r

LEFT JOIN user_funnel_features AS f
    ON r.user_id = f.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 53, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_category_business_features AS

WITH weighted_preferences AS (
    SELECT
        user_id,
        item_category,
        user_category_preference_rank,
        user_category_recency_hours,

        user_category_total_actions_30d,
        user_category_view_count_30d,
        user_category_favorite_count_30d,
        user_category_cart_count_30d,
        user_category_purchase_count_30d,

        (
            user_category_view_count_30d
            + 2.0 * user_category_favorite_count_30d
            + 3.0 * user_category_cart_count_30d
            + 5.0 * user_category_purchase_count_30d
        ) AS user_category_weighted_actions_30d

    FROM user_category_features
),

preference_shares AS (
    SELECT
        *,

        100.0 * user_category_weighted_actions_30d
        / SUM(user_category_weighted_actions_30d) OVER (
            PARTITION BY user_id
        ) AS user_category_weighted_share_pct_30d

    FROM weighted_preferences
)

SELECT
    user_id,
    item_category,
    user_category_preference_rank,
    user_category_recency_hours,

    user_category_total_actions_30d,
    user_category_weighted_actions_30d,

    ROUND(
        user_category_weighted_share_pct_30d,
        6
    ) AS user_category_weighted_share_pct_30d,

    ROUND(
        POWER(
            0.5,
            user_category_recency_hours / 168.0
        ),
        6
    ) AS user_category_recency_decay_factor_7d,

    ROUND(
        user_category_weighted_share_pct_30d
        * POWER(
            0.5,
            user_category_recency_hours / 168.0
        ),
        6
    ) AS user_category_preference_strength_score,

    ROUND(
        100.0 * (
            user_category_favorite_count_30d
            + user_category_cart_count_30d
            + user_category_purchase_count_30d
        ) / user_category_total_actions_30d,
        6
    ) AS user_category_high_intent_rate_pct_30d

FROM preference_shares
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 53, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH user_checks AS (
    SELECT
        COUNT(*) AS user_rows,

        SUM(user_item_pair_count_30d)
            AS restored_user_item_pairs,

        MIN(user_rfm_proxy_score)
            AS min_rfm_proxy_score,

        MAX(user_rfm_proxy_score)
            AS max_rfm_proxy_score,

        SUM(
            CASE
                WHEN user_r_score NOT BETWEEN 1 AND 5
                  OR user_f_score NOT BETWEEN 1 AND 5
                  OR user_m_purchase_proxy_score NOT BETWEEN 1 AND 5
                  OR user_rfm_proxy_score NOT BETWEEN 3 AND 15
                THEN 1 ELSE 0
            END
        ) AS rfm_score_violations,

        SUM(
            CASE
                WHEN user_view_to_favorite_rate_pct_30d
                        NOT BETWEEN 0 AND 100
                  OR user_favorite_to_cart_rate_pct_30d
                        NOT BETWEEN 0 AND 100
                  OR user_cart_to_purchase_rate_pct_30d
                        NOT BETWEEN 0 AND 100
                  OR user_view_to_purchase_rate_pct_30d
                        NOT BETWEEN 0 AND 100
                THEN 1 ELSE 0
            END
        ) AS funnel_rate_violations

    FROM user_business_features
),

preference_checks AS (
    SELECT
        COUNT(*) AS user_category_rows,

        MIN(user_category_preference_strength_score)
            AS min_preference_strength_score,

        MAX(user_category_preference_strength_score)
            AS max_preference_strength_score,

        SUM(
            CASE
                WHEN user_category_preference_strength_score
                        NOT BETWEEN 0 AND 100
                  OR user_category_recency_decay_factor_7d
                        NOT BETWEEN 0 AND 1
                THEN 1 ELSE 0
            END
        ) AS preference_score_violations

    FROM user_category_business_features
)

SELECT *
FROM user_checks
CROSS JOIN preference_checks
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 53, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    user_recency_hours,
    user_total_actions_30d,
    user_purchase_count_30d,
    user_r_score,
    user_f_score,
    user_m_purchase_proxy_score,
    user_rfm_proxy_score,
    user_rfm_proxy_segment,
    user_view_to_favorite_rate_pct_30d,
    user_favorite_to_cart_rate_pct_30d,
    user_cart_to_purchase_rate_pct_30d,
    user_view_to_purchase_rate_pct_30d
FROM user_business_features
ORDER BY
    user_rfm_proxy_score DESC,
    user_purchase_count_30d DESC,
    user_total_actions_30d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 53, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_category,
    user_category_preference_rank,
    user_category_recency_hours,
    user_category_total_actions_30d,
    user_category_weighted_actions_30d,
    user_category_weighted_share_pct_30d,
    user_category_recency_decay_factor_7d,
    user_category_preference_strength_score,
    user_category_high_intent_rate_pct_30d
FROM user_category_business_features
ORDER BY
    user_category_preference_strength_score DESC,
    user_category_weighted_actions_30d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 54, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE svd_user_index AS
SELECT
    user_id,

    CAST(
        ROW_NUMBER() OVER (ORDER BY user_id) - 1
        AS INTEGER
    ) AS user_index

FROM user_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 54, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE svd_item_index AS
SELECT
    item_id,

    CAST(
        ROW_NUMBER() OVER (ORDER BY item_id) - 1
        AS INTEGER
    ) AS item_index

FROM item_time_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 54, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE svd_pair_strength AS
SELECT
    user_id,
    item_id,

    SUM(
        CASE behavior_type
            WHEN 1 THEN 1.0
            WHEN 2 THEN 2.0
            WHEN 3 THEN 3.0
            WHEN 4 THEN 5.0
        END
    ) AS weighted_interaction_strength

FROM observation_events

GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 54, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE svd_indexed_interactions AS
SELECT
    u.user_index,
    i.item_index,

    CAST(
        LN(1.0 + p.weighted_interaction_strength)
        AS FLOAT
    ) AS log_interaction_strength

FROM svd_pair_strength AS p

INNER JOIN svd_user_index AS u
    ON p.user_id = u.user_id

INNER JOIN svd_item_index AS i
    ON p.item_id = i.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 54, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_index,
    item_index,
    log_interaction_strength
FROM svd_indexed_interactions
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 54, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*) FROM svd_user_index
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 54, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*) FROM svd_item_index
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 55, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT user_id
FROM svd_user_index
ORDER BY user_index
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 55, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_svd_embeddings AS
SELECT *
FROM svd_user_frame_source
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 55, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT item_id
FROM svd_item_index
ORDER BY item_index
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 55, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE item_svd_embeddings AS
SELECT *
FROM svd_item_frame_source
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 55, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY user_svd_embeddings
TO '{svd_user_output_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 55, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY item_svd_embeddings
TO '{svd_item_output_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 55, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH user_validation AS (
    SELECT
        COUNT(*) AS user_embedding_rows,

        COUNT(*) - COUNT(DISTINCT user_id)
            AS duplicate_user_ids

    FROM user_svd_embeddings
),

item_validation AS (
    SELECT
        COUNT(*) AS item_embedding_rows,

        COUNT(*) - COUNT(DISTINCT item_id)
            AS duplicate_item_ids

    FROM item_svd_embeddings
)

SELECT *
FROM user_validation
CROSS JOIN item_validation
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 56, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    e.item_id,

    COUNT(*) AS observation_actions,

    COUNT(DISTINCT o.user_id)
        AS interacting_users,

    COUNT(DISTINCT o.time)
        AS active_hours,

    MIN(o.time)
        AS first_action_time,

    MAX(o.time)
        AS last_action_time,

    SUM(
        CASE o.behavior_type
            WHEN 1 THEN 1.0
            WHEN 2 THEN 2.0
            WHEN 3 THEN 3.0
            WHEN 4 THEN 5.0
        END
    ) AS weighted_interaction_strength

FROM item_svd_embeddings AS e

INNER JOIN observation_events AS o
    ON e.item_id = o.item_id

WHERE e.item_svd_norm = 0

GROUP BY e.item_id
ORDER BY observation_actions DESC
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 56, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE item_cooccurrence_support AS
SELECT
    item_id,

    COUNT(*) AS action_support,

    COUNT(DISTINCT user_id)
        AS user_support,

    COUNT(DISTINCT time)
        AS active_hour_support

FROM observation_events
GROUP BY item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 56, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS total_items,

    SUM(
        CASE WHEN user_support >= 2
             THEN 1 ELSE 0 END
    ) AS items_user_support_ge_2,

    SUM(
        CASE WHEN user_support >= 5
             THEN 1 ELSE 0 END
    ) AS items_user_support_ge_5,

    SUM(
        CASE WHEN user_support >= 10
             THEN 1 ELSE 0 END
    ) AS items_user_support_ge_10,

    SUM(
        CASE WHEN action_support >= 5
             THEN 1 ELSE 0 END
    ) AS items_action_support_ge_5,

    SUM(
        CASE WHEN action_support >= 10
             THEN 1 ELSE 0 END
    ) AS items_action_support_ge_10

FROM item_cooccurrence_support
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 56, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH user_hour_items AS (
    SELECT DISTINCT
        o.user_id,
        o.time,
        o.item_id,
        s.user_support

    FROM observation_events AS o

    INNER JOIN item_cooccurrence_support AS s
        ON o.item_id = s.item_id
),

user_hour_counts AS (
    SELECT
        user_id,
        time,

        COUNT(*) AS item_count_all,

        COUNT(*) FILTER (
            WHERE user_support >= 2
        ) AS item_count_support_2,

        COUNT(*) FILTER (
            WHERE user_support >= 5
        ) AS item_count_support_5,

        COUNT(*) FILTER (
            WHERE user_support >= 10
        ) AS item_count_support_10

    FROM user_hour_items
    GROUP BY
        user_id,
        time
)

SELECT
    '全部商品' AS threshold_strategy,

    MAX(item_count_all)
        AS max_items_per_user_hour,

    SUM(
        item_count_all
        * (item_count_all - 1) / 2
    ) AS estimated_pair_expansion

FROM user_hour_counts

UNION ALL

SELECT
    '用户支持度>=2',

    MAX(item_count_support_2),

    SUM(
        item_count_support_2
        * (item_count_support_2 - 1) / 2
    )

FROM user_hour_counts

UNION ALL

SELECT
    '用户支持度>=5',

    MAX(item_count_support_5),

    SUM(
        item_count_support_5
        * (item_count_support_5 - 1) / 2
    )

FROM user_hour_counts

UNION ALL

SELECT
    '用户支持度>=10',

    MAX(item_count_support_10),

    SUM(
        item_count_support_10
        * (item_count_support_10 - 1) / 2
    )

FROM user_hour_counts
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE eligible_user_hour_items AS
SELECT DISTINCT
    o.user_id,
    o.time,
    o.item_id

FROM observation_events AS o

INNER JOIN item_cooccurrence_support AS s
    ON o.item_id = s.item_id

WHERE s.user_support >= 5
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE eligible_item_session_support AS
SELECT
    item_id,
    COUNT(*) AS item_session_count

FROM eligible_user_hour_items
GROUP BY item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*)
FROM (
    SELECT DISTINCT
        user_id,
        time
    FROM eligible_user_hour_items
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE item_cooccurrence_pairs AS
SELECT
    a.item_id AS item_a_id,
    b.item_id AS item_b_id,

    COUNT(*) AS cooccurrence_session_count

FROM eligible_user_hour_items AS a

INNER JOIN eligible_user_hour_items AS b
    ON a.user_id = b.user_id
   AND a.time = b.time
   AND a.item_id < b.item_id

GROUP BY
    a.item_id,
    b.item_id

HAVING COUNT(*) >= 2
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE item_association_features AS
SELECT
    p.item_a_id,
    p.item_b_id,

    p.cooccurrence_session_count,

    sa.item_session_count
        AS item_a_session_count,

    sb.item_session_count
        AS item_b_session_count,

    ROUND(
        p.cooccurrence_session_count
        / SQRT(
            sa.item_session_count
            * sb.item_session_count
        ),
        8
    ) AS cooccurrence_cosine_similarity,

    ROUND(
        100.0
        * p.cooccurrence_session_count
        / {eligible_session_count},
        8
    ) AS association_support_pct,

    ROUND(
        100.0
        * p.cooccurrence_session_count
        / sa.item_session_count,
        8
    ) AS confidence_a_to_b_pct,

    ROUND(
        100.0
        * p.cooccurrence_session_count
        / sb.item_session_count,
        8
    ) AS confidence_b_to_a_pct,

    ROUND(
        p.cooccurrence_session_count
        * {eligible_session_count}
        / (
            sa.item_session_count
            * sb.item_session_count
        ),
        8
    ) AS association_lift

FROM item_cooccurrence_pairs AS p

INNER JOIN eligible_item_session_support AS sa
    ON p.item_a_id = sa.item_id

INNER JOIN eligible_item_session_support AS sb
    ON p.item_b_id = sb.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS association_pair_rows,

    MIN(cooccurrence_session_count)
        AS min_cooccurrence_sessions,

    MAX(cooccurrence_session_count)
        AS max_cooccurrence_sessions,

    MIN(cooccurrence_cosine_similarity)
        AS min_cosine_similarity,

    MAX(cooccurrence_cosine_similarity)
        AS max_cosine_similarity,

    MIN(association_lift)
        AS min_association_lift,

    MAX(association_lift)
        AS max_association_lift,

    SUM(
        CASE
            WHEN cooccurrence_session_count
                 > LEAST(
                     item_a_session_count,
                     item_b_session_count
                 )
            THEN 1 ELSE 0
        END
    ) AS cooccurrence_count_violations,

    SUM(
        CASE
            WHEN cooccurrence_cosine_similarity
                    NOT BETWEEN 0 AND 1
              OR association_support_pct
                    NOT BETWEEN 0 AND 100
              OR confidence_a_to_b_pct
                    NOT BETWEEN 0 AND 100
              OR confidence_b_to_a_pct
                    NOT BETWEEN 0 AND 100
              OR association_lift < 0
            THEN 1 ELSE 0
        END
    ) AS metric_range_violations,

    SUM(
        CASE
            WHEN cooccurrence_cosine_similarity IS NULL
              OR association_support_pct IS NULL
              OR confidence_a_to_b_pct IS NULL
              OR confidence_b_to_a_pct IS NULL
              OR association_lift IS NULL
            THEN 1 ELSE 0
        END
    ) AS null_metric_violations

FROM item_association_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    item_a_id,
    item_b_id,
    cooccurrence_session_count,
    item_a_session_count,
    item_b_session_count,
    cooccurrence_cosine_similarity,
    association_support_pct,
    confidence_a_to_b_pct,
    confidence_b_to_a_pct,
    association_lift
FROM item_association_features
ORDER BY
    cooccurrence_session_count DESC,
    cooccurrence_cosine_similarity DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 57, SQL block 8
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY item_association_features
TO '{association_output_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 58, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE item_association_rules_directional AS

SELECT
    item_a_id AS antecedent_item_id,
    item_b_id AS consequent_item_id,

    cooccurrence_session_count,
    cooccurrence_cosine_similarity,
    association_support_pct,

    confidence_a_to_b_pct
        AS association_confidence_pct,

    association_lift

FROM item_association_features

UNION ALL

SELECT
    item_b_id AS antecedent_item_id,
    item_a_id AS consequent_item_id,

    cooccurrence_session_count,
    cooccurrence_cosine_similarity,
    association_support_pct,

    confidence_b_to_a_pct
        AS association_confidence_pct,

    association_lift

FROM item_association_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 58, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE recent_7d_user_items AS
SELECT DISTINCT
    user_id,
    item_id

FROM observation_events

WHERE time >= (
    TIMESTAMP '2025-12-18 00:00:00'
    - INTERVAL '7 days'
)
AND time < TIMESTAMP '2025-12-18 00:00:00'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 58, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_item_association_aggregate AS

WITH candidate_rule_matches AS (
    SELECT
        candidate.user_id,
        candidate.item_id,

        history.item_id
            AS antecedent_item_id,

        rule.cooccurrence_session_count,
        rule.cooccurrence_cosine_similarity,
        rule.association_support_pct,
        rule.association_confidence_pct,
        rule.association_lift,

        (
            rule.cooccurrence_cosine_similarity
            * (rule.association_confidence_pct / 100.0)
            * LN(1.0 + rule.association_lift)
        ) AS association_evidence_score

    FROM recent_7d_user_items AS history

    INNER JOIN item_association_rules_directional AS rule
        ON history.item_id = rule.antecedent_item_id

    INNER JOIN user_item_stage_flags AS candidate
        ON history.user_id = candidate.user_id
       AND rule.consequent_item_id = candidate.item_id
)

SELECT
    user_id,
    item_id,

    COUNT(*) AS matched_association_rule_count,

    COUNT(DISTINCT antecedent_item_id)
        AS matched_antecedent_item_count,

    MAX(cooccurrence_session_count)
        AS max_cooccurrence_session_count,

    ROUND(
        MAX(cooccurrence_cosine_similarity),
        8
    ) AS max_cooccurrence_cosine_similarity,

    ROUND(
        AVG(cooccurrence_cosine_similarity),
        8
    ) AS avg_cooccurrence_cosine_similarity,

    ROUND(
        MAX(association_support_pct),
        8
    ) AS max_association_support_pct,

    ROUND(
        MAX(association_confidence_pct),
        8
    ) AS max_association_confidence_pct,

    ROUND(
        AVG(association_confidence_pct),
        8
    ) AS avg_association_confidence_pct,

    ROUND(
        MAX(association_lift),
        8
    ) AS max_association_lift,

    ROUND(
        MAX(association_evidence_score),
        8
    ) AS max_association_evidence_score

FROM candidate_rule_matches

GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 58, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_item_association_features AS
SELECT
    candidate.user_id,
    candidate.item_id,

    COALESCE(
        association.matched_association_rule_count,
        0
    ) AS matched_association_rule_count,

    COALESCE(
        association.matched_antecedent_item_count,
        0
    ) AS matched_antecedent_item_count,

    COALESCE(
        association.max_cooccurrence_session_count,
        0
    ) AS max_cooccurrence_session_count,

    COALESCE(
        association.max_cooccurrence_cosine_similarity,
        0
    ) AS max_cooccurrence_cosine_similarity,

    COALESCE(
        association.avg_cooccurrence_cosine_similarity,
        0
    ) AS avg_cooccurrence_cosine_similarity,

    COALESCE(
        association.max_association_support_pct,
        0
    ) AS max_association_support_pct,

    COALESCE(
        association.max_association_confidence_pct,
        0
    ) AS max_association_confidence_pct,

    COALESCE(
        association.avg_association_confidence_pct,
        0
    ) AS avg_association_confidence_pct,

    COALESCE(
        association.max_association_lift,
        0
    ) AS max_association_lift,

    COALESCE(
        association.max_association_evidence_score,
        0
    ) AS max_association_evidence_score

FROM user_item_stage_flags AS candidate

LEFT JOIN user_item_association_aggregate AS association
    ON candidate.user_id = association.user_id
   AND candidate.item_id = association.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 58, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH duplicate_check AS (
    SELECT
        COALESCE(
            SUM(key_rows - 1),
            0
        ) AS duplicate_keys

    FROM (
        SELECT
            user_id,
            item_id,
            COUNT(*) AS key_rows

        FROM user_item_association_features

        GROUP BY
            user_id,
            item_id

        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS candidate_pair_rows,

    SUM(
        CASE
            WHEN matched_association_rule_count > 0
            THEN 1 ELSE 0
        END
    ) AS association_covered_pairs,

    ROUND(
        100.0 * SUM(
            CASE
                WHEN matched_association_rule_count > 0
                THEN 1 ELSE 0
            END
        ) / COUNT(*),
        6
    ) AS association_coverage_pct,

    MIN(matched_association_rule_count)
        AS min_matched_rule_count,

    MAX(matched_association_rule_count)
        AS max_matched_rule_count,

    SUM(
        CASE
            WHEN max_cooccurrence_cosine_similarity
                    NOT BETWEEN 0 AND 1
              OR avg_cooccurrence_cosine_similarity
                    NOT BETWEEN 0 AND 1
              OR max_association_support_pct
                    NOT BETWEEN 0 AND 100
              OR max_association_confidence_pct
                    NOT BETWEEN 0 AND 100
              OR avg_association_confidence_pct
                    NOT BETWEEN 0 AND 100
              OR max_association_lift < 0
              OR max_association_evidence_score < 0
            THEN 1 ELSE 0
        END
    ) AS metric_range_violations,

    SUM(
        CASE
            WHEN matched_association_rule_count IS NULL
              OR matched_antecedent_item_count IS NULL
              OR max_cooccurrence_cosine_similarity IS NULL
              OR max_association_confidence_pct IS NULL
              OR max_association_lift IS NULL
              OR max_association_evidence_score IS NULL
            THEN 1 ELSE 0
        END
    ) AS null_feature_violations,

    MAX(duplicate_check.duplicate_keys)
        AS duplicate_keys

FROM user_item_association_features
CROSS JOIN duplicate_check
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 58, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,
    matched_association_rule_count,
    matched_antecedent_item_count,
    max_cooccurrence_session_count,
    max_cooccurrence_cosine_similarity,
    max_association_support_pct,
    max_association_confidence_pct,
    max_association_lift,
    max_association_evidence_score
FROM user_item_association_features
WHERE matched_association_rule_count > 0
ORDER BY
    max_association_evidence_score DESC,
    matched_association_rule_count DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 58, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY user_item_association_features
TO '{candidate_association_output_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 59, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_item_svd_features AS

WITH svd_joined AS (
    SELECT
        candidate.user_id,
        candidate.item_id,

        user_embedding.user_svd_norm,
        item_embedding.item_svd_norm,

        (
            user_embedding.user_svd_01
                * item_embedding.item_svd_01
            + user_embedding.user_svd_02
                * item_embedding.item_svd_02
            + user_embedding.user_svd_03
                * item_embedding.item_svd_03
            + user_embedding.user_svd_04
                * item_embedding.item_svd_04
            + user_embedding.user_svd_05
                * item_embedding.item_svd_05
            + user_embedding.user_svd_06
                * item_embedding.item_svd_06
            + user_embedding.user_svd_07
                * item_embedding.item_svd_07
            + user_embedding.user_svd_08
                * item_embedding.item_svd_08
        ) AS svd_dot_product

    FROM user_item_stage_flags AS candidate

    INNER JOIN user_svd_embeddings AS user_embedding
        ON candidate.user_id = user_embedding.user_id

    INNER JOIN item_svd_embeddings AS item_embedding
        ON candidate.item_id = item_embedding.item_id
)

SELECT
    user_id,
    item_id,

    ROUND(
        svd_dot_product,
        8
    ) AS user_item_svd_dot_product,

    ROUND(
        CASE
            WHEN user_svd_norm > 0
             AND item_svd_norm > 0
            THEN svd_dot_product
                 / (user_svd_norm * item_svd_norm)
            ELSE 0
        END,
        8
    ) AS user_item_svd_cosine_similarity,

    ROUND(
        user_svd_norm,
        8
    ) AS user_svd_vector_norm,

    ROUND(
        item_svd_norm,
        8
    ) AS item_svd_vector_norm,

    CASE
        WHEN user_svd_norm = 0
          OR item_svd_norm = 0
        THEN 1
        ELSE 0
    END AS svd_zero_norm_flag

FROM svd_joined
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 59, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH duplicate_check AS (
    SELECT
        COALESCE(
            SUM(key_rows - 1),
            0
        ) AS duplicate_keys

    FROM (
        SELECT
            user_id,
            item_id,
            COUNT(*) AS key_rows

        FROM user_item_svd_features

        GROUP BY
            user_id,
            item_id

        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS candidate_pair_rows,

    MIN(user_item_svd_dot_product)
        AS min_svd_dot_product,

    MAX(user_item_svd_dot_product)
        AS max_svd_dot_product,

    MIN(user_item_svd_cosine_similarity)
        AS min_svd_cosine_similarity,

    MAX(user_item_svd_cosine_similarity)
        AS max_svd_cosine_similarity,

    SUM(svd_zero_norm_flag)
        AS zero_norm_candidate_pairs,

    SUM(
        CASE
            WHEN user_item_svd_cosine_similarity
                    < -1.000001
              OR user_item_svd_cosine_similarity
                    > 1.000001
            THEN 1 ELSE 0
        END
    ) AS cosine_range_violations,

    SUM(
        CASE
            WHEN user_item_svd_dot_product IS NULL
              OR user_item_svd_cosine_similarity IS NULL
              OR user_svd_vector_norm IS NULL
              OR item_svd_vector_norm IS NULL
            THEN 1 ELSE 0
        END
    ) AS null_feature_violations,

    MAX(duplicate_check.duplicate_keys)
        AS duplicate_keys

FROM user_item_svd_features
CROSS JOIN duplicate_check
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 59, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,
    user_item_svd_dot_product,
    user_item_svd_cosine_similarity,
    user_svd_vector_norm,
    item_svd_vector_norm,
    svd_zero_norm_flag
FROM user_item_svd_features
WHERE svd_zero_norm_flag = 0
ORDER BY
    user_item_svd_cosine_similarity DESC,
    user_item_svd_dot_product DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 59, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY user_item_svd_features
TO '{svd_pair_output_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 60, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE user_item_svd_features AS

WITH svd_joined AS (
    SELECT
        candidate.user_id,
        candidate.item_id,

        CAST(
            user_embedding.user_svd_norm
            AS DOUBLE
        ) AS user_svd_norm,

        CAST(
            item_embedding.item_svd_norm
            AS DOUBLE
        ) AS item_svd_norm,

        CAST(
            (
                user_embedding.user_svd_01
                    * item_embedding.item_svd_01
                + user_embedding.user_svd_02
                    * item_embedding.item_svd_02
                + user_embedding.user_svd_03
                    * item_embedding.item_svd_03
                + user_embedding.user_svd_04
                    * item_embedding.item_svd_04
                + user_embedding.user_svd_05
                    * item_embedding.item_svd_05
                + user_embedding.user_svd_06
                    * item_embedding.item_svd_06
                + user_embedding.user_svd_07
                    * item_embedding.item_svd_07
                + user_embedding.user_svd_08
                    * item_embedding.item_svd_08
            )
            AS DOUBLE
        ) AS svd_dot_product

    FROM user_item_stage_flags AS candidate

    INNER JOIN user_svd_embeddings AS user_embedding
        ON candidate.user_id = user_embedding.user_id

    INNER JOIN item_svd_embeddings AS item_embedding
        ON candidate.item_id = item_embedding.item_id
),

raw_cosine AS (
    SELECT
        *,

        CASE
            WHEN user_svd_norm > 0
             AND item_svd_norm > 0
            THEN svd_dot_product
                 / (user_svd_norm * item_svd_norm)
            ELSE NULL
        END AS raw_svd_cosine_similarity

    FROM svd_joined
)

SELECT
    user_id,
    item_id,

    ROUND(
        svd_dot_product,
        8
    ) AS user_item_svd_dot_product,

    ROUND(
        CASE
            WHEN user_svd_norm <= {SVD_NORM_EPSILON}
              OR item_svd_norm <= {SVD_NORM_EPSILON}
            THEN 0.0

            ELSE LEAST(
                1.0,
                GREATEST(
                    -1.0,
                    raw_svd_cosine_similarity
                )
            )
        END,
        8
    ) AS user_item_svd_cosine_similarity,

    user_svd_norm AS user_svd_vector_norm,
    item_svd_norm AS item_svd_vector_norm,

    CASE
        WHEN user_svd_norm = 0
          OR item_svd_norm = 0
        THEN 1 ELSE 0
    END AS svd_exact_zero_norm_flag,

    CASE
        WHEN user_svd_norm <= {SVD_NORM_EPSILON}
          OR item_svd_norm <= {SVD_NORM_EPSILON}
        THEN 1 ELSE 0
    END AS svd_low_norm_flag,

    CASE
        WHEN user_svd_norm > {SVD_NORM_EPSILON}
         AND item_svd_norm > {SVD_NORM_EPSILON}
         AND (
                raw_svd_cosine_similarity < -1.0
             OR raw_svd_cosine_similarity > 1.0
         )
        THEN 1 ELSE 0
    END AS svd_cosine_clipped_flag

FROM raw_cosine
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 60, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH duplicate_check AS (
    SELECT
        COALESCE(
            SUM(key_rows - 1),
            0
        ) AS duplicate_keys

    FROM (
        SELECT
            user_id,
            item_id,
            COUNT(*) AS key_rows

        FROM user_item_svd_features

        GROUP BY
            user_id,
            item_id

        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS candidate_pair_rows,

    MIN(user_item_svd_dot_product)
        AS min_svd_dot_product,

    MAX(user_item_svd_dot_product)
        AS max_svd_dot_product,

    MIN(user_item_svd_cosine_similarity)
        AS min_svd_cosine_similarity,

    MAX(user_item_svd_cosine_similarity)
        AS max_svd_cosine_similarity,

    SUM(svd_exact_zero_norm_flag)
        AS exact_zero_norm_candidate_pairs,

    SUM(svd_low_norm_flag)
        AS low_norm_candidate_pairs,

    SUM(svd_cosine_clipped_flag)
        AS cosine_clipped_candidate_pairs,

    SUM(
        CASE
            WHEN user_item_svd_cosine_similarity
                    NOT BETWEEN -1 AND 1
            THEN 1 ELSE 0
        END
    ) AS cosine_range_violations,

    SUM(
        CASE
            WHEN user_item_svd_dot_product IS NULL
              OR user_item_svd_cosine_similarity IS NULL
              OR user_svd_vector_norm IS NULL
              OR item_svd_vector_norm IS NULL
            THEN 1 ELSE 0
        END
    ) AS null_feature_violations,

    MAX(duplicate_check.duplicate_keys)
        AS duplicate_keys

FROM user_item_svd_features
CROSS JOIN duplicate_check
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 60, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,
    user_item_svd_dot_product,
    user_item_svd_cosine_similarity,
    user_svd_vector_norm,
    item_svd_vector_norm,
    svd_exact_zero_norm_flag,
    svd_low_norm_flag,
    svd_cosine_clipped_flag
FROM user_item_svd_features
WHERE svd_low_norm_flag = 0
ORDER BY
    user_item_svd_cosine_similarity DESC,
    user_item_svd_dot_product DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 60, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY user_item_svd_features
TO '{svd_pair_output_path_v2}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 61, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE final_candidate_keys AS
SELECT
    candidate.user_id,
    candidate.item_id,
    item.item_category

FROM user_item_stage_flags AS candidate

INNER JOIN item_time_features AS item
    ON candidate.item_id = item.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 61, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS candidate_pair_rows,

    SUM(
        CASE WHEN user_feature.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_time_features,

    SUM(
        CASE WHEN item_feature.item_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_item_time_features,

    SUM(
        CASE WHEN category_feature.item_category IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_category_time_features,

    SUM(
        CASE WHEN user_category.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_category_features,

    SUM(
        CASE WHEN user_item.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_item_time_features,

    SUM(
        CASE WHEN user_lifecycle.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_lifecycle_features,

    SUM(
        CASE WHEN item_lifecycle.item_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_item_lifecycle_features,

    SUM(
        CASE WHEN sequence_feature.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_item_sequence_features,

    SUM(
        CASE WHEN user_business.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_business_features,

    SUM(
        CASE WHEN category_business.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_category_business_features,

    SUM(
        CASE WHEN user_embedding.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_svd_embeddings,

    SUM(
        CASE WHEN item_embedding.item_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_item_svd_embeddings,

    SUM(
        CASE WHEN svd_pair.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_item_svd_features,

    SUM(
        CASE WHEN association.user_id IS NULL
             THEN 1 ELSE 0 END
    ) AS missing_user_item_association_features

FROM final_candidate_keys AS candidate

LEFT JOIN user_time_features AS user_feature
    ON candidate.user_id = user_feature.user_id

LEFT JOIN item_time_features AS item_feature
    ON candidate.item_id = item_feature.item_id

LEFT JOIN category_time_features AS category_feature
    ON candidate.item_category = category_feature.item_category

LEFT JOIN user_category_features AS user_category
    ON candidate.user_id = user_category.user_id
   AND candidate.item_category = user_category.item_category

LEFT JOIN user_item_time_features AS user_item
    ON candidate.user_id = user_item.user_id
   AND candidate.item_id = user_item.item_id

LEFT JOIN user_lifecycle_features AS user_lifecycle
    ON candidate.user_id = user_lifecycle.user_id

LEFT JOIN item_lifecycle_features AS item_lifecycle
    ON candidate.item_id = item_lifecycle.item_id

LEFT JOIN user_item_sequence_features AS sequence_feature
    ON candidate.user_id = sequence_feature.user_id
   AND candidate.item_id = sequence_feature.item_id

LEFT JOIN user_business_features AS user_business
    ON candidate.user_id = user_business.user_id

LEFT JOIN user_category_business_features AS category_business
    ON candidate.user_id = category_business.user_id
   AND candidate.item_category = category_business.item_category

LEFT JOIN user_svd_embeddings AS user_embedding
    ON candidate.user_id = user_embedding.user_id

LEFT JOIN item_svd_embeddings AS item_embedding
    ON candidate.item_id = item_embedding.item_id

LEFT JOIN user_item_svd_features AS svd_pair
    ON candidate.user_id = svd_pair.user_id
   AND candidate.item_id = svd_pair.item_id

LEFT JOIN user_item_association_features AS association
    ON candidate.user_id = association.user_id
   AND candidate.item_id = association.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
{wide_select_sql}
{wide_join_sql}
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    {wide_query}
)
TO '{final_wide_output_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD,
    ROW_GROUP_SIZE 100000
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW final_user_item_feature_wide AS
SELECT *
FROM read_parquet('{final_wide_output_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE final_user_item_feature_wide
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH duplicate_check AS (
    SELECT
        COALESCE(
            SUM(key_rows - 1),
            0
        ) AS duplicate_keys

    FROM (
        SELECT
            user_id,
            item_id,
            COUNT(*) AS key_rows

        FROM final_user_item_feature_wide

        GROUP BY
            user_id,
            item_id

        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS feature_rows,

    COUNT(DISTINCT user_id)
        AS covered_users,

    COUNT(DISTINCT item_id)
        AS covered_items,

    MIN(feature_cutoff_time)
        AS min_feature_cutoff_time,

    MAX(feature_cutoff_time)
        AS max_feature_cutoff_time,

    MAX(duplicate_check.duplicate_keys)
        AS duplicate_keys

FROM final_user_item_feature_wide
CROSS JOIN duplicate_check
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {null_check_expression}
        AS null_cell_count
FROM final_user_item_feature_wide
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    GREATEST(
        {timestamp_max_expressions}
    )
FROM final_user_item_feature_wide
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 62, SQL block 8
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,
    item_category,
    feature_cutoff_time,
    user_recency_hours,
    item_recency_hours,
    user_rfm_proxy_score,
    user_category_preference_strength_score,
    item_heat_decay_coefficient_7d,
    user_item_svd_cosine_similarity,
    matched_association_rule_count,
    association_evidence_flag,
    max_association_lift_log1p
FROM final_user_item_feature_wide
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 63, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet('{label_file_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 63, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS label_rows,

    SUM("{label_column_name}")
        AS positive_labels,

    COUNT(*) - SUM("{label_column_name}")
        AS negative_labels,

    ROUND(
        100.0 * SUM("{label_column_name}")
        / COUNT(*),
        6
    ) AS positive_rate_pct

FROM read_parquet('{label_file_path}')
;
