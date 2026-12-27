CREATE DATABASE IF NOT EXISTS saas_churn;
USE saas_churn;


SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers
UNION ALL
SELECT 'product_usage', COUNT(*) FROM product_usage
UNION ALL
SELECT 'subscriptions', COUNT(*) FROM subscriptions
UNION ALL
SELECT 'support_tickets', COUNT(*) FROM support_tickets;

SELECT is_churned, COUNT(*) AS customer_count
FROM saas_churn.customers
GROUP BY is_churned;

-- Q1 — Har plan mein average revenue per active customer.


WITH paid_by_customer AS (
    SELECT customer_id, SUM(amount) AS total_paid
    FROM subscriptions
    WHERE payment_status = 'Paid'
    GROUP BY customer_id
)
SELECT
    c.plan_type,
    COUNT(*) AS active_customers,
    ROUND(SUM(COALESCE(p.total_paid, 0)), 2) AS total_paid_revenue,
    ROUND(AVG(COALESCE(p.total_paid, 0)), 2) AS avg_revenue_per_active_customer
FROM customers AS c
LEFT JOIN paid_by_customer AS p
    ON c.customer_id = p.customer_id
WHERE LOWER(CAST(c.is_churned AS CHAR)) IN ('false', '0')
GROUP BY c.plan_type
ORDER BY avg_revenue_per_active_customer DESC;

-- Standard had the highest average paid subscription revenue per active customer at 56.87, followed by Premium at 53.54 and Free at 49.05.
-- The calculation included all active customers, with zero paid revenue assigned to those without a paid subscription record.

-- Q2 — Top 5 customers by total usage time.

SELECT
    c.customer_id,
    c.customer_name,
    ROUND(SUM(u.total_minutes), 2) AS total_usage_minutes
FROM customers AS c
JOIN product_usage AS u
    ON c.customer_id = u.customer_id
GROUP BY c.customer_id, c.customer_name
ORDER BY SUM(u.total_minutes) DESC, c.customer_id
LIMIT 5;

-- Q3 — What is the churn rate by industry?
-- churned customers ÷ total customers × 100

SELECT
    industry,
    COUNT(*) AS total_customers,
    COUNT(CASE
        WHEN LOWER(CAST(is_churned AS CHAR)) IN ('true', '1')
        THEN 1
    END) AS churned_customers,
    ROUND(
        100.0 * COUNT(CASE
            WHEN LOWER(CAST(is_churned AS CHAR)) IN ('true', '1')
            THEN 1
        END) / COUNT(*),
        2
    ) AS churn_rate_pct
FROM customers
GROUP BY industry
ORDER BY churn_rate_pct DESC;

-- Q4 — Har month kitne customers ne signup kiya aur kitne churn hue?


WITH customer_events AS (
    SELECT
        DATE_FORMAT(signup_date, '%Y-%m') AS event_month,
        1 AS signup_count,
        0 AS churn_count
    FROM customers

    UNION ALL

    SELECT
        DATE_FORMAT(churn_date, '%Y-%m') AS event_month,
        0 AS signup_count,
        1 AS churn_count
    FROM customers
    WHERE LOWER(CAST(is_churned AS CHAR)) IN ('true', '1')
      AND NULLIF(TRIM(CAST(churn_date AS CHAR)), '') IS NOT NULL
)
SELECT
    SUM(signup_count) AS total_signups,
    SUM(churn_count) AS total_churned,
    COUNT(*) - COUNT(event_month) AS events_without_valid_month
FROM customer_events;


-- Q5 — Churn se pehle wale month mein kin customers ke zero recorded logins the?

WITH churned_customers AS (
    SELECT
        customer_id,
        customer_name,
        DATE(churn_date) AS churn_date,
        CAST(DATE_FORMAT(churn_date, '%Y-%m-01') AS DATE) AS churn_month_start
    FROM customers
    WHERE LOWER(CAST(is_churned AS CHAR)) IN ('true', '1')
      AND NULLIF(TRIM(CAST(churn_date AS CHAR)), '') IS NOT NULL
)
SELECT
    c.customer_id,
    c.customer_name,
    c.churn_date,
    DATE_FORMAT(c.churn_month_start - INTERVAL 1 MONTH, '%Y-%m') AS month_checked,
    COUNT(u.usage_id) AS recorded_usage_rows,
    COALESCE(SUM(u.logins), 0) AS recorded_logins
