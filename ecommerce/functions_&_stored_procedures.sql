-- ============================================================
-- Functions and stored procedures
-- Run after CreateDbTable.sql. Safe to run again.
--
-- Error codes used (the application maps them to HTTP status):
--   22023  invalid input                  (400)
--   42501  not allowed for this member    (403)
--   P0002  record not found               (404)
--   23505  duplicate                      (409)
-- ============================================================

-- ============================================================
-- REVIEW
-- ============================================================

-- Shared validation for rating and review text.
CREATE OR REPLACE FUNCTION public.validate_review_input(p_rating INTEGER, p_review_text TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.' USING ERRCODE = '22023';
    END IF;
    IF p_review_text IS NULL OR btrim(p_review_text, E' \t\r\n') = '' THEN
        RAISE EXCEPTION 'Review text is required.' USING ERRCODE = '22023';
    END IF;
    IF char_length(btrim(p_review_text, E' \t\r\n')) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters.' USING ERRCODE = '22023';
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE public.create_review(
    p_member_id INTEGER,
    p_product_id INTEGER,
    p_rating INTEGER,
    p_review_text TEXT,
    INOUT p_review_id INTEGER DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_sale_order_item_id INTEGER;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.product WHERE id = p_product_id) THEN
        RAISE EXCEPTION 'Product not found.' USING ERRCODE = 'P0002';
    END IF;
    PERFORM public.validate_review_input(p_rating, p_review_text);

    IF NOT EXISTS (
        SELECT 1
        FROM public.sale_order so
        JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
        WHERE so.member_id = p_member_id AND soi.product_id = p_product_id
    ) THEN
        RAISE EXCEPTION 'You can only review a product that you have ordered.' USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.sale_order so
        JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
        WHERE so.member_id = p_member_id AND soi.product_id = p_product_id
          AND so.status = 'COMPLETED'
    ) THEN
        RAISE EXCEPTION 'You can only review a product after its order is completed.' USING ERRCODE = '42501';
    END IF;

    -- Oldest completed purchase of this product that has no review yet.
    SELECT soi.id INTO v_sale_order_item_id
    FROM public.sale_order so
    JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
    WHERE so.member_id = p_member_id
      AND soi.product_id = p_product_id
      AND so.status = 'COMPLETED'
      AND NOT EXISTS (SELECT 1 FROM public.review r WHERE r.sale_order_item_id = soi.id)
    ORDER BY so.order_datetime, soi.id
    LIMIT 1;

    IF v_sale_order_item_id IS NULL THEN
        RAISE EXCEPTION 'You have already reviewed every completed purchase of this product.' USING ERRCODE = '23505';
    END IF;

    BEGIN
        INSERT INTO public.review (sale_order_item_id, rating, review_text)
        VALUES (v_sale_order_item_id, p_rating, btrim(p_review_text, E' \t\r\n'))
        RETURNING id INTO p_review_id;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'This purchase has just been reviewed. Please try again.' USING ERRCODE = '23505';
    END;
END;
$$;

-- Raises an error unless the review exists and belongs to the member.
-- The review row is locked until the calling transaction ends.
CREATE OR REPLACE FUNCTION public.assert_review_owner(p_member_id INTEGER, p_review_id INTEGER)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_author_id INTEGER;
BEGIN
    SELECT so.member_id INTO v_author_id
    FROM public.review r
    JOIN public.sale_order_item soi ON soi.id = r.sale_order_item_id
    JOIN public.sale_order so ON so.id = soi.sale_order_id
    WHERE r.id = p_review_id
    FOR UPDATE OF r;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P0002';
    END IF;
    IF v_author_id IS DISTINCT FROM p_member_id THEN
        RAISE EXCEPTION 'You can only change your own reviews.' USING ERRCODE = '42501';
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE public.update_review(
    p_member_id INTEGER,
    p_review_id INTEGER,
    p_rating INTEGER,
    p_review_text TEXT
)
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM public.assert_review_owner(p_member_id, p_review_id);
    PERFORM public.validate_review_input(p_rating, p_review_text);

    UPDATE public.review
    SET rating = p_rating,
        review_text = btrim(p_review_text, E' \t\r\n'),
        updated_at = CURRENT_TIMESTAMP
    WHERE id = p_review_id;
END;
$$;

