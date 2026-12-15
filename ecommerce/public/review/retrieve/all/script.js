document.addEventListener("DOMContentLoaded", async () => {
  if (!requireLogin()) return;
  const list = document.getElementById("reviewList");
  try {
    const { reviews } = await api("/api/review/retrieve/all");
    if (reviews.length === 0) {
      list.innerHTML = '<div class="review-panel">You have not written any reviews yet.</div>';
      return;
    }
    list.innerHTML = reviews.map((r) => `
      <div class="review-panel">
        <h3>Review ID: ${r.reviewId}</h3>
        <p>Product Name: ${escapeHtml(r.productName)}</p>
        <p>Rating: ${stars(r.rating)}</p>
        <p>Review Text: ${escapeHtml(r.reviewText)}</p>
        <p>Last Updated: ${formatDateTime(r.updatedAt)}</p>
        <a class="button" href="/review/update?reviewId=${r.reviewId}">Update</a>
        <a class="button danger" href="/review/delete?reviewId=${r.reviewId}">Delete</a>
      </div>`).join("");
  } catch (err) {
    showText(err.message, "error");
  }
});
