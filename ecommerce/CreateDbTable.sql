-- ============================================
-- CREATE DATABASE (run separately in psql)
-- ============================================
-- CREATE DATABASE ecommerce;

-- ============================================
-- DROP EXISTING TABLES (for clean setup)
-- ============================================

DROP TABLE IF EXISTS public.comment CASCADE;
DROP TABLE IF EXISTS public.review CASCADE;
DROP TABLE IF EXISTS public.sale_order_item CASCADE;
DROP TABLE IF EXISTS public.sale_order CASCADE;
DROP TABLE IF EXISTS public.member CASCADE;
DROP TABLE IF EXISTS public.member_role CASCADE;
DROP TABLE IF EXISTS public.product CASCADE;

-- ============================================
-- CREATE TABLES (Pre-existing schema)
-- ============================================

CREATE TABLE public.member_role (
    id SERIAL PRIMARY KEY,
    name CHARACTER VARYING(25)
);

CREATE TABLE public.member (
    id SERIAL PRIMARY KEY,
    username CHARACTER VARYING(50) NOT NULL UNIQUE,
    email CHARACTER VARYING(50) NOT NULL UNIQUE,
    dob DATE NOT NULL,
    password CHARACTER VARYING(255) NOT NULL,
    role INTEGER NOT NULL,
    gender CHARACTER(1) NOT NULL,
    CONSTRAINT fk_member_role_id FOREIGN KEY (role) REFERENCES public.member_role(id)
);

CREATE TABLE public.product (
    id SERIAL PRIMARY KEY,
    name CHARACTER VARYING(255),
    description TEXT,
    unit_price NUMERIC NOT NULL,
    stock_quantity NUMERIC DEFAULT 0 NOT NULL,
    country CHARACTER VARYING(100),
    product_type CHARACTER VARYING(50),
    image_url CHARACTER VARYING(255) DEFAULT '/images/product.png',
    manufactured_on TIMESTAMP WITHOUT TIME ZONE
);

CREATE TABLE public.sale_order (
    id SERIAL PRIMARY KEY,
    member_id INTEGER,
    order_datetime TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    status CHARACTER VARYING(10),
    CONSTRAINT fk_sale_order_member FOREIGN KEY (member_id) REFERENCES public.member(id)
);

CREATE TABLE public.sale_order_item (
    id SERIAL PRIMARY KEY,
    sale_order_id INTEGER NOT NULL,
    product_id INTEGER NOT NULL,
    quantity NUMERIC NOT NULL,
    CONSTRAINT fk_sale_order_item_sale_order FOREIGN KEY (sale_order_id) REFERENCES public.sale_order(id),
    CONSTRAINT fk_sale_order_item_product FOREIGN KEY (product_id) REFERENCES public.product(id)
);

-- ============================================
-- CREATE TABLES (Review and Comment features)
-- ============================================

-- A review belongs to one purchased order line. The reviewer and the product
-- are derived through sale_order_item and sale_order, so they are not stored
-- again here (3NF).
CREATE TABLE public.review (
    id SERIAL PRIMARY KEY,
    sale_order_item_id INTEGER NOT NULL,
    rating SMALLINT NOT NULL,
    review_text VARCHAR(1000) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_review_sale_order_item UNIQUE (sale_order_item_id),
    CONSTRAINT fk_review_sale_order_item FOREIGN KEY (sale_order_item_id) REFERENCES public.sale_order_item(id),
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT chk_review_text CHECK (btrim(review_text) <> '')
);

-- parent_comment_id is NULL for a top-level comment. The composite foreign key
-- guarantees that a reply belongs to the same review as its parent.
CREATE TABLE public.comment (
    id SERIAL PRIMARY KEY,
    review_id INTEGER NOT NULL,
    member_id INTEGER NOT NULL,
    parent_comment_id INTEGER,
    comment_text VARCHAR(500),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_comment_id_review UNIQUE (id, review_id),
    CONSTRAINT fk_comment_review FOREIGN KEY (review_id) REFERENCES public.review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id) REFERENCES public.member(id),
    CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id, review_id) REFERENCES public.comment(id, review_id),
    CONSTRAINT chk_comment_not_own_parent CHECK (parent_comment_id <> id),
    CONSTRAINT chk_comment_text CHECK (
        (is_deleted AND comment_text IS NULL)
        OR (NOT is_deleted AND comment_text IS NOT NULL AND btrim(comment_text) <> '')
    )
);

-- ============================================
-- INDEXES on foreign key columns used in joins
-- ============================================
CREATE INDEX idx_comment_review ON public.comment (review_id);
CREATE INDEX idx_comment_parent ON public.comment (parent_comment_id);
CREATE INDEX idx_comment_member ON public.comment (member_id);
CREATE INDEX idx_sale_order_member ON public.sale_order (member_id);
CREATE INDEX idx_sale_order_item_order ON public.sale_order_item (sale_order_id);
CREATE INDEX idx_sale_order_item_product ON public.sale_order_item (product_id);