CREATE OR REPLACE PROCEDURE public.delete_review(p_member_id INTEGER, p_review_id INTEGER)
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM public.assert_review_owner(p_member_id, p_review_id);

    -- All comments and replies of the review go with it.
    DELETE FROM public.comment WHERE review_id = p_review_id;
    DELETE FROM public.review WHERE id = p_review_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_reviews(p_member_id INTEGER)
RETURNS TABLE (
    review_id INTEGER,
    product_id INTEGER,
    product_name VARCHAR,
    rating SMALLINT,
    review_text VARCHAR,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.member m WHERE m.id = p_member_id) THEN
        RAISE EXCEPTION 'Member not found.' USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT r.id, p.id, p.name, r.rating, r.review_text, r.created_at, r.updated_at
    FROM public.review r
    JOIN public.sale_order_item soi ON soi.id = r.sale_order_item_id
    JOIN public.sale_order so ON so.id = soi.sale_order_id
    JOIN public.product p ON p.id = soi.product_id
    WHERE so.member_id = p_member_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;

-- Products the member can review now: bought in a completed order, with at
-- least one such purchase not yet reviewed. Used to fill the create form.
CREATE OR REPLACE FUNCTION public.get_reviewable_products(p_member_id INTEGER)
RETURNS TABLE (
    product_id INTEGER,
    product_name VARCHAR,
    unreviewed_purchases BIGINT
)
LANGUAGE plpgsql STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.member m WHERE m.id = p_member_id) THEN
        RAISE EXCEPTION 'Member not found.' USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT p.id, p.name, count(*)
    FROM public.sale_order so
    JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
    JOIN public.product p ON p.id = soi.product_id
    WHERE so.member_id = p_member_id
      AND so.status = 'COMPLETED'
      AND NOT EXISTS (SELECT 1 FROM public.review r WHERE r.sale_order_item_id = soi.id)
    GROUP BY p.id, p.name
    ORDER BY p.name;
END;
$$;

-- All reviews of one product, for the single product page.
-- comment_count counts the comments still shown (deleted ones are left out).
-- Dropped first because comment_count was added to the result later.
DROP FUNCTION IF EXISTS public.get_product_reviews(INTEGER);
CREATE OR REPLACE FUNCTION public.get_product_reviews(p_product_id INTEGER)
RETURNS TABLE (
    review_id INTEGER,
    member_id INTEGER,
    member_username VARCHAR,
    rating SMALLINT,
    review_text VARCHAR,
    updated_at TIMESTAMPTZ,
    comment_count BIGINT
)
LANGUAGE plpgsql STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id = p_product_id) THEN
        RAISE EXCEPTION 'Product not found.' USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT r.id, m.id, m.username, r.rating, r.review_text, r.updated_at,
           (SELECT count(*) FROM public.comment c WHERE c.review_id = r.id AND NOT c.is_deleted)
    FROM public.review r
    JOIN public.sale_order_item soi ON soi.id = r.sale_order_item_id
    JOIN public.sale_order so ON so.id = soi.sale_order_id
    JOIN public.member m ON m.id = so.member_id
    WHERE soi.product_id = p_product_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;

-- Products with their average rating (1 decimal place) and number of reviews.
-- Returns every product, or one product when p_product_id is given.
-- Products without reviews have a NULL average and a count of 0.
CREATE OR REPLACE FUNCTION public.get_products(p_product_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    id INTEGER,
    name VARCHAR,
    description TEXT,
    unit_price NUMERIC,
    stock_quantity NUMERIC,
    country VARCHAR,
    product_type VARCHAR,
    image_url VARCHAR,
    manufactured_on TIMESTAMP,
    avg_rating NUMERIC,
    review_count BIGINT
)
LANGUAGE plpgsql STABLE
AS $$
BEGIN
    IF p_product_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id = p_product_id) THEN
        RAISE EXCEPTION 'Product not found.' USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT p.id, p.name, p.description, p.unit_price, p.stock_quantity, p.country,
           p.product_type, p.image_url, p.manufactured_on,
           round(avg(r.rating), 1),
           count(r.id)
    FROM public.product p
    LEFT JOIN public.sale_order_item soi ON soi.product_id = p.id
    LEFT JOIN public.review r ON r.sale_order_item_id = soi.id
    WHERE p_product_id IS NULL OR p.id = p_product_id
    GROUP BY p.id
    ORDER BY p.id;
END;
$$;

-- ============================================================
-- COMMENT
-- ============================================================

