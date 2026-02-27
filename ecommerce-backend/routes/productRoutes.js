const express = require("express");
const router = express.Router();
const Product = require("../models/Product");
const auth = require("../middleware/authMiddleware");
const admin = require("../middleware/adminMiddleware");


// CREATE PRODUCT (Admin Only)
router.post("/create", auth, admin, async (req, res) => {
  try {
    const { name, description, price, category, stock, image } = req.body;

    const product = new Product({
      name,
      description,
      price,
      category,
      stock,
      image
    });

    await product.save();
    res.json({ msg: "Product Created", product });

  } catch (err) {
    res.status(500).json({ msg: "Server Error" });
  }
});

// UPDATE PRODUCT (Admin Only)
router.put("/:id", auth, admin, async (req, res) => {
  try {
    const { name, description, price, category, stock, image } = req.body;

    const updated = await Product.findByIdAndUpdate(
      req.params.id,
      { name, description, price, category, stock, image },
      { new: true, runValidators: true }
    );

    if (!updated) return res.status(404).json({ msg: "Product Not Found" });
    res.json({ msg: "Product Updated", product: updated });
  } catch (err) {
    res.status(500).json({ msg: "Server Error" });
  }
});

// DELETE PRODUCT (Admin Only)
router.delete("/:id", auth, admin, async (req, res) => {
  try {
    const deleted = await Product.findByIdAndDelete(req.params.id);
    if (!deleted) return res.status(404).json({ msg: "Product Not Found" });
    res.json({ msg: "Product Deleted" });
  } catch (err) {
    res.status(500).json({ msg: "Server Error" });
  }
});


// GET ALL PRODUCTS
router.get("/", async (req, res) => {
  const products = await Product.find();
  res.json(products);
});


// GET SINGLE PRODUCT BY ID
router.get("/:id", async (req, res) => {
  try {
    const product = await Product.findById(req.params.id);
    if(!product) return res.status(404).json({ msg: "Product Not Found" });

    res.json(product);

  } catch {
    res.status(500).json({ msg: "Server Error" });
  }
});


module.exports = router;
