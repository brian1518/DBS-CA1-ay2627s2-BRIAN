document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;
  const idInput = document.getElementById("reviewId");
  const details = document.getElementById("reviewDetails");
  let myReviews = [];
  let shown = null;

  // Shows the review the member is about to delete, so they can check it first.
  function showDetails() {
    shown = myReviews.find((r) => String(r.reviewId) === idInput.value.trim()) || null;
    if (!idInput.value.trim()) {
      details.className = "review-details hidden";
    } else if (!shown) {
      details.className = "review-details";
      details.innerHTML = "<p>This is not one of your reviews.</p>";
    } else {
      details.className = "review-details";
      details.innerHTML = `
        <h3>${escapeHtml(shown.productName)}</h3>
        <p>Rating: ${stars(shown.rating)}</p>
        <p>${escapeHtml(shown.reviewText)}</p>
        <p><small>Last updated ${formatDateTime(shown.updatedAt)}</small></p>`;
    }
  }

  async function loadMyReviews() {
    try {
      ({ reviews: myReviews } = await api("/api/review/retrieve/all"));
    } catch (err) {
      showText(err.message, "error");
    }
    showDetails();
  }

  idInput.value = new URLSearchParams(location.search).get("reviewId") || "";
  idInput.addEventListener("input", showDetails);
  loadMyReviews();

  document.getElementById("reviewForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const what = shown ? `your review of ${shown.productName}` : "this review";
    if (!confirm(`Delete ${what} and all of its comments?`)) return;
    try {
      const data = await api("/api/review/delete", "DELETE", { reviewId: idInput.value });
      e.target.reset();
      await loadMyReviews();
      showText(data.message, "success");
    } catch (err) {
      showText(err.message, "error");
    }
  });
});
