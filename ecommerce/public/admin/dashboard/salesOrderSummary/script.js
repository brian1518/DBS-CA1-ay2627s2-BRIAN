// All filtering, sorting, grouping and totals come from get_sale_order_summary.
// This script only reads the form and displays the result.
const FILTER_IDS = {
  startDate: "startDate",
  endDate: "endDate",
  productType: "productCategory",
  gender: "genderFilter",
  status: "statusFilter",
  ageGroup: "ageGroup",
  country: "countryFilter",
  groupBy: "groupBy",
  sortBy: "sortBy",
  sortDir: "sortDir",
  minTotal: "minTotal",
  limit: "limit",
};

const money = (v) => (v === null ? "–" : `S$${Number(v).toFixed(2)}`);
const date = (v) =>
  new Date(v).toLocaleDateString("en-SG", { day: "2-digit", month: "short", year: "numeric" });
const gender = (v) => ({ M: "Male", F: "Female" })[v] || "–";

// Column = [heading, function that returns the cell text]
const DETAIL_COLUMNS = [
  ["Order ID", (r) => r.orderId],
  ["Order Date", (r) => date(r.orderDatetime)],
  ["Customer Name", (r) => r.customerName],
  ["Gender", (r) => gender(r.gender)],
  ["Age Group", (r) => r.ageGroup],
  ["Product Name", (r) => r.productName],
  ["Category", (r) => r.productType],
  ["Country", (r) => r.country],
  ["Qty", (r) => r.unitsSold],
  ["Unit Price", (r) => money(r.unitPrice)],
  ["Total Amount", (r) => money(r.totalAmount)],
  ["Status", (r) => r.status],
];

const groupedColumns = (heading) => [
  [heading, (r) => r.groupLabel],
  ["Orders", (r) => r.orderCount],
  ["Customers", (r) => r.customerCount],
  ["Units Sold", (r) => r.unitsSold],
  ["Total Sales", (r) => money(r.totalAmount)],
  ["Avg Order Value", (r) => money(r.avgOrderValue)],
  ["Latest Order", (r) => date(r.orderDatetime)],
];

let currentRows = [];
let currentColumns = DETAIL_COLUMNS;

document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;
  if (Number(localStorage.getItem("role")) !== 1) {
    window.location.href = "/auth/login";
    return;
  }
  loadCountries();
  loadSummary();
});

// Fills the country dropdown from the countries the products are made in.
async function loadCountries() {
  try {
    const { products } = await api("/api/product/retrieve/all");
    const countries = [...new Set(products.map((p) => p.country).filter(Boolean))].sort();
    document.getElementById("countryFilter").insertAdjacentHTML("beforeend",
      countries.map((c) => `<option value="${escapeHtml(c)}">${escapeHtml(c)}</option>`).join(""));
  } catch (err) {
    showText(err.message, "error");
  }
}

async function loadSummary() {
  const params = new URLSearchParams();
  for (const [name, id] of Object.entries(FILTER_IDS)) {
    const value = document.getElementById(id).value;
    if (value) params.append(name, value);
  }

  try {
    const { data } = await api(`/api/admin/dashboard/salesOrderSummary?${params}`);
    document.getElementById("message").className = "message hidden";
    const groupSelect = document.getElementById("groupBy");
    currentColumns = groupSelect.value === "none"
      ? DETAIL_COLUMNS
      : groupedColumns(groupSelect.selectedOptions[0].text);
    currentRows = data;
    renderTable(data);
    updateStatCards(data);
  } catch (err) {
    clearTable();
    showText(err.message, "error");
  }
}

function renderTable(rows) {
  document.getElementById("summaryTableHead").innerHTML =
    `<tr>${currentColumns.map(([heading]) => `<th>${escapeHtml(heading)}</th>`).join("")}</tr>`;
  document.getElementById("resultCount").textContent =
    `${rows.length} record${rows.length !== 1 ? "s" : ""} found`;

  document.getElementById("summaryTableBody").innerHTML = rows.length
    ? rows.map((row) =>
        `<tr>${currentColumns.map(([, cell]) => `<td>${escapeHtml(cell(row) ?? "–")}</td>`).join("")}</tr>`
      ).join("")
    : `<tr><td colspan="${currentColumns.length}" class="table-placeholder">No records match your filters.</td></tr>`;
}

function updateStatCards(rows) {
  // Every row carries the same overall totals.
  const totals = rows[0] || {
    overallOrders: 0, overallRevenue: 0, overallCustomers: 0, overallAvgOrderValue: 0,
  };
  document.getElementById("statTotalOrders").textContent = totals.overallOrders;
  document.getElementById("statTotalRevenue").textContent = money(totals.overallRevenue);
  document.getElementById("statTotalCustomers").textContent = totals.overallCustomers;
  document.getElementById("statAvgOrder").textContent = money(totals.overallAvgOrderValue);
}

function clearTable() {
  currentRows = [];
  document.getElementById("resultCount").textContent = "No data loaded";
  document.getElementById("summaryTableHead").innerHTML = "";
  document.getElementById("summaryTableBody").innerHTML =
    '<tr><td class="table-placeholder">Use the filters above and click Search to load data.</td></tr>';
  ["statTotalOrders", "statTotalRevenue", "statTotalCustomers", "statAvgOrder"]
    .forEach((id) => { document.getElementById(id).textContent = "–"; });
}

function resetFilters() {
  for (const id of Object.values(FILTER_IDS)) {
    const el = document.getElementById(id);
    // Selects go back to their first option, inputs become empty.
    if (el.tagName === "SELECT") el.selectedIndex = 0;
    else el.value = "";
  }
  document.getElementById("message").className = "message hidden";
  loadSummary();
}

function exportCSV() {
  if (currentRows.length === 0) {
    showText("No data to export. Please search first.", "error");
    return;
  }
  const quote = (v) => {
    let text = String(v ?? "");
    // Stop spreadsheet programs treating user text as a formula.
    if (/^[=+\-@]/.test(text)) text = `'${text}`;
    return `"${text.replace(/"/g, '""')}"`;
  };
  const lines = [
    currentColumns.map(([heading]) => quote(heading)),
    ...currentRows.map((row) => currentColumns.map(([, cell]) => quote(cell(row)))),
  ];
  const blob = new Blob([lines.map((l) => l.join(",")).join("\r\n")], { type: "text/csv" });
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = "sales_order_summary.csv";
  link.click();
  URL.revokeObjectURL(link.href);
}
