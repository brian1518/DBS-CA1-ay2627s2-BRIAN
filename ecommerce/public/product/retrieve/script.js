let allProducts = [];
const productId = new URLSearchParams(location.search).get("id");

document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;
  if (productId) {
    document.getElementById("listView").classList.add("hidden");
    document.getElementById("singleView").classList.remove("hidden");
    document.getElementById("reviewList").addEventListener("click", onReviewClick);
    loadSingleProduct();
  } else {
    loadProducts();
  }
});

async function loadSingleProduct() {
  try {
    const { product: p } = await api(`/api/product/retrieve/${encodeURIComponent(productId)}`);
    document.getElementById("productDetail").innerHTML = `
      <div class="detail-card">
        <h2>${escapeHtml(p.name)}</h2>
        <p class="product-rating">${ratingSummary(p)}</p>
        <p>${escapeHtml(p.description)}</p>
        <p><strong>S$${parseFloat(p.unitPrice).toFixed(2)}</strong> · ${escapeHtml(p.productType)} · Made in ${escapeHtml(p.country)}</p>
        <p>Manufactured on ${p.manufacturedOn ? formatDateTime(p.manufacturedOn) : "N/A"}</p>
        <a class="btn-small" href="/review/create?productId=${p.id}">Write a Review</a>
      </div>`;
    await loadReviews();
  } catch (err) {
    showReviewMessage(err.message, "error");
  }
}

// Reloads the reviews and every comment of this product.
async function loadReviews() {
  const id = encodeURIComponent(productId);
  const [{ reviews }, { comments }] = await Promise.all([
    api(`/api/product/retrieve/${id}`),
    api(`/api/comment/retrieve?productId=${id}`),
  ]);
  const myId = Number(localStorage.getItem("memberId"));
  const list = document.getElementById("reviewList");

  if (reviews.length === 0) {
    list.innerHTML = '<div class="detail-card">No reviews yet.</div>';
    return;
  }

  list.innerHTML = reviews.map((r) => `
    <div class="detail-card" data-review="${r.reviewId}">
      <h3>Member Username: ${escapeHtml(r.memberUsername)}</h3>
      <p>Rating: ${stars(r.rating)}</p>
      <p class="user-text">Review Text: ${escapeHtml(r.reviewText)}</p>
      <p>Last Updated: ${formatDateTime(r.updatedAt)}</p>
      <p class="comment-count">💬 ${r.commentCount} comment${Number(r.commentCount) !== 1 ? "s" : ""}</p>
      <div class="comments">
        ${comments
          .filter((c) => c.reviewId === r.reviewId)
          .map((c) => commentHtml(c, r.memberId, myId))
          .join("") || "<p>No comments yet.</p>"}
        ${r.memberId === myId ? "" : commentForm("Add a comment")}
      </div>
    </div>`).join("");
}

// Comments arrive in tree order, so indenting by depth shows the hierarchy.
function commentHtml(c, authorId, myId) {
  const indent = Math.min(c.depth, 8) * 24;
  if (c.isDeleted) {
    return `<div class="comment" style="margin-left:${indent}px"><em>This comment was deleted.</em></div>`;
  }
  // The buttons mirror the rules; the database is what enforces them.
  const canReply = !(myId === authorId && c.memberId === myId);
  return `
    <div class="comment" style="margin-left:${indent}px" data-comment="${c.commentId}">
      <strong>${escapeHtml(c.memberUsername)}</strong>
      ${c.memberId === authorId ? '<span class="author-badge">Author</span>' : ""}
      <small>${formatDateTime(c.createdAt)}</small>
      <p class="user-text">${escapeHtml(c.commentText)}</p>
      ${canReply ? '<button class="link-button" data-action="reply">Reply</button>' : ""}
      ${c.memberId === myId ? '<button class="link-button" data-action="delete">Delete</button>' : ""}
    </div>`;
}

function commentForm(placeholder) {
  return `
    <div class="comment-form">
      <textarea rows="2" placeholder="${placeholder}"></textarea>
      <button class="btn-small" data-action="post">Post</button>
    </div>`;
}