CREATE OR REPLACE PROCEDURE public.create_comment(
    p_member_id INTEGER,
    p_review_id INTEGER,
    p_comment_text TEXT,
    p_parent_comment_id INTEGER DEFAULT NULL,
    INOUT p_comment_id INTEGER DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_review_author_id INTEGER;
    v_parent public.comment%ROWTYPE;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member not found.' USING ERRCODE = 'P0002';
    END IF;

    -- FOR SHARE stops the review being deleted while the comment is added.
    SELECT so.member_id INTO v_review_author_id
    FROM public.review r
    JOIN public.sale_order_item soi ON soi.id = r.sale_order_item_id
    JOIN public.sale_order so ON so.id = soi.sale_order_id
    WHERE r.id = p_review_id
    FOR SHARE OF r;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P0002';
    END IF;
    IF p_comment_text IS NULL OR btrim(p_comment_text, E' \t\r\n') = '' THEN
        RAISE EXCEPTION 'Comment text is required.' USING ERRCODE = '22023';
    END IF;
    IF char_length(btrim(p_comment_text, E' \t\r\n')) > 500 THEN
        RAISE EXCEPTION 'Comment text cannot exceed 500 characters.' USING ERRCODE = '22023';
    END IF;

    IF p_parent_comment_id IS NULL THEN
        IF p_member_id = v_review_author_id THEN
            RAISE EXCEPTION 'You cannot add a top-level comment on your own review. You may reply to other members.'
                USING ERRCODE = '42501';
        END IF;
    ELSE
        SELECT * INTO v_parent FROM public.comment WHERE id = p_parent_comment_id FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The comment you are replying to was not found.' USING ERRCODE = 'P0002';
        END IF;
        IF v_parent.review_id <> p_review_id THEN
            RAISE EXCEPTION 'The comment you are replying to belongs to a different review.' USING ERRCODE = '22023';
        END IF;
        IF v_parent.is_deleted THEN
            RAISE EXCEPTION 'You cannot reply to a deleted comment.' USING ERRCODE = '22023';
        END IF;
        IF p_member_id = v_review_author_id AND v_parent.member_id = p_member_id THEN
            RAISE EXCEPTION 'On your own review you may only reply to comments made by other members.'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, btrim(p_comment_text, E' \t\r\n'))
    RETURNING id INTO p_comment_id;
END;
$$;

-- Returns the comment tree of one review, or of every review of one product.
-- Rows come back in display order: each reply directly under its parent.
CREATE OR REPLACE FUNCTION public.get_comments(
    p_review_id INTEGER DEFAULT NULL,
    p_product_id INTEGER DEFAULT NULL
)
RETURNS TABLE (
    comment_id INTEGER,
    review_id INTEGER,
    parent_comment_id INTEGER,
    member_id INTEGER,
    member_username VARCHAR,
    comment_text VARCHAR,
    is_deleted BOOLEAN,
    created_at TIMESTAMPTZ,
    depth INTEGER
)
LANGUAGE plpgsql STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_review_id IS NULL AND p_product_id IS NULL THEN
        RAISE EXCEPTION 'A review ID or a product ID is required.' USING ERRCODE = '22023';
    END IF;
    IF p_review_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.review r WHERE r.id = p_review_id) THEN
        RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P0002';
    END IF;
    IF p_product_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id = p_product_id) THEN
        RAISE EXCEPTION 'Product not found.' USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    WITH RECURSIVE tree AS (
        SELECT c.id, c.review_id, c.parent_comment_id, c.member_id, c.comment_text,
               c.is_deleted, c.created_at, 0 AS depth, ARRAY[c.id] AS path
        FROM public.comment c
        JOIN public.review r ON r.id = c.review_id
        JOIN public.sale_order_item soi ON soi.id = r.sale_order_item_id
        WHERE c.parent_comment_id IS NULL
          AND (p_review_id IS NULL OR c.review_id = p_review_id)
          AND (p_product_id IS NULL OR soi.product_id = p_product_id)

        UNION ALL

        SELECT c.id, c.review_id, c.parent_comment_id, c.member_id, c.comment_text,
               c.is_deleted, c.created_at, t.depth + 1, t.path || c.id
        FROM public.comment c
        JOIN tree t ON c.parent_comment_id = t.id
    )
    SELECT t.id, t.review_id, t.parent_comment_id, t.member_id, m.username,
           t.comment_text, t.is_deleted, t.created_at, t.depth
    FROM tree t
    JOIN public.member m ON m.id = t.member_id
    ORDER BY t.review_id, t.path;
