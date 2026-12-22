-- ============================================================
-- Comment procedure tests
--
-- Run in the pgAdmin Query Tool on a freshly seeded database
-- (CreateDbTable.sql, functions_&_stored_procedures.sql, SeedData.sql).
-- Results appear in the Messages tab. Everything is rolled back at the end,
-- so the data is left unchanged.
--
-- Seed data used:
--   review 1 by johnsmith (member 2), review 2 by janetaylor (member 3)
--   comment 1 janetaylor on review 1
--     comment 2 johnsmith replies to 1
--       comment 3 janetaylor replies to 2
--   comment 4 mikewong (member 4) on review 1
--   comment 5 johnsmith on review 2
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


-- ---------- create_comment: validation ----------
SELECT pg_temp.expect_error('create: unknown member', $q$CALL create_comment(999, 1, 'Hi')$q$, 'P0002');
SELECT pg_temp.expect_error('create: unknown review', $q$CALL create_comment(3, 999, 'Hi')$q$, 'P0002');
SELECT pg_temp.expect_error('create: blank text', $q$CALL create_comment(3, 1, '   ')$q$, '22023');
SELECT pg_temp.expect_error('create: no text', $q$CALL create_comment(3, 1, NULL)$q$, '22023');
SELECT pg_temp.expect_error('create: text over 500 characters', $q$CALL create_comment(3, 1, repeat('a', 501))$q$, '22023');
SELECT pg_temp.expect_error('create: unknown parent comment', $q$CALL create_comment(3, 1, 'Hi', 999)$q$, 'P0002');
SELECT pg_temp.expect_error('create: parent belongs to another review', $q$CALL create_comment(4, 1, 'Hi', 5)$q$, '22023');

-- ---------- create_comment: who may comment ----------
SELECT pg_temp.expect_error('rule: author cannot add a top-level comment', $q$CALL create_comment(2, 1, 'My own review')$q$, '42501');
SELECT pg_temp.expect_error('rule: author cannot reply to own comment', $q$CALL create_comment(2, 1, 'Me again', 2)$q$, '42501');
SELECT pg_temp.expect_ok('rule: author can reply to another member', $q$CALL create_comment(2, 1, 'Thanks Mike', 4)$q$);
SELECT pg_temp.expect_ok('rule: other member can add a top-level comment', $q$CALL create_comment(4, 2, 'Sorry to hear that')$q$);
SELECT pg_temp.expect_ok('rule: other member can reply at any depth', $q$CALL create_comment(4, 1, 'Agreed', 3)$q$);

-- ---------- get_comments ----------
-- Expected tree for review 1:
--   1 janetaylor            depth 0
--     2 johnsmith           depth 1
--       3 janetaylor        depth 2
--         mikewong Agreed   depth 3
--   4 mikewong              depth 0
--     johnsmith Thanks Mike depth 1
SELECT pg_temp.check('get: replies listed under their parent',
    (SELECT array_agg(depth ORDER BY ordinality) = ARRAY[0, 1, 2, 3, 0, 1]
     FROM get_comments(1) WITH ORDINALITY));
SELECT pg_temp.check('get: reply points to its parent',
    EXISTS (SELECT 1 FROM get_comments(1) WHERE comment_text = 'Thanks Mike' AND parent_comment_id = 4));
SELECT pg_temp.check('get: by product returns comments of all its reviews',
    (SELECT count(*) = 6 FROM get_comments(p_product_id => 1)));
SELECT pg_temp.check('get: review with no comments returns nothing', (SELECT count(*) = 0 FROM get_comments(3)));
SELECT pg_temp.expect_error('get: no review or product given', $q$SELECT * FROM get_comments()$q$, '22023');
SELECT pg_temp.expect_error('get: unknown review', $q$SELECT * FROM get_comments(999)$q$, 'P0002');
SELECT pg_temp.expect_error('get: unknown product', $q$SELECT * FROM get_comments(p_product_id => 999)$q$, 'P0002');
SELECT pg_temp.check('count: review 1 shows 6 comments on the product page',
    (SELECT comment_count = 6 FROM get_product_reviews(1) WHERE review_id = 1));
SELECT pg_temp.check('count: every review''s count matches the comment table',
    NOT EXISTS (SELECT 1 FROM review r JOIN sale_order_item soi ON soi.id = r.sale_order_item_id
                CROSS JOIN LATERAL get_product_reviews(soi.product_id) g
                WHERE g.review_id = r.id
                  AND g.comment_count <> (SELECT count(*) FROM comment c WHERE c.review_id = r.id)));

-- ---------- delete_comment ----------
SELECT pg_temp.expect_error('delete: unknown comment', $q$CALL delete_comment(3, 999)$q$, 'P0002');
SELECT pg_temp.expect_error('delete: another member''s comment', $q$CALL delete_comment(4, 1)$q$, '42501');

-- Comment 1 has replies, so it is kept as a placeholder.
SELECT pg_temp.expect_ok('delete: comment with replies', $q$CALL delete_comment(3, 1)$q$);
SELECT pg_temp.check('delete: placeholder kept with no text',
    EXISTS (SELECT 1 FROM comment WHERE id = 1 AND is_deleted AND comment_text IS NULL));
SELECT pg_temp.check('delete: replies still shown', (SELECT count(*) = 6 FROM get_comments(1)));
SELECT pg_temp.check('count: deleted placeholder not counted',
    (SELECT comment_count = 5 FROM get_product_reviews(1) WHERE review_id = 1));
SELECT pg_temp.expect_error('delete: already deleted', $q$CALL delete_comment(3, 1)$q$, 'P0002');
SELECT pg_temp.expect_error('delete: cannot reply to a deleted comment', $q$CALL create_comment(4, 1, 'Hi', 1)$q$, '22023');

-- Removing the last reply under deleted comments removes those placeholders too.
SELECT pg_temp.expect_ok('delete: reply Agreed',
    $q$DO $d$
       DECLARE v_id INTEGER;
       BEGIN
           SELECT id INTO v_id FROM comment WHERE comment_text = 'Agreed';
           CALL delete_comment(4, v_id);
       END $d$$q$);
SELECT pg_temp.expect_ok('delete: comment 3 (now has no replies)', $q$CALL delete_comment(3, 3)$q$);
SELECT pg_temp.expect_ok('delete: comment 2 (now has no replies)', $q$CALL delete_comment(2, 2)$q$);
SELECT pg_temp.check('delete: empty placeholder 1 removed', NOT EXISTS (SELECT 1 FROM comment WHERE id = 1));
SELECT pg_temp.check('delete: other thread untouched', (SELECT count(*) = 2 FROM get_comments(1)));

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