function onReviewClick(e) {
  const action = e.target.dataset.action;
  if (!action) return;
  const reviewId = e.target.closest("[data-review]").dataset.review;
  const comment = e.target.closest("[data-comment]");

  if (action === "reply" && !comment.querySelector(".comment-form")) {
    comment.insertAdjacentHTML("beforeend", commentForm("Write a reply"));
  } else if (action === "delete") {
    deleteComment(comment.dataset.comment);
  } else if (action === "post") {
    const text = e.target.closest(".comment-form").querySelector("textarea").value;
    createComment(reviewId, text, comment ? comment.dataset.comment : null);
  }
}

async function createComment(reviewId, commentText, parentCommentId) {
  try {
    const data = await api("/api/comment/create", "POST", { reviewId, commentText, parentCommentId });
    await loadReviews();
    showReviewMessage(data.message, "success");
  } catch (err) {
    showReviewMessage(err.message, "error");
  }
}

async function deleteComment(commentId) {
  if (!confirm("Delete this comment?")) return;
  try {
    const data = await api("/api/comment/delete", "DELETE", { commentId });
    await loadReviews();
    showReviewMessage(data.message, "success");
  } catch (err) {
    showReviewMessage(err.message, "error");
  }
}

function showReviewMessage(text, type) {
  const el = document.getElementById("reviewMessage");
  el.textContent = text;
  el.className = `message toast ${type}`;
  clearTimeout(el.timer);
  el.timer = setTimeout(() => el.classList.add("hidden"), 5000);
}

async function loadProducts() {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (data.success) {
      allProducts = data.products;
      renderProducts(allProducts);
    } else {
      showError(data.message);
    }
  } catch (err) {
    showError("Failed to load products. Please try again.");
  }
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const countEl = document.getElementById("productCount");

  countEl.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;

  if (products.length === 0) {
    grid.innerHTML = `
      <div class="no-results">
        <div class="no-results-icon">🔍</div>
        <h3>No products found</h3>
        <p>Try adjusting your search or filter.</p>
      </div>`;
    return;
  }

  grid.innerHTML = products.map((p) => {
    const stockClass = p.stockQuantity === 0 ? "out" : p.stockQuantity < 20 ? "low" : "";
    const stockLabel = p.stockQuantity === 0 ? "Out of Stock" : `${p.stockQuantity} in stock`;
    return `
      <div class="product-card">
        <div class="product-image-wrapper">
          <div class="product-image-placeholder">🍶</div>
          <span class="product-type-badge">${escapeHtml(p.productType || "Bottle")}</span>
        </div>
        <div class="product-body">
          <div class="product-name">${escapeHtml(p.name)}</div>
          <div class="product-rating">${ratingSummary(p)}</div>
          <div class="product-description">${escapeHtml(p.description || "No description available.")}</div>
          <div class="product-country">🌏 Made in ${escapeHtml(p.country || "N/A")}</div>
          <div class="product-meta">
            <span class="product-price">S$${parseFloat(p.unitPrice).toFixed(2)}</span>
            <span class="product-stock ${stockClass}">${stockLabel}</span>
          </div>
          <a class="btn-review" href="/product/retrieve?id=${p.id}">💬 View Reviews</a>
          <a class="btn-review" href="/review/create?productId=${p.id}">✍️ Write a Review</a>
        </div>
      </div>`;
  }).join("");
}

// Average rating and review count come from get_products.
function ratingSummary(p) {
  const count = Number(p.reviewCount);
  if (count === 0) return "No reviews yet";
  return `⭐ ${Number(p.avgRating).toFixed(1)} / 5 · ${count} review${count !== 1 ? "s" : ""}`;
}

function filterProducts() {
  const search = document.getElementById("searchInput").value.toLowerCase();
  const category = document.getElementById("categoryFilter").value;
  const sort = document.getElementById("sortFilter").value;

  let filtered = allProducts.filter((p) => {
    const matchSearch =
      p.name.toLowerCase().includes(search) ||
      (p.description && p.description.toLowerCase().includes(search));
    const matchCategory = !category || p.productType === category;
    return matchSearch && matchCategory;
  });

  if (sort === "price-asc") filtered.sort((a, b) => a.unitPrice - b.unitPrice);
  else if (sort === "price-desc") filtered.sort((a, b) => b.unitPrice - a.unitPrice);
  else if (sort === "name-asc") filtered.sort((a, b) => a.name.localeCompare(b.name));
  // Products without reviews go last.
  else if (sort === "rating-desc") filtered.sort((a, b) => (b.avgRating ?? 0) - (a.avgRating ?? 0));

  renderProducts(filtered);
}

function showError(msg) {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = "message error";
}