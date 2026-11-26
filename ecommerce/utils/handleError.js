// Validation lives in the database. This only maps its error codes to HTTP.
const STATUS_BY_CODE = {
  "22023": 400, // invalid input
  "42501": 403, // not allowed
  P0002: 404, // not found
  "23505": 409, // duplicate
};

// Errors PostgreSQL raises while converting parameters, before our code runs.
const FORMAT_CODES = ["22P02", "22003", "22007", "22008"];

const handleError = (res, err) => {
  // Only errors raised by RAISE EXCEPTION carry messages written for users.
  const raisedByUs = err.routine === "exec_stmt_raise";
  if (raisedByUs && STATUS_BY_CODE[err.code]) {
    return res.status(STATUS_BY_CODE[err.code]).json({ success: false, message: err.message });
  }
  if (FORMAT_CODES.includes(err.code)) {
    return res.status(400).json({ success: false, message: "Invalid number or date format." });
  }
  console.error(err);
  return res.status(500).json({ success: false, message: "Server error." });
};

module.exports = handleError;
