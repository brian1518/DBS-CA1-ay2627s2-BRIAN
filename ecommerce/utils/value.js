// Missing and empty values are sent as NULL so the database can validate them.
const value = (v) => (v === undefined || v === "" ? null : v);

module.exports = value;