FROM churned_customers AS c
LEFT JOIN product_usage AS u
    ON c.customer_id = u.customer_id
   AND DATE(u.`date`) >= c.churn_month_start - INTERVAL 1 MONTH
   AND DATE(u.`date`) < c.churn_month_start
GROUP BY c.customer_id, c.customer_name, c.churn_date, c.churn_month_start
HAVING COALESCE(SUM(u.logins), 0) = 0
ORDER BY c.churn_date, c.customer_id;

-- Q6 — Churned customers ne sabse zyada kis type ke issues report kiye?

SELECT
    t.ticket_type,
    COUNT(*) AS ticket_count,
    COUNT(DISTINCT t.customer_id) AS customers_affected
FROM support_tickets AS t
JOIN customers AS c
    ON t.customer_id = c.customer_id
WHERE LOWER(CAST(c.is_churned AS CHAR)) IN ('true', '1')
GROUP BY t.ticket_type
ORDER BY ticket_count DESC, t.ticket_type;

-- Q7 — Calculate the rolling 30-day average logins per user. 

WITH daily_logins AS (
    SELECT
        customer_id,
        DATE(`date`) AS usage_date,
        SUM(logins) AS daily_logins
    FROM product_usage
    GROUP BY customer_id, DATE(`date`)
),
rolling_logins AS (
    SELECT
        customer_id,
        usage_date,
        daily_logins,
        SUM(daily_logins) OVER (
            PARTITION BY customer_id
            ORDER BY usage_date
            RANGE BETWEEN INTERVAL 29 DAY PRECEDING AND CURRENT ROW
        ) AS logins_last_30_days
    FROM daily_logins
)
SELECT
    customer_id,
    usage_date,
    daily_logins,
    logins_last_30_days,
    ROUND(logins_last_30_days / 30.0, 2) AS avg_daily_logins_30d
FROM rolling_logins
ORDER BY customer_id, usage_date;

-- Q8 —  Which customer had the biggest drop in average usage minutes between two consecutive months?

WITH monthly_usage AS (
    SELECT
        customer_id,
        CAST(DATE_FORMAT(`date`, '%Y-%m-01') AS DATE) AS usage_month,
        AVG(total_minutes) AS avg_minutes
    FROM product_usage
    GROUP BY customer_id, CAST(DATE_FORMAT(`date`, '%Y-%m-01') AS DATE)
),
month_comparison AS (
    SELECT
        customer_id,
        usage_month,
        avg_minutes,
        LAG(usage_month) OVER (
            PARTITION BY customer_id ORDER BY usage_month
        ) AS previous_month,
        LAG(avg_minutes) OVER (
            PARTITION BY customer_id ORDER BY usage_month
        ) AS previous_avg_minutes
    FROM monthly_usage
)
SELECT
    m.customer_id,
    c.customer_name,
    DATE_FORMAT(m.previous_month, '%Y-%m') AS previous_month,
    DATE_FORMAT(m.usage_month, '%Y-%m') AS current_month,
    ROUND(m.previous_avg_minutes, 2) AS previous_avg_minutes,
    ROUND(m.avg_minutes, 2) AS current_avg_minutes,
    ROUND(m.previous_avg_minutes - m.avg_minutes, 2) AS drop_in_minutes
FROM month_comparison AS m
JOIN customers AS c ON c.customer_id = m.customer_id
WHERE m.usage_month = m.previous_month + INTERVAL 1 MONTH
  AND m.avg_minutes < m.previous_avg_minutes
ORDER BY m.previous_avg_minutes - m.avg_minutes DESC,
         m.customer_id, m.usage_month
LIMIT 1;

-- Q9-  Find customers who paid but never used the product.

SELECT
    c.customer_id,
    c.customer_name,
    c.plan_type,
    COUNT(*) AS paid_subscription_count,
    ROUND(SUM(s.amount), 2) AS total_amount_paid
FROM customers AS c
JOIN subscriptions AS s
    ON s.customer_id = c.customer_id
WHERE s.payment_status = 'Paid'
  AND NOT EXISTS (
      SELECT 1
      FROM product_usage AS u
      WHERE u.customer_id = c.customer_id
  )
GROUP BY c.customer_id, c.customer_name, c.plan_type
ORDER BY SUM(s.amount) DESC, c.customer_id;

