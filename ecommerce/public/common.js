// Helpers shared by the pages.

// Escape text from the database before putting it into HTML.
function escapeHtml(text) {
  return String(text ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]
  );
}

// Calls the API with the login token. Throws with the server's message on failure.
async function api(url, method = "GET", body) {
  const res = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${localStorage.getItem("token")}`,
      "Content-Type": "application/json",
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  // 401 and "invalid token" mean the session is over.
  if (res.status === 401 || data.message === "Invalid or expired token.") logout();
  if (!res.ok || !data.success) throw new Error(data.message || "Request failed.");
  return data;
}

function showText(text, type) {
  const el = document.getElementById("message");
  el.textContent = text;
  el.className = `message ${type}`;
  el.scrollIntoView({ block: "nearest" });
}

function stars(rating) {
  return "⭐".repeat(Number(rating));
}

function formatDateTime(value) {
  return new Date(value).toLocaleString("en-SG");
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

// Redirects to login if needed and fills in the navbar name.
function requireLogin() {
  if (!localStorage.getItem("token")) {
    window.location.href = "/auth/login";
    return false;
  }
  const el = document.getElementById("navUsername");
  if (el) el.textContent = localStorage.getItem("username") || "User";
  return true;
}
