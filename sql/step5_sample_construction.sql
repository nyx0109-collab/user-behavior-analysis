-- Extracted from the formal project notebook for review and reproducibility.
-- Dialect: DuckDB SQL. Replace Python placeholders before standalone execution.

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 83, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS total_rows,

    MIN(time) AS earliest_time,

    MAX(time) AS latest_time,

    COUNT(*) FILTER (
        WHERE time >= TIMESTAMP '{observation_start_sql}'
          AND time <  TIMESTAMP '{feature_cutoff_sql}'
    ) AS observation_rows,

    COUNT(*) FILTER (
        WHERE time >= TIMESTAMP '{label_start_sql}'
          AND time <  TIMESTAMP '{label_end_sql}'
    ) AS label_rows,

    COUNT(*) FILTER (
        WHERE time >= TIMESTAMP '{label_start_sql}'
          AND time <  TIMESTAMP '{label_end_sql}'
          AND behavior_type = 4
    ) AS label_purchase_actions

FROM read_parquet(
    '{standardized_data_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 84, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH label_purchases AS (
    SELECT
        user_id,
        item_id,
        time

    FROM read_parquet(
        '{standardized_data_sql_path}'
    )

    WHERE time >= TIMESTAMP '{label_start_sql}'
      AND time <  TIMESTAMP '{label_end_sql}'
      AND behavior_type = 4
),

purchase_pair_level AS (
    SELECT
        user_id,
        item_id,
        COUNT(*) AS purchase_actions_per_pair

    FROM label_purchases

    GROUP BY
        user_id,
        item_id
)

SELECT
    (
        SELECT COUNT(*)
        FROM label_purchases
    ) AS label_purchase_actions,

    COUNT(*) AS label_purchase_pairs,

    COUNT(DISTINCT user_id) AS label_purchase_users,

    COUNT(DISTINCT item_id) AS label_purchase_items,

    SUM(
        CASE
            WHEN purchase_actions_per_pair > 1
            THEN 1
            ELSE 0
        END
    ) AS repeated_purchase_pairs,

    SUM(
        purchase_actions_per_pair - 1
    ) AS repeated_purchase_actions

FROM purchase_pair_level
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 85, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH observation_pairs AS (
    SELECT
        user_id,
        item_id,
        COUNT(*) AS observation_actions

    FROM read_parquet(
        '{standardized_data_sql_path}'
    )

    WHERE time >= TIMESTAMP '{observation_start_sql}'
      AND time <  TIMESTAMP '{feature_cutoff_sql}'

    GROUP BY
        user_id,
        item_id
),

label_purchase_pairs AS (
    SELECT DISTINCT
        user_id,
        item_id

    FROM read_parquet(
        '{standardized_data_sql_path}'
    )

    WHERE time >= TIMESTAMP '{label_start_sql}'
      AND time <  TIMESTAMP '{label_end_sql}'
      AND behavior_type = 4
),

covered_purchase_pairs AS (
    SELECT
        label.user_id,
        label.item_id

    FROM label_purchase_pairs AS label

    INNER JOIN observation_pairs AS observation
        ON label.user_id = observation.user_id
       AND label.item_id = observation.item_id
),

summary AS (
    SELECT
        (
            SELECT COUNT(*)
            FROM observation_pairs
        ) AS candidate_pairs,

        (
            SELECT SUM(observation_actions)
            FROM observation_pairs
        ) AS restored_observation_actions,

        (
            SELECT COUNT(DISTINCT user_id)
            FROM observation_pairs
        ) AS candidate_users,

        (
            SELECT COUNT(DISTINCT item_id)
            FROM observation_pairs
        ) AS candidate_items,

        (
            SELECT COUNT(*)
            FROM label_purchase_pairs
        ) AS total_label_purchase_pairs,

        (
            SELECT COUNT(*)
            FROM covered_purchase_pairs
        ) AS covered_purchase_pairs
)

SELECT
    candidate_pairs,
    restored_observation_actions,
    candidate_users,
    candidate_items,
    total_label_purchase_pairs,
    covered_purchase_pairs,

    total_label_purchase_pairs
        - covered_purchase_pairs
        AS uncovered_purchase_pairs,

    ROUND(
        100.0
        * covered_purchase_pairs
        / NULLIF(total_label_purchase_pairs, 0),
        6
    ) AS candidate_purchase_coverage_pct,

    ROUND(
        100.0
        * covered_purchase_pairs
        / NULLIF(candidate_pairs, 0),
        6
    ) AS candidate_positive_rate_pct

FROM summary
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 86, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_candidate_labels_7d AS

WITH observation_pairs AS (
    SELECT DISTINCT
        user_id,
        item_id

    FROM read_parquet(
        '{standardized_data_sql_path}'
    )

    WHERE time >= TIMESTAMP '{observation_start_sql}'
      AND time <  TIMESTAMP '{feature_cutoff_sql}'
),

label_purchase_pairs AS (
    SELECT DISTINCT
        user_id,
        item_id

    FROM read_parquet(
        '{standardized_data_sql_path}'
    )

    WHERE time >= TIMESTAMP '{label_start_sql}'
      AND time <  TIMESTAMP '{label_end_sql}'
      AND behavior_type = 4
)

SELECT
    observation.user_id,
    observation.item_id,

    CAST(
        CASE
            WHEN label.user_id IS NOT NULL
            THEN 1
            ELSE 0
        END
        AS UTINYINT
    ) AS purchase_label

FROM observation_pairs AS observation

LEFT JOIN label_purchase_pairs AS label
    ON observation.user_id = label.user_id
   AND observation.item_id = label.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 87, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS label_rows,

    SUM(purchase_label) AS positive_labels,

    COUNT(*)
        - SUM(purchase_label)
        AS negative_labels,

    ROUND(
        100.0
        * SUM(purchase_label)
        / NULLIF(COUNT(*), 0),
        6
    ) AS positive_rate_pct,

    MIN(purchase_label) AS minimum_label,

    MAX(purchase_label) AS maximum_label,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                item_id

            FROM step5_candidate_labels_7d

            GROUP BY
                user_id,
                item_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_keys

FROM step5_candidate_labels_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 89, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT
        user_id,
        item_id,
        purchase_label

    FROM step5_candidate_labels_7d

    ORDER BY
        user_id,
        item_id
)

TO '{step5_label_sql_path}'

(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 90, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS saved_rows,

    SUM(purchase_label) AS positive_labels,

    COUNT(*)
        - SUM(purchase_label)
        AS negative_labels,

    MIN(purchase_label) AS minimum_label,

    MAX(purchase_label) AS maximum_label,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                item_id

            FROM read_parquet(
                '{step5_label_sql_path}'
            )

            GROUP BY
                user_id,
                item_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_keys

FROM read_parquet(
    '{step5_label_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 91, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_observation_events_7d AS

SELECT
    time,
    user_id,
    item_id,
    item_category,
    behavior_type

FROM read_parquet(
    '{standardized_data_sql_path}'
)

WHERE time >= TIMESTAMP '{observation_start_sql}'
  AND time <  TIMESTAMP '{feature_cutoff_sql}'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 92, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS observation_rows,

    COUNT(DISTINCT user_id) AS observation_users,

    COUNT(DISTINCT item_id) AS observation_items,

    COUNT(DISTINCT item_category)
        AS observation_categories,

    MIN(time) AS earliest_time,

    MAX(time) AS latest_time,

    COUNT(*) FILTER (
        WHERE behavior_type = 1
    ) AS view_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 2
    ) AS favorite_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 3
    ) AS cart_actions,

    COUNT(*) FILTER (
        WHERE behavior_type = 4
    ) AS purchase_actions

FROM step5_observation_events_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 93, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_item_base_7d AS

WITH pair_aggregation AS (
    SELECT
        user_id,

        item_id,

        MIN(item_category) AS item_category,

        COUNT(DISTINCT item_category)
            AS item_category_count,

        COUNT(*) AS pair_raw_action_count,

        COUNT(*) FILTER (
            WHERE behavior_type = 1
        ) AS pair_view_count_observation,

        COUNT(*) FILTER (
            WHERE behavior_type = 2
        ) AS pair_favorite_count_observation,

        COUNT(*) FILTER (
            WHERE behavior_type = 3
        ) AS pair_cart_count_observation,

        COUNT(*) FILTER (
            WHERE behavior_type = 4
        ) AS pair_purchase_count_observation,

        MIN(time) AS pair_first_action_time,

        MAX(time) AS pair_last_action_time,

        COUNT(
            DISTINCT CAST(time AS DATE)
        ) AS pair_active_days_observation,

        COUNT(
            DISTINCT time
        ) AS pair_active_hours_observation

    FROM step5_observation_events_7d

    GROUP BY
        user_id,
        item_id
)

SELECT
    user_id,

    item_id,

    item_category,

    item_category_count,

    pair_raw_action_count,

    pair_view_count_observation,

    pair_favorite_count_observation,

    pair_cart_count_observation,

    pair_purchase_count_observation,

    pair_first_action_time,

    pair_last_action_time,

    pair_active_days_observation,

    pair_active_hours_observation,

    GREATEST(
        pair_view_count_observation - 1,
        0
    ) AS pair_repeat_view_count_observation,

    DATE_DIFF(
        'hour',
        pair_last_action_time,
        TIMESTAMP '{feature_cutoff_sql}'
    ) AS pair_recency_hours

FROM pair_aggregation
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 94, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,

    SUM(pair_raw_action_count)
        AS restored_observation_actions,

    MIN(pair_recency_hours)
        AS minimum_recency_hours,

    MAX(pair_recency_hours)
        AS maximum_recency_hours,

    SUM(
        CASE
            WHEN item_category_count > 1
            THEN 1
            ELSE 0
        END
    ) AS multiple_category_pairs,

    SUM(
        CASE
            WHEN
                pair_view_count_observation
                + pair_favorite_count_observation
                + pair_cart_count_observation
                + pair_purchase_count_observation
                != pair_raw_action_count
            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                item_id

            FROM step5_user_item_base_7d

            GROUP BY
                user_id,
                item_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_keys

FROM step5_user_item_base_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 94, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS base_feature_rows,

    COUNT(label.purchase_label)
        AS matched_label_rows,

    COUNT(*) FILTER (
        WHERE label.purchase_label IS NULL
    ) AS missing_label_rows,

    SUM(
        COALESCE(
            label.purchase_label,
            0
        )
    ) AS matched_positive_labels

FROM step5_user_item_base_7d AS feature

LEFT JOIN read_parquet(
    '{step5_label_sql_path}'
) AS label

    ON feature.user_id = label.user_id
   AND feature.item_id = label.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 96, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_item_time_features_7d AS

SELECT
    user_id,

    item_id,

    MIN(item_category)
        AS item_category,

    MIN(time)
        AS pair_first_action_time,

    MAX(time)
        AS pair_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    ) AS pair_recency_hours,

    {pair_window_feature_sql}

FROM step5_observation_events_7d

GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 97, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,

    SUM(pair_total_actions_30d)
        AS restored_observation_actions,

    MIN(pair_recency_hours)
        AS minimum_recency_hours,

    MAX(pair_recency_hours)
        AS maximum_recency_hours,

    SUM(
        CASE
            WHEN pair_total_actions_1d
                 > pair_total_actions_3d

              OR pair_total_actions_3d
                 > pair_total_actions_7d

              OR pair_total_actions_7d
                 > pair_total_actions_14d

              OR pair_total_actions_14d
                 > pair_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                pair_view_count_1d
                + pair_favorite_count_1d
                + pair_cart_count_1d
                + pair_purchase_count_1d
                != pair_total_actions_1d

            OR
                pair_view_count_3d
                + pair_favorite_count_3d
                + pair_cart_count_3d
                + pair_purchase_count_3d
                != pair_total_actions_3d

            OR
                pair_view_count_7d
                + pair_favorite_count_7d
                + pair_cart_count_7d
                + pair_purchase_count_7d
                != pair_total_actions_7d

            OR
                pair_view_count_14d
                + pair_favorite_count_14d
                + pair_cart_count_14d
                + pair_purchase_count_14d
                != pair_total_actions_14d

            OR
                pair_view_count_30d
                + pair_favorite_count_30d
                + pair_cart_count_30d
                + pair_purchase_count_30d
                != pair_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                item_id

            FROM step5_user_item_time_features_7d

            GROUP BY
                user_id,
                item_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_keys

FROM step5_user_item_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 97, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE step5_user_item_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 99, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_time_features_7d AS

SELECT
    user_id,

    MIN(time)
        AS user_first_action_time,

    MAX(time)
        AS user_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    ) AS user_recency_hours,

    {user_window_feature_sql}

FROM step5_observation_events_7d

GROUP BY
    user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 100, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_feature_rows,

    SUM(user_total_actions_30d)
        AS restored_observation_actions,

    MIN(user_recency_hours)
        AS minimum_user_recency_hours,

    MAX(user_recency_hours)
        AS maximum_user_recency_hours,

    SUM(
        CASE
            WHEN user_total_actions_1d
                 > user_total_actions_3d

              OR user_total_actions_3d
                 > user_total_actions_7d

              OR user_total_actions_7d
                 > user_total_actions_14d

              OR user_total_actions_14d
                 > user_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                user_view_count_1d
                + user_favorite_count_1d
                + user_cart_count_1d
                + user_purchase_count_1d
                != user_total_actions_1d

            OR
                user_view_count_3d
                + user_favorite_count_3d
                + user_cart_count_3d
                + user_purchase_count_3d
                != user_total_actions_3d

            OR
                user_view_count_7d
                + user_favorite_count_7d
                + user_cart_count_7d
                + user_purchase_count_7d
                != user_total_actions_7d

            OR
                user_view_count_14d
                + user_favorite_count_14d
                + user_cart_count_14d
                + user_purchase_count_14d
                != user_total_actions_14d

            OR
                user_view_count_30d
                + user_favorite_count_30d
                + user_cart_count_30d
                + user_purchase_count_30d
                != user_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT user_id

            FROM step5_user_time_features_7d

            GROUP BY user_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_user_ids

FROM step5_user_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 100, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE step5_user_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 102, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_item_time_features_7d AS

SELECT
    item_id,

    MIN(item_category)
        AS item_category,

    COUNT(DISTINCT item_category)
        AS item_category_count,

    MIN(time)
        AS item_first_action_time,

    MAX(time)
        AS item_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    ) AS item_recency_hours,

    {item_window_feature_sql}

FROM step5_observation_events_7d

GROUP BY
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 103, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_feature_rows,

    SUM(item_total_actions_30d)
        AS restored_observation_actions,

    MIN(item_recency_hours)
        AS minimum_item_recency_hours,

    MAX(item_recency_hours)
        AS maximum_item_recency_hours,

    SUM(
        CASE
            WHEN item_category_count > 1
            THEN 1
            ELSE 0
        END
    ) AS multiple_category_items,

    SUM(
        CASE
            WHEN item_total_actions_1d
                 > item_total_actions_7d

              OR item_total_actions_7d
                 > item_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                item_view_count_1d
                + item_favorite_count_1d
                + item_cart_count_1d
                + item_purchase_count_1d
                != item_total_actions_1d

            OR
                item_view_count_7d
                + item_favorite_count_7d
                + item_cart_count_7d
                + item_purchase_count_7d
                != item_total_actions_7d

            OR
                item_view_count_30d
                + item_favorite_count_30d
                + item_cart_count_30d
                + item_purchase_count_30d
                != item_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT item_id

            FROM step5_item_time_features_7d

            GROUP BY item_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_item_ids

FROM step5_item_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 103, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE step5_item_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 105, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_category_time_features_7d AS

SELECT
    item_category,

    MIN(time)
        AS category_first_action_time,

    MAX(time)
        AS category_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    ) AS category_recency_hours,

    {category_window_feature_sql}

FROM step5_observation_events_7d

GROUP BY
    item_category
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 106, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS category_feature_rows,

    SUM(category_total_actions_30d)
        AS restored_observation_actions,

    SUM(category_unique_items_30d)
        AS restored_observation_items,

    MIN(category_recency_hours)
        AS minimum_category_recency_hours,

    MAX(category_recency_hours)
        AS maximum_category_recency_hours,

    SUM(
        CASE
            WHEN category_total_actions_1d
                 > category_total_actions_3d

              OR category_total_actions_3d
                 > category_total_actions_7d

              OR category_total_actions_7d
                 > category_total_actions_14d

              OR category_total_actions_14d
                 > category_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                category_view_count_1d
                + category_favorite_count_1d
                + category_cart_count_1d
                + category_purchase_count_1d
                != category_total_actions_1d

            OR
                category_view_count_3d
                + category_favorite_count_3d
                + category_cart_count_3d
                + category_purchase_count_3d
                != category_total_actions_3d

            OR
                category_view_count_7d
                + category_favorite_count_7d
                + category_cart_count_7d
                + category_purchase_count_7d
                != category_total_actions_7d

            OR
                category_view_count_14d
                + category_favorite_count_14d
                + category_cart_count_14d
                + category_purchase_count_14d
                != category_total_actions_14d

            OR
                category_view_count_30d
                + category_favorite_count_30d
                + category_cart_count_30d
                + category_purchase_count_30d
                != category_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT item_category

            FROM step5_category_time_features_7d

            GROUP BY item_category

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_categories

FROM step5_category_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 106, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE step5_category_time_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 108, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_category_features_7d AS

WITH user_category_aggregation AS (
    SELECT
        user_id,

        item_category,

        MIN(time)
            AS user_category_first_action_time,

        MAX(time)
            AS user_category_last_action_time,

        DATE_DIFF(
            'hour',
            MAX(time),
            TIMESTAMP '{feature_cutoff_sql}'
        ) AS user_category_recency_hours,

        {user_category_raw_sql}

    FROM step5_observation_events_7d

    GROUP BY
        user_id,
        item_category
),

joined_user_totals AS (
    SELECT
        category_feature.*,

        user_feature.user_total_actions_1d
            AS all_category_actions_1d,

        user_feature.user_total_actions_7d
            AS all_category_actions_7d,

        user_feature.user_total_actions_30d
            AS all_category_actions_30d

    FROM user_category_aggregation
        AS category_feature

    INNER JOIN step5_user_time_features_7d
        AS user_feature

        ON category_feature.user_id
           = user_feature.user_id
),

ranked_categories AS (
    SELECT
        *,

        ROW_NUMBER() OVER (
            PARTITION BY user_id

            ORDER BY
                user_category_total_actions_30d
                    DESC,

                item_category ASC
        ) AS user_category_preference_rank

    FROM joined_user_totals
)

SELECT
    user_id,

    item_category,

    user_category_preference_rank,

    user_category_first_action_time,

    user_category_last_action_time,

    user_category_recency_hours,

    user_category_total_actions_1d,

    user_category_view_count_1d,

    user_category_favorite_count_1d,

    user_category_cart_count_1d,

    user_category_purchase_count_1d,

    user_category_unique_items_1d,

    COALESCE(
        ROUND(
            100.0
            * user_category_total_actions_1d
            / NULLIF(
                all_category_actions_1d,
                0
            ),
            6
        ),
        0.0
    ) AS user_category_action_share_1d,

    user_category_total_actions_7d,

    user_category_view_count_7d,

    user_category_favorite_count_7d,

    user_category_cart_count_7d,

    user_category_purchase_count_7d,

    user_category_unique_items_7d,

    COALESCE(
        ROUND(
            100.0
            * user_category_total_actions_7d
            / NULLIF(
                all_category_actions_7d,
                0
            ),
            6
        ),
        0.0
    ) AS user_category_action_share_7d,

    user_category_total_actions_30d,

    user_category_view_count_30d,

    user_category_favorite_count_30d,

    user_category_cart_count_30d,

    user_category_purchase_count_30d,

    user_category_unique_items_30d,

    COALESCE(
        ROUND(
            100.0
            * user_category_total_actions_30d
            / NULLIF(
                all_category_actions_30d,
                0
            ),
            6
        ),
        0.0
    ) AS user_category_action_share_30d

FROM ranked_categories
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 109, SQL block 1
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
        AS minimum_recency_hours,

    MAX(user_category_recency_hours)
        AS maximum_recency_hours,

    SUM(
        CASE
            WHEN user_category_total_actions_1d
                 > user_category_total_actions_7d

              OR user_category_total_actions_7d
                 > user_category_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                user_category_view_count_1d
                + user_category_favorite_count_1d
                + user_category_cart_count_1d
                + user_category_purchase_count_1d
                != user_category_total_actions_1d

            OR
                user_category_view_count_7d
                + user_category_favorite_count_7d
                + user_category_cart_count_7d
                + user_category_purchase_count_7d
                != user_category_total_actions_7d

            OR
                user_category_view_count_30d
                + user_category_favorite_count_30d
                + user_category_cart_count_30d
                + user_category_purchase_count_30d
                != user_category_total_actions_30d

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    SUM(
        CASE
            WHEN user_category_action_share_1d
                 < 0

              OR user_category_action_share_1d
                 > 100.000001

              OR user_category_action_share_7d
                 < 0

              OR user_category_action_share_7d
                 > 100.000001

              OR user_category_action_share_30d
                 < 0

              OR user_category_action_share_30d
                 > 100.000001

            THEN 1
            ELSE 0
        END
    ) AS action_share_violations,

    SUM(
        CASE
            WHEN user_category_preference_rank = 1
            THEN 1
            ELSE 0
        END
    ) AS rank_one_rows,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                item_category

            FROM step5_user_category_features_7d

            GROUP BY
                user_id,
                item_category

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_keys

FROM step5_user_category_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 109, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE step5_user_category_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 111, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS candidate_pair_rows,

    SUM(
        CASE
            WHEN user_feature.user_id IS NULL
            THEN 1
            ELSE 0
        END
    ) AS missing_user_features,

    SUM(
        CASE
            WHEN item_feature.item_id IS NULL
            THEN 1
            ELSE 0
        END
    ) AS missing_item_features,

    SUM(
        CASE
            WHEN category_feature.item_category
                 IS NULL
            THEN 1
            ELSE 0
        END
    ) AS missing_category_features,

    SUM(
        CASE
            WHEN user_category_feature.user_id
                 IS NULL
            THEN 1
            ELSE 0
        END
    ) AS missing_user_category_features,

    SUM(
        CASE
            WHEN label.purchase_label IS NULL
            THEN 1
            ELSE 0
        END
    ) AS missing_labels,

    SUM(
        COALESCE(
            label.purchase_label,
            0
        )
    ) AS joined_positive_labels

FROM step5_user_item_time_features_7d
    AS pair_feature

LEFT JOIN step5_user_time_features_7d
    AS user_feature

    ON pair_feature.user_id
       = user_feature.user_id

LEFT JOIN step5_item_time_features_7d
    AS item_feature

    ON pair_feature.item_id
       = item_feature.item_id

LEFT JOIN step5_category_time_features_7d
    AS category_feature

    ON pair_feature.item_category
       = category_feature.item_category

LEFT JOIN step5_user_category_features_7d
    AS user_category_feature

    ON pair_feature.user_id
       = user_category_feature.user_id

   AND pair_feature.item_category
       = user_category_feature.item_category

LEFT JOIN read_parquet(
    '{step5_label_sql_path}'
) AS label

    ON pair_feature.user_id
       = label.user_id

   AND pair_feature.item_id
       = label.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 112, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_lifecycle_features_7d AS

WITH active_dates AS (
    SELECT DISTINCT
        user_id,

        CAST(time AS DATE)
            AS action_date

    FROM step5_observation_events_7d
),

numbered_dates AS (
    SELECT
        user_id,

        action_date,

        ROW_NUMBER() OVER (
            PARTITION BY user_id
            ORDER BY action_date
        ) AS date_sequence_number

    FROM active_dates
),

streak_groups AS (
    SELECT
        user_id,

        action_date,

        DATE_DIFF(
            'day',
            DATE '1970-01-01',
            action_date
        ) - date_sequence_number
            AS streak_group_id

    FROM numbered_dates
),

individual_streaks AS (
    SELECT
        user_id,

        streak_group_id,

        MIN(action_date)
            AS streak_start_date,

        MAX(action_date)
            AS streak_end_date,

        COUNT(*)
            AS streak_days

    FROM streak_groups

    GROUP BY
        user_id,
        streak_group_id
),

ranked_streaks AS (
    SELECT
        *,

        ROW_NUMBER() OVER (
            PARTITION BY user_id

            ORDER BY
                streak_end_date DESC
        ) AS latest_streak_rank

    FROM individual_streaks
),

user_streak_summary AS (
    SELECT
        user_id,

        MAX(streak_days)
            AS maximum_streak_days,

        COUNT(*)
            AS streak_count,

        AVG(streak_days)
            AS average_streak_days,

        MAX(
            CASE
                WHEN latest_streak_rank = 1
                THEN streak_days
            END
        ) AS latest_streak_days,

        MAX(streak_end_date)
            AS latest_streak_end_date

    FROM ranked_streaks

    GROUP BY
        user_id
)

SELECT
    user_feature.user_id,

    user_feature.user_last_action_time,

    streak.maximum_streak_days
        AS user_max_consecutive_active_days_30d,

    CASE
        WHEN streak.latest_streak_end_date
             = CAST(
                 TIMESTAMP '{feature_cutoff_sql}'
                 AS DATE
               ) - 1

        THEN streak.latest_streak_days

        ELSE 0
    END AS
        user_current_consecutive_active_days,

    streak.streak_count
        AS user_active_streak_count_30d,

    ROUND(
        streak.average_streak_days,
        6
    ) AS user_avg_active_streak_days_30d

FROM step5_user_time_features_7d
    AS user_feature

INNER JOIN user_streak_summary
    AS streak

    ON user_feature.user_id
       = streak.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 113, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_rows,

    MIN(
        user_max_consecutive_active_days_30d
    ) AS minimum_max_streak_days,

    MAX(
        user_max_consecutive_active_days_30d
    ) AS maximum_max_streak_days,

    MIN(
        user_current_consecutive_active_days
    ) AS minimum_current_streak_days,

    MAX(
        user_current_consecutive_active_days
    ) AS maximum_current_streak_days,

    SUM(
        CASE
            WHEN
                user_current_consecutive_active_days
                >
                user_max_consecutive_active_days_30d

            THEN 1
            ELSE 0
        END
    ) AS streak_relation_violations,

    SUM(
        CASE
            WHEN
                user_current_consecutive_active_days
                > 0

            AND CAST(
                user_last_action_time AS DATE
            ) != CAST(
                TIMESTAMP '{feature_cutoff_sql}'
                AS DATE
            ) - 1

            THEN 1
            ELSE 0
        END
    ) AS stale_current_streak_violations,

    SUM(
        CASE
            WHEN ABS(
                user_avg_active_streak_days_30d
                * user_active_streak_count_30d
                - user_time.user_active_days_30d
            ) > 0.0001

            THEN 1
            ELSE 0
        END
    ) AS active_day_reconciliation_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT user_id

            FROM step5_user_lifecycle_features_7d

            GROUP BY user_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_user_ids

FROM step5_user_lifecycle_features_7d
    AS lifecycle

INNER JOIN step5_user_time_features_7d
    AS user_time

    ON lifecycle.user_id
       = user_time.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 113, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE step5_user_lifecycle_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 114, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_rows,

    MIN(
        lifecycle.user_max_consecutive_active_days_30d
    ) AS minimum_max_streak_days,

    MAX(
        lifecycle.user_max_consecutive_active_days_30d
    ) AS maximum_max_streak_days,

    MIN(
        lifecycle.user_current_consecutive_active_days
    ) AS minimum_current_streak_days,

    MAX(
        lifecycle.user_current_consecutive_active_days
    ) AS maximum_current_streak_days,

    SUM(
        CASE
            WHEN
                lifecycle.user_current_consecutive_active_days
                >
                lifecycle.user_max_consecutive_active_days_30d

            THEN 1
            ELSE 0
        END
    ) AS streak_relation_violations,

    SUM(
        CASE
            WHEN
                lifecycle.user_current_consecutive_active_days
                > 0

            AND CAST(
                lifecycle.user_last_action_time
                AS DATE
            ) != CAST(
                TIMESTAMP '{feature_cutoff_sql}'
                AS DATE
            ) - 1

            THEN 1
            ELSE 0
        END
    ) AS stale_current_streak_violations,

    SUM(
        CASE
            WHEN ABS(
                lifecycle.user_avg_active_streak_days_30d
                * lifecycle.user_active_streak_count_30d
                - user_time.user_active_days_30d
            ) > 0.0001

            THEN 1
            ELSE 0
        END
    ) AS active_day_reconciliation_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT user_id

            FROM step5_user_lifecycle_features_7d

            GROUP BY user_id

            HAVING COUNT(*) > 1
        )
    ) AS duplicate_user_ids