-- Q10. Find customers who have spent more time than the average across all users.

WITH customer_usage AS (
    SELECT
        c.customer_id,
        c.customer_name,
        COALESCE(SUM(u.total_minutes), 0) AS total_usage_minutes
    FROM customers AS c
    LEFT JOIN product_usage AS u
        ON c.customer_id = u.customer_id
    GROUP BY c.customer_id, c.customer_name
),
usage_benchmark AS (
    SELECT AVG(total_usage_minutes) AS avg_usage_minutes
    FROM customer_usage
)
SELECT
    cu.customer_id,
    cu.customer_name,
    ROUND(cu.total_usage_minutes, 2) AS total_usage_minutes,
    ROUND(b.avg_usage_minutes, 2) AS overall_avg_minutes
FROM customer_usage AS cu
CROSS JOIN usage_benchmark AS b
WHERE cu.total_usage_minutes > b.avg_usage_minutes
ORDER BY cu.total_usage_minutes DESC, cu.customer_id;

-- Q11. List customers who churned but had no support tickets before churning.

SELECT
    c.customer_id,
    c.customer_name,
    c.plan_type,
    DATE(c.churn_date) AS churn_date
FROM customers AS c
WHERE LOWER(CAST(c.is_churned AS CHAR)) IN ('true', '1')
  AND NULLIF(TRIM(CAST(c.churn_date AS CHAR)), '') IS NOT NULL
  AND NOT EXISTS (
      SELECT 1
      FROM support_tickets AS t
      WHERE t.customer_id = c.customer_id
        AND DATE(t.ticket_date) < DATE(c.churn_date)
  )
ORDER BY churn_date, c.customer_id; 

-- Q12. Find customers who used the product on the same day they submitted a support ticket.

SELECT DISTINCT
    c.customer_id,
    c.customer_name,
    DATE(u.`date`) AS activity_date
FROM customers AS c
JOIN product_usage AS u
    ON u.customer_id = c.customer_id
JOIN support_tickets AS t
    ON t.customer_id = u.customer_id
   AND DATE(t.ticket_date) = DATE(u.`date`)
ORDER BY activity_date, c.customer_id;

-- Q13. What proportion of total subscription revenue comes from customers who eventually churned? 

SELECT
    ROUND(SUM(s.amount), 2) AS total_paid_revenue,
    ROUND(SUM(CASE
        WHEN LOWER(CAST(c.is_churned AS CHAR)) IN ('true', '1')
        THEN s.amount
        ELSE 0
    END), 2) AS churned_customer_revenue,
    ROUND(
        100.0 * SUM(CASE
            WHEN LOWER(CAST(c.is_churned AS CHAR)) IN ('true', '1')
            THEN s.amount
            ELSE 0
        END) / NULLIF(SUM(s.amount), 0),
        2
    ) AS churned_revenue_pct
FROM subscriptions AS s
JOIN customers AS c
    ON s.customer_id = c.customer_id
WHERE s.payment_status = 'Paid';

-- Q14. Which support-ticket types are most frequently associated with churned customers? 

WITH ticket_counts AS (
    SELECT
        t.ticket_type,
        COUNT(*) AS ticket_count
    FROM support_tickets AS t
    JOIN customers AS c
        ON t.customer_id = c.customer_id
    WHERE LOWER(CAST(c.is_churned AS CHAR)) IN ('true', '1')
    GROUP BY t.ticket_type
)
SELECT
    ticket_type,
    ticket_count,
    ROUND(100.0 * ticket_count / SUM(ticket_count) OVER (), 2) AS ticket_share_pct
FROM ticket_counts
ORDER BY ticket_count DESC, ticket_type;

-- Q15. Which products have the highest proportion of escalated support tickets? 

SELECT
    product_name,
    COUNT(*) AS total_tickets,
    SUM(CASE WHEN ticket_status = 'Escalated' THEN 1 ELSE 0 END)
        AS escalated_tickets,
    ROUND(
        100.0 * SUM(CASE WHEN ticket_status = 'Escalated' THEN 1 ELSE 0 END)
        / COUNT(*),
        2
    ) AS escalation_rate_pct
FROM support_tickets
GROUP BY product_name
ORDER BY escalation_rate_pct DESC, product_name;

-- Q16. Which customer-tenure period has the highest proportion of churn? 

