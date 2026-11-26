const { query } = require("../config/database");

const createComment = async (memberId, reviewId, commentText, parentCommentId) => {
  const result = await query("CALL public.create_comment($1, $2, $3, $4, NULL)", [
    memberId, reviewId, commentText, parentCommentId,
  ]);
  return result.rows[0].pCommentId;
};

const getComments = async (reviewId, productId) => {
  const result = await query("SELECT * FROM public.get_comments($1, $2)", [reviewId, productId]);
  return result.rows;
};

const deleteComment = (memberId, commentId) =>
  query("CALL public.delete_comment($1, $2)", [memberId, commentId]);

module.exports = { createComment, getComments, deleteComment };
