const { query } = require("../config/database");

const getSaleOrderSummary = async (filters) => {
  const result = await query(
    "SELECT * FROM public.get_sale_order_summary($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)",
    [
      filters.startDate, filters.endDate, filters.productType, filters.gender,
      filters.status, filters.ageGroup, filters.groupBy, filters.sortBy,
      filters.sortDir, filters.minTotal, filters.limit, filters.country,
    ]
  );
  return result.rows;
};

module.exports = { getSaleOrderSummary };