WITH customer_tenure AS (
    SELECT
        CASE
            WHEN LOWER(CAST(is_churned AS CHAR)) IN ('true', '1') THEN 1
            ELSE 0
        END AS churned,
        DATEDIFF(
            CASE
                WHEN LOWER(CAST(is_churned AS CHAR)) IN ('true', '1')
                    THEN DATE(churn_date)
                ELSE '2025-07-31'
            END,
            DATE(signup_date)
        ) AS tenure_days
    FROM customers
),
tenure_groups AS (
    SELECT
        churned,
        CASE
            WHEN tenure_days <= 30 THEN '0-30 days'
            WHEN tenure_days <= 90 THEN '31-90 days'
            WHEN tenure_days <= 180 THEN '91-180 days'
            ELSE '181+ days'
        END AS tenure_group
    FROM customer_tenure
    WHERE tenure_days >= 0
)
SELECT
    tenure_group,
    COUNT(*) AS total_customers,
    SUM(churned) AS churned_customers,
    ROUND(100.0 * SUM(churned) / COUNT(*), 2) AS churn_rate_pct
FROM tenure_groups
GROUP BY tenure_group
ORDER BY churn_rate_pct DESC, tenure_group;


-- Q17. How many customers have more than one subscription record, and what does this indicate about subscription continuity? 

WITH repeat_subscriptions AS (
    SELECT
        customer_id,
        COUNT(*) AS subscription_count,
        SUM(CASE WHEN payment_status = 'Paid' THEN 1 ELSE 0 END)
            AS paid_count
    FROM subscriptions
    GROUP BY customer_id
    HAVING COUNT(*) > 1
)
SELECT
    COUNT(*) AS customers_with_multiple_records,
    COUNT(CASE WHEN paid_count > 1 THEN 1 END)
        AS customers_with_multiple_paid_records
FROM repeat_subscriptions;

-- CONTINUITY check 

WITH paid_periods AS (
    SELECT
        customer_id,
        subscription_id,
        DATE(start_date) AS period_start,
        DATE(end_date) AS period_end
    FROM subscriptions
    WHERE payment_status = 'Paid'
),
coverage AS (
    SELECT
        customer_id,
        period_start,
        MAX(period_end) OVER (
            PARTITION BY customer_id
            ORDER BY period_start, subscription_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ) AS previous_coverage_end
    FROM paid_periods
),
customer_gaps AS (
    SELECT
        customer_id,
        MAX(CASE
            WHEN DATEDIFF(period_start, previous_coverage_end) > 1 THEN 1
            ELSE 0
        END) AS has_gap
    FROM coverage
    GROUP BY customer_id
    HAVING COUNT(*) > 1
)
SELECT
    COUNT(*) AS customers_checked,
    SUM(has_gap) AS customers_with_gap,
    COUNT(*) - SUM(has_gap) AS customers_without_gap
FROM customer_gaps;


SELECT USER();


-- Q1. Plan-wise churn rate

SELECT
    plan_type,
    COUNT(*) AS total_customers,
    SUM(CASE WHEN UPPER(is_churned) = 'TRUE' THEN 1 ELSE 0 END)
        AS churned_customers,
    ROUND(
        100.0 * SUM(CASE WHEN UPPER(is_churned) = 'TRUE' THEN 1 ELSE 0 END)
        / COUNT(*), 2
    ) AS churn_rate_pct
FROM saas_churn.customers
GROUP BY plan_type
ORDER BY churn_rate_pct DESC;

-- Q1. Churn Rate by Location

SELECT
    location,
    COUNT(*) AS total_customers,
    SUM(CASE WHEN UPPER(is_churned) = 'TRUE' THEN 1 ELSE 0 END)
        AS churned_customers,
    ROUND(
        100.0 * SUM(CASE WHEN UPPER(is_churned) = 'TRUE' THEN 1 ELSE 0 END)
        / COUNT(*), 2
    ) AS churn_rate_pct
FROM saas_churn.customers
GROUP BY location
ORDER BY churn_rate_pct DESC;

-- Q2. Churn Time Window


