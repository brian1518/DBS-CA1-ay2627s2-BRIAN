const productModel = require("../models/productModel");
const handleError = require("../utils/handleError");

const getAllProducts = async (req, res) => {
  try {
    const products = await productModel.getAllProducts();
    res.json({ success: true, products });
  } catch (err) {
    handleError(res, err);
  }
};

const getProductById = async (req, res) => {
  try {
    const { id } = req.params;
    const data = await productModel.getProductWithReviews(id);
    res.json({ success: true, ...data });
  } catch (err) {
    handleError(res, err);
  }
};

module.exports = { getAllProducts, getProductById };