FROM step5_user_lifecycle_features_7d
    AS lifecycle

INNER JOIN step5_user_time_features_7d
    AS user_time

    ON lifecycle.user_id
       = user_time.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 114, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE step5_user_lifecycle_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 115, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE step5_item_lifecycle_features_7d AS

WITH weighted_events AS (
    SELECT
        item_id,
        time,
        behavior_type,

        -- 不同行为的业务权重
        CASE
            WHEN behavior_type = 1 THEN 1.0
            WHEN behavior_type = 2 THEN 2.0
            WHEN behavior_type = 3 THEN 3.0
            WHEN behavior_type = 4 THEN 4.0
            ELSE 0.0
        END AS behavior_weight,

        -- 当前行为距离特征截止时间的小时数
        DATE_DIFF(
            'hour',
            time,
            TIMESTAMP '{feature_cutoff_sql}'
        ) AS action_age_hours

    FROM step5_observation_events_7d
),

item_aggregation AS (
    SELECT
        item_id,

        MIN(time) AS item_first_action_time,
        MAX(time) AS item_last_action_time,

        -- 商品从第一次到最后一次出现所跨越的自然天数
        DATE_DIFF(
            'day',
            CAST(MIN(time) AS DATE),
            CAST(MAX(time) AS DATE)
        ) + 1 AS item_active_span_days_30d,

        -- 商品实际有行为记录的天数
        COUNT(DISTINCT CAST(time AS DATE))
            AS item_active_days_30d,

        -- 整个可用观察期的加权热度
        SUM(behavior_weight)
            AS item_weighted_heat_30d,

        -- 最近7天加权热度
        SUM(
            CASE
                WHEN time >=
                     TIMESTAMP '{feature_cutoff_sql}'
                     - INTERVAL '7 days'
                THEN behavior_weight
                ELSE 0.0
            END
        ) AS item_weighted_heat_7d,

        -- 最近7天之前的17天加权热度
        SUM(
            CASE
                WHEN time <
                     TIMESTAMP '{feature_cutoff_sql}'
                     - INTERVAL '7 days'
                THEN behavior_weight
                ELSE 0.0
            END
        ) AS item_weighted_heat_prior_17d,

        -- 7天半衰期的时间衰减热度
        SUM(
            behavior_weight
            * EXP(
                -LN(2.0)
                * action_age_hours
                / 168.0
            )
        ) AS item_decayed_heat_score_7d

    FROM weighted_events
    GROUP BY item_id
)

SELECT
    item_id,
    item_first_action_time,
    item_last_action_time,
    item_active_span_days_30d,
    item_active_days_30d,
    item_weighted_heat_30d,
    item_weighted_heat_7d,
    item_weighted_heat_prior_17d,
    item_decayed_heat_score_7d,

    -- 衰减后热度占原始加权热度的比例
    item_decayed_heat_score_7d
    / NULLIF(item_weighted_heat_30d, 0)
        AS item_heat_decay_coefficient_7d,

    -- 最近7天热度占整个观察期热度的比例
    item_weighted_heat_7d
    / NULLIF(item_weighted_heat_30d, 0)
    * 100.0
        AS item_recent_heat_share_pct_7d,

    -- 最近7天日均热度与此前17天日均热度的比值
    -- 加1用于避免此前热度为0时出现除零
    (
        (item_weighted_heat_7d + 1.0) / 7.0
    )
    /
    (
        (item_weighted_heat_prior_17d + 1.0) / 17.0
    )
        AS item_heat_trend_ratio_7d_vs_prior_17d

FROM item_aggregation
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 115, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_rows
FROM step5_item_lifecycle_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 115, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*) AS column_count
FROM pragma_table_info(
    'step5_item_lifecycle_features_7d'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 115, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM step5_item_lifecycle_features_7d
ORDER BY item_decayed_heat_score_7d DESC
LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 116, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
UPDATE step5_item_lifecycle_features_7d

SET item_heat_trend_ratio_7d_vs_prior_17d =
    (
        item_weighted_heat_7d / 7.0 + 1.0
    )
    /
    (
        item_weighted_heat_prior_17d / 17.0 + 1.0
    )
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 116, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_rows,

    MIN(item_active_span_days_30d)
        AS minimum_active_span_days,

    MAX(item_active_span_days_30d)
        AS maximum_active_span_days,

    MIN(item_active_days_30d)
        AS minimum_active_days,

    MAX(item_active_days_30d)
        AS maximum_active_days,

    MIN(item_heat_decay_coefficient_7d)
        AS minimum_decay_coefficient,

    MAX(item_heat_decay_coefficient_7d)
        AS maximum_decay_coefficient,

    MIN(item_recent_heat_share_pct_7d)
        AS minimum_recent_heat_share_pct,

    MAX(item_recent_heat_share_pct_7d)
        AS maximum_recent_heat_share_pct,

    MIN(item_heat_trend_ratio_7d_vs_prior_17d)
        AS minimum_heat_trend_ratio,

    MAX(item_heat_trend_ratio_7d_vs_prior_17d)
        AS maximum_heat_trend_ratio,

    -- 活跃天数不能超过首尾时间跨度
    SUM(
        CASE
            WHEN item_active_days_30d >
                 item_active_span_days_30d
            THEN 1
            ELSE 0
        END
    ) AS active_day_span_violations,

    -- 整体热度应等于最近7天加此前17天
    SUM(
        CASE
            WHEN ABS(
                item_weighted_heat_30d
                - item_weighted_heat_7d
                - item_weighted_heat_prior_17d
            ) > 0.000001
            THEN 1
            ELSE 0
        END
    ) AS heat_reconciliation_violations,

    -- 衰减热度应在0和原始热度之间
    SUM(
        CASE
            WHEN item_decayed_heat_score_7d < 0
              OR item_decayed_heat_score_7d >
                 item_weighted_heat_30d + 0.000001
            THEN 1
            ELSE 0
        END
    ) AS decayed_score_violations,

    -- 衰减系数应在0到1之间
    SUM(
        CASE
            WHEN item_heat_decay_coefficient_7d < 0
              OR item_heat_decay_coefficient_7d > 1
            THEN 1
            ELSE 0
        END
    ) AS decay_coefficient_range_violations,

    -- 最近热度占比应在0%到100%之间
    SUM(
        CASE
            WHEN item_recent_heat_share_pct_7d < 0
              OR item_recent_heat_share_pct_7d > 100
            THEN 1
            ELSE 0
        END
    ) AS recent_heat_share_violations,

    -- 特征不能使用截止时间及之后的数据
    SUM(
        CASE
            WHEN item_last_action_time >=
                 TIMESTAMP '{feature_cutoff_sql}'
            THEN 1
            ELSE 0
        END
    ) AS feature_time_leakage_violations,

    -- 检查关键数值是否缺失或为无限值
    SUM(
        CASE
            WHEN item_decayed_heat_score_7d IS NULL
              OR item_heat_decay_coefficient_7d IS NULL
              OR item_recent_heat_share_pct_7d IS NULL
              OR item_heat_trend_ratio_7d_vs_prior_17d IS NULL
              OR NOT ISFINITE(item_decayed_heat_score_7d)
              OR NOT ISFINITE(item_heat_decay_coefficient_7d)
              OR NOT ISFINITE(item_recent_heat_share_pct_7d)
              OR NOT ISFINITE(
                     item_heat_trend_ratio_7d_vs_prior_17d
                 )
            THEN 1
            ELSE 0
        END
    ) AS invalid_numeric_rows,

    COUNT(*) - COUNT(DISTINCT item_id)
        AS duplicate_item_ids

FROM step5_item_lifecycle_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 117, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_item_sequence_features_7d AS

WITH hourly_behavior_state AS (
    SELECT
        user_id,
        item_id,
        time,

        -- 同一小时原始行为记录数
        COUNT(*) AS hourly_raw_action_count,

        -- 同一小时保留最高意向行为
        MAX(behavior_type) AS behavior_stage

    FROM step5_observation_events_7d

    GROUP BY
        user_id,
        item_id,
        time
),

ordered_behavior_state AS (
    SELECT
        user_id,
        item_id,
        time,
        hourly_raw_action_count,
        behavior_stage,

        -- 上一个活跃小时
        LAG(time) OVER (
            PARTITION BY user_id, item_id
            ORDER BY time
        ) AS previous_time,

        -- 上一个活跃小时的行为阶段
        LAG(behavior_stage) OVER (
            PARTITION BY user_id, item_id
            ORDER BY time
        ) AS previous_behavior_stage,

        -- 倒序编号为1的记录就是最后一次行为
        ROW_NUMBER() OVER (
            PARTITION BY user_id, item_id
            ORDER BY time DESC
        ) AS reverse_time_order

    FROM hourly_behavior_state
),

behavior_transition AS (
    SELECT
        *,

        -- 当前行为与上一次行为之间的小时数
        CASE
            WHEN previous_time IS NULL THEN NULL
            ELSE DATE_DIFF(
                'hour',
                previous_time,
                time
            )
        END AS gap_hours

    FROM ordered_behavior_state
),

sequence_aggregation AS (
    SELECT
        user_id,
        item_id,

        MIN(time) AS pair_sequence_first_time,
        MAX(time) AS pair_sequence_last_time,

        -- 原始行为总数
        SUM(hourly_raw_action_count)
            AS pair_raw_action_count,

        -- 出现行为的不同小时数
        COUNT(*)
            AS pair_distinct_active_hours,

        -- 第一次到最后一次行为所跨越的小时数
        DATE_DIFF(
            'hour',
            MIN(time),
            MAX(time)
        ) AS pair_first_to_last_span_hours,

        -- 相邻行为平均时间间隔
        COALESCE(
            AVG(gap_hours)
                FILTER (
                    WHERE previous_time IS NOT NULL
                ),
            0.0
        ) AS pair_avg_gap_hours,

        -- 相邻行为时间间隔中位数
        COALESCE(
            MEDIAN(gap_hours)
                FILTER (
                    WHERE previous_time IS NOT NULL
                ),
            0.0
        ) AS pair_median_gap_hours,

        -- 最后两次行为之间的时间间隔
        MAX(
            CASE
                WHEN reverse_time_order = 1
                THEN COALESCE(gap_hours, 0)
                ELSE 0
            END
        ) AS pair_last_gap_hours,

        -- 第一次行为阶段
        ARG_MIN(behavior_stage, time)
            AS pair_first_behavior_stage,

        -- 最后一次行为阶段
        ARG_MAX(behavior_stage, time)
            AS pair_last_behavior_stage,

        -- 相同行为阶段跳转，例如浏览→浏览
        SUM(
            CASE
                WHEN previous_behavior_stage IS NOT NULL
                 AND behavior_stage =
                     previous_behavior_stage
                THEN 1
                ELSE 0
            END
        ) AS pair_same_stage_transition_count,

        -- 正向跳转，例如浏览→收藏、浏览→加购
        SUM(
            CASE
                WHEN previous_behavior_stage IS NOT NULL
                 AND behavior_stage >
                     previous_behavior_stage
                THEN 1
                ELSE 0
            END
        ) AS pair_forward_stage_transition_count,

        -- 反向跳转，例如加购→浏览
        SUM(
            CASE
                WHEN previous_behavior_stage IS NOT NULL
                 AND behavior_stage <
                     previous_behavior_stage
                THEN 1
                ELSE 0
            END
        ) AS pair_reverse_stage_transition_count,

        -- 浏览→收藏
        SUM(
            CASE
                WHEN previous_behavior_stage = 1
                 AND behavior_stage = 2
                THEN 1
                ELSE 0
            END
        ) AS pair_view_to_favorite_count,

        -- 浏览→加购
        SUM(
            CASE
                WHEN previous_behavior_stage = 1
                 AND behavior_stage = 3
                THEN 1
                ELSE 0
            END
        ) AS pair_view_to_cart_count,

        -- 浏览→购买
        SUM(
            CASE
                WHEN previous_behavior_stage = 1
                 AND behavior_stage = 4
                THEN 1
                ELSE 0
            END
        ) AS pair_view_to_purchase_count,

        -- 收藏→加购
        SUM(
            CASE
                WHEN previous_behavior_stage = 2
                 AND behavior_stage = 3
                THEN 1
                ELSE 0
            END
        ) AS pair_favorite_to_cart_count,

        -- 收藏→购买
        SUM(
            CASE
                WHEN previous_behavior_stage = 2
                 AND behavior_stage = 4
                THEN 1
                ELSE 0
            END
        ) AS pair_favorite_to_purchase_count,

        -- 加购→购买
        SUM(
            CASE
                WHEN previous_behavior_stage = 3
                 AND behavior_stage = 4
                THEN 1
                ELSE 0
            END
        ) AS pair_cart_to_purchase_count

    FROM behavior_transition

    GROUP BY
        user_id,
        item_id
)

SELECT
    *,

    -- 相同阶段跳转占全部跳转的比例
    CASE
        WHEN pair_distinct_active_hours <= 1
        THEN 0.0
        ELSE
            pair_same_stage_transition_count
            * 100.0
            / (pair_distinct_active_hours - 1)
    END AS pair_same_stage_transition_pct,

    -- 正向阶段跳转占全部跳转的比例
    CASE
        WHEN pair_distinct_active_hours <= 1
        THEN 0.0
        ELSE
            pair_forward_stage_transition_count
            * 100.0
            / (pair_distinct_active_hours - 1)
    END AS pair_forward_stage_transition_pct

FROM sequence_aggregation
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 117, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS pair_rows,

    SUM(pair_raw_action_count)
        AS restored_observation_actions,

    MIN(pair_distinct_active_hours)
        AS minimum_distinct_active_hours,

    MAX(pair_distinct_active_hours)
        AS maximum_distinct_active_hours

FROM step5_user_item_sequence_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 117, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*) AS column_count