WITH churn_days AS (
    SELECT DATEDIFF(churn_date, signup_date) AS days_to_churn
    FROM saas_churn.customers
    WHERE UPPER(is_churned) = 'TRUE'
)
SELECT
    COUNT(*) AS total_churned,
    SUM(CASE WHEN days_to_churn >= 0 THEN 1 ELSE 0 END) AS analyzed_customers,
    SUM(CASE WHEN days_to_churn IS NULL OR days_to_churn < 0
             THEN 1 ELSE 0 END) AS excluded_customers,
    ROUND(AVG(CASE WHEN days_to_churn >= 0 THEN days_to_churn END), 2)
        AS avg_days_to_churn,
    SUM(CASE WHEN days_to_churn BETWEEN 0 AND 30 THEN 1 ELSE 0 END)
        AS churn_0_to_30,
    SUM(CASE WHEN days_to_churn BETWEEN 31 AND 90 THEN 1 ELSE 0 END)
        AS churn_31_to_90,
    SUM(CASE WHEN days_to_churn BETWEEN 91 AND 180 THEN 1 ELSE 0 END)
        AS churn_91_to_180,
    SUM(CASE WHEN days_to_churn > 180 THEN 1 ELSE 0 END)
        AS churn_over_180,
    ROUND(
        100.0 * SUM(CASE WHEN days_to_churn BETWEEN 0 AND 90 THEN 1 ELSE 0 END)
        / NULLIF(SUM(CASE WHEN days_to_churn >= 0 THEN 1 ELSE 0 END), 0),
        2
    ) AS pct_churned_within_90_days
FROM churn_days;


-- Q3. Power Users

WITH weekly_usage AS (
    SELECT
        customer_id,
        YEARWEEK(`date`, 3) AS usage_week,
        SUM(total_minutes) AS total_usage_minutes,
        COUNT(total_minutes) AS usage_records_with_minutes,
        SUM(logins) AS weekly_logins
    FROM saas_churn.product_usage
    WHERE `date` IS NOT NULL
    GROUP BY customer_id, YEARWEEK(`date`, 3)
),
customer_usage AS (
    SELECT
        customer_id,
        SUM(total_usage_minutes)
            / NULLIF(SUM(usage_records_with_minutes), 0) AS avg_usage_minutes,
        AVG(weekly_logins) AS avg_logins_per_week,
        COUNT(weekly_logins) AS weeks_analyzed
    FROM weekly_usage
    GROUP BY customer_id
)
SELECT
    customer_id,
    ROUND(avg_usage_minutes, 2) AS avg_usage_minutes,
    ROUND(avg_logins_per_week, 2) AS avg_logins_per_week,
    weeks_analyzed
FROM customer_usage
WHERE avg_usage_minutes > 60
  AND avg_logins_per_week > 4
ORDER BY avg_logins_per_week DESC, avg_usage_minutes DESC;

-- Q3. At-Risk Users

WITH monthly_logins AS (
    SELECT
        customer_id,
        CAST(DATE_FORMAT(`date`, '%Y-%m-01') AS DATE) AS usage_month,
        SUM(logins) AS total_logins
    FROM saas_churn.product_usage
    WHERE `date` IS NOT NULL
    GROUP BY customer_id, usage_month
),
login_history AS (
    SELECT
        customer_id,
        usage_month,
        total_logins,
        LAG(usage_month, 2) OVER customer_months AS first_month,
        LAG(usage_month, 1) OVER customer_months AS second_month,
        LAG(total_logins, 2) OVER customer_months AS first_month_logins,
        LAG(total_logins, 1) OVER customer_months AS second_month_logins
    FROM monthly_logins
    WINDOW customer_months AS (
        PARTITION BY customer_id ORDER BY usage_month
    )
),
qualifying_windows AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY customer_id ORDER BY usage_month DESC
        ) AS window_rank
    FROM login_history
    WHERE second_month = DATE_SUB(usage_month, INTERVAL 1 MONTH)
      AND first_month = DATE_SUB(usage_month, INTERVAL 2 MONTH)
      AND first_month_logins > second_month_logins
      AND second_month_logins > total_logins
)
SELECT
    customer_id,
    first_month,
    first_month_logins,
    second_month,
    second_month_logins,
    usage_month AS third_month,
    total_logins AS third_month_logins
FROM qualifying_windows
WHERE window_rank = 1
ORDER BY third_month DESC, customer_id;

-- Q4. Product Usage vs. Churn

