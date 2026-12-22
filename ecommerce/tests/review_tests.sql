-- ============================================================
-- Review procedure tests
--
-- Run in the pgAdmin Query Tool on a freshly seeded database
-- (CreateDbTable.sql, functions_&_stored_procedures.sql, SeedData.sql).
-- Results appear in the Messages tab. Everything is rolled back at the end,
-- so the data is left unchanged.
--
-- Seed data used:
--   member 2 johnsmith: completed orders of products 1 (twice), 3, 5, 11, 17
--   member 3 janetaylor, member 4 mikewong (product 4 only in a PACKING order)
--   member 6 davidtan (product 9 only in a CANCELLED order)
--   review 1 = johnsmith on product 1, review 2 = janetaylor on product 2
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

-- ---------- get_reviewable_products ----------
-- johnsmith has reviewed his first purchase of product 1 and his purchase of
-- product 5, so product 1 (second purchase), 3, 11 and 17 remain.
SELECT pg_temp.check('reviewable: completed and unreviewed purchases only',
    (SELECT array_agg(product_id ORDER BY product_id) = ARRAY[1, 3, 11, 17]
     FROM get_reviewable_products(2)));
SELECT pg_temp.check('reviewable: packing and cancelled orders excluded',
    NOT EXISTS (SELECT 1 FROM get_reviewable_products(4) WHERE product_id = 4)
    AND NOT EXISTS (SELECT 1 FROM get_reviewable_products(6) WHERE product_id = 9));
SELECT pg_temp.check('reviewable: member with no orders gets nothing',
    (SELECT count(*) = 0 FROM get_reviewable_products(1)));
SELECT pg_temp.expect_error('reviewable: unknown member', $q$SELECT * FROM get_reviewable_products(999)$q$, 'P0002');

-- ---------- get_products (average rating and review count) ----------
SELECT pg_temp.check('products: one row per product',
    (SELECT count(*) FROM get_products()) = (SELECT count(*) FROM product));
SELECT pg_temp.check('products: average and count match the review table',
    NOT EXISTS (
        SELECT 1
        FROM get_products() g
        LEFT JOIN (SELECT soi.product_id, round(avg(r.rating), 1) AS avg_rating, count(*) AS n
                   FROM review r JOIN sale_order_item soi ON soi.id = r.sale_order_item_id
                   GROUP BY soi.product_id) x ON x.product_id = g.id
        WHERE g.review_count <> COALESCE(x.n, 0)
           OR g.avg_rating IS DISTINCT FROM x.avg_rating));
SELECT pg_temp.check('products: no reviews means NULL average and 0 count',
    (SELECT avg_rating IS NULL AND review_count = 0 FROM get_products(3)));
SELECT pg_temp.check('products: one product when an ID is given',
    (SELECT count(*) = 1 AND min(id) = 1 FROM get_products(1)));
SELECT pg_temp.expect_error('products: unknown product', $q$SELECT * FROM get_products(999)$q$, 'P0002');

-- ---------- create_review ----------
SELECT pg_temp.expect_error('create: unknown member', $q$CALL create_review(999, 1, 5, 'Nice')$q$, 'P0002');
SELECT pg_temp.expect_error('create: unknown product', $q$CALL create_review(2, 999, 5, 'Nice')$q$, 'P0002');
SELECT pg_temp.expect_error('create: rating 0', $q$CALL create_review(2, 3, 0, 'Nice')$q$, '22023');
SELECT pg_temp.expect_error('create: rating 6', $q$CALL create_review(2, 3, 6, 'Nice')$q$, '22023');
SELECT pg_temp.expect_error('create: no rating', $q$CALL create_review(2, 3, NULL, 'Nice')$q$, '22023');
SELECT pg_temp.expect_error('create: blank text', $q$CALL create_review(2, 3, 5, '   ')$q$, '22023');
SELECT pg_temp.expect_error('create: no text', $q$CALL create_review(2, 3, 5, NULL)$q$, '22023');
SELECT pg_temp.expect_error('create: text over 1000 characters', $q$CALL create_review(2, 3, 5, repeat('a', 1001))$q$, '22023');
SELECT pg_temp.expect_error('create: product never ordered', $q$CALL create_review(2, 2, 5, 'Nice')$q$, '42501');
SELECT pg_temp.expect_error('create: order still packing', $q$CALL create_review(4, 4, 5, 'Nice')$q$, '42501');
SELECT pg_temp.expect_error('create: order cancelled', $q$CALL create_review(6, 9, 5, 'Nice')$q$, '42501');