FROM pragma_table_info(
    'step5_user_item_sequence_features_7d'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 117, SQL block 4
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

FROM step5_user_item_sequence_features_7d

ORDER BY
    pair_distinct_active_hours DESC,
    pair_raw_action_count DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 118, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS pair_rows,

    SUM(pair_raw_action_count)
        AS restored_observation_actions,

    MIN(pair_distinct_active_hours)
        AS minimum_distinct_active_hours,

    MAX(pair_distinct_active_hours)
        AS maximum_distinct_active_hours,

    MIN(pair_first_to_last_span_hours)
        AS minimum_pair_span_hours,

    MAX(pair_first_to_last_span_hours)
        AS maximum_pair_span_hours,

    MIN(pair_avg_gap_hours)
        AS minimum_average_gap_hours,

    MAX(pair_avg_gap_hours)
        AS maximum_average_gap_hours,

    -- 原始行为数不能小于不同活跃小时数
    SUM(
        CASE
            WHEN pair_raw_action_count <
                 pair_distinct_active_hours
            THEN 1
            ELSE 0
        END
    ) AS raw_action_hour_violations,

    -- 首次时间不能晚于末次时间
    SUM(
        CASE
            WHEN pair_sequence_first_time >
                 pair_sequence_last_time
            THEN 1
            ELSE 0
        END
    ) AS sequence_time_order_violations,

    -- 间隔不能小于0，也不能超过整个行为跨度
    SUM(
        CASE
            WHEN pair_avg_gap_hours < 0
              OR pair_median_gap_hours < 0
              OR pair_last_gap_hours < 0
              OR pair_avg_gap_hours >
                 pair_first_to_last_span_hours
              OR pair_median_gap_hours >
                 pair_first_to_last_span_hours
              OR pair_last_gap_hours >
                 pair_first_to_last_span_hours
            THEN 1
            ELSE 0
        END
    ) AS gap_range_violations,

    -- 只有一个活跃小时的组合，所有间隔都应为0
    SUM(
        CASE
            WHEN pair_distinct_active_hours = 1
             AND (
                    pair_first_to_last_span_hours <> 0
                 OR pair_avg_gap_hours <> 0
                 OR pair_median_gap_hours <> 0
                 OR pair_last_gap_hours <> 0
             )
            THEN 1
            ELSE 0
        END
    ) AS single_hour_gap_violations,

    -- 跳转总数应等于不同活跃小时数减1
    SUM(
        CASE
            WHEN (
                pair_same_stage_transition_count
                + pair_forward_stage_transition_count
                + pair_reverse_stage_transition_count
            ) <> pair_distinct_active_hours - 1
            THEN 1
            ELSE 0
        END
    ) AS transition_reconciliation_violations,

    -- 六类具体正向跳转之和应等于全部正向跳转数
    SUM(
        CASE
            WHEN (
                pair_view_to_favorite_count
                + pair_view_to_cart_count
                + pair_view_to_purchase_count
                + pair_favorite_to_cart_count
                + pair_favorite_to_purchase_count
                + pair_cart_to_purchase_count
            ) <> pair_forward_stage_transition_count
            THEN 1
            ELSE 0
        END
    ) AS forward_transition_detail_violations,

    -- 首次和末次行为阶段必须在1到4之间
    SUM(
        CASE
            WHEN pair_first_behavior_stage NOT BETWEEN 1 AND 4
              OR pair_last_behavior_stage NOT BETWEEN 1 AND 4
            THEN 1
            ELSE 0
        END
    ) AS behavior_stage_range_violations,

    -- 两个跳转比例必须位于0%到100%之间
    SUM(
        CASE
            WHEN pair_same_stage_transition_pct < 0
              OR pair_same_stage_transition_pct > 100
              OR pair_forward_stage_transition_pct < 0
              OR pair_forward_stage_transition_pct > 100
            THEN 1
            ELSE 0
        END
    ) AS transition_percentage_range_violations,

    -- 相同阶段跳转比例必须能由次数还原
    SUM(
        CASE
            WHEN pair_distinct_active_hours = 1
             AND pair_same_stage_transition_pct <> 0
            THEN 1

            WHEN pair_distinct_active_hours > 1
             AND ABS(
                 pair_same_stage_transition_pct
                 -
                 (
                     pair_same_stage_transition_count
                     * 100.0
                     / (pair_distinct_active_hours - 1)
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS same_stage_percentage_violations,

    -- 正向跳转比例必须能由次数还原
    SUM(
        CASE
            WHEN pair_distinct_active_hours = 1
             AND pair_forward_stage_transition_pct <> 0
            THEN 1

            WHEN pair_distinct_active_hours > 1
             AND ABS(
                 pair_forward_stage_transition_pct
                 -
                 (
                     pair_forward_stage_transition_count
                     * 100.0
                     / (pair_distinct_active_hours - 1)
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS forward_percentage_violations,

    -- 所有特征必须来自特征截止时间之前
    SUM(
        CASE
            WHEN pair_sequence_last_time >=
                 TIMESTAMP '{feature_cutoff_sql}'
            THEN 1
            ELSE 0
        END
    ) AS feature_time_leakage_violations,

    -- 检查关键数值字段是否缺失或为无限值
    SUM(
        CASE
            WHEN pair_raw_action_count IS NULL
              OR pair_distinct_active_hours IS NULL
              OR pair_first_to_last_span_hours IS NULL
              OR pair_avg_gap_hours IS NULL
              OR pair_median_gap_hours IS NULL
              OR pair_last_gap_hours IS NULL
              OR pair_first_behavior_stage IS NULL
              OR pair_last_behavior_stage IS NULL
              OR pair_same_stage_transition_pct IS NULL
              OR pair_forward_stage_transition_pct IS NULL
              OR NOT ISFINITE(pair_avg_gap_hours)
              OR NOT ISFINITE(pair_median_gap_hours)
              OR NOT ISFINITE(pair_same_stage_transition_pct)
              OR NOT ISFINITE(pair_forward_stage_transition_pct)
            THEN 1
            ELSE 0
        END
    ) AS invalid_numeric_rows,

    -- user_id和item_id的组合必须唯一
    COUNT(*)
    - COUNT(DISTINCT (user_id, item_id))
        AS duplicate_keys

FROM step5_user_item_sequence_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 119, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_business_features_7d AS

WITH user_pair_statistics AS (
    SELECT
        user_id,

        -- 用户历史接触过的商品组合数量
        COUNT(*) AS user_item_pair_count_30d,

        -- 有浏览行为的商品组合数量
        SUM(
            CASE
                WHEN pair_view_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_viewed_item_pairs_30d,

        -- 有收藏行为的商品组合数量
        SUM(
            CASE
                WHEN pair_favorite_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_favorited_item_pairs_30d,

        -- 有加购行为的商品组合数量
        SUM(
            CASE
                WHEN pair_cart_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_carted_item_pairs_30d,

        -- 有购买行为的商品组合数量
        SUM(
            CASE
                WHEN pair_purchase_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_purchased_item_pairs_30d,

        -- 同时发生过浏览和收藏的商品组合数量
        SUM(
            CASE
                WHEN pair_view_count_30d > 0
                 AND pair_favorite_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_view_favorite_pairs_30d,

        -- 同时发生过浏览和加购的商品组合数量
        SUM(
            CASE
                WHEN pair_view_count_30d > 0
                 AND pair_cart_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_view_cart_pairs_30d,

        -- 同时发生过浏览和购买的商品组合数量
        SUM(
            CASE
                WHEN pair_view_count_30d > 0
                 AND pair_purchase_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_view_purchase_pairs_30d,

        -- 同时发生过收藏和加购的商品组合数量
        SUM(
            CASE
                WHEN pair_favorite_count_30d > 0
                 AND pair_cart_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_favorite_cart_pairs_30d,

        -- 同时发生过加购和购买的商品组合数量
        SUM(
            CASE
                WHEN pair_cart_count_30d > 0
                 AND pair_purchase_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS user_cart_purchase_pairs_30d

    FROM step5_user_item_time_features_7d

    GROUP BY user_id
),

user_business_base AS (
    SELECT
        user_time.user_id,

        user_time.user_recency_hours,
        user_time.user_total_actions_30d,
        user_time.user_purchase_count_30d,
        user_time.user_active_days_30d,

        pair_stats.user_item_pair_count_30d,
        pair_stats.user_viewed_item_pairs_30d,
        pair_stats.user_favorited_item_pairs_30d,
        pair_stats.user_carted_item_pairs_30d,
        pair_stats.user_purchased_item_pairs_30d,
        pair_stats.user_view_favorite_pairs_30d,
        pair_stats.user_view_cart_pairs_30d,
        pair_stats.user_view_purchase_pairs_30d,
        pair_stats.user_favorite_cart_pairs_30d,
        pair_stats.user_cart_purchase_pairs_30d

    FROM step5_user_time_features_7d AS user_time

    INNER JOIN user_pair_statistics AS pair_stats
        ON user_time.user_id = pair_stats.user_id
),

user_percentile_rank AS (
    SELECT
        *,

        -- Recency越小越好
        PERCENT_RANK() OVER (
            ORDER BY user_recency_hours
        ) AS recency_percentile,

        -- 行为总数越大越好
        PERCENT_RANK() OVER (
            ORDER BY user_total_actions_30d
        ) AS frequency_percentile,

        -- 购买次数越大越好
        PERCENT_RANK() OVER (
            ORDER BY user_purchase_count_30d
        ) AS purchase_percentile

    FROM user_business_base
),

user_rfm_score AS (
    SELECT
        *,

        -- R评分：最近活跃的用户得分较高
        CAST(
            LEAST(
                5,
                GREATEST(
                    1,
                    FLOOR(
                        5 * (1 - recency_percentile)
                    ) + 1
                )
            ) AS INTEGER
        ) AS user_r_score,

        -- F评分：行为次数多的用户得分较高
        CAST(
            LEAST(
                5,
                GREATEST(
                    1,
                    FLOOR(
                        5 * frequency_percentile
                    ) + 1
                )
            ) AS INTEGER
        ) AS user_f_score,

        -- M代理评分：购买次数多的用户得分较高
        CAST(
            LEAST(
                5,
                GREATEST(
                    1,
                    FLOOR(
                        5 * purchase_percentile
                    ) + 1
                )
            ) AS INTEGER
        ) AS user_m_purchase_proxy_score

    FROM user_percentile_rank
),

user_rfm_total AS (
    SELECT
        *,

        user_r_score
        + user_f_score
        + user_m_purchase_proxy_score
            AS user_rfm_proxy_score

    FROM user_rfm_score
)

SELECT
    user_id,
    user_recency_hours,
    user_total_actions_30d,
    user_purchase_count_30d,
    user_active_days_30d,

    user_item_pair_count_30d,
    user_viewed_item_pairs_30d,
    user_favorited_item_pairs_30d,
    user_carted_item_pairs_30d,
    user_purchased_item_pairs_30d,

    user_view_favorite_pairs_30d,
    user_view_cart_pairs_30d,
    user_view_purchase_pairs_30d,
    user_cart_purchase_pairs_30d,

    user_r_score,
    user_f_score,
    user_m_purchase_proxy_score,
    user_rfm_proxy_score,

    -- 根据RFM总分进行用户分群
    CASE
        WHEN user_rfm_proxy_score >= 13
            THEN '核心活跃购买用户'

        WHEN user_rfm_proxy_score >= 10
            THEN '潜力用户'

        WHEN user_rfm_proxy_score >= 7
            THEN '一般用户'

        ELSE '低活跃用户'
    END AS user_rfm_proxy_segment,

    -- 浏览商品组合中，同时收藏的比例
    CASE
        WHEN user_viewed_item_pairs_30d = 0
        THEN 0.0
        ELSE
            user_view_favorite_pairs_30d
            * 100.0
            / user_viewed_item_pairs_30d
    END AS user_view_to_favorite_rate_pct_30d,

    -- 收藏商品组合中，同时加购的比例
    CASE
        WHEN user_favorited_item_pairs_30d = 0
        THEN 0.0
        ELSE
            user_favorite_cart_pairs_30d
            * 100.0
            / user_favorited_item_pairs_30d
    END AS user_favorite_to_cart_rate_pct_30d,

    -- 加购商品组合中，同时购买的比例
    CASE
        WHEN user_carted_item_pairs_30d = 0
        THEN 0.0
        ELSE
            user_cart_purchase_pairs_30d
            * 100.0
            / user_carted_item_pairs_30d
    END AS user_cart_to_purchase_rate_pct_30d,

    -- 浏览商品组合中，同时购买的比例
    CASE
        WHEN user_viewed_item_pairs_30d = 0
        THEN 0.0
        ELSE
            user_view_purchase_pairs_30d
            * 100.0
            / user_viewed_item_pairs_30d
    END AS user_view_to_purchase_rate_pct_30d

FROM user_rfm_total
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 119, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_rows,

    SUM(user_item_pair_count_30d)
        AS restored_user_item_pairs,

    MIN(user_rfm_proxy_score)
        AS minimum_rfm_proxy_score,

    MAX(user_rfm_proxy_score)
        AS maximum_rfm_proxy_score

FROM step5_user_business_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 119, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*) AS column_count

FROM pragma_table_info(
    'step5_user_business_features_7d'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 119, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    user_recency_hours,
    user_total_actions_30d,
    user_purchase_count_30d,
    user_active_days_30d,
    user_r_score,
    user_f_score,
    user_m_purchase_proxy_score,
    user_rfm_proxy_score,
    user_rfm_proxy_segment,
    user_view_to_favorite_rate_pct_30d,
    user_favorite_to_cart_rate_pct_30d,
    user_cart_to_purchase_rate_pct_30d,
    user_view_to_purchase_rate_pct_30d

FROM step5_user_business_features_7d

ORDER BY
    user_rfm_proxy_score DESC,
    user_purchase_count_30d DESC,
    user_total_actions_30d DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 120, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH favorite_cart_reference AS (
    SELECT
        user_id,

        -- 重新计算同时收藏和加购的商品组合数，
        -- 用于校验收藏→加购代理率
        SUM(
            CASE
                WHEN pair_favorite_count_30d > 0
                 AND pair_cart_count_30d > 0
                THEN 1
                ELSE 0
            END
        ) AS reference_favorite_cart_pairs

    FROM step5_user_item_time_features_7d

    GROUP BY user_id
)

SELECT
    COUNT(*) AS user_rows,

    SUM(business.user_item_pair_count_30d)
        AS restored_user_item_pairs,

    MIN(business.user_r_score)
        AS minimum_r_score,

    MAX(business.user_r_score)
        AS maximum_r_score,

    MIN(business.user_f_score)
        AS minimum_f_score,

    MAX(business.user_f_score)
        AS maximum_f_score,

    MIN(business.user_m_purchase_proxy_score)
        AS minimum_m_proxy_score,

    MAX(business.user_m_purchase_proxy_score)
        AS maximum_m_proxy_score,

    MIN(business.user_rfm_proxy_score)
        AS minimum_rfm_proxy_score,

    MAX(business.user_rfm_proxy_score)
        AS maximum_rfm_proxy_score,

    -- R、F、M单项分数必须位于1到5之间
    SUM(
        CASE
            WHEN business.user_r_score NOT BETWEEN 1 AND 5
              OR business.user_f_score NOT BETWEEN 1 AND 5
              OR business.user_m_purchase_proxy_score
                 NOT BETWEEN 1 AND 5
            THEN 1
            ELSE 0
        END
    ) AS individual_score_range_violations,

    -- RFM总分必须等于三个分项之和
    SUM(
        CASE
            WHEN business.user_rfm_proxy_score
                 <>
                 business.user_r_score
                 + business.user_f_score
                 + business.user_m_purchase_proxy_score
            THEN 1
            ELSE 0
        END
    ) AS rfm_score_reconciliation_violations,

    -- RFM总分必须位于3到15之间
    SUM(
        CASE
            WHEN business.user_rfm_proxy_score
                 NOT BETWEEN 3 AND 15
            THEN 1
            ELSE 0
        END
    ) AS total_score_range_violations,

    -- 检查用户分群是否与总分对应
    SUM(
        CASE
            WHEN business.user_rfm_proxy_score >= 13
             AND business.user_rfm_proxy_segment
                 <> '核心活跃购买用户'
            THEN 1

            WHEN business.user_rfm_proxy_score
                 BETWEEN 10 AND 12
             AND business.user_rfm_proxy_segment
                 <> '潜力用户'
            THEN 1

            WHEN business.user_rfm_proxy_score
                 BETWEEN 7 AND 9
             AND business.user_rfm_proxy_segment
                 <> '一般用户'
            THEN 1

            WHEN business.user_rfm_proxy_score <= 6
             AND business.user_rfm_proxy_segment
                 <> '低活跃用户'
            THEN 1

            ELSE 0
        END
    ) AS rfm_segment_violations,

    -- 各类商品组合数量不能超过用户总商品组合数
    SUM(
        CASE
            WHEN business.user_viewed_item_pairs_30d >
                 business.user_item_pair_count_30d
              OR business.user_favorited_item_pairs_30d >
                 business.user_item_pair_count_30d
              OR business.user_carted_item_pairs_30d >
                 business.user_item_pair_count_30d
              OR business.user_purchased_item_pairs_30d >
                 business.user_item_pair_count_30d
            THEN 1
            ELSE 0
        END
    ) AS pair_count_range_violations,

    -- 两种行为的交集不能超过任意一个单独集合
    SUM(
        CASE
            WHEN business.user_view_favorite_pairs_30d >
                 LEAST(
                     business.user_viewed_item_pairs_30d,
                     business.user_favorited_item_pairs_30d
                 )

              OR business.user_view_cart_pairs_30d >
                 LEAST(
                     business.user_viewed_item_pairs_30d,
                     business.user_carted_item_pairs_30d
                 )

              OR business.user_view_purchase_pairs_30d >
                 LEAST(
                     business.user_viewed_item_pairs_30d,
                     business.user_purchased_item_pairs_30d
                 )

              OR business.user_cart_purchase_pairs_30d >
                 LEAST(
                     business.user_carted_item_pairs_30d,
                     business.user_purchased_item_pairs_30d
                 )

              OR reference.reference_favorite_cart_pairs >
                 LEAST(
                     business.user_favorited_item_pairs_30d,
                     business.user_carted_item_pairs_30d
                 )
            THEN 1
            ELSE 0
        END
    ) AS pair_intersection_violations,

    -- 购买行为次数不能少于有购买行为的商品组合数
    SUM(
        CASE
            WHEN business.user_purchase_count_30d <
                 business.user_purchased_item_pairs_30d
            THEN 1
            ELSE 0
        END
    ) AS purchase_action_pair_violations,

    -- 四项转化率都必须位于0%到100%之间
    SUM(
        CASE
            WHEN business.user_view_to_favorite_rate_pct_30d
                 NOT BETWEEN 0 AND 100

              OR business.user_favorite_to_cart_rate_pct_30d
                 NOT BETWEEN 0 AND 100

              OR business.user_cart_to_purchase_rate_pct_30d
                 NOT BETWEEN 0 AND 100

              OR business.user_view_to_purchase_rate_pct_30d
                 NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS funnel_rate_range_violations,

    -- 校验浏览→收藏代理率
    SUM(
        CASE
            WHEN business.user_viewed_item_pairs_30d = 0
             AND business.user_view_to_favorite_rate_pct_30d
                 <> 0
            THEN 1

            WHEN business.user_viewed_item_pairs_30d > 0
             AND ABS(
                 business.user_view_to_favorite_rate_pct_30d
                 -
                 (
                     business.user_view_favorite_pairs_30d
                     * 100.0
                     / business.user_viewed_item_pairs_30d
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS view_favorite_rate_violations,

    -- 校验收藏→加购代理率
    SUM(
        CASE
            WHEN business.user_favorited_item_pairs_30d = 0
             AND business.user_favorite_to_cart_rate_pct_30d
                 <> 0
            THEN 1

            WHEN business.user_favorited_item_pairs_30d > 0
             AND ABS(
                 business.user_favorite_to_cart_rate_pct_30d
                 -
                 (
                     reference.reference_favorite_cart_pairs
                     * 100.0
                     / business.user_favorited_item_pairs_30d
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS favorite_cart_rate_violations,

    -- 校验加购→购买代理率
    SUM(
        CASE
            WHEN business.user_carted_item_pairs_30d = 0
             AND business.user_cart_to_purchase_rate_pct_30d
                 <> 0
            THEN 1

            WHEN business.user_carted_item_pairs_30d > 0
             AND ABS(
                 business.user_cart_to_purchase_rate_pct_30d
                 -
                 (
                     business.user_cart_purchase_pairs_30d
                     * 100.0
                     / business.user_carted_item_pairs_30d
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS cart_purchase_rate_violations,

    -- 校验浏览→购买代理率
    SUM(
        CASE
            WHEN business.user_viewed_item_pairs_30d = 0
             AND business.user_view_to_purchase_rate_pct_30d
                 <> 0
            THEN 1

            WHEN business.user_viewed_item_pairs_30d > 0
             AND ABS(
                 business.user_view_to_purchase_rate_pct_30d
                 -
                 (
                     business.user_view_purchase_pairs_30d
                     * 100.0
                     / business.user_viewed_item_pairs_30d
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS view_purchase_rate_violations,

    -- 检查是否存在负数
    SUM(
        CASE
            WHEN business.user_recency_hours < 0
              OR business.user_total_actions_30d < 0
              OR business.user_purchase_count_30d < 0
              OR business.user_active_days_30d < 0
              OR business.user_item_pair_count_30d < 0
              OR business.user_viewed_item_pairs_30d < 0
              OR business.user_favorited_item_pairs_30d < 0
              OR business.user_carted_item_pairs_30d < 0
              OR business.user_purchased_item_pairs_30d < 0
            THEN 1
            ELSE 0
        END
    ) AS negative_value_violations,

    -- 检查关键字段是否存在缺失或无限值
    SUM(
        CASE
            WHEN business.user_id IS NULL
              OR business.user_recency_hours IS NULL
              OR business.user_total_actions_30d IS NULL
              OR business.user_purchase_count_30d IS NULL
              OR business.user_rfm_proxy_score IS NULL
              OR business.user_rfm_proxy_segment IS NULL
              OR business.user_view_to_favorite_rate_pct_30d
                 IS NULL
              OR business.user_favorite_to_cart_rate_pct_30d
                 IS NULL
              OR business.user_cart_to_purchase_rate_pct_30d
                 IS NULL
              OR business.user_view_to_purchase_rate_pct_30d
                 IS NULL
              OR NOT ISFINITE(
                     business.user_view_to_favorite_rate_pct_30d
                 )
              OR NOT ISFINITE(
                     business.user_favorite_to_cart_rate_pct_30d
                 )
              OR NOT ISFINITE(
                     business.user_cart_to_purchase_rate_pct_30d
                 )
              OR NOT ISFINITE(
                     business.user_view_to_purchase_rate_pct_30d
                 )
            THEN 1
            ELSE 0
        END
    ) AS invalid_value_rows,

    COUNT(*) - COUNT(DISTINCT business.user_id)
        AS duplicate_user_ids

FROM step5_user_business_features_7d AS business

INNER JOIN favorite_cart_reference AS reference
    ON business.user_id = reference.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 120, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_rfm_proxy_segment,
    COUNT(*) AS user_count,
    ROUND(
        COUNT(*) * 100.0
        / SUM(COUNT(*)) OVER (),
        4
    ) AS user_pct,

    ROUND(
        AVG(user_total_actions_30d),
        2
    ) AS average_actions,

    ROUND(
        AVG(user_purchase_count_30d),
        2
    ) AS average_purchase_actions

FROM step5_user_business_features_7d

GROUP BY user_rfm_proxy_segment

ORDER BY
    AVG(user_rfm_proxy_score) DESC
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 121, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_category_business_features_7d AS

WITH weighted_category_behavior AS (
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

        -- 用户对该品类的加权行为总分
        (
            user_category_view_count_30d * 1.0
            + user_category_favorite_count_30d * 2.0
            + user_category_cart_count_30d * 3.0
            + user_category_purchase_count_30d * 4.0
        ) AS user_category_weighted_actions_30d

    FROM step5_user_category_features_7d
),

user_weighted_total AS (
    SELECT
        *,

        -- 同一用户在所有品类上的加权行为总分
        SUM(user_category_weighted_actions_30d)
        OVER (
            PARTITION BY user_id
        ) AS user_all_category_weighted_actions_30d

    FROM weighted_category_behavior
),

category_preference_components AS (
    SELECT
        *,

        -- 该品类加权行为占用户全部加权行为的比例
        CASE
            WHEN user_all_category_weighted_actions_30d = 0
            THEN 0.0
            ELSE
                user_category_weighted_actions_30d
                * 100.0
                / user_all_category_weighted_actions_30d
        END AS user_category_weighted_share_pct_30d,

        -- 7天半衰期的最近行为衰减系数
        EXP(
            -LN(2.0)
            * user_category_recency_hours
            / 168.0
        ) AS user_category_recency_decay_factor_7d,

        -- 收藏、加购和购买属于高意向行为
        CASE
            WHEN user_category_total_actions_30d = 0
            THEN 0.0
            ELSE
                (
                    user_category_favorite_count_30d
                    + user_category_cart_count_30d
                    + user_category_purchase_count_30d
                )
                * 100.0
                / user_category_total_actions_30d
        END AS user_category_high_intent_rate_pct_30d

    FROM user_weighted_total
)

SELECT
    user_id,
    item_category,
    user_category_preference_rank,
    user_category_recency_hours,
    user_category_total_actions_30d,
    user_category_weighted_actions_30d,
    user_category_weighted_share_pct_30d,
    user_category_recency_decay_factor_7d,

    -- 最终用户—品类偏好强度
    user_category_weighted_share_pct_30d
    * user_category_recency_decay_factor_7d
        AS user_category_preference_strength_score,

    user_category_high_intent_rate_pct_30d

FROM category_preference_components
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 121, SQL block 2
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

    MIN(user_category_preference_strength_score)
        AS minimum_preference_strength,

    MAX(user_category_preference_strength_score)
        AS maximum_preference_strength

FROM step5_user_category_business_features_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 121, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*) AS column_count

FROM pragma_table_info(
    'step5_user_category_business_features_7d'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 121, SQL block 4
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

FROM step5_user_category_business_features_7d

ORDER BY
    user_category_preference_strength_score DESC,
    user_category_weighted_actions_30d DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 122, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH feature_and_source AS (
    SELECT
        business.*,

        source.user_category_view_count_30d,
        source.user_category_favorite_count_30d,
        source.user_category_cart_count_30d,
        source.user_category_purchase_count_30d

    FROM step5_user_category_business_features_7d
        AS business

    INNER JOIN step5_user_category_features_7d
        AS source

        ON business.user_id = source.user_id
       AND business.item_category =
           source.item_category
),

user_share_summary AS (
    SELECT
        user_id,

        SUM(user_category_weighted_share_pct_30d)
            AS user_total_weighted_share_pct

    FROM feature_and_source

    GROUP BY user_id
),

main_quality AS (
    SELECT
        COUNT(*) AS user_category_rows,

        COUNT(DISTINCT user_id)
            AS covered_users,

        COUNT(DISTINCT item_category)
            AS covered_categories,

        SUM(user_category_total_actions_30d)
            AS restored_observation_actions,

        MIN(user_category_weighted_actions_30d)
            AS minimum_weighted_actions,

        MAX(user_category_weighted_actions_30d)
            AS maximum_weighted_actions,

        MIN(user_category_weighted_share_pct_30d)
            AS minimum_weighted_share_pct,

        MAX(user_category_weighted_share_pct_30d)
            AS maximum_weighted_share_pct,

        MIN(user_category_recency_decay_factor_7d)
            AS minimum_recency_decay_factor,

        MAX(user_category_recency_decay_factor_7d)
            AS maximum_recency_decay_factor,

        MIN(user_category_preference_strength_score)
            AS minimum_preference_strength,

        MAX(user_category_preference_strength_score)
            AS maximum_preference_strength,

        MIN(user_category_high_intent_rate_pct_30d)
            AS minimum_high_intent_rate_pct,

        MAX(user_category_high_intent_rate_pct_30d)
            AS maximum_high_intent_rate_pct,

        -- 每名用户必须有且只有一个排名第一的品类
        SUM(
            CASE
                WHEN user_category_preference_rank = 1
                THEN 1
                ELSE 0
            END
        ) AS rank_one_rows,

        -- 加权行为数必须等于：
        -- 浏览×1 + 收藏×2 + 加购×3 + 购买×4
        SUM(
            CASE
                WHEN ABS(
                    user_category_weighted_actions_30d
                    -
                    (
                        user_category_view_count_30d * 1.0
                        + user_category_favorite_count_30d * 2.0
                        + user_category_cart_count_30d * 3.0
                        + user_category_purchase_count_30d * 4.0
                    )
                ) > 0.000001
                THEN 1
                ELSE 0
            END
        ) AS weighted_action_reconciliation_violations,

        -- 加权占比必须在0%到100%之间
        SUM(
            CASE
                WHEN user_category_weighted_share_pct_30d
                     NOT BETWEEN 0 AND 100
                THEN 1
                ELSE 0
            END
        ) AS weighted_share_range_violations,

        -- 衰减系数必须大于0且不超过1
        SUM(
            CASE
                WHEN user_category_recency_decay_factor_7d
                     <= 0
                  OR user_category_recency_decay_factor_7d
                     > 1
                THEN 1
                ELSE 0
            END
        ) AS decay_factor_range_violations,

        -- 检查时间衰减公式是否正确
        SUM(
            CASE
                WHEN ABS(
                    user_category_recency_decay_factor_7d
                    -
                    EXP(
                        -LN(2.0)
                        * user_category_recency_hours
                        / 168.0
                    )
                ) > 0.000001
                THEN 1
                ELSE 0
            END
        ) AS decay_factor_reconciliation_violations,

        -- 偏好强度必须等于占比乘以衰减系数
        SUM(
            CASE
                WHEN ABS(
                    user_category_preference_strength_score
                    -
                    (
                        user_category_weighted_share_pct_30d
                        * user_category_recency_decay_factor_7d
                    )
                ) > 0.000001
                THEN 1
                ELSE 0
            END
        ) AS preference_strength_reconciliation_violations,

        -- 偏好强度必须位于0到100之间
        SUM(
            CASE
                WHEN user_category_preference_strength_score
                     NOT BETWEEN 0 AND 100
                THEN 1
                ELSE 0
            END
        ) AS preference_strength_range_violations,

        -- 高意向行为率必须位于0%到100%之间
        SUM(
            CASE
                WHEN user_category_high_intent_rate_pct_30d
                     NOT BETWEEN 0 AND 100
                THEN 1
                ELSE 0
            END
        ) AS high_intent_rate_range_violations,

        -- 检查高意向行为率公式
        SUM(
            CASE
                WHEN user_category_total_actions_30d > 0
                 AND ABS(
                     user_category_high_intent_rate_pct_30d
                     -
                     (
                         (
                             user_category_favorite_count_30d
                             + user_category_cart_count_30d
                             + user_category_purchase_count_30d
                         )
                         * 100.0
                         / user_category_total_actions_30d
                     )
                 ) > 0.000001
                THEN 1
                ELSE 0
            END
        ) AS high_intent_rate_reconciliation_violations,

        -- 不能出现负值
        SUM(
            CASE
                WHEN user_category_preference_rank < 1
                  OR user_category_recency_hours < 0
                  OR user_category_total_actions_30d < 0
                  OR user_category_weighted_actions_30d < 0
                THEN 1
                ELSE 0
            END
        ) AS negative_value_violations,

        -- 检查缺失值和无限值
        SUM(
            CASE
                WHEN user_id IS NULL
                  OR item_category IS NULL
                  OR user_category_preference_rank IS NULL
                  OR user_category_recency_hours IS NULL
                  OR user_category_total_actions_30d IS NULL
                  OR user_category_weighted_actions_30d IS NULL
                  OR user_category_weighted_share_pct_30d
                     IS NULL
                  OR user_category_recency_decay_factor_7d
                     IS NULL
                  OR user_category_preference_strength_score
                     IS NULL
                  OR user_category_high_intent_rate_pct_30d
                     IS NULL
                  OR NOT ISFINITE(
                         user_category_weighted_share_pct_30d
                     )
                  OR NOT ISFINITE(
                         user_category_recency_decay_factor_7d
                     )
                  OR NOT ISFINITE(
                         user_category_preference_strength_score
                     )
                  OR NOT ISFINITE(
                         user_category_high_intent_rate_pct_30d
                     )
                THEN 1
                ELSE 0
            END
        ) AS invalid_value_rows,

        COUNT(*)
        - COUNT(
            DISTINCT (user_id, item_category)
        ) AS duplicate_keys

    FROM feature_and_source
),

user_share_quality AS (
    SELECT
        SUM(
            CASE
                WHEN ABS(
                    user_total_weighted_share_pct - 100.0
                ) > 0.000001
                THEN 1
                ELSE 0
            END
        ) AS user_share_sum_violations

    FROM user_share_summary
)

SELECT
    main_quality.*,
    user_share_quality.user_share_sum_violations

FROM main_quality
CROSS JOIN user_share_quality
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 123, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE step5_svd_user_index_7d AS

SELECT
    user_id,

    ROW_NUMBER() OVER (
        ORDER BY user_id
    ) - 1 AS user_matrix_index

FROM (
    SELECT DISTINCT user_id

    FROM step5_user_item_time_features_7d
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 123, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE step5_svd_item_index_7d AS

SELECT
    item_id,

    ROW_NUMBER() OVER (
        ORDER BY item_id
    ) - 1 AS item_matrix_index

FROM (
    SELECT DISTINCT item_id

    FROM step5_user_item_time_features_7d
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 123, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    (
        SELECT COUNT(*)
        FROM step5_svd_user_index_7d
    ) AS matrix_users,

    (
        SELECT COUNT(*)
        FROM step5_svd_item_index_7d
    ) AS matrix_items,

    (
        SELECT COUNT(*)
        FROM step5_user_item_time_features_7d
    ) AS nonzero_interactions
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 123, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    CAST(
        user_index.user_matrix_index
        AS INTEGER
    ) AS user_matrix_index,

    CAST(
        item_index.item_matrix_index
        AS INTEGER
    ) AS item_matrix_index,

    CAST(
        LN(
            1.0
            + pair_features.pair_view_count_30d * 1.0
            + pair_features.pair_favorite_count_30d * 2.0
            + pair_features.pair_cart_count_30d * 3.0
            + pair_features.pair_purchase_count_30d * 4.0
        )
        AS FLOAT
    ) AS log_interaction_strength

FROM step5_user_item_time_features_7d
    AS pair_features

INNER JOIN step5_svd_user_index_7d
    AS user_index

    ON pair_features.user_id =
       user_index.user_id

INNER JOIN step5_svd_item_index_7d
    AS item_index

    ON pair_features.item_id =
       item_index.item_id

ORDER BY
    user_index.user_matrix_index,
    item_index.item_matrix_index
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 125, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT user_id

FROM step5_svd_user_index_7d

ORDER BY user_matrix_index
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 125, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT item_id

FROM step5_svd_item_index_7d

ORDER BY item_matrix_index
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 125, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS saved_rows,

    COUNT(*) - COUNT(DISTINCT user_id)
        AS duplicate_user_ids,

    COUNT(*) FILTER (
        WHERE user_svd_norm = 0
    ) AS exact_zero_norm_users,

    COUNT(*) FILTER (
        WHERE user_svd_norm < 1e-8
    ) AS low_norm_users,

    MIN(user_svd_norm)
        AS minimum_user_norm,

    MAX(user_svd_norm)
        AS maximum_user_norm,

    SUM(
        CASE
            WHEN user_svd_norm IS NULL
              OR NOT ISFINITE(user_svd_norm)
            THEN 1
            ELSE 0
        END
    ) AS invalid_user_norms

FROM read_parquet(
    '{step5_user_svd_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 125, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS saved_rows,

    COUNT(*) - COUNT(DISTINCT item_id)
        AS duplicate_item_ids,

    COUNT(*) FILTER (
        WHERE item_svd_norm = 0
    ) AS exact_zero_norm_items,

    COUNT(*) FILTER (
        WHERE item_svd_norm < 1e-8
    ) AS low_norm_items,

    MIN(item_svd_norm)
        AS minimum_item_norm,

    MAX(item_svd_norm)
        AS maximum_item_norm,

    SUM(
        CASE
            WHEN item_svd_norm IS NULL
              OR NOT ISFINITE(item_svd_norm)
            THEN 1
            ELSE 0
        END
    ) AS invalid_item_norms

FROM read_parquet(
    '{step5_item_svd_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 126, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    WITH matched_vectors AS (
        SELECT
            candidate.user_id,
            candidate.item_id,

            CAST(
                {svd_dot_product_expression}
                AS DOUBLE
            ) AS user_item_svd_dot_product,

            CAST(u.user_svd_norm AS DOUBLE)
                AS user_svd_vector_norm,

            CAST(i.item_svd_norm AS DOUBLE)
                AS item_svd_vector_norm

        FROM step5_user_item_time_features_7d AS candidate

        INNER JOIN read_parquet(
            '{user_svd_sql_path}'
        ) AS u
            ON candidate.user_id = u.user_id

        INNER JOIN read_parquet(
            '{item_svd_sql_path}'
        ) AS i
            ON candidate.item_id = i.item_id
    ),

    raw_cosine AS (
        SELECT
            *,

            CASE
                WHEN user_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                  OR item_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                THEN 0.0

                ELSE
                    user_item_svd_dot_product
                    / NULLIF(
                        user_svd_vector_norm
                        * item_svd_vector_norm,
                        0.0
                    )
            END AS raw_svd_cosine_similarity

        FROM matched_vectors
    )

    SELECT
        user_id,
        item_id,

        user_item_svd_dot_product,

        CASE
            WHEN raw_svd_cosine_similarity > 1.0
                THEN 1.0
            WHEN raw_svd_cosine_similarity < -1.0
                THEN -1.0
            ELSE raw_svd_cosine_similarity
        END AS user_item_svd_cosine_similarity,

        user_svd_vector_norm,
        item_svd_vector_norm,

        CAST(
            CASE
                WHEN user_svd_vector_norm = 0.0
                  OR item_svd_vector_norm = 0.0
                THEN 1
                ELSE 0
            END
            AS UTINYINT
        ) AS svd_exact_zero_norm_flag,

        CAST(
            CASE
                WHEN user_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                  OR item_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                THEN 1
                ELSE 0
            END
            AS UTINYINT
        ) AS svd_low_norm_flag,

        CAST(
            CASE
                WHEN raw_svd_cosine_similarity > 1.0
                  OR raw_svd_cosine_similarity < -1.0
                THEN 1
                ELSE 0
            END
            AS UTINYINT
        ) AS svd_cosine_clipped_flag

    FROM raw_cosine
)
TO '{output_svd_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 126, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH svd_features AS (
    SELECT *
    FROM read_parquet('{output_svd_sql_path}')
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            user_id,
            item_id
        FROM svd_features
        GROUP BY
            user_id,
            item_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS candidate_pair_rows,

    MIN(user_item_svd_dot_product)
        AS minimum_svd_dot_product,

    MAX(user_item_svd_dot_product)
        AS maximum_svd_dot_product,

    MIN(user_item_svd_cosine_similarity)
        AS minimum_svd_cosine_similarity,

    MAX(user_item_svd_cosine_similarity)
        AS maximum_svd_cosine_similarity,

    SUM(svd_exact_zero_norm_flag)
        AS exact_zero_norm_candidate_pairs,

    SUM(svd_low_norm_flag)
        AS low_norm_candidate_pairs,

    SUM(svd_cosine_clipped_flag)
        AS cosine_clipped_candidate_pairs,

    SUM(
        CASE
            WHEN user_item_svd_cosine_similarity < -1.0
              OR user_item_svd_cosine_similarity > 1.0
            THEN 1
            ELSE 0
        END
    ) AS cosine_range_violations,

    SUM(
        CASE
            WHEN user_item_svd_dot_product IS NULL
              OR user_item_svd_cosine_similarity IS NULL
              OR user_svd_vector_norm IS NULL
              OR item_svd_vector_norm IS NULL
              OR NOT isfinite(user_item_svd_dot_product)
              OR NOT isfinite(user_item_svd_cosine_similarity)
              OR NOT isfinite(user_svd_vector_norm)
              OR NOT isfinite(item_svd_vector_norm)
            THEN 1
            ELSE 0
        END
    ) AS invalid_feature_rows,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM svd_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 126, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,
    ROUND(user_item_svd_dot_product, 8)
        AS user_item_svd_dot_product,
    ROUND(user_item_svd_cosine_similarity, 8)
        AS user_item_svd_cosine_similarity,
    ROUND(user_svd_vector_norm, 8)
        AS user_svd_vector_norm,
    ROUND(item_svd_vector_norm, 8)
        AS item_svd_vector_norm,
    svd_exact_zero_norm_flag,
    svd_low_norm_flag,
    svd_cosine_clipped_flag

FROM read_parquet('{output_svd_sql_path}')

ORDER BY
    user_item_svd_cosine_similarity DESC,
    user_item_svd_dot_product DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 128, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    WITH matched_vectors AS (
        SELECT
            candidate.user_id,
            candidate.item_id,

            CAST(
                {svd_dot_product_expression}
                AS DOUBLE
            ) AS user_item_svd_dot_product,

            CAST(u.user_svd_norm AS DOUBLE)
                AS user_svd_vector_norm,

            CAST(i.item_svd_norm AS DOUBLE)
                AS item_svd_vector_norm

        FROM step5_user_item_time_features_7d AS candidate

        INNER JOIN read_parquet(
            '{user_svd_sql_path}'
        ) AS u
            ON candidate.user_id = u.user_id

        INNER JOIN read_parquet(
            '{item_svd_sql_path}'
        ) AS i
            ON candidate.item_id = i.item_id
    ),

    raw_cosine AS (
        SELECT
            *,

            CASE
                WHEN user_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                  OR item_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                THEN 0.0

                ELSE
                    user_item_svd_dot_product
                    / NULLIF(
                        user_svd_vector_norm
                        * item_svd_vector_norm,
                        0.0
                    )
            END AS raw_svd_cosine_similarity

        FROM matched_vectors
    )

    SELECT
        user_id,
        item_id,

        user_item_svd_dot_product,

        CASE
            WHEN raw_svd_cosine_similarity > 1.0
                THEN 1.0
            WHEN raw_svd_cosine_similarity < -1.0
                THEN -1.0
            ELSE raw_svd_cosine_similarity
        END AS user_item_svd_cosine_similarity,

        user_svd_vector_norm,
        item_svd_vector_norm,

        CAST(
            CASE
                WHEN user_svd_vector_norm = 0.0
                  OR item_svd_vector_norm = 0.0
                THEN 1
                ELSE 0
            END
            AS UTINYINT
        ) AS svd_exact_zero_norm_flag,

        CAST(
            CASE
                WHEN user_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                  OR item_svd_vector_norm
                         < {LOW_NORM_THRESHOLD_7D}
                THEN 1
                ELSE 0
            END
            AS UTINYINT
        ) AS svd_low_norm_flag,

        CAST(
            CASE
                WHEN raw_svd_cosine_similarity > 1.0
                  OR raw_svd_cosine_similarity < -1.0
                THEN 1
                ELSE 0
            END
            AS UTINYINT
        ) AS svd_cosine_clipped_flag

    FROM raw_cosine
)
TO '{output_svd_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 128, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH svd_features AS (
    SELECT *
    FROM read_parquet('{output_svd_sql_path}')
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            user_id,
            item_id
        FROM svd_features
        GROUP BY
            user_id,
            item_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS candidate_pair_rows,

    MIN(user_item_svd_dot_product)
        AS minimum_svd_dot_product,

    MAX(user_item_svd_dot_product)
        AS maximum_svd_dot_product,

    MIN(user_item_svd_cosine_similarity)
        AS minimum_svd_cosine_similarity,

    MAX(user_item_svd_cosine_similarity)
        AS maximum_svd_cosine_similarity,

    SUM(svd_exact_zero_norm_flag)
        AS exact_zero_norm_candidate_pairs,

    SUM(svd_low_norm_flag)
        AS low_norm_candidate_pairs,

    SUM(svd_cosine_clipped_flag)
        AS cosine_clipped_candidate_pairs,

    SUM(
        CASE
            WHEN user_item_svd_cosine_similarity < -1.0
              OR user_item_svd_cosine_similarity > 1.0
            THEN 1
            ELSE 0
        END
    ) AS cosine_range_violations,

    SUM(
        CASE
            WHEN user_item_svd_dot_product IS NULL
              OR user_item_svd_cosine_similarity IS NULL
              OR user_svd_vector_norm IS NULL
              OR item_svd_vector_norm IS NULL
              OR NOT isfinite(user_item_svd_dot_product)
              OR NOT isfinite(user_item_svd_cosine_similarity)
              OR NOT isfinite(user_svd_vector_norm)
              OR NOT isfinite(item_svd_vector_norm)
            THEN 1
            ELSE 0
        END
    ) AS invalid_feature_rows,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM svd_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 128, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,
    ROUND(user_item_svd_dot_product, 8)
        AS user_item_svd_dot_product,
    ROUND(user_item_svd_cosine_similarity, 8)
        AS user_item_svd_cosine_similarity,
    ROUND(user_svd_vector_norm, 8)
        AS user_svd_vector_norm,
    ROUND(item_svd_vector_norm, 8)
        AS item_svd_vector_norm,
    svd_exact_zero_norm_flag,
    svd_low_norm_flag,
    svd_cosine_clipped_flag

FROM read_parquet('{output_svd_sql_path}')

ORDER BY
    user_item_svd_cosine_similarity DESC,
    user_item_svd_dot_product DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 130, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_item_association_support_7d AS

SELECT
    item_id,

    COUNT(*) AS interacting_users,

    SUM(pair_raw_action_count) AS observation_actions

FROM step5_user_item_base_7d

GROUP BY item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 130, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_association_session_items_7d AS

SELECT
    event.user_id,
    event.time AS session_time,
    event.item_id

FROM step5_observation_events_7d AS event

INNER JOIN step5_item_association_support_7d AS support
    ON event.item_id = support.item_id

WHERE
    support.interacting_users
        >= {ASSOCIATION_MIN_USER_SUPPORT_7D}

GROUP BY
    event.user_id,
    event.time,
    event.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 130, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_association_session_sizes_7d AS

SELECT
    user_id,
    session_time,
    COUNT(*) AS session_item_count

FROM step5_association_session_items_7d

GROUP BY
    user_id,
    session_time

HAVING COUNT(*) >= 2
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 130, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS total_items,

    SUM(
        CASE WHEN interacting_users >= 2
             THEN 1 ELSE 0 END
    ) AS items_user_support_ge_2,

    SUM(
        CASE WHEN interacting_users >= 5
             THEN 1 ELSE 0 END
    ) AS items_user_support_ge_5,

    SUM(
        CASE WHEN interacting_users >= 10
             THEN 1 ELSE 0 END
    ) AS items_user_support_ge_10,

    MIN(interacting_users)
        AS minimum_user_support,

    MAX(interacting_users)
        AS maximum_user_support

FROM step5_item_association_support_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 130, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS qualifying_user_hour_sessions,

    MIN(session_item_count)
        AS minimum_items_per_session,

    MAX(session_item_count)
        AS maximum_items_per_session,

    ROUND(
        AVG(session_item_count),
        4
    ) AS average_items_per_session,

    SUM(
        session_item_count
        * (session_item_count - 1)
        / 2
    ) AS estimated_item_pair_expansion

FROM step5_association_session_sizes_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 130, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    (
        SELECT COUNT(*)
        FROM step5_item_association_support_7d
    ) AS support_table_items,

    (
        SELECT COUNT(DISTINCT item_id)
        FROM step5_item_association_support_7d
    ) AS unique_support_items,

    (
        SELECT COUNT(*)
        FROM step5_association_session_items_7d
    ) AS eligible_session_item_rows,

    (
        SELECT COUNT(*)
        FROM step5_association_session_sizes_7d
    ) AS qualifying_sessions,

    (
        SELECT SUM(
            CASE
                WHEN session_item_count < 2
                THEN 1
                ELSE 0
            END
        )
        FROM step5_association_session_sizes_7d
    ) AS invalid_session_size_rows,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                session_time,
                item_id
            FROM step5_association_session_items_7d
            GROUP BY
                user_id,
                session_time,
                item_id
            HAVING COUNT(*) > 1
        )
    ) AS duplicate_session_item_keys
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 132, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_item_qualifying_session_counts_7d AS

SELECT
    session_item.item_id,

    COUNT(*) AS item_session_count

FROM step5_association_session_items_7d
    AS session_item

INNER JOIN step5_association_session_sizes_7d
    AS session_size

    ON session_item.user_id
        = session_size.user_id

   AND session_item.session_time
        = session_size.session_time

GROUP BY
    session_item.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 132, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*)
FROM step5_association_session_sizes_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 132, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_item_cooccurrence_pairs_7d AS

SELECT
    item_a.item_id AS item_a_id,
    item_b.item_id AS item_b_id,

    COUNT(*) AS cooccurrence_session_count

FROM step5_association_session_items_7d
    AS item_a

INNER JOIN step5_association_session_items_7d
    AS item_b

    ON item_a.user_id = item_b.user_id

   AND item_a.session_time
        = item_b.session_time

   AND item_a.item_id < item_b.item_id

GROUP BY
    item_a.item_id,
    item_b.item_id

HAVING
    COUNT(*)
        >= {ASSOCIATION_MIN_COOCCURRENCE_SESSIONS_7D}
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 132, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT
        pair.item_a_id,
        pair.item_b_id,

        pair.cooccurrence_session_count,

        item_a_count.item_session_count
            AS item_a_session_count,

        item_b_count.item_session_count
            AS item_b_session_count,

        CAST(
            pair.cooccurrence_session_count
            / SQRT(
                CAST(
                    item_a_count.item_session_count
                    AS DOUBLE
                )
                *
                CAST(
                    item_b_count.item_session_count
                    AS DOUBLE
                )
            )
            AS DOUBLE
        ) AS cooccurrence_cosine_similarity,

        CAST(
            100.0
            * pair.cooccurrence_session_count
            / {step5_qualifying_session_count_7d}
            AS DOUBLE
        ) AS association_support_pct,

        CAST(
            100.0
            * pair.cooccurrence_session_count
            / item_a_count.item_session_count
            AS DOUBLE
        ) AS confidence_a_to_b_pct,

        CAST(
            100.0
            * pair.cooccurrence_session_count
            / item_b_count.item_session_count
            AS DOUBLE
        ) AS confidence_b_to_a_pct,

        CAST(
            pair.cooccurrence_session_count
            * {step5_qualifying_session_count_7d}
            /
            (
                CAST(
                    item_a_count.item_session_count
                    AS DOUBLE
                )
                *
                CAST(
                    item_b_count.item_session_count
                    AS DOUBLE
                )
            )
            AS DOUBLE
        ) AS association_lift

    FROM step5_item_cooccurrence_pairs_7d
        AS pair

    INNER JOIN
        step5_item_qualifying_session_counts_7d
        AS item_a_count

        ON pair.item_a_id
            = item_a_count.item_id

    INNER JOIN
        step5_item_qualifying_session_counts_7d
        AS item_b_count

        ON pair.item_b_id
            = item_b_count.item_id
)
TO '{item_association_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 132, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS association_pair_rows,

    MIN(cooccurrence_session_count)
        AS minimum_cooccurrence_sessions,

    MAX(cooccurrence_session_count)
        AS maximum_cooccurrence_sessions,

    MIN(cooccurrence_cosine_similarity)
        AS minimum_cosine_similarity,

    MAX(cooccurrence_cosine_similarity)
        AS maximum_cosine_similarity,

    MIN(association_lift)
        AS minimum_association_lift,

    MAX(association_lift)
        AS maximum_association_lift

FROM read_parquet(
    '{item_association_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 132, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    item_a_id,
    item_b_id,

    cooccurrence_session_count,

    item_a_session_count,
    item_b_session_count,

    ROUND(
        cooccurrence_cosine_similarity,
        6
    ) AS cooccurrence_cosine_similarity,

    ROUND(
        association_support_pct,
        6
    ) AS association_support_pct,

    ROUND(
        confidence_a_to_b_pct,
        4
    ) AS confidence_a_to_b_pct,

    ROUND(
        confidence_b_to_a_pct,
        4
    ) AS confidence_b_to_a_pct,

    ROUND(
        association_lift,
        6
    ) AS association_lift

FROM read_parquet(
    '{item_association_sql_path}'
)

ORDER BY
    cooccurrence_session_count DESC,
    cooccurrence_cosine_similarity DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 133, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH association_rules AS (
    SELECT *
    FROM read_parquet(
        '{item_association_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            item_a_id,
            item_b_id
        FROM association_rules
        GROUP BY
            item_a_id,
            item_b_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS association_pair_rows,

    MIN(cooccurrence_session_count)
        AS minimum_cooccurrence_sessions,

    MAX(cooccurrence_session_count)
        AS maximum_cooccurrence_sessions,

    MIN(cooccurrence_cosine_similarity)
        AS minimum_cosine_similarity,

    MAX(cooccurrence_cosine_similarity)
        AS maximum_cosine_similarity,

    MIN(association_support_pct)
        AS minimum_support_pct,

    MAX(association_support_pct)
        AS maximum_support_pct,

    MIN(confidence_a_to_b_pct)
        AS minimum_confidence_a_to_b_pct,

    MAX(confidence_a_to_b_pct)
        AS maximum_confidence_a_to_b_pct,

    MIN(confidence_b_to_a_pct)
        AS minimum_confidence_b_to_a_pct,

    MAX(confidence_b_to_a_pct)
        AS maximum_confidence_b_to_a_pct,

    MIN(association_lift)
        AS minimum_association_lift,

    MAX(association_lift)
        AS maximum_association_lift,

    SUM(
        CASE
            WHEN item_a_id >= item_b_id
            THEN 1
            ELSE 0
        END
    ) AS item_order_violations,

    SUM(
        CASE
            WHEN cooccurrence_session_count
                     < {ASSOCIATION_MIN_COOCCURRENCE_SESSIONS_7D}
            THEN 1
            ELSE 0
        END
    ) AS minimum_cooccurrence_violations,

    SUM(
        CASE
            WHEN cooccurrence_session_count
                     > item_a_session_count
              OR cooccurrence_session_count
                     > item_b_session_count
            THEN 1
            ELSE 0
        END
    ) AS cooccurrence_count_violations,

    SUM(
        CASE
            WHEN cooccurrence_cosine_similarity < 0.0
              OR cooccurrence_cosine_similarity > 1.0
            THEN 1
            ELSE 0
        END
    ) AS cosine_range_violations,

    SUM(
        CASE
            WHEN association_support_pct < 0.0
              OR association_support_pct > 100.0
            THEN 1
            ELSE 0
        END
    ) AS support_range_violations,

    SUM(
        CASE
            WHEN confidence_a_to_b_pct < 0.0
              OR confidence_a_to_b_pct > 100.0
              OR confidence_b_to_a_pct < 0.0
              OR confidence_b_to_a_pct > 100.0
            THEN 1
            ELSE 0
        END
    ) AS confidence_range_violations,

    SUM(
        CASE
            WHEN association_lift <= 0.0
            THEN 1
            ELSE 0
        END
    ) AS lift_range_violations,

    SUM(
        CASE
            WHEN ABS(
                cooccurrence_cosine_similarity
                -
                (
                    cooccurrence_session_count
                    /
                    SQRT(
                        CAST(item_a_session_count AS DOUBLE)
                        *
                        CAST(item_b_session_count AS DOUBLE)
                    )
                )
            ) > 1e-9
            THEN 1
            ELSE 0
        END
    ) AS cosine_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                association_support_pct
                -
                (
                    100.0
                    * cooccurrence_session_count
                    / {step5_qualifying_session_count_7d}
                )
            ) > 1e-9
            THEN 1
            ELSE 0
        END
    ) AS support_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                confidence_a_to_b_pct
                -
                (
                    100.0
                    * cooccurrence_session_count
                    / item_a_session_count
                )
            ) > 1e-9
            THEN 1
            ELSE 0
        END
    ) AS confidence_a_to_b_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                confidence_b_to_a_pct
                -
                (
                    100.0
                    * cooccurrence_session_count
                    / item_b_session_count
                )
            ) > 1e-9
            THEN 1
            ELSE 0
        END
    ) AS confidence_b_to_a_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                association_lift
                -
                (
                    cooccurrence_session_count
                    * {step5_qualifying_session_count_7d}
                    /
                    (
                        CAST(item_a_session_count AS DOUBLE)
                        *
                        CAST(item_b_session_count AS DOUBLE)
                    )
                )
            ) > 1e-9
            THEN 1
            ELSE 0
        END
    ) AS lift_formula_violations,

    SUM(
        CASE
            WHEN item_a_id IS NULL
              OR item_b_id IS NULL
              OR cooccurrence_session_count IS NULL
              OR item_a_session_count IS NULL
              OR item_b_session_count IS NULL
              OR cooccurrence_cosine_similarity IS NULL
              OR association_support_pct IS NULL
              OR confidence_a_to_b_pct IS NULL
              OR confidence_b_to_a_pct IS NULL
              OR association_lift IS NULL
              OR NOT isfinite(
                  cooccurrence_cosine_similarity
              )
              OR NOT isfinite(
                  association_support_pct
              )
              OR NOT isfinite(
                  confidence_a_to_b_pct
              )
              OR NOT isfinite(
                  confidence_b_to_a_pct
              )
              OR NOT isfinite(
                  association_lift
              )
            THEN 1
            ELSE 0
        END
    ) AS invalid_numeric_rows,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM association_rules
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 133, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    (
        SELECT COUNT(*)
        FROM step5_item_cooccurrence_pairs_7d
    ) AS source_pair_rows,

    (
        SELECT COUNT(*)
        FROM read_parquet(
            '{item_association_sql_path}'
        )
    ) AS saved_pair_rows,

    (
        SELECT COUNT(*)
        FROM step5_item_cooccurrence_pairs_7d
    )
    -
    (
        SELECT COUNT(*)
        FROM read_parquet(
            '{item_association_sql_path}'
        )
    ) AS row_count_difference
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 135, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH association_rules AS (
    SELECT *
    FROM read_parquet(
        '{item_association_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            item_a_id,
            item_b_id
        FROM association_rules
        GROUP BY
            item_a_id,
            item_b_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS association_pair_rows,

    MIN(cooccurrence_session_count)
        AS minimum_cooccurrence_sessions,

    MAX(cooccurrence_session_count)
        AS maximum_cooccurrence_sessions,

    MIN(cooccurrence_cosine_similarity)
        AS minimum_cosine_similarity,

    MAX(cooccurrence_cosine_similarity)
        AS maximum_cosine_similarity,

    MIN(association_support_pct)
        AS minimum_support_pct,

    MAX(association_support_pct)
        AS maximum_support_pct,

    MIN(confidence_a_to_b_pct)
        AS minimum_confidence_a_to_b_pct,

    MAX(confidence_a_to_b_pct)
        AS maximum_confidence_a_to_b_pct,

    MIN(confidence_b_to_a_pct)
        AS minimum_confidence_b_to_a_pct,

    MAX(confidence_b_to_a_pct)
        AS maximum_confidence_b_to_a_pct,

    MIN(association_lift)
        AS minimum_association_lift,

    MAX(association_lift)
        AS maximum_association_lift,

    SUM(
        CASE
            WHEN item_a_id >= item_b_id
            THEN 1 ELSE 0
        END
    ) AS item_order_violations,

    SUM(
        CASE
            WHEN cooccurrence_session_count
                     < {ASSOCIATION_MIN_COOCCURRENCE_SESSIONS_7D}
            THEN 1 ELSE 0
        END
    ) AS minimum_cooccurrence_violations,

    SUM(
        CASE
            WHEN cooccurrence_session_count
                     > item_a_session_count
              OR cooccurrence_session_count
                     > item_b_session_count
            THEN 1 ELSE 0
        END
    ) AS cooccurrence_count_violations,

    SUM(
        CASE
            WHEN cooccurrence_cosine_similarity < 0.0
              OR cooccurrence_cosine_similarity > 1.0
            THEN 1 ELSE 0
        END
    ) AS cosine_range_violations,

    SUM(
        CASE
            WHEN association_support_pct < 0.0
              OR association_support_pct > 100.0
            THEN 1 ELSE 0
        END
    ) AS support_range_violations,

    SUM(
        CASE
            WHEN confidence_a_to_b_pct < 0.0
              OR confidence_a_to_b_pct > 100.0
              OR confidence_b_to_a_pct < 0.0
              OR confidence_b_to_a_pct > 100.0
            THEN 1 ELSE 0
        END
    ) AS confidence_range_violations,

    SUM(
        CASE
            WHEN association_lift <= 0.0
            THEN 1 ELSE 0
        END
    ) AS lift_range_violations,

    SUM(
        CASE
            WHEN ABS(
                cooccurrence_cosine_similarity
                -
                (
                    cooccurrence_session_count
                    /
                    SQRT(
                        CAST(item_a_session_count AS DOUBLE)
                        *
                        CAST(item_b_session_count AS DOUBLE)
                    )
                )
            ) > 1e-9
            THEN 1 ELSE 0
        END
    ) AS cosine_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                association_support_pct
                -
                (
                    100.0
                    * cooccurrence_session_count
                    / {step5_qualifying_session_count_7d}
                )
            ) > 1e-9
            THEN 1 ELSE 0
        END
    ) AS support_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                confidence_a_to_b_pct
                -
                (
                    100.0
                    * cooccurrence_session_count
                    / item_a_session_count
                )
            ) > 1e-9
            THEN 1 ELSE 0
        END
    ) AS confidence_a_to_b_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                confidence_b_to_a_pct
                -
                (
                    100.0
                    * cooccurrence_session_count
                    / item_b_session_count
                )
            ) > 1e-9
            THEN 1 ELSE 0
        END
    ) AS confidence_b_to_a_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                association_lift
                -
                (
                    cooccurrence_session_count
                    * {step5_qualifying_session_count_7d}
                    /
                    (
                        CAST(item_a_session_count AS DOUBLE)
                        *
                        CAST(item_b_session_count AS DOUBLE)
                    )
                )
            ) > 1e-9
            THEN 1 ELSE 0
        END
    ) AS lift_formula_violations,

    SUM(
        CASE
            WHEN item_a_id IS NULL
              OR item_b_id IS NULL
              OR cooccurrence_session_count IS NULL
              OR item_a_session_count IS NULL
              OR item_b_session_count IS NULL
              OR cooccurrence_cosine_similarity IS NULL
              OR association_support_pct IS NULL
              OR confidence_a_to_b_pct IS NULL
              OR confidence_b_to_a_pct IS NULL
              OR association_lift IS NULL
              OR NOT isfinite(
                  cooccurrence_cosine_similarity
              )
              OR NOT isfinite(
                  association_support_pct
              )
              OR NOT isfinite(
                  confidence_a_to_b_pct
              )
              OR NOT isfinite(
                  confidence_b_to_a_pct
              )
              OR NOT isfinite(
                  association_lift
              )
            THEN 1 ELSE 0
        END
    ) AS invalid_numeric_rows,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM association_rules
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 136, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{step5_label_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 136, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{standardized_data_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 136, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{item_association_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 138, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    WITH candidate_keys AS (
        SELECT
            user_id,
            item_id

        FROM read_parquet(
            '{step5_label_sql_path}'
        )
    ),

    directional_rules AS (
        SELECT
            item_a_id AS antecedent_item_id,
            item_b_id AS consequent_item_id,

            cooccurrence_session_count,
            cooccurrence_cosine_similarity,
            association_support_pct,

            confidence_a_to_b_pct
                AS directional_confidence_pct,

            association_lift,

            LN(1.0 + association_lift)
            * cooccurrence_cosine_similarity
            * (confidence_a_to_b_pct / 100.0)
                AS association_evidence_score

        FROM read_parquet(
            '{item_association_sql_path}'
        )

        UNION ALL

        SELECT
            item_b_id AS antecedent_item_id,
            item_a_id AS consequent_item_id,

            cooccurrence_session_count,
            cooccurrence_cosine_similarity,
            association_support_pct,

            confidence_b_to_a_pct
                AS directional_confidence_pct,

            association_lift,

            LN(1.0 + association_lift)
            * cooccurrence_cosine_similarity
            * (confidence_b_to_a_pct / 100.0)
                AS association_evidence_score

        FROM read_parquet(
            '{item_association_sql_path}'
        )
    ),

    association_evidence AS (
        SELECT
            candidate.user_id,
            candidate.item_id,

            COUNT(*)
                AS matched_association_rule_count,

            COUNT(
                DISTINCT rule.antecedent_item_id
            ) AS matched_antecedent_item_count,

            MAX(
                rule.cooccurrence_session_count
            ) AS max_cooccurrence_session_count,

            MAX(
                rule.cooccurrence_cosine_similarity
            ) AS max_cooccurrence_cosine_similarity,

            MAX(
                rule.association_support_pct
            ) AS max_association_support_pct,

            MAX(
                rule.directional_confidence_pct
            ) AS max_association_confidence_pct,

            MAX(
                rule.association_lift
            ) AS max_association_lift,

            MAX(
                rule.association_evidence_score
            ) AS max_association_evidence_score,

            AVG(
                rule.association_evidence_score
            ) AS mean_association_evidence_score,

            SUM(
                rule.association_evidence_score
            ) AS sum_association_evidence_score

        FROM candidate_keys AS history

        INNER JOIN directional_rules AS rule
            ON history.item_id
                = rule.antecedent_item_id

        INNER JOIN candidate_keys AS candidate
            ON history.user_id
                = candidate.user_id

           AND rule.consequent_item_id
                = candidate.item_id

        GROUP BY
            candidate.user_id,
            candidate.item_id
    )

    SELECT
        candidate.user_id,
        candidate.item_id,

        COALESCE(
            evidence.matched_association_rule_count,
            0
        ) AS matched_association_rule_count,

        COALESCE(
            evidence.matched_antecedent_item_count,
            0
        ) AS matched_antecedent_item_count,

        COALESCE(
            evidence.max_cooccurrence_session_count,
            0
        ) AS max_cooccurrence_session_count,

        COALESCE(
            evidence.max_cooccurrence_cosine_similarity,
            0.0
        ) AS max_cooccurrence_cosine_similarity,

        COALESCE(
            evidence.max_association_support_pct,
            0.0
        ) AS max_association_support_pct,

        COALESCE(
            evidence.max_association_confidence_pct,
            0.0
        ) AS max_association_confidence_pct,

        COALESCE(
            evidence.max_association_lift,
            0.0
        ) AS max_association_lift,

        COALESCE(
            evidence.max_association_evidence_score,
            0.0
        ) AS max_association_evidence_score,

        COALESCE(
            evidence.mean_association_evidence_score,
            0.0
        ) AS mean_association_evidence_score,

        COALESCE(
            evidence.sum_association_evidence_score,
            0.0
        ) AS sum_association_evidence_score

    FROM candidate_keys AS candidate

    LEFT JOIN association_evidence AS evidence
        ON candidate.user_id = evidence.user_id
       AND candidate.item_id = evidence.item_id
)
TO '{user_item_association_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 138, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS candidate_pair_rows,

    SUM(
        CASE
            WHEN matched_association_rule_count > 0
            THEN 1
            ELSE 0
        END
    ) AS association_covered_pairs,

    ROUND(
        100.0
        * SUM(
            CASE
                WHEN matched_association_rule_count > 0
                THEN 1
                ELSE 0
            END
        )
        / COUNT(*),
        6
    ) AS association_coverage_pct,

    MIN(
        matched_association_rule_count
    ) AS minimum_matched_rule_count,

    MAX(
        matched_association_rule_count
    ) AS maximum_matched_rule_count,

    MIN(
        max_association_evidence_score
    ) AS minimum_max_evidence_score,

    MAX(
        max_association_evidence_score
    ) AS maximum_max_evidence_score

FROM read_parquet(
    '{user_item_association_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 138, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS positive_candidate_pairs,

    SUM(
        CASE
            WHEN feature.matched_association_rule_count > 0
            THEN 1
            ELSE 0
        END
    ) AS association_covered_positive_pairs,

    ROUND(
        100.0
        * SUM(
            CASE
                WHEN feature.matched_association_rule_count > 0
                THEN 1
                ELSE 0
            END
        )
        / COUNT(*),
        6
    ) AS positive_association_coverage_pct

FROM read_parquet(
    '{step5_label_sql_path}'
) AS label

INNER JOIN read_parquet(
    '{user_item_association_sql_path}'
) AS feature

    ON label.user_id = feature.user_id
   AND label.item_id = feature.item_id

WHERE label.purchase_label = 1
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 138, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_id,
    item_id,

    matched_association_rule_count,
    matched_antecedent_item_count,

    max_cooccurrence_session_count,

    ROUND(
        max_cooccurrence_cosine_similarity,
        6
    ) AS max_cooccurrence_cosine_similarity,

    ROUND(
        max_association_support_pct,
        6
    ) AS max_association_support_pct,

    ROUND(
        max_association_confidence_pct,
        4
    ) AS max_association_confidence_pct,

    ROUND(
        max_association_lift,
        6
    ) AS max_association_lift,

    ROUND(
        max_association_evidence_score,
        6
    ) AS max_association_evidence_score,

    ROUND(
        sum_association_evidence_score,
        6
    ) AS sum_association_evidence_score

FROM read_parquet(
    '{user_item_association_sql_path}'
)

ORDER BY
    max_association_evidence_score DESC,
    sum_association_evidence_score DESC

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 139, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH feature AS (
    SELECT *
    FROM read_parquet(
        '{user_item_association_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            user_id,
            item_id
        FROM feature
        GROUP BY
            user_id,
            item_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS feature_rows,

    SUM(
        CASE
            WHEN matched_association_rule_count > 0
            THEN 1 ELSE 0
        END
    ) AS association_covered_pairs,

    MIN(matched_association_rule_count)
        AS minimum_matched_rule_count,

    MAX(matched_association_rule_count)
        AS maximum_matched_rule_count,

    MIN(matched_antecedent_item_count)
        AS minimum_matched_antecedent_count,

    MAX(matched_antecedent_item_count)
        AS maximum_matched_antecedent_count,

    SUM(
        CASE
            WHEN matched_association_rule_count < 0
              OR matched_antecedent_item_count < 0
            THEN 1 ELSE 0
        END
    ) AS negative_count_violations,

    SUM(
        CASE
            WHEN matched_antecedent_item_count
                     > matched_association_rule_count
            THEN 1 ELSE 0
        END
    ) AS antecedent_rule_relation_violations,

    SUM(
        CASE
            WHEN max_cooccurrence_session_count < 0
            THEN 1 ELSE 0
        END
    ) AS cooccurrence_count_violations,

    SUM(
        CASE
            WHEN max_cooccurrence_cosine_similarity < 0.0
              OR max_cooccurrence_cosine_similarity > 1.0
            THEN 1 ELSE 0
        END
    ) AS cosine_range_violations,

    SUM(
        CASE
            WHEN max_association_support_pct < 0.0
              OR max_association_support_pct > 100.0
            THEN 1 ELSE 0
        END
    ) AS support_range_violations,

    SUM(
        CASE
            WHEN max_association_confidence_pct < 0.0
              OR max_association_confidence_pct > 100.0
            THEN 1 ELSE 0
        END
    ) AS confidence_range_violations,

    SUM(
        CASE
            WHEN max_association_lift < 0.0
            THEN 1 ELSE 0
        END
    ) AS lift_range_violations,

    SUM(
        CASE
            WHEN max_association_evidence_score < 0.0
              OR mean_association_evidence_score < 0.0
              OR sum_association_evidence_score < 0.0
            THEN 1 ELSE 0
        END
    ) AS evidence_range_violations,

    SUM(
        CASE
            WHEN matched_association_rule_count = 0
             AND (
                    matched_antecedent_item_count <> 0
                 OR max_cooccurrence_session_count <> 0
                 OR max_cooccurrence_cosine_similarity <> 0.0
                 OR max_association_support_pct <> 0.0
                 OR max_association_confidence_pct <> 0.0
                 OR max_association_lift <> 0.0
                 OR max_association_evidence_score <> 0.0
                 OR mean_association_evidence_score <> 0.0
                 OR sum_association_evidence_score <> 0.0
             )
            THEN 1 ELSE 0
        END
    ) AS uncovered_zero_fill_violations,

    SUM(
        CASE
            WHEN matched_association_rule_count > 0
             AND (
                    matched_antecedent_item_count <= 0
                 OR max_cooccurrence_session_count
                        < {ASSOCIATION_MIN_COOCCURRENCE_SESSIONS_7D}
                 OR max_cooccurrence_cosine_similarity <= 0.0
                 OR max_association_support_pct <= 0.0
                 OR max_association_confidence_pct <= 0.0
                 OR max_association_lift <= 0.0
                 OR max_association_evidence_score <= 0.0
                 OR mean_association_evidence_score <= 0.0
                 OR sum_association_evidence_score <= 0.0
             )
            THEN 1 ELSE 0
        END
    ) AS covered_positive_metric_violations,

    SUM(
        CASE
            WHEN mean_association_evidence_score
                     > max_association_evidence_score + 1e-10
              OR sum_association_evidence_score + 1e-10
                     < max_association_evidence_score
            THEN 1 ELSE 0
        END
    ) AS evidence_order_violations,

    SUM(
        CASE
            WHEN matched_association_rule_count > 0
             AND ABS(
                    sum_association_evidence_score
                    -
                    mean_association_evidence_score
                    * matched_association_rule_count
                 )
                 >
                 (
                     1e-7
                     * GREATEST(
                         1.0,
                         ABS(sum_association_evidence_score)
                     )
                 )
            THEN 1 ELSE 0
        END
    ) AS evidence_reconciliation_violations,

    SUM(
        CASE
            WHEN user_id IS NULL
              OR item_id IS NULL
              OR matched_association_rule_count IS NULL
              OR matched_antecedent_item_count IS NULL
              OR max_cooccurrence_session_count IS NULL
              OR max_cooccurrence_cosine_similarity IS NULL
              OR max_association_support_pct IS NULL
              OR max_association_confidence_pct IS NULL
              OR max_association_lift IS NULL
              OR max_association_evidence_score IS NULL
              OR mean_association_evidence_score IS NULL
              OR sum_association_evidence_score IS NULL
              OR NOT isfinite(
                  max_cooccurrence_cosine_similarity
              )
              OR NOT isfinite(
                  max_association_support_pct
              )
              OR NOT isfinite(
                  max_association_confidence_pct
              )
              OR NOT isfinite(
                  max_association_lift
              )
              OR NOT isfinite(
                  max_association_evidence_score
              )
              OR NOT isfinite(
                  mean_association_evidence_score
              )
              OR NOT isfinite(
                  sum_association_evidence_score
              )
            THEN 1 ELSE 0
        END
    ) AS invalid_feature_rows,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM feature
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 139, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH feature AS (
    SELECT
        user_id,
        item_id,
        matched_association_rule_count

    FROM read_parquet(
        '{user_item_association_sql_path}'
    )
),

label AS (
    SELECT
        user_id,
        item_id,
        purchase_label

    FROM read_parquet(
        '{step5_label_sql_path}'
    )
)

SELECT
    (
        SELECT COUNT(*)
        FROM feature
    ) AS feature_rows,

    (
        SELECT COUNT(*)
        FROM label
    ) AS label_rows,

    (
        SELECT COUNT(*)
        FROM feature
        INNER JOIN label
        USING (user_id, item_id)
    ) AS matched_rows,

    (
        SELECT COUNT(*)
        FROM feature
        LEFT JOIN label
        USING (user_id, item_id)
        WHERE label.user_id IS NULL
    ) AS feature_rows_without_label,

    (
        SELECT COUNT(*)
        FROM label
        LEFT JOIN feature
        USING (user_id, item_id)
        WHERE feature.user_id IS NULL
    ) AS label_rows_without_feature,

    (
        SELECT SUM(label.purchase_label)
        FROM label
        INNER JOIN feature
        USING (user_id, item_id)
    ) AS restored_positive_labels,

    (
        SELECT SUM(
            CASE
                WHEN label.purchase_label = 1
                 AND feature.matched_association_rule_count > 0
                THEN 1
                ELSE 0
            END
        )
        FROM label
        INNER JOIN feature
        USING (user_id, item_id)
    ) AS covered_positive_labels
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 139, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_item_association_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 140, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*)
FROM read_parquet(
    '{parquet_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 140, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{parquet_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 141, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_observation_events_7d AS

SELECT
    time,
    user_id,
    item_id,
    item_category,
    behavior_type

FROM read_parquet(
    '{standardized_data_sql_path}'
)

WHERE time >= TIMESTAMP '{observation_start_sql}'
  AND time <  TIMESTAMP '{feature_cutoff_sql}'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 141, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_candidate_labels_7d AS

SELECT
    user_id,
    item_id,
    purchase_label

FROM read_parquet(
    '{step5_label_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 141, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_candidate_pairs_7d AS

SELECT
    user_id,
    item_id

FROM step5_candidate_labels_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 141, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    (
        SELECT COUNT(*)
        FROM step5_observation_events_7d
    ) AS observation_rows,

    (
        SELECT COUNT(DISTINCT user_id)
        FROM step5_observation_events_7d
    ) AS observation_users,

    (
        SELECT COUNT(DISTINCT item_id)
        FROM step5_observation_events_7d
    ) AS observation_items,

    (
        SELECT COUNT(DISTINCT item_category)
        FROM step5_observation_events_7d
    ) AS observation_categories,

    (
        SELECT MIN(time)
        FROM step5_observation_events_7d
    ) AS earliest_observation_time,

    (
        SELECT MAX(time)
        FROM step5_observation_events_7d
    ) AS latest_observation_time,

    (
        SELECT COUNT(*)
        FROM step5_candidate_pairs_7d
    ) AS candidate_pair_rows,

    (
        SELECT SUM(purchase_label)
        FROM step5_candidate_labels_7d
    ) AS positive_labels,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                item_id
            FROM step5_candidate_pairs_7d
            GROUP BY
                user_id,
                item_id
            HAVING COUNT(*) > 1
        )
    ) AS duplicate_candidate_keys
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 142, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_item_base_7d AS

WITH pair_aggregation AS (
    SELECT
        user_id,
        item_id,

        MIN(item_category)
            AS item_category,

        COUNT(DISTINCT item_category)
            AS item_category_count,

        COUNT(*)
            AS pair_raw_action_count,

        COUNT(*) FILTER (
            WHERE behavior_type = 1
        ) AS pair_view_count_observation,

        COUNT(*) FILTER (
            WHERE behavior_type = 2
        ) AS pair_favorite_count_observation,

        COUNT(*) FILTER (
            WHERE behavior_type = 3
        ) AS pair_cart_count_observation,

        COUNT(*) FILTER (
            WHERE behavior_type = 4
        ) AS pair_purchase_count_observation,

        MIN(time)
            AS pair_first_action_time,

        MAX(time)
            AS pair_last_action_time,

        COUNT(
            DISTINCT CAST(time AS DATE)
        ) AS pair_active_days_observation,

        COUNT(DISTINCT time)
            AS pair_active_hours_observation

    FROM step5_observation_events_7d

    GROUP BY
        user_id,
        item_id
)

SELECT
    user_id,
    item_id,
    item_category,
    item_category_count,

    pair_raw_action_count,

    pair_view_count_observation,
    pair_favorite_count_observation,
    pair_cart_count_observation,
    pair_purchase_count_observation,

    pair_first_action_time,
    pair_last_action_time,

    pair_active_days_observation,
    pair_active_hours_observation,

    GREATEST(
        pair_view_count_observation - 1,
        0
    ) AS pair_repeat_view_count_observation,

    DATE_DIFF(
        'hour',
        pair_last_action_time,
        TIMESTAMP '{feature_cutoff_sql}'
    ) AS pair_recency_hours,

    CAST(
        100.0
        * pair_purchase_count_observation
        / NULLIF(pair_raw_action_count, 0)
        AS DOUBLE
    ) AS pair_purchase_action_pct_observation,

    CAST(
        100.0
        * (
            pair_favorite_count_observation
            + pair_cart_count_observation
            + pair_purchase_count_observation
        )
        / NULLIF(pair_raw_action_count, 0)
        AS DOUBLE
    ) AS pair_high_intent_action_pct_observation

FROM pair_aggregation
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 142, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,

    SUM(pair_raw_action_count)
        AS restored_observation_actions,

    COUNT(DISTINCT user_id)
        AS covered_users,

    COUNT(DISTINCT item_id)
        AS covered_items,

    MIN(pair_recency_hours)
        AS minimum_recency_hours,

    MAX(pair_recency_hours)
        AS maximum_recency_hours,

    SUM(
        CASE
            WHEN item_category_count > 1
            THEN 1 ELSE 0
        END
    ) AS multiple_category_pairs,

    SUM(
        CASE
            WHEN pair_raw_action_count
                 <>
                 (
                     pair_view_count_observation
                     + pair_favorite_count_observation
                     + pair_cart_count_observation
                     + pair_purchase_count_observation
                 )
            THEN 1 ELSE 0
        END
    ) AS behavior_sum_violations,

    (
        SELECT COUNT(*)
        FROM (
            SELECT
                user_id,
                item_id
            FROM step5_user_item_base_7d
            GROUP BY
                user_id,
                item_id
            HAVING COUNT(*) > 1
        )
    ) AS duplicate_keys

FROM step5_user_item_base_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 143, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_item_base_7d
)
TO '{user_item_base_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 143, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_data AS (
    SELECT *
    FROM read_parquet(
        '{user_item_base_7d_sql_path}'
    )
),
duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            user_id,
            item_id
        FROM saved_data
        GROUP BY
            user_id,
            item_id
        HAVING COUNT(*) > 1
    )
)
SELECT
    COUNT(*) AS saved_rows,

    SUM(
        pair_raw_action_count
    ) AS restored_observation_actions,

    COUNT(
        DISTINCT user_id
    ) AS covered_users,

    COUNT(
        DISTINCT item_id
    ) AS covered_items,

    MIN(
        pair_recency_hours
    ) AS minimum_recency_hours,

    MAX(
        pair_recency_hours
    ) AS maximum_recency_hours,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM saved_data
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 144, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_item_time_features_7d AS

SELECT
    user_id,
    item_id,

    MIN(item_category)
        AS item_category,

    MIN(time)
        AS pair_first_action_time,

    MAX(time)
        AS pair_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    )
        AS pair_recency_hours,

    {pair_window_sql}

FROM step5_observation_events_7d

GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 144, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_item_time_features_7d
)
TO '{user_item_time_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 144, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{user_item_time_features_7d_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            user_id,
            item_id
        FROM saved_features
        GROUP BY
            user_id,
            item_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS feature_rows,

    SUM(
        pair_total_actions_30d
    ) AS restored_observation_actions,

    MIN(
        pair_recency_hours
    ) AS minimum_recency_hours,

    MAX(
        pair_recency_hours
    ) AS maximum_recency_hours,

    SUM(
        CASE
            WHEN {order_violation_sql}
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                pair_total_actions_1d
                != (
                    pair_view_count_1d
                    + pair_favorite_count_1d
                    + pair_cart_count_1d
                    + pair_purchase_count_1d
                )

                OR pair_total_actions_3d
                != (
                    pair_view_count_3d
                    + pair_favorite_count_3d
                    + pair_cart_count_3d
                    + pair_purchase_count_3d
                )

                OR pair_total_actions_7d
                != (
                    pair_view_count_7d
                    + pair_favorite_count_7d
                    + pair_cart_count_7d
                    + pair_purchase_count_7d
                )

                OR pair_total_actions_14d
                != (
                    pair_view_count_14d
                    + pair_favorite_count_14d
                    + pair_cart_count_14d
                    + pair_purchase_count_14d
                )

                OR pair_total_actions_30d
                != (
                    pair_view_count_30d
                    + pair_favorite_count_30d
                    + pair_cart_count_30d
                    + pair_purchase_count_30d
                )

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    SUM(
        CASE
            WHEN
                pair_purchase_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR pair_purchase_action_pct_3d
                    NOT BETWEEN 0 AND 100
                OR pair_purchase_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR pair_purchase_action_pct_14d
                    NOT BETWEEN 0 AND 100
                OR pair_purchase_action_pct_30d
                    NOT BETWEEN 0 AND 100
                OR pair_high_intent_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR pair_high_intent_action_pct_3d
                    NOT BETWEEN 0 AND 100
                OR pair_high_intent_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR pair_high_intent_action_pct_14d
                    NOT BETWEEN 0 AND 100
                OR pair_high_intent_action_pct_30d
                    NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS percentage_range_violations,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM saved_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 144, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*) AS column_count
FROM DESCRIBE
    SELECT *
    FROM read_parquet(
        '{user_item_time_features_7d_sql_path}'
    )
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 145, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_item_time_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 146, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_time_features_7d AS

SELECT
    user_id,

    MIN(time)
        AS user_first_action_time,

    MAX(time)
        AS user_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    )
        AS user_recency_hours,

    {user_window_sql}

FROM step5_observation_events_7d

GROUP BY user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 146, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_time_features_7d
)
TO '{user_time_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 146, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{user_time_features_7d_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_user_ids
    FROM (
        SELECT user_id
        FROM saved_features
        GROUP BY user_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS user_feature_rows,

    SUM(
        user_total_actions_30d
    ) AS restored_observation_actions,

    MIN(
        user_recency_hours
    ) AS minimum_user_recency_hours,

    MAX(
        user_recency_hours
    ) AS maximum_user_recency_hours,

    SUM(
        CASE
            WHEN {user_order_violation_sql}
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                user_total_actions_1d
                != (
                    user_view_count_1d
                    + user_favorite_count_1d
                    + user_cart_count_1d
                    + user_purchase_count_1d
                )

                OR user_total_actions_3d
                != (
                    user_view_count_3d
                    + user_favorite_count_3d
                    + user_cart_count_3d
                    + user_purchase_count_3d
                )

                OR user_total_actions_7d
                != (
                    user_view_count_7d
                    + user_favorite_count_7d
                    + user_cart_count_7d
                    + user_purchase_count_7d
                )

                OR user_total_actions_14d
                != (
                    user_view_count_14d
                    + user_favorite_count_14d
                    + user_cart_count_14d
                    + user_purchase_count_14d
                )

                OR user_total_actions_30d
                != (
                    user_view_count_30d
                    + user_favorite_count_30d
                    + user_cart_count_30d
                    + user_purchase_count_30d
                )

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    SUM(
        CASE
            WHEN
                user_purchase_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR user_purchase_action_pct_3d
                    NOT BETWEEN 0 AND 100
                OR user_purchase_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR user_purchase_action_pct_14d
                    NOT BETWEEN 0 AND 100
                OR user_purchase_action_pct_30d
                    NOT BETWEEN 0 AND 100
                OR user_high_intent_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR user_high_intent_action_pct_3d
                    NOT BETWEEN 0 AND 100
                OR user_high_intent_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR user_high_intent_action_pct_14d
                    NOT BETWEEN 0 AND 100
                OR user_high_intent_action_pct_30d
                    NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS percentage_range_violations,

    (
        SELECT duplicate_user_ids
        FROM duplicate_check
    ) AS duplicate_user_ids

FROM saved_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 146, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_time_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 147, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_item_time_features_7d AS

SELECT
    item_id,

    MIN(item_category)
        AS item_category,

    COUNT(DISTINCT item_category)
        AS item_category_count,

    MIN(time)
        AS item_first_action_time,

    MAX(time)
        AS item_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    )
        AS item_recency_hours,

    {item_window_sql}

FROM step5_observation_events_7d

GROUP BY item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 147, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_item_time_features_7d
)
TO '{item_time_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 147, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{item_time_features_7d_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_item_ids
    FROM (
        SELECT item_id
        FROM saved_features
        GROUP BY item_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS item_feature_rows,

    SUM(
        item_total_actions_30d
    ) AS restored_observation_actions,

    MIN(
        item_recency_hours
    ) AS minimum_item_recency_hours,

    MAX(
        item_recency_hours
    ) AS maximum_item_recency_hours,

    SUM(
        CASE
            WHEN item_category_count > 1
            THEN 1
            ELSE 0
        END
    ) AS multiple_category_items,

    SUM(
        CASE
            WHEN {item_order_violation_sql}
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                item_total_actions_1d
                != (
                    item_view_count_1d
                    + item_favorite_count_1d
                    + item_cart_count_1d
                    + item_purchase_count_1d
                )

                OR item_total_actions_7d
                != (
                    item_view_count_7d
                    + item_favorite_count_7d
                    + item_cart_count_7d
                    + item_purchase_count_7d
                )

                OR item_total_actions_30d
                != (
                    item_view_count_30d
                    + item_favorite_count_30d
                    + item_cart_count_30d
                    + item_purchase_count_30d
                )

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    SUM(
        CASE
            WHEN
                item_purchase_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR item_purchase_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR item_purchase_action_pct_30d
                    NOT BETWEEN 0 AND 100
                OR item_high_intent_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR item_high_intent_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR item_high_intent_action_pct_30d
                    NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS percentage_range_violations,

    (
        SELECT duplicate_item_ids
        FROM duplicate_check
    ) AS duplicate_item_ids

FROM saved_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 147, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{item_time_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 148, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_category_time_features_7d AS

SELECT
    item_category,

    MIN(time)
        AS category_first_action_time,

    MAX(time)
        AS category_last_action_time,

    DATE_DIFF(
        'hour',
        MAX(time),
        TIMESTAMP '{feature_cutoff_sql}'
    )
        AS category_recency_hours,

    {category_window_sql}

FROM step5_observation_events_7d

GROUP BY item_category
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 148, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_category_time_features_7d
)
TO '{category_time_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 148, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{category_time_features_7d_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_categories
    FROM (
        SELECT item_category
        FROM saved_features
        GROUP BY item_category
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS category_feature_rows,

    SUM(
        category_total_actions_30d
    ) AS restored_observation_actions,

    SUM(
        category_unique_items_30d
    ) AS restored_observation_items,

    MIN(
        category_recency_hours
    ) AS minimum_category_recency_hours,

    MAX(
        category_recency_hours
    ) AS maximum_category_recency_hours,

    SUM(
        CASE
            WHEN {category_order_violation_sql}
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                category_total_actions_1d
                != (
                    category_view_count_1d
                    + category_favorite_count_1d
                    + category_cart_count_1d
                    + category_purchase_count_1d
                )

                OR category_total_actions_3d
                != (
                    category_view_count_3d
                    + category_favorite_count_3d
                    + category_cart_count_3d
                    + category_purchase_count_3d
                )

                OR category_total_actions_7d
                != (
                    category_view_count_7d
                    + category_favorite_count_7d
                    + category_cart_count_7d
                    + category_purchase_count_7d
                )

                OR category_total_actions_14d
                != (
                    category_view_count_14d
                    + category_favorite_count_14d
                    + category_cart_count_14d
                    + category_purchase_count_14d
                )

                OR category_total_actions_30d
                != (
                    category_view_count_30d
                    + category_favorite_count_30d
                    + category_cart_count_30d
                    + category_purchase_count_30d
                )

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    SUM(
        CASE
            WHEN
                category_purchase_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR category_purchase_action_pct_3d
                    NOT BETWEEN 0 AND 100
                OR category_purchase_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR category_purchase_action_pct_14d
                    NOT BETWEEN 0 AND 100
                OR category_purchase_action_pct_30d
                    NOT BETWEEN 0 AND 100
                OR category_high_intent_action_pct_1d
                    NOT BETWEEN 0 AND 100
                OR category_high_intent_action_pct_3d
                    NOT BETWEEN 0 AND 100
                OR category_high_intent_action_pct_7d
                    NOT BETWEEN 0 AND 100
                OR category_high_intent_action_pct_14d
                    NOT BETWEEN 0 AND 100
                OR category_high_intent_action_pct_30d
                    NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS percentage_range_violations,

    (
        SELECT duplicate_categories
        FROM duplicate_check
    ) AS duplicate_categories

FROM saved_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 148, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{category_time_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 149, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_category_features_7d AS

WITH aggregated AS (
    SELECT
        user_id,
        item_category,

        MIN(time)
            AS user_category_first_action_time,

        MAX(time)
            AS user_category_last_action_time,

        DATE_DIFF(
            'hour',
            MAX(time),
            TIMESTAMP '{feature_cutoff_sql}'
        )
            AS user_category_recency_hours,

        {user_category_aggregate_sql}

    FROM step5_observation_events_7d

    GROUP BY
        user_id,
        item_category
),

ranked AS (
    SELECT
        *,

        ROW_NUMBER() OVER (
            PARTITION BY user_id
            ORDER BY
                user_category_total_actions_30d DESC,
                user_category_recency_hours ASC,
                item_category ASC
        ) AS user_category_preference_rank

    FROM aggregated
),

scored AS (
    SELECT
        *,

        COALESCE(
            CAST(
                100.0
                * user_category_total_actions_1d
                / NULLIF(
                    SUM(
                        user_category_total_actions_1d
                    ) OVER (
                        PARTITION BY user_id
                    ),
                    0
                )
                AS DOUBLE
            ),
            0.0
        ) AS user_category_action_share_1d,

        COALESCE(
            CAST(
                100.0
                * user_category_total_actions_7d
                / NULLIF(
                    SUM(
                        user_category_total_actions_7d
                    ) OVER (
                        PARTITION BY user_id
                    ),
                    0
                )
                AS DOUBLE
            ),
            0.0
        ) AS user_category_action_share_7d,

        COALESCE(
            CAST(
                100.0
                * user_category_total_actions_30d
                / NULLIF(
                    SUM(
                        user_category_total_actions_30d
                    ) OVER (
                        PARTITION BY user_id
                    ),
                    0
                )
                AS DOUBLE
            ),
            0.0
        ) AS user_category_action_share_30d

    FROM ranked
)

SELECT
    user_id,
    item_category,
    user_category_preference_rank,
    user_category_first_action_time,
    user_category_last_action_time,
    user_category_recency_hours,

    {user_category_final_sql}

FROM scored
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 149, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_category_features_7d
)
TO '{user_category_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 149, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{user_category_features_7d_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            user_id,
            item_category
        FROM saved_features
        GROUP BY
            user_id,
            item_category
        HAVING COUNT(*) > 1
    )
),

user_share_sums AS (
    SELECT
        user_id,

        SUM(
            user_category_action_share_1d
        ) AS share_sum_1d,

        SUM(
            user_category_action_share_7d
        ) AS share_sum_7d,

        SUM(
            user_category_action_share_30d
        ) AS share_sum_30d

    FROM saved_features

    GROUP BY user_id
),

share_sum_check AS (
    SELECT
        SUM(
            CASE
                WHEN
                    (
                        ABS(share_sum_1d) > 0.0001
                        AND ABS(
                            share_sum_1d - 100
                        ) > 0.0001
                    )
                    OR (
                        ABS(share_sum_7d) > 0.0001
                        AND ABS(
                            share_sum_7d - 100
                        ) > 0.0001
                    )
                    OR ABS(
                        share_sum_30d - 100
                    ) > 0.0001
                THEN 1
                ELSE 0
            END
        ) AS action_share_sum_violations

    FROM user_share_sums
)

SELECT
    COUNT(*) AS user_category_rows,

    COUNT(
        DISTINCT user_id
    ) AS covered_users,

    COUNT(
        DISTINCT item_category
    ) AS covered_categories,

    SUM(
        user_category_total_actions_30d
    ) AS restored_observation_actions,

    MIN(
        user_category_recency_hours
    ) AS minimum_recency_hours,

    MAX(
        user_category_recency_hours
    ) AS maximum_recency_hours,

    SUM(
        CASE
            WHEN {user_category_order_violation_sql}
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                user_category_total_actions_1d
                != (
                    user_category_view_count_1d
                    + user_category_favorite_count_1d
                    + user_category_cart_count_1d
                    + user_category_purchase_count_1d
                )

                OR user_category_total_actions_7d
                != (
                    user_category_view_count_7d
                    + user_category_favorite_count_7d
                    + user_category_cart_count_7d
                    + user_category_purchase_count_7d
                )

                OR user_category_total_actions_30d
                != (
                    user_category_view_count_30d
                    + user_category_favorite_count_30d
                    + user_category_cart_count_30d
                    + user_category_purchase_count_30d
                )

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    SUM(
        CASE
            WHEN
                user_category_action_share_1d
                    NOT BETWEEN 0 AND 100
                OR user_category_action_share_7d
                    NOT BETWEEN 0 AND 100
                OR user_category_action_share_30d
                    NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS action_share_range_violations,

    (
        SELECT action_share_sum_violations
        FROM share_sum_check
    ) AS action_share_sum_violations,

    SUM(
        CASE
            WHEN user_category_preference_rank = 1
            THEN 1
            ELSE 0
        END
    ) AS rank_one_rows,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM saved_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 149, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_category_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 150, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_category_features_7d AS

WITH aggregated AS (
    SELECT
        user_id,
        item_category,

        MIN(time)
            AS user_category_first_action_time,

        MAX(time)
            AS user_category_last_action_time,

        DATE_DIFF(
            'hour',
            MAX(time),
            TIMESTAMP '{feature_cutoff_sql}'
        )
            AS user_category_recency_hours,

        {user_category_aggregate_sql}

    FROM step5_observation_events_7d

    GROUP BY
        user_id,
        item_category
),

ranked AS (
    SELECT
        *,

        ROW_NUMBER() OVER (
            PARTITION BY user_id
            ORDER BY
                user_category_total_actions_30d DESC,
                user_category_recency_hours ASC,
                item_category ASC
        ) AS user_category_preference_rank

    FROM aggregated
),

scored AS (
    SELECT
        *,

        COALESCE(
            CAST(
                100.0
                * user_category_total_actions_1d
                / NULLIF(
                    SUM(
                        user_category_total_actions_1d
                    ) OVER (
                        PARTITION BY user_id
                    ),
                    0
                )
                AS DOUBLE
            ),
            0.0
        ) AS user_category_action_share_1d,

        COALESCE(
            CAST(
                100.0
                * user_category_total_actions_7d
                / NULLIF(
                    SUM(
                        user_category_total_actions_7d
                    ) OVER (
                        PARTITION BY user_id
                    ),
                    0
                )
                AS DOUBLE
            ),
            0.0
        ) AS user_category_action_share_7d,

        COALESCE(
            CAST(
                100.0
                * user_category_total_actions_30d
                / NULLIF(
                    SUM(
                        user_category_total_actions_30d
                    ) OVER (
                        PARTITION BY user_id
                    ),
                    0
                )
                AS DOUBLE
            ),
            0.0
        ) AS user_category_action_share_30d

    FROM ranked
)

SELECT
    user_id,
    item_category,
    user_category_preference_rank,
    user_category_first_action_time,
    user_category_last_action_time,
    user_category_recency_hours,

    {user_category_final_sql}

FROM scored
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 150, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_category_features_7d
)
TO '{user_category_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 150, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{user_category_features_7d_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_keys
    FROM (
        SELECT
            user_id,
            item_category
        FROM saved_features
        GROUP BY
            user_id,
            item_category
        HAVING COUNT(*) > 1
    )
),

user_share_sums AS (
    SELECT
        user_id,

        SUM(
            user_category_action_share_1d
        ) AS share_sum_1d,

        SUM(
            user_category_action_share_7d
        ) AS share_sum_7d,

        SUM(
            user_category_action_share_30d
        ) AS share_sum_30d

    FROM saved_features

    GROUP BY user_id
),

share_sum_check AS (
    SELECT
        SUM(
            CASE
                WHEN
                    (
                        ABS(share_sum_1d) > 0.0001
                        AND ABS(
                            share_sum_1d - 100
                        ) > 0.0001
                    )
                    OR (
                        ABS(share_sum_7d) > 0.0001
                        AND ABS(
                            share_sum_7d - 100
                        ) > 0.0001
                    )
                    OR ABS(
                        share_sum_30d - 100
                    ) > 0.0001
                THEN 1
                ELSE 0
            END
        ) AS action_share_sum_violations

    FROM user_share_sums
)

SELECT
    COUNT(*) AS user_category_rows,

    COUNT(
        DISTINCT user_id
    ) AS covered_users,

    COUNT(
        DISTINCT item_category
    ) AS covered_categories,

    SUM(
        user_category_total_actions_30d
    ) AS restored_observation_actions,

    MIN(
        user_category_recency_hours
    ) AS minimum_recency_hours,

    MAX(
        user_category_recency_hours
    ) AS maximum_recency_hours,

    SUM(
        CASE
            WHEN {user_category_order_violation_sql}
            THEN 1
            ELSE 0
        END
    ) AS window_order_violations,

    SUM(
        CASE
            WHEN
                user_category_total_actions_1d
                != (
                    user_category_view_count_1d
                    + user_category_favorite_count_1d
                    + user_category_cart_count_1d
                    + user_category_purchase_count_1d
                )

                OR user_category_total_actions_7d
                != (
                    user_category_view_count_7d
                    + user_category_favorite_count_7d
                    + user_category_cart_count_7d
                    + user_category_purchase_count_7d
                )

                OR user_category_total_actions_30d
                != (
                    user_category_view_count_30d
                    + user_category_favorite_count_30d
                    + user_category_cart_count_30d
                    + user_category_purchase_count_30d
                )

            THEN 1
            ELSE 0
        END
    ) AS behavior_sum_violations,

    SUM(
        CASE
            WHEN
                user_category_action_share_1d
                    NOT BETWEEN 0 AND 100
                OR user_category_action_share_7d
                    NOT BETWEEN 0 AND 100
                OR user_category_action_share_30d
                    NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS action_share_range_violations,

    (
        SELECT action_share_sum_violations
        FROM share_sum_check
    ) AS action_share_sum_violations,

    SUM(
        CASE
            WHEN user_category_preference_rank = 1
            THEN 1
            ELSE 0
        END
    ) AS rank_one_rows,

    (
        SELECT duplicate_keys
        FROM duplicate_check
    ) AS duplicate_keys

FROM saved_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 150, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_category_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 151, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_lifecycle_features_7d AS

WITH active_dates AS (
    -- 每名用户每天只保留一条活跃记录
    SELECT DISTINCT
        user_id,
        CAST(time AS DATE) AS action_date

    FROM step5_observation_events_7d
),

numbered_dates AS (
    -- 连续日期减去连续序号后会得到相同的分组标识
    SELECT
        user_id,
        action_date,

        action_date
        - CAST(
            ROW_NUMBER() OVER (
                PARTITION BY user_id
                ORDER BY action_date
            )
            AS INTEGER
        ) AS streak_group

    FROM active_dates
),

streak_details AS (
    -- 统计每一段连续活跃区间
    SELECT
        user_id,
        streak_group,

        MIN(action_date)
            AS streak_start_date,

        MAX(action_date)
            AS streak_end_date,

        COUNT(*)
            AS streak_length_days

    FROM numbered_dates

    GROUP BY
        user_id,
        streak_group
),

lifecycle_summary AS (
    -- 汇总到一名用户一行
    SELECT
        user_id,

        MAX(streak_length_days)
            AS user_max_consecutive_active_days_30d,

        MAX(
            CASE
                WHEN streak_end_date = CAST(
                    TIMESTAMP '{feature_cutoff_sql}'
                    - INTERVAL '1 day'
                    AS DATE
                )
                THEN streak_length_days
                ELSE 0
            END
        ) AS user_current_consecutive_active_days,

        COUNT(*)
            AS user_active_streak_count_30d,

        CAST(
            AVG(streak_length_days)
            AS DOUBLE
        ) AS user_avg_active_streak_days_30d

    FROM streak_details

    GROUP BY user_id
),

user_time AS (
    SELECT *
    FROM read_parquet(
        '{user_time_features_7d_sql_path}'
    )
)

SELECT
    user_time.user_id,

    user_time.user_last_action_time,

    lifecycle_summary
        .user_max_consecutive_active_days_30d,

    lifecycle_summary
        .user_current_consecutive_active_days,

    lifecycle_summary
        .user_active_streak_count_30d,

    lifecycle_summary
        .user_avg_active_streak_days_30d

FROM user_time

INNER JOIN lifecycle_summary
    ON user_time.user_id
    = lifecycle_summary.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 151, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_lifecycle_features_7d
)
TO '{user_lifecycle_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 151, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{user_lifecycle_features_7d_sql_path}'
    )
),

user_time AS (
    SELECT *
    FROM read_parquet(
        '{user_time_features_7d_sql_path}'
    )
),

duplicate_check AS (
    SELECT
        COUNT(*) AS duplicate_user_ids
    FROM (
        SELECT user_id
        FROM saved_features
        GROUP BY user_id
        HAVING COUNT(*) > 1
    )
)

SELECT
    COUNT(*) AS user_rows,

    MIN(
        lifecycle.user_max_consecutive_active_days_30d
    ) AS minimum_max_streak_days,

    MAX(
        lifecycle.user_max_consecutive_active_days_30d
    ) AS maximum_max_streak_days,

    MIN(
        lifecycle.user_current_consecutive_active_days
    ) AS minimum_current_streak_days,

    MAX(
        lifecycle.user_current_consecutive_active_days
    ) AS maximum_current_streak_days,

    SUM(
        CASE
            WHEN
                lifecycle
                    .user_current_consecutive_active_days
                >
                lifecycle
                    .user_max_consecutive_active_days_30d
            THEN 1
            ELSE 0
        END
    ) AS streak_relation_violations,

    SUM(
        CASE
            WHEN
                CAST(
                    lifecycle.user_last_action_time
                    AS DATE
                )
                != CAST(
                    TIMESTAMP '{feature_cutoff_sql}'
                    - INTERVAL '1 day'
                    AS DATE
                )
                AND lifecycle
                    .user_current_consecutive_active_days
                    != 0
            THEN 1
            ELSE 0
        END
    ) AS stale_current_streak_violations,

    SUM(
        CASE
            WHEN
                ABS(
                    lifecycle
                        .user_avg_active_streak_days_30d
                    * lifecycle
                        .user_active_streak_count_30d
                    - user_time.user_active_days_30d
                ) > 0.0001
            THEN 1
            ELSE 0
        END
    ) AS active_day_reconciliation_violations,

    (
        SELECT duplicate_user_ids
        FROM duplicate_check
    ) AS duplicate_user_ids

FROM saved_features AS lifecycle

INNER JOIN user_time
    ON lifecycle.user_id
    = user_time.user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 151, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_lifecycle_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 152, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_item_lifecycle_features_7d AS

WITH weighted_events AS (
    SELECT
        item_id,
        time,
        CAST(time AS DATE) AS action_date,

        CASE behavior_type
            WHEN 1 THEN 1.0
            WHEN 2 THEN 2.0
            WHEN 3 THEN 3.0
            WHEN 4 THEN 4.0
            ELSE 0.0
        END AS action_weight,

        DATEDIFF(
            'hour',
            time,
            TIMESTAMP '{FEATURE_CUTOFF_7D}'
        ) AS event_age_hours

    FROM step5_observation_events_7d
),

item_aggregated AS (
    SELECT
        item_id,

        MIN(time) AS item_first_action_time,
        MAX(time) AS item_last_action_time,

        DATEDIFF(
            'day',
            MIN(CAST(time AS DATE)),
            MAX(CAST(time AS DATE))
        ) + 1 AS item_active_span_days_30d,

        COUNT(DISTINCT action_date)
            AS item_active_days_30d,

        SUM(action_weight)
            AS item_weighted_heat_30d,

        SUM(
            CASE
                WHEN time >=
                     TIMESTAMP '{FEATURE_CUTOFF_7D}'
                     - INTERVAL '7 days'
                THEN action_weight
                ELSE 0.0
            END
        ) AS item_weighted_heat_7d,

        SUM(
            CASE
                WHEN time <
                     TIMESTAMP '{FEATURE_CUTOFF_7D}'
                     - INTERVAL '7 days'
                THEN action_weight
                ELSE 0.0
            END
        ) AS item_weighted_heat_prior_17d,

        SUM(
            action_weight
            * POWER(
                0.5,
                event_age_hours / (7.0 * 24.0)
            )
        ) AS item_decayed_heat_score_7d

    FROM weighted_events
    GROUP BY item_id
)

SELECT
    item_id,
    item_first_action_time,
    item_last_action_time,
    item_active_span_days_30d,
    item_active_days_30d,
    item_weighted_heat_30d,
    item_weighted_heat_7d,
    item_weighted_heat_prior_17d,
    item_decayed_heat_score_7d,

    item_decayed_heat_score_7d
    / NULLIF(item_weighted_heat_30d, 0)
        AS item_heat_decay_coefficient_7d,

    100.0
    * item_weighted_heat_7d
    / NULLIF(item_weighted_heat_30d, 0)
        AS item_recent_heat_share_pct_7d,

    (
        (item_weighted_heat_7d + 1.0) / 7.0
    )
    /
    (
        (item_weighted_heat_prior_17d + 1.0) / 17.0
    ) AS item_heat_trend_ratio_7d_vs_prior_17d

FROM item_aggregated
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 152, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_item_lifecycle_features_7d
)
TO '{item_lifecycle_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 152, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_rows,

    MIN(item_active_span_days_30d)
        AS minimum_active_span_days,

    MAX(item_active_span_days_30d)
        AS maximum_active_span_days,

    MIN(item_active_days_30d)
        AS minimum_active_days,

    MAX(item_active_days_30d)
        AS maximum_active_days,

    MIN(item_heat_decay_coefficient_7d)
        AS minimum_decay_coefficient,

    MAX(item_heat_decay_coefficient_7d)
        AS maximum_decay_coefficient,

    MIN(item_recent_heat_share_pct_7d)
        AS minimum_recent_heat_share_pct,

    MAX(item_recent_heat_share_pct_7d)
        AS maximum_recent_heat_share_pct,

    MIN(item_heat_trend_ratio_7d_vs_prior_17d)
        AS minimum_heat_trend_ratio,

    MAX(item_heat_trend_ratio_7d_vs_prior_17d)
        AS maximum_heat_trend_ratio,

    SUM(
        CASE
            WHEN item_active_days_30d < 1
              OR item_active_days_30d
                 > item_active_span_days_30d
            THEN 1
            ELSE 0
        END
    ) AS active_day_span_violations,

    SUM(
        CASE
            WHEN ABS(
                item_weighted_heat_30d
                - item_weighted_heat_7d
                - item_weighted_heat_prior_17d
            ) > 0.000001
            THEN 1
            ELSE 0
        END
    ) AS heat_reconciliation_violations,

    SUM(
        CASE
            WHEN item_decayed_heat_score_7d < 0
              OR item_decayed_heat_score_7d
                 > item_weighted_heat_30d + 0.000001
            THEN 1
            ELSE 0
        END
    ) AS decayed_score_violations,

    SUM(
        CASE
            WHEN item_heat_decay_coefficient_7d <= 0
              OR item_heat_decay_coefficient_7d > 1
            THEN 1
            ELSE 0
        END
    ) AS decay_coefficient_range_violations,

    SUM(
        CASE
            WHEN item_recent_heat_share_pct_7d < 0
              OR item_recent_heat_share_pct_7d > 100
            THEN 1
            ELSE 0
        END
    ) AS recent_heat_share_violations,

    SUM(
        CASE
            WHEN item_last_action_time
                 >= TIMESTAMP '{FEATURE_CUTOFF_7D}'
            THEN 1
            ELSE 0
        END
    ) AS feature_time_leakage_violations,

    SUM(
        CASE
            WHEN NOT ISFINITE(
                CAST(item_decayed_heat_score_7d AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(item_heat_decay_coefficient_7d AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(item_recent_heat_share_pct_7d AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(
                    item_heat_trend_ratio_7d_vs_prior_17d
                    AS DOUBLE
                )
            )
            THEN 1
            ELSE 0
        END
    ) AS invalid_numeric_rows,

    COUNT(*) - COUNT(DISTINCT item_id)
        AS duplicate_item_ids

FROM read_parquet(
    '{item_lifecycle_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 152, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{item_lifecycle_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 153, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_item_lifecycle_features_7d AS

WITH weighted_events AS (
    SELECT
        item_id,
        time,
        CAST(time AS DATE) AS action_date,

        CASE behavior_type
            WHEN 1 THEN 1.0
            WHEN 2 THEN 2.0
            WHEN 3 THEN 3.0
            WHEN 4 THEN 4.0
            ELSE 0.0
        END AS action_weight,

        DATEDIFF(
            'hour',
            time,
            TIMESTAMP '{FEATURE_CUTOFF_7D}'
        ) AS event_age_hours

    FROM step5_observation_events_7d
),

item_aggregated AS (
    SELECT
        item_id,

        MIN(time) AS item_first_action_time,
        MAX(time) AS item_last_action_time,

        DATEDIFF(
            'day',
            MIN(CAST(time AS DATE)),
            MAX(CAST(time AS DATE))
        ) + 1 AS item_active_span_days_30d,

        COUNT(DISTINCT action_date)
            AS item_active_days_30d,

        SUM(action_weight)
            AS item_weighted_heat_30d,

        SUM(
            CASE
                WHEN time >=
                     TIMESTAMP '{FEATURE_CUTOFF_7D}'
                     - INTERVAL '7 days'
                THEN action_weight
                ELSE 0.0
            END
        ) AS item_weighted_heat_7d,

        SUM(
            CASE
                WHEN time <
                     TIMESTAMP '{FEATURE_CUTOFF_7D}'
                     - INTERVAL '7 days'
                THEN action_weight
                ELSE 0.0
            END
        ) AS item_weighted_heat_prior_17d,

        SUM(
            action_weight
            * POWER(
                0.5,
                event_age_hours / (7.0 * 24.0)
            )
        ) AS item_decayed_heat_score_7d

    FROM weighted_events
    GROUP BY item_id
)

SELECT
    item_id,
    item_first_action_time,
    item_last_action_time,
    item_active_span_days_30d,
    item_active_days_30d,
    item_weighted_heat_30d,
    item_weighted_heat_7d,
    item_weighted_heat_prior_17d,
    item_decayed_heat_score_7d,

    item_decayed_heat_score_7d
    / NULLIF(item_weighted_heat_30d, 0)
        AS item_heat_decay_coefficient_7d,

    100.0
    * item_weighted_heat_7d
    / NULLIF(item_weighted_heat_30d, 0)
        AS item_recent_heat_share_pct_7d,

    (
        (item_weighted_heat_7d + 1.0) / 7.0
    )
    /
    (
        (item_weighted_heat_prior_17d + 1.0) / 17.0
    ) AS item_heat_trend_ratio_7d_vs_prior_17d

FROM item_aggregated
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 153, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_item_lifecycle_features_7d
)
TO '{item_lifecycle_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 153, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS item_rows,

    MIN(item_active_span_days_30d)
        AS minimum_active_span_days,

    MAX(item_active_span_days_30d)
        AS maximum_active_span_days,

    MIN(item_active_days_30d)
        AS minimum_active_days,

    MAX(item_active_days_30d)
        AS maximum_active_days,

    MIN(item_heat_decay_coefficient_7d)
        AS minimum_decay_coefficient,

    MAX(item_heat_decay_coefficient_7d)
        AS maximum_decay_coefficient,

    MIN(item_recent_heat_share_pct_7d)
        AS minimum_recent_heat_share_pct,

    MAX(item_recent_heat_share_pct_7d)
        AS maximum_recent_heat_share_pct,

    MIN(item_heat_trend_ratio_7d_vs_prior_17d)
        AS minimum_heat_trend_ratio,

    MAX(item_heat_trend_ratio_7d_vs_prior_17d)
        AS maximum_heat_trend_ratio,

    SUM(
        CASE
            WHEN item_active_days_30d < 1
              OR item_active_days_30d
                 > item_active_span_days_30d
            THEN 1
            ELSE 0
        END
    ) AS active_day_span_violations,

    SUM(
        CASE
            WHEN ABS(
                item_weighted_heat_30d
                - item_weighted_heat_7d
                - item_weighted_heat_prior_17d
            ) > 0.000001
            THEN 1
            ELSE 0
        END
    ) AS heat_reconciliation_violations,

    SUM(
        CASE
            WHEN item_decayed_heat_score_7d < 0
              OR item_decayed_heat_score_7d
                 > item_weighted_heat_30d + 0.000001
            THEN 1
            ELSE 0
        END
    ) AS decayed_score_violations,

    SUM(
        CASE
            WHEN item_heat_decay_coefficient_7d <= 0
              OR item_heat_decay_coefficient_7d > 1
            THEN 1
            ELSE 0
        END
    ) AS decay_coefficient_range_violations,

    SUM(
        CASE
            WHEN item_recent_heat_share_pct_7d < 0
              OR item_recent_heat_share_pct_7d > 100
            THEN 1
            ELSE 0
        END
    ) AS recent_heat_share_violations,

    SUM(
        CASE
            WHEN item_last_action_time
                 >= TIMESTAMP '{FEATURE_CUTOFF_7D}'
            THEN 1
            ELSE 0
        END
    ) AS feature_time_leakage_violations,

    SUM(
        CASE
            WHEN NOT ISFINITE(
                CAST(item_decayed_heat_score_7d AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(item_heat_decay_coefficient_7d AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(item_recent_heat_share_pct_7d AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(
                    item_heat_trend_ratio_7d_vs_prior_17d
                    AS DOUBLE
                )
            )
            THEN 1
            ELSE 0
        END
    ) AS invalid_numeric_rows,

    COUNT(*) - COUNT(DISTINCT item_id)
        AS duplicate_item_ids

FROM read_parquet(
    '{item_lifecycle_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 153, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{item_lifecycle_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 154, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_item_sequence_features_7d AS

WITH hourly_behavior AS (
    SELECT
        user_id,
        item_id,
        time AS action_hour,

        COUNT(*) AS hourly_raw_action_count,

        MAX(CAST(behavior_type AS INTEGER))
            AS behavior_stage

    FROM step5_observation_events_7d

    GROUP BY
        user_id,
        item_id,
        time
),

ordered_behavior AS (
    SELECT
        user_id,
        item_id,
        action_hour,
        hourly_raw_action_count,
        behavior_stage,

        LAG(action_hour) OVER (
            PARTITION BY user_id, item_id
            ORDER BY action_hour
        ) AS previous_action_hour,

        LAG(behavior_stage) OVER (
            PARTITION BY user_id, item_id
            ORDER BY action_hour
        ) AS previous_behavior_stage

    FROM hourly_behavior
),

behavior_with_gaps AS (
    SELECT
        *,

        CASE
            WHEN previous_action_hour IS NULL
            THEN NULL

            ELSE DATEDIFF(
                'hour',
                previous_action_hour,
                action_hour
            )
        END AS pair_gap_hours

    FROM ordered_behavior
),

sequence_aggregated AS (
    SELECT
        user_id,
        item_id,

        MIN(action_hour)
            AS pair_sequence_first_time,

        MAX(action_hour)
            AS pair_sequence_last_time,

        SUM(hourly_raw_action_count)
            AS pair_raw_action_count,

        COUNT(*)
            AS pair_distinct_active_hours,

        DATEDIFF(
            'hour',
            MIN(action_hour),
            MAX(action_hour)
        ) AS pair_first_to_last_span_hours,

        COALESCE(
            AVG(pair_gap_hours),
            0.0
        ) AS pair_avg_gap_hours,

        COALESCE(
            MEDIAN(pair_gap_hours),
            0.0
        ) AS pair_median_gap_hours,

        COALESCE(
            ARG_MAX(
                pair_gap_hours,
                action_hour
            ),
            0
        ) AS pair_last_gap_hours,

        ARG_MIN(
            behavior_stage,
            action_hour
        ) AS pair_first_behavior_stage,

        ARG_MAX(
            behavior_stage,
            action_hour
        ) AS pair_last_behavior_stage,

        SUM(
            CASE
                WHEN previous_behavior_stage
                     IS NOT NULL
                 AND behavior_stage
                     = previous_behavior_stage
                THEN 1
                ELSE 0
            END
        ) AS pair_same_stage_transition_count,

        SUM(
            CASE
                WHEN previous_behavior_stage
                     IS NOT NULL
                 AND behavior_stage
                     > previous_behavior_stage
                THEN 1
                ELSE 0
            END
        ) AS pair_forward_stage_transition_count,

        SUM(
            CASE
                WHEN previous_behavior_stage
                     IS NOT NULL
                 AND behavior_stage
                     < previous_behavior_stage
                THEN 1
                ELSE 0
            END
        ) AS pair_reverse_stage_transition_count,

        SUM(
            CASE
                WHEN previous_behavior_stage = 1
                 AND behavior_stage = 2
                THEN 1
                ELSE 0
            END
        ) AS pair_view_to_favorite_count,

        SUM(
            CASE
                WHEN previous_behavior_stage = 1
                 AND behavior_stage = 3
                THEN 1
                ELSE 0
            END
        ) AS pair_view_to_cart_count,

        SUM(
            CASE
                WHEN previous_behavior_stage = 1
                 AND behavior_stage = 4
                THEN 1
                ELSE 0
            END
        ) AS pair_view_to_purchase_count,

        SUM(
            CASE
                WHEN previous_behavior_stage = 2
                 AND behavior_stage = 3
                THEN 1
                ELSE 0
            END
        ) AS pair_favorite_to_cart_count,

        SUM(
            CASE
                WHEN previous_behavior_stage = 2
                 AND behavior_stage = 4
                THEN 1
                ELSE 0
            END
        ) AS pair_favorite_to_purchase_count,

        SUM(
            CASE
                WHEN previous_behavior_stage = 3
                 AND behavior_stage = 4
                THEN 1
                ELSE 0
            END
        ) AS pair_cart_to_purchase_count

    FROM behavior_with_gaps

    GROUP BY
        user_id,
        item_id
)

SELECT
    *,

    CASE
        WHEN pair_distinct_active_hours <= 1
        THEN 0.0

        ELSE
            100.0
            * pair_same_stage_transition_count
            / (pair_distinct_active_hours - 1)
    END AS pair_same_stage_transition_pct,

    CASE
        WHEN pair_distinct_active_hours <= 1
        THEN 0.0

        ELSE
            100.0
            * pair_forward_stage_transition_count
            / (pair_distinct_active_hours - 1)
    END AS pair_forward_stage_transition_pct

FROM sequence_aggregated
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 154, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_item_sequence_features_7d
)
TO '{user_item_sequence_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 154, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS pair_rows,

    SUM(pair_raw_action_count)
        AS restored_observation_actions,

    MIN(pair_distinct_active_hours)
        AS minimum_distinct_active_hours,

    MAX(pair_distinct_active_hours)
        AS maximum_distinct_active_hours,

    MIN(pair_first_to_last_span_hours)
        AS minimum_pair_span_hours,

    MAX(pair_first_to_last_span_hours)
        AS maximum_pair_span_hours,

    MIN(pair_avg_gap_hours)
        AS minimum_average_gap_hours,

    MAX(pair_avg_gap_hours)
        AS maximum_average_gap_hours,

    SUM(
        CASE
            WHEN pair_raw_action_count
                 < pair_distinct_active_hours
            THEN 1
            ELSE 0
        END
    ) AS raw_action_hour_violations,

    SUM(
        CASE
            WHEN pair_sequence_first_time
                 > pair_sequence_last_time
            THEN 1
            ELSE 0
        END
    ) AS sequence_time_order_violations,

    SUM(
        CASE
            WHEN pair_avg_gap_hours < 0
              OR pair_median_gap_hours < 0
              OR pair_last_gap_hours < 0
              OR pair_avg_gap_hours
                 > pair_first_to_last_span_hours
              OR pair_median_gap_hours
                 > pair_first_to_last_span_hours
              OR pair_last_gap_hours
                 > pair_first_to_last_span_hours
            THEN 1
            ELSE 0
        END
    ) AS gap_range_violations,

    SUM(
        CASE
            WHEN pair_distinct_active_hours = 1
             AND (
                 pair_avg_gap_hours <> 0
                 OR pair_median_gap_hours <> 0
                 OR pair_last_gap_hours <> 0
             )
            THEN 1
            ELSE 0
        END
    ) AS single_hour_gap_violations,

    SUM(
        CASE
            WHEN
                pair_same_stage_transition_count
                + pair_forward_stage_transition_count
                + pair_reverse_stage_transition_count
                <> pair_distinct_active_hours - 1
            THEN 1
            ELSE 0
        END
    ) AS transition_reconciliation_violations,

    SUM(
        CASE
            WHEN
                pair_view_to_favorite_count
                + pair_view_to_cart_count
                + pair_view_to_purchase_count
                + pair_favorite_to_cart_count
                + pair_favorite_to_purchase_count
                + pair_cart_to_purchase_count
                <> pair_forward_stage_transition_count
            THEN 1
            ELSE 0
        END
    ) AS forward_transition_detail_violations,

    SUM(
        CASE
            WHEN pair_first_behavior_stage
                 NOT BETWEEN 1 AND 4
              OR pair_last_behavior_stage
                 NOT BETWEEN 1 AND 4
            THEN 1
            ELSE 0
        END
    ) AS behavior_stage_range_violations,

    SUM(
        CASE
            WHEN pair_same_stage_transition_pct
                 NOT BETWEEN 0 AND 100
              OR pair_forward_stage_transition_pct
                 NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS transition_percentage_range_violations,

    SUM(
        CASE
            WHEN pair_distinct_active_hours = 1
             AND pair_same_stage_transition_pct <> 0
            THEN 1

            WHEN pair_distinct_active_hours > 1
             AND ABS(
                 pair_same_stage_transition_pct
                 - (
                     100.0
                     * pair_same_stage_transition_count
                     / (pair_distinct_active_hours - 1)
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS same_stage_percentage_violations,

    SUM(
        CASE
            WHEN pair_distinct_active_hours = 1
             AND pair_forward_stage_transition_pct <> 0
            THEN 1

            WHEN pair_distinct_active_hours > 1
             AND ABS(
                 pair_forward_stage_transition_pct
                 - (
                     100.0
                     * pair_forward_stage_transition_count
                     / (pair_distinct_active_hours - 1)
                 )
             ) > 0.000001
            THEN 1

            ELSE 0
        END
    ) AS forward_percentage_violations,

    SUM(
        CASE
            WHEN pair_sequence_last_time
                 >= TIMESTAMP '{FEATURE_CUTOFF_7D}'
            THEN 1
            ELSE 0
        END
    ) AS feature_time_leakage_violations,

    SUM(
        CASE
            WHEN NOT ISFINITE(
                CAST(pair_avg_gap_hours AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(pair_median_gap_hours AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(pair_same_stage_transition_pct AS DOUBLE)
            )
              OR NOT ISFINITE(
                CAST(pair_forward_stage_transition_pct AS DOUBLE)
            )
            THEN 1
            ELSE 0
        END
    ) AS invalid_numeric_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys

FROM read_parquet(
    '{user_item_sequence_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 154, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_item_sequence_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 155, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_item_behavior_flags_7d AS

SELECT
    user_id,
    item_id,

    MAX(
        CASE
            WHEN behavior_type = 1 THEN 1
            ELSE 0
        END
    ) AS pair_has_view,

    MAX(
        CASE
            WHEN behavior_type = 2 THEN 1
            ELSE 0
        END
    ) AS pair_has_favorite,

    MAX(
        CASE
            WHEN behavior_type = 3 THEN 1
            ELSE 0
        END
    ) AS pair_has_cart,

    MAX(
        CASE
            WHEN behavior_type = 4 THEN 1
            ELSE 0
        END
    ) AS pair_has_purchase

FROM step5_observation_events_7d

GROUP BY
    user_id,
    item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 155, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_pair_funnel_summary_7d AS

SELECT
    user_id,

    COUNT(*)
        AS user_item_pair_count_30d,

    SUM(pair_has_view)
        AS user_viewed_item_pairs_30d,

    SUM(pair_has_favorite)
        AS user_favorited_item_pairs_30d,

    SUM(pair_has_cart)
        AS user_carted_item_pairs_30d,

    SUM(pair_has_purchase)
        AS user_purchased_item_pairs_30d,

    SUM(
        CASE
            WHEN pair_has_view = 1
             AND pair_has_favorite = 1
            THEN 1
            ELSE 0
        END
    ) AS user_view_favorite_pairs_30d,

    SUM(
        CASE
            WHEN pair_has_favorite = 1
             AND pair_has_cart = 1
            THEN 1
            ELSE 0
        END
    ) AS user_favorite_cart_pairs_30d,

    SUM(
        CASE
            WHEN pair_has_cart = 1
             AND pair_has_purchase = 1
            THEN 1
            ELSE 0
        END
    ) AS user_cart_purchase_pairs_30d,

    SUM(
        CASE
            WHEN pair_has_view = 1
             AND pair_has_purchase = 1
            THEN 1
            ELSE 0
        END
    ) AS user_view_purchase_pairs_30d

FROM step5_user_item_behavior_flags_7d

GROUP BY user_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 155, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_business_features_7d AS

WITH user_base AS (
    SELECT
        user_time.user_id,

        user_time.user_recency_hours,
        user_time.user_total_actions_30d,
        user_time.user_purchase_count_30d,
        user_time.user_active_days_30d,

        funnel.user_item_pair_count_30d,
        funnel.user_viewed_item_pairs_30d,
        funnel.user_favorited_item_pairs_30d,
        funnel.user_carted_item_pairs_30d,
        funnel.user_purchased_item_pairs_30d,
        funnel.user_view_favorite_pairs_30d,
        funnel.user_favorite_cart_pairs_30d,
        funnel.user_cart_purchase_pairs_30d,
        funnel.user_view_purchase_pairs_30d

    FROM read_parquet(
        '{user_time_features_7d_sql_path}'
    ) AS user_time

    INNER JOIN step5_user_pair_funnel_summary_7d
        AS funnel
        ON user_time.user_id = funnel.user_id
),

scored_users AS (
    SELECT
        *,

        6 - NTILE(5) OVER (
            ORDER BY
                user_recency_hours ASC,
                user_id ASC
        ) AS user_r_score,

        NTILE(5) OVER (
            ORDER BY
                user_total_actions_30d ASC,
                user_id ASC
        ) AS user_f_score,

        NTILE(5) OVER (
            ORDER BY
                user_purchase_count_30d ASC,
                user_id ASC
        ) AS user_m_purchase_proxy_score

    FROM user_base
),

rfm_users AS (
    SELECT
        *,

        user_r_score
        + user_f_score
        + user_m_purchase_proxy_score
            AS user_rfm_proxy_score

    FROM scored_users
)

SELECT
    user_id,
    user_recency_hours,
    user_total_actions_30d,
    user_purchase_count_30d,
    user_active_days_30d,

    user_r_score,
    user_f_score,
    user_m_purchase_proxy_score,
    user_rfm_proxy_score,

    CASE
        WHEN user_rfm_proxy_score >= 12
            THEN '核心活跃购买用户'

        WHEN user_rfm_proxy_score >= 9
            THEN '潜力用户'

        WHEN user_rfm_proxy_score >= 6
            THEN '一般用户'

        ELSE '低活跃用户'
    END AS user_rfm_proxy_segment,

    user_item_pair_count_30d,
    user_viewed_item_pairs_30d,
    user_favorited_item_pairs_30d,
    user_carted_item_pairs_30d,
    user_purchased_item_pairs_30d,

    user_view_favorite_pairs_30d,
    user_favorite_cart_pairs_30d,
    user_cart_purchase_pairs_30d,
    user_view_purchase_pairs_30d,

    CASE
        WHEN user_viewed_item_pairs_30d = 0
            THEN 0.0
        ELSE
            100.0
            * user_view_favorite_pairs_30d
            / user_viewed_item_pairs_30d
    END AS user_view_to_favorite_rate_pct_30d,

    CASE
        WHEN user_favorited_item_pairs_30d = 0
            THEN 0.0
        ELSE
            100.0
            * user_favorite_cart_pairs_30d
            / user_favorited_item_pairs_30d
    END AS user_favorite_to_cart_rate_pct_30d,

    CASE
        WHEN user_carted_item_pairs_30d = 0
            THEN 0.0
        ELSE
            100.0
            * user_cart_purchase_pairs_30d
            / user_carted_item_pairs_30d
    END AS user_cart_to_purchase_rate_pct_30d,

    CASE
        WHEN user_viewed_item_pairs_30d = 0
            THEN 0.0
        ELSE
            100.0
            * user_view_purchase_pairs_30d
            / user_viewed_item_pairs_30d
    END AS user_view_to_purchase_rate_pct_30d

FROM rfm_users
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 155, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_business_features_7d
)
TO '{user_business_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 155, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS user_rows,

    SUM(user_item_pair_count_30d)
        AS restored_user_item_pairs,

    MIN(user_r_score)
        AS minimum_r_score,

    MAX(user_r_score)
        AS maximum_r_score,

    MIN(user_f_score)
        AS minimum_f_score,

    MAX(user_f_score)
        AS maximum_f_score,

    MIN(user_m_purchase_proxy_score)
        AS minimum_m_proxy_score,

    MAX(user_m_purchase_proxy_score)
        AS maximum_m_proxy_score,

    MIN(user_rfm_proxy_score)
        AS minimum_rfm_proxy_score,

    MAX(user_rfm_proxy_score)
        AS maximum_rfm_proxy_score,

    SUM(
        CASE
            WHEN user_r_score NOT BETWEEN 1 AND 5
              OR user_f_score NOT BETWEEN 1 AND 5
              OR user_m_purchase_proxy_score
                 NOT BETWEEN 1 AND 5
            THEN 1
            ELSE 0
        END
    ) AS rfm_component_score_violations,

    SUM(
        CASE
            WHEN user_rfm_proxy_score
                 <> user_r_score
                    + user_f_score
                    + user_m_purchase_proxy_score
            THEN 1
            ELSE 0
        END
    ) AS rfm_score_reconciliation_violations,

    SUM(
        CASE
            WHEN user_rfm_proxy_score
                 NOT BETWEEN 3 AND 15
            THEN 1
            ELSE 0
        END
    ) AS rfm_score_range_violations,

    SUM(
        CASE
            WHEN (
                user_rfm_proxy_score >= 12
                AND user_rfm_proxy_segment
                    <> '核心活跃购买用户'
            )
            OR (
                user_rfm_proxy_score BETWEEN 9 AND 11
                AND user_rfm_proxy_segment
                    <> '潜力用户'
            )
            OR (
                user_rfm_proxy_score BETWEEN 6 AND 8
                AND user_rfm_proxy_segment
                    <> '一般用户'
            )
            OR (
                user_rfm_proxy_score <= 5
                AND user_rfm_proxy_segment
                    <> '低活跃用户'
            )
            THEN 1
            ELSE 0
        END
    ) AS rfm_segment_violations,

    SUM(
        CASE
            WHEN user_viewed_item_pairs_30d
                 > user_item_pair_count_30d
              OR user_favorited_item_pairs_30d
                 > user_item_pair_count_30d
              OR user_carted_item_pairs_30d
                 > user_item_pair_count_30d
              OR user_purchased_item_pairs_30d
                 > user_item_pair_count_30d
            THEN 1
            ELSE 0
        END
    ) AS pair_count_range_violations,

    SUM(
        CASE
            WHEN user_view_favorite_pairs_30d
                 > LEAST(
                     user_viewed_item_pairs_30d,
                     user_favorited_item_pairs_30d
                 )
              OR user_favorite_cart_pairs_30d
                 > LEAST(
                     user_favorited_item_pairs_30d,
                     user_carted_item_pairs_30d
                 )
              OR user_cart_purchase_pairs_30d
                 > LEAST(
                     user_carted_item_pairs_30d,
                     user_purchased_item_pairs_30d
                 )
              OR user_view_purchase_pairs_30d
                 > LEAST(
                     user_viewed_item_pairs_30d,
                     user_purchased_item_pairs_30d
                 )
            THEN 1
            ELSE 0
        END
    ) AS pair_intersection_violations,

    SUM(
        CASE
            WHEN user_purchased_item_pairs_30d
                 > user_purchase_count_30d
            THEN 1
            ELSE 0
        END
    ) AS purchase_action_pair_violations,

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
            THEN 1
            ELSE 0
        END
    ) AS funnel_rate_range_violations,

    SUM(
        CASE
            WHEN user_item_pair_count_30d < 0
              OR user_viewed_item_pairs_30d < 0
              OR user_favorited_item_pairs_30d < 0
              OR user_carted_item_pairs_30d < 0
              OR user_purchased_item_pairs_30d < 0
            THEN 1
            ELSE 0
        END
    ) AS negative_value_violations,

    SUM(
        CASE
            WHEN NOT ISFINITE(
                CAST(
                    user_view_to_favorite_rate_pct_30d
                    AS DOUBLE
                )
            )
              OR NOT ISFINITE(
                CAST(
                    user_favorite_to_cart_rate_pct_30d
                    AS DOUBLE
                )
            )
              OR NOT ISFINITE(
                CAST(
                    user_cart_to_purchase_rate_pct_30d
                    AS DOUBLE
                )
            )
              OR NOT ISFINITE(
                CAST(
                    user_view_to_purchase_rate_pct_30d
                    AS DOUBLE
                )
            )
            THEN 1
            ELSE 0
        END
    ) AS invalid_value_rows,

    COUNT(*) - COUNT(DISTINCT user_id)
        AS duplicate_user_ids

FROM read_parquet(
    '{user_business_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 155, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    user_rfm_proxy_segment,

    COUNT(*) AS user_count,

    ROUND(
        100.0 * COUNT(*)
        / SUM(COUNT(*)) OVER (),
        4
    ) AS user_pct,

    ROUND(
        AVG(user_total_actions_30d),
        2
    ) AS average_actions,

    ROUND(
        AVG(user_purchase_count_30d),
        2
    ) AS average_purchase_actions

FROM read_parquet(
    '{user_business_features_7d_sql_path}'
)

GROUP BY user_rfm_proxy_segment

ORDER BY
    AVG(user_rfm_proxy_score) DESC
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 155, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_business_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 156, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_user_category_business_features_7d AS

WITH weighted_category AS (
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
            + 4.0 * user_category_purchase_count_30d
        ) AS user_category_weighted_actions_30d

    FROM read_parquet(
        '{user_category_features_7d_sql_path}'
    )
),

weighted_share AS (
    SELECT
        *,

        100.0
        * user_category_weighted_actions_30d
        / NULLIF(
            SUM(
                user_category_weighted_actions_30d
            ) OVER (
                PARTITION BY user_id
            ),
            0
        ) AS user_category_weighted_share_pct_30d

    FROM weighted_category
),

preference_features AS (
    SELECT
        *,

        POWER(
            0.5,
            user_category_recency_hours
            / (7.0 * 24.0)
        ) AS user_category_recency_decay_factor_7d

    FROM weighted_share
)

SELECT
    user_id,
    item_category,

    user_category_preference_rank,
    user_category_recency_hours,
    user_category_total_actions_30d,

    user_category_weighted_actions_30d,
    user_category_weighted_share_pct_30d,
    user_category_recency_decay_factor_7d,

    (
        user_category_weighted_share_pct_30d
        * user_category_recency_decay_factor_7d
    ) AS user_category_preference_strength_score,

    CASE
        WHEN user_category_total_actions_30d = 0
            THEN 0.0

        ELSE
            100.0
            * (
                user_category_favorite_count_30d
                + user_category_cart_count_30d
                + user_category_purchase_count_30d
            )
            / user_category_total_actions_30d
    END AS user_category_high_intent_rate_pct_30d

FROM preference_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 156, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_user_category_business_features_7d
)
TO '{user_category_business_features_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 156, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH saved_features AS (
    SELECT *
    FROM read_parquet(
        '{user_category_business_features_7d_sql_path}'
    )
),

user_share_check AS (
    SELECT
        user_id,

        SUM(
            user_category_weighted_share_pct_30d
        ) AS total_weighted_share_pct

    FROM saved_features

    GROUP BY user_id
)

SELECT
    COUNT(*) AS user_category_rows,

    COUNT(DISTINCT user_id)
        AS covered_users,

    COUNT(DISTINCT item_category)
        AS covered_categories,

    SUM(user_category_total_actions_30d)
        AS restored_observation_actions,

    MIN(user_category_weighted_actions_30d)
        AS minimum_weighted_actions,

    MAX(user_category_weighted_actions_30d)
        AS maximum_weighted_actions,

    MIN(user_category_weighted_share_pct_30d)
        AS minimum_weighted_share_pct,

    MAX(user_category_weighted_share_pct_30d)
        AS maximum_weighted_share_pct,

    MIN(user_category_recency_decay_factor_7d)
        AS minimum_recency_decay_factor,

    MAX(user_category_recency_decay_factor_7d)
        AS maximum_recency_decay_factor,

    MIN(user_category_preference_strength_score)
        AS minimum_preference_strength,

    MAX(user_category_preference_strength_score)
        AS maximum_preference_strength,

    MIN(user_category_high_intent_rate_pct_30d)
        AS minimum_high_intent_rate_pct,

    MAX(user_category_high_intent_rate_pct_30d)
        AS maximum_high_intent_rate_pct,

    SUM(
        CASE
            WHEN user_category_preference_rank = 1
            THEN 1
            ELSE 0
        END
    ) AS rank_one_rows,

    SUM(
        CASE
            WHEN user_category_weighted_actions_30d < 0
            THEN 1
            ELSE 0
        END
    ) AS weighted_action_violations,

    SUM(
        CASE
            WHEN user_category_weighted_share_pct_30d
                 NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS weighted_share_range_violations,

    (
        SELECT COUNT(*)
        FROM user_share_check
        WHERE ABS(
            total_weighted_share_pct - 100.0
        ) > 0.0001
    ) AS weighted_share_sum_violations,

    SUM(
        CASE
            WHEN user_category_recency_decay_factor_7d
                 <= 0
              OR user_category_recency_decay_factor_7d
                 > 1
            THEN 1
            ELSE 0
        END
    ) AS recency_decay_range_violations,

    SUM(
        CASE
            WHEN ABS(
                user_category_recency_decay_factor_7d
                - POWER(
                    0.5,
                    user_category_recency_hours
                    / (7.0 * 24.0)
                )
            ) > 0.000001
            THEN 1
            ELSE 0
        END
    ) AS recency_decay_formula_violations,

    SUM(
        CASE
            WHEN ABS(
                user_category_preference_strength_score
                - (
                    user_category_weighted_share_pct_30d
                    * user_category_recency_decay_factor_7d
                )
            ) > 0.000001
            THEN 1
            ELSE 0
        END
    ) AS preference_formula_violations,

    SUM(
        CASE
            WHEN user_category_preference_strength_score
                 < 0
              OR user_category_preference_strength_score
                 > 100
            THEN 1
            ELSE 0
        END
    ) AS preference_range_violations,

    SUM(
        CASE
            WHEN user_category_high_intent_rate_pct_30d
                 NOT BETWEEN 0 AND 100
            THEN 1
            ELSE 0
        END
    ) AS high_intent_rate_range_violations,

    SUM(
        CASE
            WHEN NOT ISFINITE(
                CAST(
                    user_category_weighted_actions_30d
                    AS DOUBLE
                )
            )
              OR NOT ISFINITE(
                CAST(
                    user_category_weighted_share_pct_30d
                    AS DOUBLE
                )
            )
              OR NOT ISFINITE(
                CAST(
                    user_category_recency_decay_factor_7d
                    AS DOUBLE
                )
            )
              OR NOT ISFINITE(
                CAST(
                    user_category_preference_strength_score
                    AS DOUBLE
                )
            )
              OR NOT ISFINITE(
                CAST(
                    user_category_high_intent_rate_pct_30d
                    AS DOUBLE
                )
            )
            THEN 1
            ELSE 0
        END
    ) AS invalid_numeric_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_category)
    ) AS duplicate_keys

FROM saved_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 156, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{user_category_business_features_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 156, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM read_parquet(
    '{user_category_business_features_7d_sql_path}'
)

ORDER BY
    user_category_preference_strength_score DESC,
    user_id,
    item_category

LIMIT 10
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 158, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*)
FROM read_parquet('{sql_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 158, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet('{sql_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 159, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{sql_paths["user_item_time"]}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 159, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
WITH joined_features AS (
    SELECT
        candidate.user_id,
        candidate.item_id,
        candidate.purchase_label,

        pair_feature.user_id
            AS matched_pair_feature,

        user_time.user_id
            AS matched_user_time,

        item_time.item_id
            AS matched_item_time,

        category_time.item_category
            AS matched_category_time,

        user_category.user_id
            AS matched_user_category,

        user_lifecycle.user_id
            AS matched_user_lifecycle,

        item_lifecycle.item_id
            AS matched_item_lifecycle,

        sequence_feature.user_id
            AS matched_sequence,

        user_business.user_id
            AS matched_user_business,

        category_business.user_id
            AS matched_category_business,

        user_svd.user_id
            AS matched_user_svd,

        item_svd.item_id
            AS matched_item_svd,

        pair_svd.user_id
            AS matched_pair_svd,

        pair_association.user_id
            AS matched_pair_association

    FROM read_parquet(
        '{sql_paths["candidate_labels"]}'
    ) AS candidate

    LEFT JOIN read_parquet(
        '{sql_paths["user_item_time"]}'
    ) AS pair_feature
        ON candidate.user_id = pair_feature.user_id
       AND candidate.item_id = pair_feature.item_id

    LEFT JOIN read_parquet(
        '{sql_paths["user_time"]}'
    ) AS user_time
        ON candidate.user_id = user_time.user_id

    LEFT JOIN read_parquet(
        '{sql_paths["item_time"]}'
    ) AS item_time
        ON candidate.item_id = item_time.item_id

    LEFT JOIN read_parquet(
        '{sql_paths["category_time"]}'
    ) AS category_time
        ON pair_feature.item_category
           = category_time.item_category

    LEFT JOIN read_parquet(
        '{sql_paths["user_category"]}'
    ) AS user_category
        ON candidate.user_id
           = user_category.user_id
       AND pair_feature.item_category
           = user_category.item_category

    LEFT JOIN read_parquet(
        '{sql_paths["user_lifecycle"]}'
    ) AS user_lifecycle
        ON candidate.user_id
           = user_lifecycle.user_id

    LEFT JOIN read_parquet(
        '{sql_paths["item_lifecycle"]}'
    ) AS item_lifecycle
        ON candidate.item_id
           = item_lifecycle.item_id

    LEFT JOIN read_parquet(
        '{sql_paths["user_item_sequence"]}'
    ) AS sequence_feature
        ON candidate.user_id
           = sequence_feature.user_id
       AND candidate.item_id
           = sequence_feature.item_id

    LEFT JOIN read_parquet(
        '{sql_paths["user_business"]}'
    ) AS user_business
        ON candidate.user_id
           = user_business.user_id

    LEFT JOIN read_parquet(
        '{sql_paths["user_category_business"]}'
    ) AS category_business
        ON candidate.user_id
           = category_business.user_id
       AND pair_feature.item_category
           = category_business.item_category

    LEFT JOIN read_parquet(
        '{sql_paths["user_svd"]}'
    ) AS user_svd
        ON candidate.user_id
           = user_svd.user_id

    LEFT JOIN read_parquet(
        '{sql_paths["item_svd"]}'
    ) AS item_svd
        ON candidate.item_id
           = item_svd.item_id

    LEFT JOIN read_parquet(
        '{sql_paths["user_item_svd"]}'
    ) AS pair_svd
        ON candidate.user_id
           = pair_svd.user_id
       AND candidate.item_id
           = pair_svd.item_id

    LEFT JOIN read_parquet(
        '{sql_paths["user_item_association"]}'
    ) AS pair_association
        ON candidate.user_id
           = pair_association.user_id
       AND candidate.item_id
           = pair_association.item_id
)

SELECT
    COUNT(*) AS joined_rows,

    SUM(purchase_label)
        AS restored_positive_labels,

    SUM(
        CASE
            WHEN matched_pair_feature IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_user_item_time_features,

    SUM(
        CASE
            WHEN matched_user_time IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_user_time_features,

    SUM(
        CASE
            WHEN matched_item_time IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_item_time_features,

    SUM(
        CASE
            WHEN matched_category_time IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_category_time_features,

    SUM(
        CASE
            WHEN matched_user_category IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_user_category_features,

    SUM(
        CASE
            WHEN matched_user_lifecycle IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_user_lifecycle_features,

    SUM(
        CASE
            WHEN matched_item_lifecycle IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_item_lifecycle_features,

    SUM(
        CASE
            WHEN matched_sequence IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_sequence_features,

    SUM(
        CASE
            WHEN matched_user_business IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_user_business_features,

    SUM(
        CASE
            WHEN matched_category_business IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_category_business_features,

    SUM(
        CASE
            WHEN matched_user_svd IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_user_svd_features,

    SUM(
        CASE
            WHEN matched_item_svd IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_item_svd_features,

    SUM(
        CASE
            WHEN matched_pair_svd IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_user_item_svd_features,

    SUM(
        CASE
            WHEN matched_pair_association IS NULL
            THEN 1 ELSE 0
        END
    ) AS missing_association_features

FROM joined_features
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 159, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet('{sql_path}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 160, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{sql_paths[source_name]}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 160, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    {wide_select_sql}
)
TO '{final_wide_7d_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD,
    OVERWRITE_OR_IGNORE TRUE
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 160, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{final_wide_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 160, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys,

    MIN(feature_cutoff_time)
        AS minimum_feature_cutoff_time,

    MAX(feature_cutoff_time)
        AS maximum_feature_cutoff_time

FROM read_parquet(
    '{final_wide_7d_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 161, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{wide_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 161, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys,

    SUM(
        {null_cell_expression}
    ) AS null_cells,

    SUM(
        {nonfinite_cell_expression}
    ) AS nonfinite_numeric_cells,

    MIN(feature_cutoff_time)
        AS minimum_feature_cutoff_time,

    MAX(feature_cutoff_time)
        AS maximum_feature_cutoff_time,

    MAX(
        {latest_time_expression}
    ) AS latest_observed_feature_time

FROM read_parquet(
    '{wide_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 161, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,

    COUNT(labels.user_id)
        AS matched_label_rows,

    SUM(
        CASE
            WHEN labels.user_id IS NULL
            THEN 1
            ELSE 0
        END
    ) AS feature_rows_without_label,

    SUM(
        COALESCE(
            labels.purchase_label,
            0
        )
    ) AS restored_positive_labels

FROM read_parquet(
    '{wide_sql_path}'
) AS features

LEFT JOIN read_parquet(
    '{label_sql_path}'
) AS labels

    ON features.user_id = labels.user_id
   AND features.item_id = labels.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 161, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS label_rows_without_feature

FROM read_parquet(
    '{label_sql_path}'
) AS labels

LEFT JOIN read_parquet(
    '{wide_sql_path}'
) AS features

    ON labels.user_id = features.user_id
   AND labels.item_id = features.item_id

WHERE features.user_id IS NULL
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 162, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_split_assignment_7d AS

WITH ranked_samples AS (
    SELECT
        user_id,
        item_id,
        purchase_label,

        ROW_NUMBER() OVER (
            PARTITION BY purchase_label

            ORDER BY
                HASH(
                    user_id,
                    item_id,
                    {SPLIT_RANDOM_SEED}
                ),
                user_id,
                item_id
        ) AS class_row_number,

        COUNT(*) OVER (
            PARTITION BY purchase_label
        ) AS class_sample_count

    FROM read_parquet(
        '{label_sql_path}'
    )
),

assigned_samples AS (
    SELECT
        user_id,
        item_id,

        CASE
            WHEN class_row_number
                 <= FLOOR(
                     class_sample_count
                     * {TRAIN_RATIO}
                 )
            THEN 'train'

            WHEN class_row_number
                 <= FLOOR(
                     class_sample_count
                     * (
                         {TRAIN_RATIO}
                         + {VALIDATION_RATIO}
                     )
                 )
            THEN 'validation'

            ELSE 'test'
        END AS dataset_split

    FROM ranked_samples
)

SELECT
    user_id,
    item_id,
    dataset_split

FROM assigned_samples
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 162, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_split_assignment_7d
)
TO '{split_assignment_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD,
    OVERWRITE_OR_IGNORE TRUE
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 162, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    assignment.dataset_split,

    COUNT(*) AS total_rows,

    SUM(labels.purchase_label)
        AS positive_labels,

    COUNT(*)
    - SUM(labels.purchase_label)
        AS negative_labels,

    ROUND(
        100.0
        * SUM(labels.purchase_label)
        / COUNT(*),
        6
    ) AS positive_rate_pct,

    ROUND(
        100.0
        * COUNT(*)
        / SUM(COUNT(*)) OVER (),
        4
    ) AS dataset_share_pct,

    COUNT(
        DISTINCT assignment.user_id
    ) AS unique_users,

    COUNT(
        DISTINCT assignment.item_id
    ) AS unique_items

FROM read_parquet(
    '{split_assignment_sql_path}'
) AS assignment

INNER JOIN read_parquet(
    '{label_sql_path}'
) AS labels

    ON assignment.user_id = labels.user_id
   AND assignment.item_id = labels.item_id

GROUP BY
    assignment.dataset_split

ORDER BY
    CASE assignment.dataset_split
        WHEN 'train' THEN 1
        WHEN 'validation' THEN 2
        WHEN 'test' THEN 3
        ELSE 4
    END
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 162, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS assignment_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys,

    SUM(
        CASE
            WHEN dataset_split
                 NOT IN (
                     'train',
                     'validation',
                     'test'
                 )
            THEN 1
            ELSE 0
        END
    ) AS invalid_split_rows,

    SUM(
        CASE
            WHEN dataset_split = 'train'
            THEN 1
            ELSE 0
        END
    ) AS train_rows,

    SUM(
        CASE
            WHEN dataset_split = 'validation'
            THEN 1
            ELSE 0
        END
    ) AS validation_rows,

    SUM(
        CASE
            WHEN dataset_split = 'test'
            THEN 1
            ELSE 0
        END
    ) AS test_rows

FROM read_parquet(
    '{split_assignment_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 162, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS assignment_rows,

    COUNT(labels.user_id)
        AS matched_label_rows,

    SUM(
        CASE
            WHEN labels.user_id IS NULL
            THEN 1
            ELSE 0
        END
    ) AS assignment_rows_without_label,

    SUM(
        COALESCE(
            labels.purchase_label,
            0
        )
    ) AS restored_positive_labels

FROM read_parquet(
    '{split_assignment_sql_path}'
) AS assignment

LEFT JOIN read_parquet(
    '{label_sql_path}'
) AS labels

    ON assignment.user_id = labels.user_id
   AND assignment.item_id = labels.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 162, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS label_rows_without_split

FROM read_parquet(
    '{label_sql_path}'
) AS labels

LEFT JOIN read_parquet(
    '{split_assignment_sql_path}'
) AS assignment

    ON labels.user_id = assignment.user_id
   AND labels.item_id = assignment.item_id

WHERE assignment.user_id IS NULL
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 162, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows_without_split

FROM read_parquet(
    '{wide_sql_path}'
) AS features

LEFT JOIN read_parquet(
    '{split_assignment_sql_path}'
) AS assignment

    ON features.user_id = assignment.user_id
   AND features.item_id = assignment.item_id

WHERE assignment.user_id IS NULL
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 163, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{wide_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 163, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(DISTINCT features.item_category)
        AS training_item_categories,

    COUNT(DISTINCT features.user_rfm_proxy_segment)
        AS training_rfm_segments,

    SUM(
        CASE
            WHEN features.item_category IS NULL
            THEN 1
            ELSE 0
        END
    ) AS missing_item_category_rows,

    SUM(
        CASE
            WHEN features.user_rfm_proxy_segment
                 IS NULL
            THEN 1
            ELSE 0
        END
    ) AS missing_rfm_segment_rows,

    COUNT(*) AS training_rows

FROM read_parquet(
    '{wide_sql_path}'
) AS features

INNER JOIN read_parquet(
    '{split_sql_path}'
) AS assignment

    ON features.user_id = assignment.user_id
   AND features.item_id = assignment.item_id

WHERE assignment.dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_category_encoding_base_7d AS

SELECT
    features.user_id,
    features.item_id,
    features.item_category,
    features.user_rfm_proxy_segment,

    assignment.dataset_split,

    labels.purchase_label,

    CASE
        WHEN assignment.dataset_split = 'train'
        THEN
            HASH(
                features.user_id,
                features.item_id,
                {TARGET_ENCODING_RANDOM_SEED}
            ) % {TARGET_ENCODING_FOLDS}

        ELSE NULL
    END AS target_encoding_fold

FROM read_parquet(
    '{wide_sql_path}'
) AS features

INNER JOIN read_parquet(
    '{split_sql_path}'
) AS assignment

    ON features.user_id = assignment.user_id
   AND features.item_id = assignment.item_id

INNER JOIN read_parquet(
    '{label_sql_path}'
) AS labels

    ON features.user_id = labels.user_id
   AND features.item_id = labels.item_id
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_target_encoding_global_7d AS

SELECT
    COUNT(*) AS training_rows,

    SUM(purchase_label)
        AS training_positive_labels,

    AVG(
        CAST(
            purchase_label
            AS DOUBLE
        )
    ) AS global_positive_rate

FROM step5_category_encoding_base_7d

WHERE dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT *
FROM step5_target_encoding_global_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_category_full_statistics_7d AS

SELECT
    item_category,

    COUNT(*) AS category_training_rows,

    SUM(purchase_label)
        AS category_positive_labels

FROM step5_category_encoding_base_7d

WHERE dataset_split = 'train'

GROUP BY item_category
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_category_fold_statistics_7d AS

SELECT
    item_category,
    target_encoding_fold,

    COUNT(*) AS fold_category_rows,

    SUM(purchase_label)
        AS fold_category_positive_labels

FROM step5_category_encoding_base_7d

WHERE dataset_split = 'train'

GROUP BY
    item_category,
    target_encoding_fold
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_category_encoding_map_7d AS

SELECT
    category.item_category,

    category.category_training_rows,

    category.category_positive_labels,

    (
        category.category_positive_labels
        + {TARGET_ENCODING_SMOOTHING}
          * global.global_positive_rate
    )
    /
    (
        category.category_training_rows
        + {TARGET_ENCODING_SMOOTHING}
    ) AS item_category_target_encoding

FROM step5_category_full_statistics_7d
    AS category

CROSS JOIN step5_target_encoding_global_7d
    AS global
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_category_encoding_map_7d
)
TO '{encoding_map_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD,
    OVERWRITE_OR_IGNORE TRUE
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 8
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_categorical_preprocessed_7d AS

WITH training_oof_encoding AS (
    SELECT
        base.user_id,
        base.item_id,

        (
            (
                full_stats.category_positive_labels
                - COALESCE(
                    fold_stats.fold_category_positive_labels,
                    0
                )
            )
            + {TARGET_ENCODING_SMOOTHING}
              * global.global_positive_rate
        )
        /
        (
            (
                full_stats.category_training_rows
                - COALESCE(
                    fold_stats.fold_category_rows,
                    0
                )
            )
            + {TARGET_ENCODING_SMOOTHING}
        ) AS item_category_target_encoding,

        CASE
            WHEN (
                full_stats.category_training_rows
                - COALESCE(
                    fold_stats.fold_category_rows,
                    0
                )
            ) = 0
            THEN 1
            ELSE 0
        END AS item_category_unseen_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '核心活跃购买用户'
            THEN 1
            ELSE 0
        END AS rfm_core_active_purchase_user_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '潜力用户'
            THEN 1
            ELSE 0
        END AS rfm_potential_user_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '一般用户'
            THEN 1
            ELSE 0
        END AS rfm_general_user_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '低活跃用户'
            THEN 1
            ELSE 0
        END AS rfm_low_active_user_flag

    FROM step5_category_encoding_base_7d
        AS base

    INNER JOIN step5_category_full_statistics_7d
        AS full_stats

        ON base.item_category
           = full_stats.item_category

    LEFT JOIN step5_category_fold_statistics_7d
        AS fold_stats

        ON base.item_category
           = fold_stats.item_category

       AND base.target_encoding_fold
           = fold_stats.target_encoding_fold

    CROSS JOIN step5_target_encoding_global_7d
        AS global

    WHERE base.dataset_split = 'train'
),

validation_test_encoding AS (
    SELECT
        base.user_id,
        base.item_id,

        COALESCE(
            encoding_map.item_category_target_encoding,
            global.global_positive_rate
        ) AS item_category_target_encoding,

        CASE
            WHEN encoding_map.item_category IS NULL
            THEN 1
            ELSE 0
        END AS item_category_unseen_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '核心活跃购买用户'
            THEN 1
            ELSE 0
        END AS rfm_core_active_purchase_user_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '潜力用户'
            THEN 1
            ELSE 0
        END AS rfm_potential_user_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '一般用户'
            THEN 1
            ELSE 0
        END AS rfm_general_user_flag,

        CASE
            WHEN base.user_rfm_proxy_segment
                 = '低活跃用户'
            THEN 1
            ELSE 0
        END AS rfm_low_active_user_flag

    FROM step5_category_encoding_base_7d
        AS base

    LEFT JOIN step5_category_encoding_map_7d
        AS encoding_map

        ON base.item_category
           = encoding_map.item_category

    CROSS JOIN step5_target_encoding_global_7d
        AS global

    WHERE base.dataset_split IN (
        'validation',
        'test'
    )
)

SELECT *
FROM training_oof_encoding

UNION ALL

SELECT *
FROM validation_test_encoding
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 9
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_categorical_preprocessed_7d
)
TO '{categorical_preprocessed_sql_path}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD,
    OVERWRITE_OR_IGNORE TRUE
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 10
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    target_encoding_fold,

    COUNT(*) AS fold_rows,

    SUM(purchase_label)
        AS positive_labels,

    ROUND(
        100.0
        * SUM(purchase_label)
        / COUNT(*),
        6
    ) AS positive_rate_pct

FROM step5_category_encoding_base_7d

WHERE dataset_split = 'train'

GROUP BY target_encoding_fold

ORDER BY target_encoding_fold
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 11
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS encoded_categories,

    SUM(category_training_rows)
        AS restored_training_rows,

    SUM(category_positive_labels)
        AS restored_training_positive_labels,

    MIN(item_category_target_encoding)
        AS minimum_encoding,

    MAX(item_category_target_encoding)
        AS maximum_encoding,

    SUM(
        CASE
            WHEN item_category_target_encoding IS NULL
            THEN 1
            ELSE 0
        END
    ) AS null_encodings,

    SUM(
        CASE
            WHEN item_category_target_encoding
                 NOT BETWEEN 0 AND 1
            THEN 1
            ELSE 0
        END
    ) AS encoding_range_violations

FROM read_parquet(
    '{encoding_map_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 12
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    assignment.dataset_split,

    COUNT(*) AS saved_rows,

    SUM(labels.purchase_label)
        AS positive_labels,

    MIN(
        encoded.item_category_target_encoding
    ) AS minimum_target_encoding,

    MAX(
        encoded.item_category_target_encoding
    ) AS maximum_target_encoding,

    SUM(
        CASE
            WHEN encoded.item_category_target_encoding
                 IS NULL
            THEN 1
            ELSE 0
        END
    ) AS null_target_encodings,

    SUM(
        encoded.item_category_unseen_flag
    ) AS unseen_encoding_rows,

    SUM(
        CASE
            WHEN (
                encoded.rfm_core_active_purchase_user_flag
                + encoded.rfm_potential_user_flag
                + encoded.rfm_general_user_flag
                + encoded.rfm_low_active_user_flag
            ) <> 1
            THEN 1
            ELSE 0
        END
    ) AS invalid_rfm_one_hot_rows

FROM read_parquet(
    '{categorical_preprocessed_sql_path}'
) AS encoded

INNER JOIN read_parquet(
    '{split_sql_path}'
) AS assignment

    ON encoded.user_id = assignment.user_id
   AND encoded.item_id = assignment.item_id

INNER JOIN read_parquet(
    '{label_sql_path}'
) AS labels

    ON encoded.user_id = labels.user_id
   AND encoded.item_id = labels.item_id

GROUP BY assignment.dataset_split

ORDER BY
    CASE assignment.dataset_split
        WHEN 'train' THEN 1
        WHEN 'validation' THEN 2
        WHEN 'test' THEN 3
        ELSE 4
    END
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 13
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS feature_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys

FROM read_parquet(
    '{categorical_preprocessed_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 164, SQL block 14
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{categorical_preprocessed_sql_path}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 166, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet('{sql_path(WIDE_FEATURE_FILE)}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 166, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet('{sql_path(CATEGORICAL_FEATURE_FILE)}')
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 166, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_variance_training_data_7d AS
SELECT
    w.*,
    c.item_category_target_encoding,
    c.item_category_unseen_flag,
    c.rfm_core_active_purchase_user_flag,
    c.rfm_potential_user_flag,
    c.rfm_general_user_flag,
    c.rfm_low_active_user_flag
FROM read_parquet(
    '{sql_path(WIDE_FEATURE_FILE)}'
) AS w
INNER JOIN read_parquet(
    '{sql_path(SPLIT_FILE)}'
) AS s
    USING (user_id, item_id)
INNER JOIN read_parquet(
    '{sql_path(CATEGORICAL_FEATURE_FILE)}'
) AS c
    USING (user_id, item_id)
WHERE s.dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 166, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT COUNT(*)
FROM step5_variance_training_data_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 166, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {", ".join(aggregate_expressions)}
FROM step5_variance_training_data_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 168, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_correlation_training_data_7d AS
SELECT
    w.user_id,
    w.item_id,
    {", ".join(training_feature_select_expressions)},
    CAST(l.purchase_label AS DOUBLE) AS purchase_label
FROM read_parquet(
    '{sql_path(WIDE_FEATURE_FILE)}'
) AS w
INNER JOIN read_parquet(
    '{sql_path(SPLIT_FILE)}'
) AS s
    USING (user_id, item_id)
INNER JOIN read_parquet(
    '{sql_path(LABEL_FILE)}'
) AS l
    USING (user_id, item_id)
INNER JOIN read_parquet(
    '{sql_path(CATEGORICAL_FEATURE_FILE)}'
) AS c
    USING (user_id, item_id)
WHERE s.dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 168, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS training_rows,
    SUM(purchase_label) AS positive_labels,
    AVG(purchase_label) AS positive_rate
FROM step5_correlation_training_data_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 168, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {", ".join(target_correlation_expressions)}
FROM step5_correlation_training_data_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 168, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_correlation_sample_keys_7d AS
SELECT
    user_id,
    item_id
FROM read_parquet(
    '{sql_path(SPLIT_FILE)}'
)
WHERE dataset_split = 'train'
ORDER BY HASH(
    user_id,
    item_id,
    {CORRELATION_SAMPLE_SEED}
)
LIMIT {CORRELATION_SAMPLE_ROWS}
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 168, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS sample_rows,
    COUNT(*) - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys
FROM step5_correlation_sample_keys_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 168, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {sample_column_sql}
FROM step5_correlation_training_data_7d AS t
INNER JOIN step5_correlation_sample_keys_7d AS k
    USING (user_id, item_id)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 170, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_mi_training_keys_7d AS

SELECT
    s.user_id,
    s.item_id,
    CAST(
        l.purchase_label
        AS UTINYINT
    ) AS purchase_label

FROM read_parquet(
    '{sql_path(SPLIT_FILE)}'
) AS s

INNER JOIN read_parquet(
    '{sql_path(LABEL_FILE)}'
) AS l
    USING (user_id, item_id)

WHERE s.dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 170, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS training_rows,

    SUM(
        purchase_label
    ) AS positive_labels,

    COUNT(*)
    - SUM(
        purchase_label
    ) AS negative_labels,

    100.0
    * AVG(
        purchase_label
    ) AS positive_rate_pct

FROM step5_mi_training_keys_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 170, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_mi_sample_keys_7d AS

WITH positive_keys AS (
    SELECT
        user_id,
        item_id,
        purchase_label
    FROM step5_mi_training_keys_7d
    WHERE purchase_label = 1
),

negative_keys AS (
    SELECT
        user_id,
        item_id,
        purchase_label
    FROM step5_mi_training_keys_7d
    WHERE purchase_label = 0
    ORDER BY HASH(
        user_id,
        item_id,
        {run_seed}
    )
    LIMIT {negative_sample_rows}
)

SELECT *
FROM positive_keys

UNION ALL

SELECT *
FROM negative_keys
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 170, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS sample_rows,

    SUM(
        purchase_label
    ) AS positive_labels,

    COUNT(*)
    - SUM(
        purchase_label
    ) AS negative_labels,

    COUNT(*)
    - COUNT(
        DISTINCT (
            user_id,
            item_id
        )
    ) AS duplicate_keys

FROM step5_mi_sample_keys_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 170, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {", ".join(feature_select_expressions)},

    CAST(
        k.purchase_label
        AS UTINYINT
    ) AS purchase_label

FROM step5_mi_sample_keys_7d AS k

INNER JOIN read_parquet(
    '{sql_path(WIDE_FEATURE_FILE)}'
) AS w
    USING (user_id, item_id)

INNER JOIN read_parquet(
    '{sql_path(CATEGORICAL_FEATURE_FILE)}'
) AS c
    USING (user_id, item_id)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_selected_feature_input_7d AS

SELECT
    w.user_id,
    w.item_id,
    s.dataset_split,
    {", ".join(feature_select_expressions)}

FROM read_parquet(
    '{sql_path(WIDE_FEATURE_FILE)}'
) AS w

INNER JOIN read_parquet(
    '{sql_path(SPLIT_FILE)}'
) AS s
    USING (user_id, item_id)

INNER JOIN read_parquet(
    '{sql_path(CATEGORICAL_FEATURE_FILE)}'
) AS c
    USING (user_id, item_id)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS total_rows,

    SUM(
        CASE
            WHEN dataset_split = 'train'
            THEN 1 ELSE 0
        END
    ) AS train_rows,

    SUM(
        CASE
            WHEN dataset_split = 'validation'
            THEN 1 ELSE 0
        END
    ) AS validation_rows,

    SUM(
        CASE
            WHEN dataset_split = 'test'
            THEN 1 ELSE 0
        END
    ) AS test_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys

FROM step5_selected_feature_input_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {", ".join(statistics_expressions)}
FROM step5_selected_feature_input_7d
WHERE dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT
        user_id,
        item_id,
        dataset_split,
        {", ".join(transformed_feature_expressions)}

    FROM step5_selected_feature_input_7d
)
TO '{sql_path(CORE_FEATURE_FILE)}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD,
    ROW_GROUP_SIZE 100000
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS saved_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys,

    SUM(
        CASE
            WHEN dataset_split = 'train'
            THEN 1 ELSE 0
        END
    ) AS train_rows,

    SUM(
        CASE
            WHEN dataset_split = 'validation'
            THEN 1 ELSE 0
        END
    ) AS validation_rows,

    SUM(
        CASE
            WHEN dataset_split = 'test'
            THEN 1 ELSE 0
        END
    ) AS test_rows,

    SUM(
        CASE
            WHEN dataset_split NOT IN (
                'train',
                'validation',
                'test'
            )
            THEN 1 ELSE 0
        END
    ) AS invalid_split_rows

FROM read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {invalid_cell_sql}
        AS invalid_numeric_cells
FROM read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 7
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {", ".join(standardized_check_expressions)}
FROM read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
)
WHERE dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 8
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {" + ".join(binary_invalid_expressions)}
        AS binary_invalid_rows
FROM read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 172, SQL block 9
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
DESCRIBE
SELECT *
FROM read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 174, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP VIEW
    step5_imbalance_training_labels_7d AS

SELECT
    s.user_id,
    s.item_id,
    CAST(
        l.purchase_label
        AS UTINYINT
    ) AS purchase_label

FROM read_parquet(
    '{sql_path(SPLIT_FILE)}'
) AS s

INNER JOIN read_parquet(
    '{sql_path(LABEL_FILE)}'
) AS l
    USING (user_id, item_id)

WHERE s.dataset_split = 'train'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 174, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS training_rows,

    SUM(
        purchase_label
    ) AS positive_labels,

    COUNT(*)
    - SUM(
        purchase_label
    ) AS negative_labels,

    100.0
    * AVG(
        purchase_label
    ) AS positive_rate_pct,

    (
        COUNT(*)
        - SUM(purchase_label)
    )
    / NULLIF(
        SUM(purchase_label),
        0
    ) AS negative_positive_ratio

FROM step5_imbalance_training_labels_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 174, SQL block 3
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
CREATE OR REPLACE TEMP TABLE
    step5_imbalance_comparison_assignment_7d AS

WITH positive_samples AS (
    SELECT
        user_id,
        item_id,
        purchase_label,

        CAST(
            1 AS UTINYINT
        ) AS in_comparison_base,

        CAST(
            1 AS UTINYINT
        ) AS in_class_weight_sample,

        CAST(
            1 AS UTINYINT
        ) AS in_undersampling_sample,

        CAST(
            1 AS UTINYINT
        ) AS in_smote_input_sample,

        CAST(
            NULL AS BIGINT
        ) AS negative_sample_rank

    FROM step5_imbalance_training_labels_7d

    WHERE purchase_label = 1
),

ranked_negative_samples AS (
    SELECT
        user_id,
        item_id,
        purchase_label,

        ROW_NUMBER() OVER (
            ORDER BY HASH(
                user_id,
                item_id,
                {RANDOM_SEED}
            )
        ) AS negative_sample_rank

    FROM step5_imbalance_training_labels_7d

    WHERE purchase_label = 0
),

selected_negative_samples AS (
    SELECT
        user_id,
        item_id,
        purchase_label,

        CAST(
            1 AS UTINYINT
        ) AS in_comparison_base,

        CAST(
            1 AS UTINYINT
        ) AS in_class_weight_sample,

        CAST(
            CASE
                WHEN negative_sample_rank
                    <= {undersampling_negative_rows}
                THEN 1
                ELSE 0
            END
            AS UTINYINT
        ) AS in_undersampling_sample,

        CAST(
            1 AS UTINYINT
        ) AS in_smote_input_sample,

        negative_sample_rank

    FROM ranked_negative_samples

    WHERE negative_sample_rank
        <= {comparison_negative_rows}
)

SELECT *
FROM positive_samples

UNION ALL

SELECT *
FROM selected_negative_samples
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 174, SQL block 4
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
COPY (
    SELECT *
    FROM step5_imbalance_comparison_assignment_7d
    ORDER BY
        purchase_label DESC,
        user_id,
        item_id
)
TO '{sql_path(COMPARISON_ASSIGNMENT_FILE)}'
(
    FORMAT PARQUET,
    COMPRESSION ZSTD
)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 174, SQL block 5
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS assignment_rows,

    SUM(
        purchase_label
    ) AS positive_labels,

    COUNT(*)
    - SUM(
        purchase_label
    ) AS negative_labels,

    SUM(
        in_class_weight_sample
    ) AS class_weight_sample_rows,

    SUM(
        CASE
            WHEN in_class_weight_sample = 1
                AND purchase_label = 1
            THEN 1 ELSE 0
        END
    ) AS class_weight_positive_labels,

    SUM(
        CASE
            WHEN in_class_weight_sample = 1
                AND purchase_label = 0
            THEN 1 ELSE 0
        END
    ) AS class_weight_negative_labels,

    SUM(
        in_undersampling_sample
    ) AS undersampling_rows,

    SUM(
        CASE
            WHEN in_undersampling_sample = 1
                AND purchase_label = 1
            THEN 1 ELSE 0
        END
    ) AS undersampling_positive_labels,

    SUM(
        CASE
            WHEN in_undersampling_sample = 1
                AND purchase_label = 0
            THEN 1 ELSE 0
        END
    ) AS undersampling_negative_labels,

    SUM(
        in_smote_input_sample
    ) AS smote_input_rows,

    COUNT(*)
    - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys

FROM step5_imbalance_comparison_assignment_7d
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 174, SQL block 6
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS assignment_rows,

    COUNT(f.user_id) AS matched_feature_rows,

    COUNT(*)
    - COUNT(f.user_id)
        AS assignment_rows_without_feature

FROM read_parquet(
    '{sql_path(COMPARISON_ASSIGNMENT_FILE)}'
) AS a

LEFT JOIN read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
) AS f
    USING (user_id, item_id)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 176, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {feature_sql},

    CAST(
        a.purchase_label
        AS UTINYINT
    ) AS purchase_label,

    CAST(
        a.in_undersampling_sample
        AS UTINYINT
    ) AS in_undersampling_sample

FROM read_parquet(
    '{sql_path(COMPARISON_ASSIGNMENT_FILE)}'
) AS a

INNER JOIN read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
) AS f
    USING (user_id, item_id)
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 176, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    {validation_feature_sql},

    CAST(
        l.purchase_label
        AS UTINYINT
    ) AS purchase_label

FROM read_parquet(
    '{sql_path(CORE_FEATURE_FILE)}'
) AS f

INNER JOIN read_parquet(
    '{sql_path(LABEL_FILE)}'
) AS l
    USING (user_id, item_id)

WHERE f.dataset_split = 'validation'
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 177, SQL block 1
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    s.dataset_split,
    COUNT(*) AS total_rows,
    SUM(l.purchase_label) AS positive_labels,
    COUNT(*) - SUM(l.purchase_label) AS negative_labels,
    100.0 * SUM(l.purchase_label) / COUNT(*)
        AS positive_rate_pct,
    COUNT(DISTINCT s.user_id) AS unique_users,
    COUNT(DISTINCT s.item_id) AS unique_items
FROM read_parquet(
    '{split_path.as_posix()}'
) AS s
INNER JOIN read_parquet(
    '{label_path.as_posix()}'
) AS l
    USING (user_id, item_id)
GROUP BY s.dataset_split
ORDER BY
    CASE s.dataset_split
        WHEN 'train' THEN 1
        WHEN 'validation' THEN 2
        WHEN 'test' THEN 3
        ELSE 4
    END
;

-- ============================================================
-- Source: notebooks/01_data_loading.ipynb, cell 177, SQL block 2
-- Python f-string placeholders in {...} are intentionally retained.
-- ============================================================
SELECT
    COUNT(*) AS candidate_pair_rows,
    SUM(purchase_label) AS positive_labels,
    COUNT(*) - SUM(purchase_label) AS negative_labels,
    100.0 * SUM(purchase_label) / COUNT(*)
        AS positive_rate_pct,
    COUNT(*) - COUNT(
        DISTINCT (user_id, item_id)
    ) AS duplicate_keys
FROM read_parquet(
    '{label_path.as_posix()}'
)
;