WITH pre_churn_usage AS (
    SELECT
        c.customer_id,
        u.product_name,
        DATEDIFF(c.churn_date, u.`date`) AS days_before_churn,
        u.features_used,
        u.total_minutes
    FROM saas_churn.customers AS c
    JOIN saas_churn.product_usage AS u
        ON c.customer_id = u.customer_id
    WHERE UPPER(c.is_churned) = 'TRUE'
      AND DATEDIFF(c.churn_date, u.`date`) BETWEEN 1 AND 60
),
customer_product AS (
    SELECT
        customer_id,
        product_name,
        AVG(CASE WHEN days_before_churn BETWEEN 31 AND 60
                 THEN features_used END) AS earlier_features,
        AVG(CASE WHEN days_before_churn BETWEEN 1 AND 30
                 THEN features_used END) AS last_features,
        AVG(CASE WHEN days_before_churn BETWEEN 31 AND 60
                 THEN total_minutes END) AS earlier_minutes,
        AVG(CASE WHEN days_before_churn BETWEEN 1 AND 30
                 THEN total_minutes END) AS last_minutes
    FROM pre_churn_usage
    GROUP BY customer_id, product_name
)
SELECT
    product_name,
    COUNT(*) AS matched_customers,
    ROUND(AVG(earlier_features), 2) AS avg_features_earlier,
    ROUND(AVG(last_features), 2) AS avg_features_last,
    ROUND(AVG(earlier_features) - AVG(last_features), 2)
        AS feature_drop,
    ROUND(AVG(earlier_minutes), 2) AS avg_minutes_earlier,
    ROUND(AVG(last_minutes), 2) AS avg_minutes_last,
    ROUND(
        100.0 * (AVG(earlier_minutes) - AVG(last_minutes))
        / NULLIF(AVG(earlier_minutes), 0), 2
    ) AS minutes_drop_pct
FROM customer_product
WHERE earlier_features IS NOT NULL
  AND last_features IS NOT NULL
  AND earlier_minutes IS NOT NULL
  AND last_minutes IS NOT NULL
GROUP BY product_name
ORDER BY minutes_drop_pct DESC, product_name;

-- Q5. Revenue Contribution by Plan

WITH revenue_by_plan AS (
    SELECT
        c.plan_type,
        SUM(s.amount) AS paid_revenue,
        SUM(CASE
            WHEN UPPER(c.is_churned) = 'TRUE' THEN s.amount
            ELSE 0
        END) AS revenue_from_churned
    FROM saas_churn.subscriptions AS s
    JOIN saas_churn.customers AS c
        ON s.customer_id = c.customer_id
    WHERE s.payment_status = 'Paid'
    GROUP BY c.plan_type
),
report_rows AS (
    SELECT
        plan_type,
        paid_revenue,
        revenue_from_churned,
        0 AS total_row
    FROM revenue_by_plan

    UNION ALL

    SELECT
        'Overall',
        SUM(paid_revenue),
        SUM(revenue_from_churned),
        1
    FROM revenue_by_plan
)
SELECT
    plan_type,
    ROUND(paid_revenue, 2) AS total_paid_revenue,
    ROUND(
        100.0 * paid_revenue
        / NULLIF((SELECT SUM(paid_revenue) FROM revenue_by_plan), 0), 2
    ) AS share_of_total_revenue_pct,
    ROUND(revenue_from_churned, 2) AS paid_revenue_from_churned,
    ROUND(
        100.0 * revenue_from_churned / NULLIF(paid_revenue, 0), 2
    ) AS pct_revenue_from_churned
FROM report_rows
ORDER BY total_row, paid_revenue DESC;

-- Q6. Failed Payment & Churn Correlation

SHOW COLUMNS FROM saas_churn.subscriptions;

WITH payment_flags AS (
    SELECT
        customer_id,
        MAX(CASE WHEN payment_status = 'Failed' THEN 1 ELSE 0 END)
            AS had_failed_payment
    FROM saas_churn.subscriptions
    GROUP BY customer_id
)
SELECT
    CASE WHEN p.had_failed_payment = 1
         THEN 'At least one failed payment'
         ELSE 'No recorded failed payment'
    END AS payment_group,
    COUNT(*) AS total_customers,
    SUM(CASE WHEN UPPER(c.is_churned) = 'TRUE' THEN 1 ELSE 0 END)
        AS churned_customers,
    ROUND(
        100.0 * AVG(CASE WHEN UPPER(c.is_churned) = 'TRUE'
                         THEN 1 ELSE 0 END), 2
    ) AS overall_churn_pct