SELECT pg_temp.expect_ok('create: second purchase of product 1', $q$CALL create_review(2, 1, 4, '  Still good  ')$q$);
SELECT pg_temp.check('create: text is trimmed',
    EXISTS (SELECT 1 FROM review WHERE review_text = 'Still good'));
SELECT pg_temp.check('create: linked to the unreviewed purchase (order line 27)',
    EXISTS (SELECT 1 FROM review WHERE sale_order_item_id = 27 AND review_text = 'Still good'));
SELECT pg_temp.expect_error('create: every purchase already reviewed', $q$CALL create_review(2, 1, 4, 'Again')$q$, '23505');
SELECT pg_temp.check('reviewable: product 1 gone once fully reviewed',
    NOT EXISTS (SELECT 1 FROM get_reviewable_products(2) WHERE product_id = 1));
SELECT pg_temp.check('products: new review counted in the average',
    (SELECT review_count = 2 AND avg_rating = round((SELECT avg(r.rating) FROM review r
                JOIN sale_order_item soi ON soi.id = r.sale_order_item_id WHERE soi.product_id = 1), 1)
     FROM get_products(1)));

-- ---------- update_review ----------
SELECT pg_temp.expect_error('update: unknown review', $q$CALL update_review(2, 999, 3, 'Ok')$q$, 'P0002');
SELECT pg_temp.expect_error('update: another member''s review', $q$CALL update_review(3, 1, 1, 'Bad')$q$, '42501');
SELECT pg_temp.expect_error('update: invalid rating', $q$CALL update_review(2, 1, 9, 'Ok')$q$, '22023');
SELECT pg_temp.expect_error('update: blank text', $q$CALL update_review(2, 1, 3, '')$q$, '22023');
SELECT pg_temp.expect_ok('update: own review', $q$CALL update_review(2, 1, 3, 'Changed my mind')$q$);
SELECT pg_temp.check('update: values saved',
    EXISTS (SELECT 1 FROM review WHERE id = 1 AND rating = 3 AND review_text = 'Changed my mind'));
SELECT pg_temp.check('update: updated_at moved forward',
    (SELECT updated_at > created_at FROM review WHERE id = 1));

-- ---------- get_reviews ----------
SELECT pg_temp.check('get: johnsmith has 3 reviews', (SELECT count(*) = 3 FROM get_reviews(2)));
-- Inside one transaction CURRENT_TIMESTAMP does not change, so this checks
-- the order rather than which review comes first.
SELECT pg_temp.check('get: sorted by last update, newest first',
    (SELECT COALESCE(bool_and(updated_at <= prev), TRUE)
     FROM (SELECT updated_at, lag(updated_at) OVER (ORDER BY ordinality) AS prev
           FROM get_reviews(2) WITH ORDINALITY) s
     WHERE prev IS NOT NULL));
SELECT pg_temp.check('get: member with no reviews returns nothing', (SELECT count(*) = 0 FROM get_reviews(14)));
SELECT pg_temp.expect_error('get: unknown member', $q$SELECT * FROM get_reviews(999)$q$, 'P0002');

-- ---------- delete_review ----------
SELECT pg_temp.expect_error('delete: another member''s review', $q$CALL delete_review(3, 1)$q$, '42501');
SELECT pg_temp.check('delete: review 1 has comments before delete',
    (SELECT count(*) > 0 FROM comment WHERE review_id = 1));
SELECT pg_temp.expect_ok('delete: own review', $q$CALL delete_review(2, 1)$q$);
SELECT pg_temp.check('delete: review removed', NOT EXISTS (SELECT 1 FROM review WHERE id = 1));
SELECT pg_temp.check('delete: its comments removed', NOT EXISTS (SELECT 1 FROM comment WHERE review_id = 1));
SELECT pg_temp.expect_error('delete: already deleted', $q$CALL delete_review(2, 1)$q$, 'P0002');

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
