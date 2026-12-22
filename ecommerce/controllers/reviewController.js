const reviewModel = require("../models/reviewModel");
const handleError = require("../utils/handleError");
const value = require("../utils/value");

// The member ID always comes from the verified token, never from the request.
const createReview = async (req, res) => {
  const { productId, rating, reviewText } = req.body;
  try {
    const reviewId = await reviewModel.createReview(
      req.user.id, value(productId), value(rating), value(reviewText)
    );
    res.status(201).json({ success: true, message: `Review ${reviewId} created.`, reviewId });
  } catch (err) {
    handleError(res, err);
  }
};

const updateReview = async (req, res) => {
  const { reviewId, rating, reviewText } = req.body;
  try {
    await reviewModel.updateReview(req.user.id, value(reviewId), value(rating), value(reviewText));
    res.json({ success: true, message: "Review updated." });
  } catch (err) {
    handleError(res, err);
  }
};

const deleteReview = async (req, res) => {
  try {
    await reviewModel.deleteReview(req.user.id, value(req.body.reviewId));
    res.json({ success: true, message: "Review and its comments deleted." });
  } catch (err) {
    handleError(res, err);
  }
};

const getReviews = async (req, res) => {
  try {
    const reviews = await reviewModel.getReviews(req.user.id);
    res.json({ success: true, reviews });
  } catch (err) {
    handleError(res, err);
  }
};

// Products the member has bought and not yet reviewed, for the create form.
const getReviewableProducts = async (req, res) => {
  try {
    const products = await reviewModel.getReviewableProducts(req.user.id);
    res.json({ success: true, products });
  } catch (err) {
    handleError(res, err);
  }
};

module.exports = { createReview, updateReview, deleteReview, getReviews, getReviewableProducts };
