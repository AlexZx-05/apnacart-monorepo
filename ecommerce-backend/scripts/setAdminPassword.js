require("dotenv").config();
const mongoose = require("mongoose");
const bcrypt = require("bcryptjs");
const User = require("../models/User");

async function run() {
  const email = process.argv[2];
  const password = process.argv[3] || "Admin@123";

  if (!email) {
    console.log("Usage: node scripts/setAdminPassword.js <email> [password]");
    process.exit(1);
  }

  await mongoose.connect(process.env.MONGO_URI);

  const user = await User.findOne({ email });
  if (!user) {
    console.log("USER_NOT_FOUND");
    await mongoose.disconnect();
    process.exit(0);
  }

  user.role = "admin";
  user.password = await bcrypt.hash(password, 10);
  await user.save();

  console.log(`UPDATED ${user.email} role=${user.role}`);
  await mongoose.disconnect();
}

run().catch(async (err) => {
  console.error("FAILED", err.message);
  try {
    await mongoose.disconnect();
  } catch (_) {}
  process.exit(1);
});