FROM saas_churn.customers AS c
JOIN payment_flags AS p ON c.customer_id = p.customer_id
GROUP BY p.had_failed_payment
ORDER BY p.had_failed_payment DESC;


-- Q7. Support Load by Product

-- Most common ticket type by product

WITH ticket_counts AS (
    SELECT product_name, ticket_type, COUNT(*) AS tickets
    FROM saas_churn.support_tickets
    GROUP BY product_name, ticket_type
),
ranked_types AS (
    SELECT
        product_name,
        ticket_type,
        tickets,
        SUM(tickets) OVER (PARTITION BY product_name) AS product_total,
        DENSE_RANK() OVER (
            PARTITION BY product_name ORDER BY tickets DESC
        ) AS type_rank
    FROM ticket_counts
)
SELECT
    product_name,
    ticket_type AS most_common_ticket_type,
    tickets,
    product_total,
    ROUND(100.0 * tickets / product_total, 2) AS pct_of_product_tickets
FROM ranked_types
WHERE type_rank = 1
ORDER BY product_total DESC, product_name, ticket_type;

-- Average resolution time by churn status and plan

WITH closed_tickets AS (
    SELECT
        c.plan_type,
        CASE
            WHEN UPPER(c.is_churned) = 'TRUE' THEN 'Churned'
            WHEN UPPER(c.is_churned) = 'FALSE' THEN 'Active'
            ELSE 'Unknown'
        END AS churn_status,
        t.resolution_time_hrs
    FROM saas_churn.support_tickets AS t
    JOIN saas_churn.customers AS c
        ON t.customer_id = c.customer_id
    WHERE t.ticket_status = 'Closed'
      AND t.resolution_time_hrs IS NOT NULL
)
SELECT
    'Churn status' AS comparison,
    churn_status AS customer_group,
    COUNT(*) AS closed_tickets,
    ROUND(AVG(resolution_time_hrs), 2) AS avg_resolution_hours
FROM closed_tickets
GROUP BY churn_status

UNION ALL

SELECT
    'Plan type' AS comparison,
    plan_type AS customer_group,
    COUNT(*) AS closed_tickets,
    ROUND(AVG(resolution_time_hrs), 2) AS avg_resolution_hours
FROM closed_tickets
GROUP BY plan_type
ORDER BY comparison, avg_resolution_hours DESC;

-- Q8. High-Risk Churn Signals

SET @assessment_date = '2025-06-30';

WITH assessment AS (
    SELECT
        CAST(@assessment_date AS DATE) AS cutoff_date,
        DATE_SUB(CAST(@assessment_date AS DATE), INTERVAL 29 DAY) AS window_start
),
recent_logins AS (
    SELECT u.customer_id, SUM(u.logins) AS logins_30d
    FROM saas_churn.product_usage AS u
    CROSS JOIN assessment AS a
    WHERE DATE(u.`date`) BETWEEN a.window_start AND a.cutoff_date
    GROUP BY u.customer_id
),
recent_tickets AS (
    SELECT t.customer_id, COUNT(*) AS tickets_30d
    FROM saas_churn.support_tickets AS t
    CROSS JOIN assessment AS a
    WHERE DATE(t.ticket_date) BETWEEN a.window_start AND a.cutoff_date
    GROUP BY t.customer_id
)
SELECT
    COUNT(*) AS customers_meeting_two_criteria,
    COUNT(CASE
        WHEN UPPER(c.is_churned) = 'TRUE'
         AND DATE(c.churn_date) > a.cutoff_date THEN 1
    END) AS subsequently_churned
FROM saas_churn.customers AS c
JOIN recent_tickets AS t ON c.customer_id = t.customer_id
LEFT JOIN recent_logins AS u ON c.customer_id = u.customer_id
CROSS JOIN assessment AS a
WHERE DATE(c.signup_date) <= a.window_start
  AND (
      UPPER(c.is_churned) = 'FALSE'
      OR (UPPER(c.is_churned) = 'TRUE' AND DATE(c.churn_date) > a.cutoff_date)
  )
  AND t.tickets_30d >= 2
  AND COALESCE(u.logins_30d, 0) * 7.0 / 30 < 3;
  
  SELECT @assessment_date AS assessment_date;