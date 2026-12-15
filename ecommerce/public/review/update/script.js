document.addEventListener("DOMContentLoaded", async () => {
  if (!requireLogin()) return;
  const idInput = document.getElementById("reviewId");
  idInput.value = new URLSearchParams(location.search).get("reviewId") || "";

  document.getElementById("reviewForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const data = await api("/api/review/update", "PUT", {
        reviewId: idInput.value,
        rating: document.getElementById("rating").value,
        reviewText: document.getElementById("reviewText").value,
      });
      showText(data.message, "success");
    } catch (err) {
      showText(err.message, "error");
    }
  });

  // Pre-fill the form with the current review.
  if (!idInput.value) return;
  try {
    const { reviews } = await api("/api/review/retrieve/all");
    const review = reviews.find((r) => String(r.reviewId) === idInput.value);
    if (review) {
      document.getElementById("rating").value = review.rating;
      document.getElementById("reviewText").value = review.reviewText;
    }
  } catch (err) {
    showText(err.message, "error");
  }
});
