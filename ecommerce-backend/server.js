require("dotenv").config();
const express = require("express");
const http = require("http");
const { Server } = require("socket.io");
const cors = require("cors");
const connectDB = require("./config/db");

const app = express();
const server = http.createServer(app);

// Create socket server
const io = new Server(server, {
  cors: {
    origin: "*"
  }
});

// Make socket available in routes
app.set("io", io);

// Connect DB
connectDB();
app.use(
  cors({
    origin: true,
    methods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allowedHeaders: ["Content-Type", "Authorization"],
  })
);
app.use(express.json());

// Route modules
const authRoutes = require("./routes/authRoutes");
const userRoutes = require("./routes/userRoutes");
const adminRoutes = require("./routes/adminRoutes");
const productRoutes = require("./routes/productRoutes");
const cartRoutes = require("./routes/cartRoutes");
const addressRoutes = require("./routes/addressRoutes");
const orderRoutes = require("./routes/orderRoutes");
const paymentRoutes = require("./routes/paymentRoutes");
const deliveryAuthRoutes = require("./routes/deliveryAuthRoutes");
const deliveryOrderRoutes = require("./routes/deliveryOrderRoutes");
const etaRoutes = require("./routes/etaRoutes");
const { registerUser, loginUser, googleLoginUser, resetPasswordDev, makeAdminDev } = require("./controllers/authController");
const DeliveryBoy = require("./models/DeliveryBoy");
const bcrypt = require("bcryptjs");

// Direct auth route safeguards (avoid any mount mismatch on production-like LAN setups).
app.post("/api/auth/register", registerUser);
app.post("/api/auth/login", loginUser);
app.post("/api/auth/google", googleLoginUser);
app.post("/api/auth/dev/reset-password", resetPasswordDev);
app.post("/api/auth/dev/make-admin", makeAdminDev);
app.post("/auth/register", registerUser);
app.post("/auth/login", loginUser);
app.post("/auth/google", googleLoginUser);
app.post("/auth/dev/reset-password", resetPasswordDev);
app.post("/auth/dev/make-admin", makeAdminDev);

// Direct delivery reset route safeguards (avoid mount mismatch on LAN/dev).
const resetDeliveryPasswordDev = async (req, res) => {
  try {
    if (process.env.NODE_ENV === "production") {
      return res.status(403).json({ msg: "Not allowed in production" });
    }
    const { email, newPassword } = req.body;
    if (!email || !newPassword || newPassword.length < 6) {
      return res.status(400).json({ msg: "Email and valid newPassword are required" });
    }
    const user = await DeliveryBoy.findOne({ email });
    if (!user) return res.status(404).json({ msg: "Delivery Boy Not Found" });

    user.password = await bcrypt.hash(newPassword, 10);
    await user.save();
    return res.json({ msg: "Delivery password reset successful" });
  } catch (err) {
    return res.status(500).json({ msg: err.message || "Reset failed" });
  }
};
app.post("/api/delivery/dev/reset-password", resetDeliveryPasswordDev);
app.post("/delivery/dev/reset-password", resetDeliveryPasswordDev);

// Routes (both /api/* and non-/api aliases for compatibility)
app.use("/api/auth", authRoutes);
app.use("/auth", authRoutes);

app.use("/api/user", userRoutes);
app.use("/user", userRoutes);

app.use("/api/admin", adminRoutes);
app.use("/admin", adminRoutes);

app.use("/api/products", productRoutes);
app.use("/products", productRoutes);

app.use("/api/cart", cartRoutes);
app.use("/cart", cartRoutes);

app.use("/api/address", addressRoutes);
app.use("/address", addressRoutes);

app.use("/api/order", orderRoutes);
app.use("/order", orderRoutes);

app.use("/api/payment", paymentRoutes);
app.use("/payment", paymentRoutes);

app.use("/api/delivery", deliveryAuthRoutes);
app.use("/delivery", deliveryAuthRoutes);
app.use("/api/delivery", deliveryOrderRoutes);
app.use("/delivery", deliveryOrderRoutes);

app.use(express.static("public"));
app.use("/api/eta", etaRoutes);
app.use("/eta", etaRoutes);

// Socket logic
io.on("connection", (socket) => {
  console.log("Socket connected:", socket.id);

  socket.on("joinOrderRoom", (orderId) => {
    socket.join(orderId);
    console.log("Joined order room:", orderId);
  });

  socket.on("locationUpdate", ({ orderId, lat, lng }) => {
    io.to(orderId).emit("locationBroadcast", { lat, lng });
  });

  socket.on("disconnect", () => {
    console.log("Socket disconnected");
  });
});

// Health
app.get("/", (req, res) => {
  res.send("API is Working");
});
app.get("/api/health", (req, res) => {
  res.json({ ok: true, service: "ecommerce-backend" });
});
app.get("/health", (req, res) => {
  res.json({ ok: true, service: "ecommerce-backend" });
});

// Standardized not found and error responses.
app.use((req, res) => {
  res.status(404).json({ msg: `Route not found: ${req.method} ${req.originalUrl}` });
});
app.use((err, req, res, _next) => {
  console.error("Unhandled error:", err);
  res.status(500).json({ msg: "Internal server error" });
});

const PORT = Number(process.env.PORT) || 5000;
server.listen(PORT, () => {
  console.log(`Server running on ${PORT}`);
});
