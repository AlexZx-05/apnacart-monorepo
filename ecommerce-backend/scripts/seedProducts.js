require("dotenv").config();
const mongoose = require("mongoose");
const Product = require("../models/Product");

const seedProducts = [
  {
    name: "Fresh Milk 1L",
    description: "Full cream milk, farm fresh.",
    price: 62,
    category: "Dairy",
    stock: 120,
    image: "",
  },
  {
    name: "Brown Bread",
    description: "Whole wheat sliced bread.",
    price: 45,
    category: "Bakery",
    stock: 80,
    image: "",
  },
  {
    name: "Basmati Rice 5kg",
    description: "Premium long grain basmati rice.",
    price: 520,
    category: "Groceries",
    stock: 45,
    image: "",
  },
  {
    name: "Eggs (12 pcs)",
    description: "Protein-rich farm eggs.",
    price: 96,
    category: "Dairy",
    stock: 200,
    image: "",
  },
  {
    name: "Banana (1 dozen)",
    description: "Naturally sweet, fresh bananas.",
    price: 70,
    category: "Fruits",
    stock: 65,
    image: "",
  },
  {
    name: "Tomato 1kg",
    description: "Fresh red tomatoes.",
    price: 38,
    category: "Vegetables",
    stock: 90,
    image: "",
  },
  {
    name: "Potato 1kg",
    description: "Fresh table potatoes.",
    price: 32,
    category: "Vegetables",
    stock: 140,
    image: "",
  },
  {
    name: "Cooking Oil 1L",
    description: "Refined sunflower cooking oil.",
    price: 165,
    category: "Groceries",
    stock: 70,
    image: "",
  },
];

async function run() {
  if (!process.env.MONGO_URI) {
    throw new Error("MONGO_URI is missing in .env");
  }

  await mongoose.connect(process.env.MONGO_URI);

  const ops = seedProducts.map((product) => ({
    updateOne: {
      filter: { name: product.name },
      update: { $set: product },
      upsert: true,
    },
  }));

  const result = await Product.bulkWrite(ops, { ordered: false });
  console.log("Products seed completed");
  console.log(
    `Matched: ${result.matchedCount}, Modified: ${result.modifiedCount}, Upserted: ${result.upsertedCount}`
  );

  await mongoose.disconnect();
}

run()
  .then(() => process.exit(0))
  .catch(async (error) => {
    console.error("Products seed failed:", error.message);
    try {
      await mongoose.disconnect();
    } catch (_) {}
    process.exit(1);
  });
