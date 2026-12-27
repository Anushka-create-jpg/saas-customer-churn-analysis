# SaaS Customer Churn Analysis

A portfolio project by Anushka Tyagi using Excel, MySQL, and Power BI to investigate customer retention, product engagement, paid subscription revenue, and support workload.

## Project workflow

- **Excel** — Reviewed data quality and compared customer, usage, subscription, and support metrics.
- **MySQL** — Validated key totals and analyzed churn by segment, time to churn, payment history, and support patterns.
- **Power BI** — Built an interactive monthly dashboard with signup, churn, retention, and usage metrics. Plan and location filter customer metrics. The product slicer filters engagement and usage metrics.

## Key findings

| Question | Finding |
|---|---|
| How many customers churned? | 462 of 1,500 customers (30.80%). |
| Which segments had the highest churn share? | USA by location (38.41%) and Standard by plan (32.22%). |
| When did customers leave? | Customers who churned left after 240.17 days on average. Of those customers, 139 left within 90 days. |
| Which product had the highest support workload? | CRM Module generated 121 of 500 tickets and averaged 14.4 hours to resolve closed tickets. |
| How concentrated was paid revenue? | Total historical paid revenue was 80,277.93. Each plan contributed approximately one-third. |
| What did the monthly dashboard show? | June 2025 recorded 80 monthly active users, 54 signups, 33 churn events, 3.17% monthly churn, and 96.83% monthly retention. |

## Business recommendations

1. Compare churn within each plan across locations to investigate the higher USA churn share.
2. Compare early feature adoption and logins before testing guided onboarding for customers at risk of leaving early.
3. Prioritize recurring CRM bugs and track repeat tickets and resolution times after fixes.

## Run the SQL analysis

Import the authorized project data into MySQL under the `saas_churn` schema. The script expects four tables named `customers`, `product_usage`, `subscriptions`, and `support_tickets`. Open [analysis.sql](analysis.sql) in MySQL Workbench after importing the tables.

## Metric definitions and limitations

- Overall churn share uses all 1,500 customers. Monthly churn and retention use the opening customer base for the selected month.
- Paid revenue includes subscription records marked Paid. The monthly revenue trend groups amounts by subscription start month.
- Average usage minutes per record serves as a proxy for session time.
- Payment attempt dates are unavailable, so the time between payment failure and churn cannot be measured. The matched pre-churn usage comparison had one customer, which limits product-level conclusions.
