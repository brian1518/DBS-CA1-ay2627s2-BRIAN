document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;
  const idInput = document.getElementById("reviewId");
  idInput.value = new URLSearchParams(location.search).get("reviewId") || "";

  document.getElementById("reviewForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    if (!confirm("Delete this review and all of its comments?")) return;
    try {
      const data = await api("/api/review/delete", "DELETE", { reviewId: idInput.value });
      showText(data.message, "success");
      e.target.reset();
    } catch (err) {
      showText(err.message, "error");
    }
  });
});
