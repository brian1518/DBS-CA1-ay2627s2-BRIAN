const { query } = require("../config/database");

// get_products adds each product's average rating and review count.
const getAllProducts = async () => {
  const result = await query("SELECT * FROM public.get_products()");
  return result.rows;
};

// Raises "Product not found." (P0002) for an unknown ID.
const getProductById = async (id) => {
  const result = await query("SELECT * FROM public.get_products($1)", [id]);
  return result.rows[0];
};

const getProductWithReviews = async (id) => {
  const product = await getProductById(id);
  const reviews = await query("SELECT * FROM public.get_product_reviews($1)", [id]);
  return { product, reviews: reviews.rows };
};

module.exports = { getAllProducts, getProductById, getProductWithReviews };
