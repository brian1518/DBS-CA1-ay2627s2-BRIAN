document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;

  // Set when the member clicks "Write a Review" on a product.
  const wantedId = new URLSearchParams(location.search).get("productId");
  const select = document.getElementById("productId");

  // Fills the dropdown with products the member bought and has not reviewed yet.
  async function loadProducts(selectedId) {
    try {
      const { products } = await api("/api/review/reviewable");
      if (products.length === 0) {
        select.innerHTML = '<option value="">No purchases left to review</option>';
        return products;
      }
      select.innerHTML = '<option value="">Select a product</option>' + products.map((p) => `
        <option value="${p.productId}">
          ${escapeHtml(p.productName)}${p.unreviewedPurchases > 1 ? ` (${p.unreviewedPurchases} purchases to review)` : ""}
        </option>`).join("");
      if (selectedId) select.value = selectedId;
      // An ID that is not in the list leaves nothing selected, so show the prompt instead.
      if (select.selectedIndex === -1) select.selectedIndex = 0;
      return products;
    } catch (err) {
      select.innerHTML = '<option value="">Could not load products</option>';
      showText(err.message, "error");
      return [];
    }
  }

  loadProducts(wantedId).then((products) => {
    if (!wantedId) return;
    const match = products.find((p) => String(p.productId) === wantedId);
    if (match) {
      document.getElementById("heading").textContent = `Create Review for ${match.productName}`;
    } else {
      showText("You have no completed purchase of this product left to review.", "error");
    }
  });

  document.getElementById("reviewForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const data = await api("/api/review/create", "POST", {
        productId: select.value,
        rating: document.getElementById("rating").value,
        reviewText: document.getElementById("reviewText").value,
      });
      e.target.reset();
      document.getElementById("heading").textContent = "Create Review";
      await loadProducts();
      showText(data.message, "success");
    } catch (err) {
      showText(err.message, "error");
    }
  });
});
