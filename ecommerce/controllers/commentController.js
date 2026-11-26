const commentModel = require("../models/commentModel");
const handleError = require("../utils/handleError");
const value = require("../utils/value");

const createComment = async (req, res) => {
  const { reviewId, commentText, parentCommentId } = req.body;
  try {
    const commentId = await commentModel.createComment(
      req.user.id, value(reviewId), value(commentText), value(parentCommentId)
    );
    res.status(201).json({ success: true, message: "Comment added.", commentId });
  } catch (err) {
    handleError(res, err);
  }
};

const getComments = async (req, res) => {
  try {
    const comments = await commentModel.getComments(
      value(req.query.reviewId), value(req.query.productId)
    );
    res.json({ success: true, comments });
  } catch (err) {
    handleError(res, err);
  }
};

const deleteComment = async (req, res) => {
  try {
    await commentModel.deleteComment(req.user.id, value(req.body.commentId));
    res.json({ success: true, message: "Comment deleted." });
  } catch (err) {
    handleError(res, err);
  }
};

module.exports = { createComment, getComments, deleteComment };