END;
$$;

-- A comment with replies is only marked as deleted, so that other members'
-- replies are kept. A comment without replies is removed, together with any
-- deleted parents that no longer have replies.
CREATE OR REPLACE PROCEDURE public.delete_comment(p_member_id INTEGER, p_comment_id INTEGER)
LANGUAGE plpgsql
AS $$
DECLARE
    v_comment public.comment%ROWTYPE;
    v_parent_id INTEGER;
BEGIN
    SELECT * INTO v_comment FROM public.comment WHERE id = p_comment_id FOR UPDATE;

    IF NOT FOUND OR v_comment.is_deleted THEN
        RAISE EXCEPTION 'Comment not found.' USING ERRCODE = 'P0002';
    END IF;
    IF v_comment.member_id IS DISTINCT FROM p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own comments.' USING ERRCODE = '42501';
    END IF;

    IF EXISTS (SELECT 1 FROM public.comment WHERE parent_comment_id = p_comment_id) THEN
        UPDATE public.comment
        SET is_deleted = TRUE, comment_text = NULL
        WHERE id = p_comment_id;
        RETURN;
    END IF;

    DELETE FROM public.comment WHERE id = p_comment_id;
    v_parent_id := v_comment.parent_comment_id;

    WHILE v_parent_id IS NOT NULL LOOP
        DELETE FROM public.comment c
        WHERE c.id = v_parent_id
          AND c.is_deleted
          AND NOT EXISTS (SELECT 1 FROM public.comment child WHERE child.parent_comment_id = c.id)
        RETURNING c.parent_comment_id INTO v_parent_id;

        EXIT WHEN NOT FOUND;
    END LOOP;
END;
$$;

-- ============================================================
-- ADMIN DASHBOARD
-- ============================================================

-- Filters apply first, then grouping, then the minimum total, sorting and
-- limit. The overall_* columns summarise all filtered order lines.
-- Sales figures exclude CANCELLED orders.
-- p_country (where the product is made) and the country column were added
-- later. Older versions are dropped so running this file again still works.
DROP FUNCTION IF EXISTS public.get_sale_order_summary(
    DATE, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, INTEGER);
DROP FUNCTION IF EXISTS public.get_sale_order_summary(
    DATE, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, INTEGER, TEXT);
CREATE OR REPLACE FUNCTION public.get_sale_order_summary(
    p_start_date DATE DEFAULT NULL,
    p_end_date DATE DEFAULT NULL,
    p_product_type TEXT DEFAULT NULL,
    p_gender TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_age_group TEXT DEFAULT NULL,
    p_group_by TEXT DEFAULT 'none',
    p_sort_by TEXT DEFAULT 'order_date',
    p_sort_dir TEXT DEFAULT 'desc',
    p_min_total NUMERIC DEFAULT NULL,
    p_limit INTEGER DEFAULT NULL,
    p_country TEXT DEFAULT NULL
)
RETURNS TABLE (
    group_label TEXT,
    order_id INTEGER,
    order_datetime TIMESTAMP,
    customer_name TEXT,
    gender TEXT,
    age_group TEXT,
    product_name TEXT,
    product_type TEXT,
    country TEXT,
    status TEXT,
    unit_price NUMERIC,
    order_count BIGINT,
    customer_count BIGINT,
    units_sold NUMERIC,
    total_amount NUMERIC,
    avg_order_value NUMERIC,
    overall_orders BIGINT,
    overall_revenue NUMERIC,
    overall_customers BIGINT,
    overall_avg_order_value NUMERIC
)
LANGUAGE plpgsql STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_group TEXT := lower(COALESCE(NULLIF(p_group_by, ''), 'none'));
    v_sort TEXT := lower(COALESCE(NULLIF(p_sort_by, ''), 'order_date'));
    v_dir TEXT := lower(COALESCE(NULLIF(p_sort_dir, ''), 'desc'));
