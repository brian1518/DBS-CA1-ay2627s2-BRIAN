document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;

  // Filled in when the member clicks "Write a Review" on a product.
  const params = new URLSearchParams(location.search);
  const productId = params.get("productId");
  if (productId) {
    document.getElementById("productId").value = productId;
    api(`/api/product/retrieve/${encodeURIComponent(productId)}`)
      .then(({ product }) => {
        document.getElementById("heading").textContent = `Create Review for ${product.name}`;
      })
      .catch((err) => showText(err.message, "error"));
  }

  document.getElementById("reviewForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const data = await api("/api/review/create", "POST", {
        productId: document.getElementById("productId").value,
        rating: document.getElementById("rating").value,
        reviewText: document.getElementById("reviewText").value,
      });
      showText(data.message, "success");
      e.target.reset();
    } catch (err) {
      showText(err.message, "error");
    }
  });
});
