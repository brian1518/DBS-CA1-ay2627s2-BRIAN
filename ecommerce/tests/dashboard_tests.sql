-- ============================================================
-- get_sale_order_summary tests
--
-- Run in the pgAdmin Query Tool on a freshly seeded database
-- (CreateDbTable.sql, functions_&_stored_procedures.sql, SeedData.sql).
-- Results appear in the Messages tab. Everything is rolled back at the end.
--
-- Most checks compare the function's output with figures worked out
-- directly from the tables, so they still hold if the seed data changes.
-- ============================================================

BEGIN;

CREATE TEMP TABLE test_result (n SERIAL, label TEXT, passed BOOLEAN, detail TEXT);

-- Passes when the statement fails with the expected SQLSTATE.
CREATE FUNCTION pg_temp.expect_error(p_label TEXT, p_sql TEXT, p_code TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE p_sql;
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_result (label, passed, detail)
        VALUES (p_label, SQLSTATE = p_code, SQLSTATE || ' ' || SQLERRM);
        RETURN;
    END;
    INSERT INTO test_result (label, passed, detail) VALUES (p_label, FALSE, 'no error raised');
END $$;

-- Passes when the statement runs without an error.
CREATE FUNCTION pg_temp.expect_ok(p_label TEXT, p_sql TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE p_sql;
    INSERT INTO test_result (label, passed, detail) VALUES (p_label, TRUE, 'ok');
EXCEPTION WHEN OTHERS THEN
    INSERT INTO test_result (label, passed, detail) VALUES (p_label, FALSE, SQLSTATE || ' ' || SQLERRM);
END $$;

-- Passes when the condition is true.
CREATE FUNCTION pg_temp.check(p_label TEXT, p_condition BOOLEAN)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO test_result (label, passed, detail)
    VALUES (p_label, COALESCE(p_condition, FALSE), CASE WHEN p_condition THEN 'ok' ELSE 'condition false' END);
END $$;


-- Revenue worked out directly from the tables, to compare against.
CREATE TEMP VIEW expected_line AS
SELECT so.id AS order_id, so.order_datetime, so.status, m.gender,
       p.product_type, p.country, soi.quantity, soi.quantity * p.unit_price AS amount
FROM sale_order so
JOIN member m ON m.id = so.member_id
JOIN sale_order_item soi ON soi.sale_order_id = so.id
JOIN product p ON p.id = soi.product_id;

-- ---------- no filters ----------
SELECT pg_temp.check('default: one row per order line',
    (SELECT count(*) = (SELECT count(*) FROM expected_line) FROM get_sale_order_summary()));
SELECT pg_temp.check('default: overall revenue excludes cancelled orders',
    (SELECT overall_revenue = (SELECT sum(amount) FROM expected_line WHERE status <> 'CANCELLED')
     FROM get_sale_order_summary() LIMIT 1));
SELECT pg_temp.check('default: overall orders counts every filtered order',
    (SELECT overall_orders = (SELECT count(DISTINCT order_id) FROM expected_line)
     FROM get_sale_order_summary() LIMIT 1));
SELECT pg_temp.check('default: latest order first',
    (SELECT COALESCE(bool_and(order_datetime <= prev), TRUE)
     FROM (SELECT order_datetime, lag(order_datetime) OVER (ORDER BY ordinality) AS prev
           FROM get_sale_order_summary() WITH ORDINALITY) s
     WHERE prev IS NOT NULL));
SELECT pg_temp.check('grouping: gender totals add up to overall revenue',
    (SELECT sum(total_amount) = min(overall_revenue) FROM get_sale_order_summary(p_group_by => 'gender')));
SELECT pg_temp.check('filter: start and end date are both inclusive',
    (SELECT count(*) = 2 FROM get_sale_order_summary('2025-01-05', '2025-01-05')));
SELECT pg_temp.check('filter: no matching orders returns nothing',
    (SELECT count(*) = 0 FROM get_sale_order_summary('2030-01-01')));
SELECT pg_temp.check('filter: country keeps only products made there',
    (SELECT count(*) = (SELECT count(*) FROM expected_line WHERE country = 'Japan')
     FROM get_sale_order_summary(p_country => 'Japan')));
SELECT pg_temp.check('grouping: one row per country, totals match the tables',
    (SELECT count(*) = (SELECT count(DISTINCT country) FROM expected_line)
            AND sum(total_amount) = (SELECT sum(amount) FROM expected_line WHERE status <> 'CANCELLED')
     FROM get_sale_order_summary(p_group_by => 'country')));

-- ---------- 5 combined cases ----------

-- 1. Top 3 products bought by women in completed orders, by units sold.
SELECT pg_temp.check('combined 1: female + completed, by product, top 3 by units sold',
    (SELECT count(*) = 3
            AND bool_and(units_sold <= COALESCE(prev, units_sold))
     FROM (SELECT units_sold, lag(units_sold) OVER (ORDER BY ordinality) AS prev
           FROM get_sale_order_summary(p_gender => 'F', p_status => 'COMPLETED',
                                       p_group_by => 'product', p_sort_by => 'units_sold',
                                       p_limit => 3) WITH ORDINALITY) s));

-- 2. Spending per member in January 2025, highest first.
SELECT pg_temp.check('combined 2: January, by member, highest spending first',
    (SELECT count(*) = (SELECT count(DISTINCT so.member_id) FROM sale_order so
                        WHERE so.order_datetime >= '2025-01-01' AND so.order_datetime < '2025-02-01')
            AND bool_and(total_amount <= COALESCE(prev, total_amount))
     FROM (SELECT total_amount, lag(total_amount) OVER (ORDER BY ordinality) AS prev
           FROM get_sale_order_summary('2025-01-01', '2025-01-31', p_group_by => 'member',
                                       p_sort_by => 'total_amount') WITH ORDINALITY) s));

-- 3. Insulated bottles by age group, A to Z, units match the tables.
SELECT pg_temp.check('combined 3: insulated bottles, by age group, A to Z',
    (SELECT array_agg(group_label ORDER BY ordinality) = array_agg(group_label ORDER BY group_label)
            AND sum(units_sold) = (SELECT sum(quantity) FROM expected_line
                                   WHERE product_type = 'Insulated Bottle' AND status <> 'CANCELLED')
     FROM get_sale_order_summary(p_product_type => 'Insulated Bottle', p_group_by => 'age_group',
                                 p_sort_by => 'group_label', p_sort_dir => 'asc') WITH ORDINALITY));

-- 4. Months with at least S$300 of sales from male members.
SELECT pg_temp.check('combined 4: male, by month, minimum S$300',
    (SELECT count(*) > 0 AND bool_and(total_amount >= 300)
            AND count(*) = (SELECT count(*) FROM (
                SELECT 1 FROM expected_line
                WHERE gender = 'M' AND status <> 'CANCELLED'
                GROUP BY to_char(order_datetime, 'YYYY-MM')
                HAVING sum(amount) >= 300) t)
     FROM get_sale_order_summary(p_gender => 'M', p_group_by => 'month', p_min_total => 300)));

-- 5. Cancelled orders count as orders but add no sales.
SELECT pg_temp.check('combined 5: cancelled, by status, orders counted but no sales',
    (SELECT count(*) = 1 AND min(order_count) = 2 AND min(total_amount) = 0 AND min(units_sold) = 0
     FROM get_sale_order_summary(p_status => 'CANCELLED', p_group_by => 'status')));

-- ---------- invalid input ----------
SELECT pg_temp.expect_error('invalid: start after end',
    $q$SELECT * FROM get_sale_order_summary('2025-02-01', '2025-01-01')$q$, '22023');
SELECT pg_temp.expect_error('invalid: group by', $q$SELECT * FROM get_sale_order_summary(p_group_by => 'city')$q$, '22023');
SELECT pg_temp.expect_error('invalid: country with no products', $q$SELECT * FROM get_sale_order_summary(p_country => 'Atlantis')$q$, '22023');
SELECT pg_temp.expect_error('invalid: sort by (SQL injection attempt)',
    $q$SELECT * FROM get_sale_order_summary(p_sort_by => 'id; DROP TABLE member')$q$, '22023');
SELECT pg_temp.expect_error('invalid: sort direction', $q$SELECT * FROM get_sale_order_summary(p_sort_dir => 'up')$q$, '22023');
SELECT pg_temp.expect_error('invalid: gender', $q$SELECT * FROM get_sale_order_summary(p_gender => 'X')$q$, '22023');
SELECT pg_temp.expect_error('invalid: status', $q$SELECT * FROM get_sale_order_summary(p_status => 'SHIPPED')$q$, '22023');
SELECT pg_temp.expect_error('invalid: age group', $q$SELECT * FROM get_sale_order_summary(p_age_group => '60+')$q$, '22023');
SELECT pg_temp.expect_error('invalid: limit 0', $q$SELECT * FROM get_sale_order_summary(p_limit => 0)$q$, '22023');
SELECT pg_temp.expect_error('invalid: negative minimum total',
    $q$SELECT * FROM get_sale_order_summary(p_min_total => -1)$q$, '22023');
SELECT pg_temp.check('invalid: member table still there', to_regclass('public.member') IS NOT NULL);

-- ---------- results (Messages tab) ----------
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN SELECT * FROM test_result ORDER BY n LOOP
        RAISE NOTICE '% %  (%)', CASE WHEN r.passed THEN 'PASS' ELSE 'FAIL' END, r.label, r.detail;
    END LOOP;
    RAISE NOTICE '% of % tests passed',
        (SELECT count(*) FROM test_result WHERE passed), (SELECT count(*) FROM test_result);
END $$;

ROLLBACK;
