const { query } = require("../config/database");

const createReview = async (memberId, productId, rating, reviewText) => {
  const result = await query("CALL public.create_review($1, $2, $3, $4, NULL)", [
    memberId, productId, rating, reviewText,
  ]);
  return result.rows[0].pReviewId;
};

const updateReview = (memberId, reviewId, rating, reviewText) =>
  query("CALL public.update_review($1, $2, $3, $4)", [memberId, reviewId, rating, reviewText]);

const deleteReview = (memberId, reviewId) =>
  query("CALL public.delete_review($1, $2)", [memberId, reviewId]);

const getReviews = async (memberId) => {
  const result = await query("SELECT * FROM public.get_reviews($1)", [memberId]);
  return result.rows;
};

const getReviewableProducts = async (memberId) => {
  const result = await query("SELECT * FROM public.get_reviewable_products($1)", [memberId]);
  return result.rows;
};

module.exports = { createReview, updateReview, deleteReview, getReviews, getReviewableProducts };
