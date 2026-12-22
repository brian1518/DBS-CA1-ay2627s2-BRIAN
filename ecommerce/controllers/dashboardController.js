const dashboardModel = require("../models/dashboardModel");
const handleError = require("../utils/handleError");
const value = require("../utils/value");

const FILTERS = [
  "startDate", "endDate", "productType", "gender", "status", "ageGroup",
  "groupBy", "sortBy", "sortDir", "minTotal", "limit", "country",
];

// All filtering, sorting, grouping and validation happens in the database.
const getSaleOrderSummary = async (req, res) => {
  const filters = Object.fromEntries(FILTERS.map((key) => [key, value(req.query[key])]));
  try {
    const data = await dashboardModel.getSaleOrderSummary(filters);
    res.json({ success: true, data });
  } catch (err) {
    handleError(res, err);
  }
};

module.exports = { getSaleOrderSummary };
