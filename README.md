# ST0525 DBS CA1: HydroMax Shop

Node.js and PostgreSQL shop with product reviews, threaded comments and an admin sales dashboard.

## Prerequisites

- Node.js 18 or later
- PostgreSQL 14 or later, with pgAdmin

## Setup

1. Create a database, for example `ecommerce`.
2. In pgAdmin's Query Tool, run these files from the `ecommerce` folder **in this order**. The first one drops and recreates the tables, so existing data in them is lost.
   1. `CreateDbTable.sql`
   2. `functions_&_stored_procedures.sql`
   3. `SeedData.sql`
3. Create `ecommerce/.env`:

   ```
   PORT=3000
   DB_HOST=localhost
   DB_PORT=5432
   DB_USER=postgres
   DB_PASSWORD=your_password
   DB_NAME=ecommerce
   JWT_SECRET=any_long_random_text
   JWT_EXPIRES_IN=1d
   ```

4. Install and start:

   ```bash
   cd ecommerce
   npm install
   npm start
   ```

5. Open http://localhost:3000.

## Test accounts

All seeded accounts use the password `Password1!`.

| Username | Role |
|---|---|
| `admin` | Administrator |
| `johnsmith`, `janetaylor`, `mikewong` and 10 others | Customer |

`johnsmith` has written reviews, and `janetaylor` and `mikewong` have commented on them, so these three show the comment rules best.

## Pages

| Page | Purpose |
|---|---|
| `/product/retrieve` | Product list |
| `/product/retrieve?id=1` | One product with its reviews and comments |
| `/review/create` | Create a review |
| `/review/retrieve/all` | Your reviews |
| `/review/update`, `/review/delete` | Change or remove a review |
| `/admin/dashboard/salesOrderSummary` | Sales summary (administrator) |

## ERD

![ERD](docs/erd.png)

The diagram is drawn from [docs/erd.mmd](docs/erd.mmd) (Mermaid).

## Database routines

| Routine | Type |
|---|---|
| `create_review`, `update_review`, `delete_review` | Procedure |
| `get_reviews`, `get_product_reviews`, `get_reviewable_products` | Function |
| `get_products` (average rating and review count) | Function |
| `create_comment`, `delete_comment` | Procedure |
| `get_comments` | Function |
| `get_sale_order_summary` | Function |

Examples to run in pgAdmin:

```sql
CALL create_review(2, 3, 5, 'Great bottle');
SELECT * FROM get_reviews(2);
SELECT * FROM get_comments(p_review_id => 1);
SELECT * FROM get_sale_order_summary(p_group_by => 'product', p_sort_by => 'units_sold', p_limit => 5);
SELECT * FROM get_sale_order_summary(p_country => 'Japan', p_group_by => 'month');
```

## Tests

The `ecommerce/tests` folder has one pgAdmin script per feature. Run each one in the Query Tool on a freshly seeded database. Each script prints PASS or FAIL for every case, ends with a total, and rolls back, so the data is unchanged afterwards.

| Script | Cases |
|---|---|
| `review_tests.sql` | 43 |
| `comment_tests.sql` | 34 |
| `dashboard_tests.sql` | 25 |

## How a request works

Page script, then route (`verifyToken`, and `verifyAdmin` for the dashboard), then controller, then model, then the stored procedure or function. The member ID comes from the login token, not the request. All validation is in the database. `utils/handleError.js` maps its error codes to HTTP: `22023` to 400, `42501` to 403, `P0002` to 404 and `23505` to 409, and passes the message on to the page.

## Design rules and assumptions

- A review belongs to one purchased order line, so a member can review each completed purchase once.
- A review needs a completed order. The product page and review forms rely on the database to enforce this.
- Every member except the author may add a top-level comment. The author may only reply to other members' comments.
- Replies can be nested to any depth.
- Deleting a comment that has replies leaves a "deleted" placeholder, so other members' replies are kept.
- Deleting a review deletes all of its comments.
- Dashboard sales figures exclude cancelled orders. Age groups use the member's current age. Revenue uses the product's current unit price, because order lines do not store a price.
- The dashboard country filter means the country where the product is made. The member table has no country.
- The dashboard chart loads Chart.js from a CDN, so it needs an internet connection. The table works without it.
- The average rating on product cards is rounded to 1 decimal place. Comment counts leave out deleted placeholders.
