const { query } = require("../config/database");

const getAllProducts = async () => {
  const result = await query("SELECT * FROM public.product ORDER BY id");
  return result.rows;
};

const getProductById = async (id) => {
  const result = await query("SELECT * FROM public.product WHERE id = $1", [id]);
  return result.rows[0];
};

const getProductWithReviews = async (id) => {
  const product = await getProductById(id);
  if (!product) return { product };
  const reviews = await query("SELECT * FROM public.get_product_reviews($1)", [id]);
  return { product, reviews: reviews.rows };
};

module.exports = { getAllProducts, getProductById, getProductWithReviews };