BEGIN
    IF p_start_date > p_end_date THEN
        RAISE EXCEPTION 'Start date cannot be after end date.' USING ERRCODE = '22023';
    END IF;
    IF v_group NOT IN ('none', 'product', 'product_type', 'country', 'member', 'gender', 'age_group', 'month', 'status') THEN
        RAISE EXCEPTION 'Invalid group by option: %', p_group_by USING ERRCODE = '22023';
    END IF;
    IF v_sort NOT IN ('order_date', 'total_amount', 'order_count', 'units_sold',
                      'avg_order_value', 'customer_name', 'status', 'group_label') THEN
        RAISE EXCEPTION 'Invalid sort option: %', p_sort_by USING ERRCODE = '22023';
    END IF;
    IF v_dir NOT IN ('asc', 'desc') THEN
        RAISE EXCEPTION 'Sort direction must be asc or desc.' USING ERRCODE = '22023';
    END IF;
    IF NULLIF(p_gender, '') IS NOT NULL AND p_gender NOT IN ('M', 'F') THEN
        RAISE EXCEPTION 'Gender must be M or F.' USING ERRCODE = '22023';
    END IF;
    IF NULLIF(p_status, '') IS NOT NULL AND p_status NOT IN ('COMPLETED', 'PACKING', 'CANCELLED') THEN
        RAISE EXCEPTION 'Invalid order status: %', p_status USING ERRCODE = '22023';
    END IF;
    IF NULLIF(p_age_group, '') IS NOT NULL
       AND p_age_group NOT IN ('Under 25', '25-34', '35-44', '45 and above') THEN
        RAISE EXCEPTION 'Invalid age group: %', p_age_group USING ERRCODE = '22023';
    END IF;
    IF NULLIF(p_country, '') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.product p WHERE p.country = p_country) THEN
        RAISE EXCEPTION 'Invalid country: %', p_country USING ERRCODE = '22023';
    END IF;
    IF p_min_total < 0 THEN
        RAISE EXCEPTION 'Minimum total cannot be negative.' USING ERRCODE = '22023';
    END IF;
    IF p_limit <= 0 THEN
        RAISE EXCEPTION 'Limit must be greater than zero.' USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    WITH base AS (
        SELECT so.id AS order_id,
               so.order_datetime,
               so.status::TEXT AS status,
               m.id AS member_id,
               m.username::TEXT AS username,
               m.gender::TEXT AS gender,
               a.age_group,
               p.id AS product_id,
               p.name::TEXT AS product_name,
               p.product_type::TEXT AS product_type,
               p.country::TEXT AS country,
               p.unit_price,
               soi.id AS item_id,
               soi.quantity,
               soi.quantity * p.unit_price AS line_amount
        FROM public.sale_order so
        JOIN public.member m ON m.id = so.member_id
        JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
        JOIN public.product p ON p.id = soi.product_id
        CROSS JOIN LATERAL (
            SELECT CASE
                       WHEN date_part('year', age(m.dob)) < 25 THEN 'Under 25'
                       WHEN date_part('year', age(m.dob)) < 35 THEN '25-34'
                       WHEN date_part('year', age(m.dob)) < 45 THEN '35-44'
                       ELSE '45 and above'
                   END AS age_group
        ) a
        WHERE (p_start_date IS NULL OR so.order_datetime >= p_start_date)
          AND (p_end_date IS NULL OR so.order_datetime < p_end_date + 1)
          AND (NULLIF(p_product_type, '') IS NULL OR p.product_type = p_product_type)
          AND (NULLIF(p_gender, '') IS NULL OR m.gender = p_gender)
          AND (NULLIF(p_status, '') IS NULL OR so.status = p_status)
          AND (NULLIF(p_age_group, '') IS NULL OR a.age_group = p_age_group)
          AND (NULLIF(p_country, '') IS NULL OR p.country = p_country)
    ),
    keyed AS (
        SELECT b.*,
               CASE v_group
                   WHEN 'product' THEN b.product_id::TEXT
                   WHEN 'product_type' THEN b.product_type
                   WHEN 'country' THEN b.country
                   WHEN 'member' THEN b.member_id::TEXT
                   WHEN 'gender' THEN b.gender
                   WHEN 'age_group' THEN b.age_group
                   WHEN 'month' THEN to_char(b.order_datetime, 'YYYY-MM')
                   WHEN 'status' THEN b.status
                   ELSE b.item_id::TEXT
               END AS group_key,
               CASE v_group
                   WHEN 'product' THEN b.product_name
                   WHEN 'product_type' THEN b.product_type
                   WHEN 'country' THEN b.country
                   WHEN 'member' THEN b.username
                   WHEN 'gender' THEN CASE b.gender WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' ELSE b.gender END
                   WHEN 'age_group' THEN b.age_group
                   WHEN 'month' THEN to_char(b.order_datetime, 'YYYY-MM')
                   WHEN 'status' THEN b.status
               END AS label
        FROM base b
    ),
    grouped AS (
        SELECT k.label,
               -- Detail columns are only filled where they have one value per row.
               CASE WHEN v_group = 'none' THEN min(k.order_id) END AS order_id,
               max(k.order_datetime) AS order_datetime,
               CASE WHEN v_group IN ('none', 'member') THEN min(k.username) END AS customer_name,
               CASE WHEN v_group IN ('none', 'member') THEN min(k.gender) END AS gender,
               CASE WHEN v_group IN ('none', 'member') THEN min(k.age_group) END AS age_group,
               CASE WHEN v_group IN ('none', 'product') THEN min(k.product_name) END AS product_name,
               CASE WHEN v_group IN ('none', 'product') THEN min(k.product_type) END AS product_type,
               CASE WHEN v_group IN ('none', 'product', 'country') THEN min(k.country) END AS country,
               CASE WHEN v_group = 'none' THEN min(k.status) END AS status,
               CASE WHEN v_group IN ('none', 'product') THEN min(k.unit_price) END AS unit_price,
               count(DISTINCT k.order_id) AS order_count,
               count(DISTINCT k.member_id) AS customer_count,
               COALESCE(sum(k.quantity) FILTER (WHERE v_group = 'none' OR k.status <> 'CANCELLED'), 0) AS units_sold,
               -- An ungrouped row shows its own line amount, whatever its status.
               COALESCE(sum(k.line_amount) FILTER (WHERE v_group = 'none' OR k.status <> 'CANCELLED'), 0) AS total_amount,
               round(
                   sum(k.line_amount) FILTER (WHERE k.status <> 'CANCELLED')
                   / NULLIF(count(DISTINCT k.order_id) FILTER (WHERE k.status <> 'CANCELLED'), 0),
                   2
               ) AS avg_order_value
        FROM keyed k
        GROUP BY k.group_key, k.label
    ),
    overall AS (
        SELECT count(DISTINCT b.order_id) AS orders,
               COALESCE(sum(b.line_amount) FILTER (WHERE b.status <> 'CANCELLED'), 0) AS revenue,
               count(DISTINCT b.member_id) AS customers,
               COALESCE(round(
                   sum(b.line_amount) FILTER (WHERE b.status <> 'CANCELLED')
                   / NULLIF(count(DISTINCT b.order_id) FILTER (WHERE b.status <> 'CANCELLED'), 0),
                   2
               ), 0) AS avg_value
        FROM base b
    )
    SELECT g.label, g.order_id, g.order_datetime, g.customer_name, g.gender, g.age_group,
           g.product_name, g.product_type, g.country, g.status, g.unit_price,
           g.order_count, g.customer_count, g.units_sold, g.total_amount, g.avg_order_value,
           o.orders, o.revenue, o.customers, o.avg_value
    FROM grouped g
    CROSS JOIN overall o
    WHERE p_min_total IS NULL OR g.total_amount >= p_min_total
    ORDER BY
        -- Numbers and text need separate CASE expressions. Unused ones are NULL.
        CASE WHEN v_dir = 'asc' THEN
            CASE v_sort
                WHEN 'total_amount' THEN g.total_amount
                WHEN 'order_count' THEN g.order_count
                WHEN 'units_sold' THEN g.units_sold
                WHEN 'avg_order_value' THEN g.avg_order_value
            END
        END ASC NULLS LAST,
        CASE WHEN v_dir = 'desc' THEN
            CASE v_sort
                WHEN 'total_amount' THEN g.total_amount
                WHEN 'order_count' THEN g.order_count
                WHEN 'units_sold' THEN g.units_sold
                WHEN 'avg_order_value' THEN g.avg_order_value
            END
        END DESC NULLS LAST,
        CASE WHEN v_dir = 'asc' THEN
            CASE v_sort
                WHEN 'customer_name' THEN g.customer_name
                WHEN 'status' THEN g.status
                WHEN 'group_label' THEN g.label
            END
        END ASC NULLS LAST,
        CASE WHEN v_dir = 'desc' THEN
            CASE v_sort
                WHEN 'customer_name' THEN g.customer_name
                WHEN 'status' THEN g.status
                WHEN 'group_label' THEN g.label
            END
        END DESC NULLS LAST,
        CASE WHEN v_sort = 'order_date' AND v_dir = 'asc' THEN g.order_datetime END ASC,
        g.order_datetime DESC,
        g.order_id DESC,
        g.label
    LIMIT p_limit;
END;
$$;
