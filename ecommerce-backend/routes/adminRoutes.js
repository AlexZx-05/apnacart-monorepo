const express = require("express");
const router = express.Router();
const auth = require("../middleware/authMiddleware");
const admin = require("../middleware/adminMiddleware");
const Order = require("../models/Order");
const User = require("../models/User");
const DeliveryBoy = require("../models/DeliveryBoy");
const Razorpay = require("razorpay");

const razorpay = new Razorpay({
  key_id: process.env.RAZORPAY_KEY,
  key_secret: process.env.RAZORPAY_SECRET
});

// ==============================
// GET ALL ORDERS
// ==============================
router.get("/orders", auth, admin, async (req, res) => {
  try {
    const orders = await Order.find()
      .populate("user", "name email")
      .populate({ path: "assignedDeliveryBoy", model: "DeliveryBoy", select: "name email phone" })
      .populate("items.product")
      .populate("address");

    res.json(orders);
  } catch (err) {
    console.error(err);
    res.status(500).json({ msg: "Failed to fetch orders" });
  }
});

// ==============================
// GET DELIVERY USERS
// ==============================
router.get("/delivery-boys", auth, admin, async (req, res) => {
  try {
    const deliveryBoys = await DeliveryBoy.find({ isActive: { $ne: false } })
      .select("name email phone isActive createdAt")
      .sort({ createdAt: -1 })
      .lean();

    // Backward-compatible fallback for projects that stored delivery users in User collection.
    const legacyUsers = await User.find({ role: "delivery" })
      .select("name email createdAt")
      .sort({ createdAt: -1 })
      .lean();

    const normalized = [
      ...deliveryBoys.map((u) => ({
        _id: String(u._id),
        name: u.name || "Delivery Partner",
        email: u.email || "",
        phone: u.phone || "",
        source: "delivery_boy",
      })),
      ...legacyUsers.map((u) => ({
        _id: String(u._id),
        name: u.name || "Delivery Partner",
        email: u.email || "",
        phone: "",
        source: "legacy_user",
      })),
    ];

    const dedupByKey = new Map();
    for (const item of normalized) {
      const key = (item.email || "").trim().toLowerCase() || `${item.source}:${item._id}`;
      if (!dedupByKey.has(key)) dedupByKey.set(key, item);
    }

    res.json(Array.from(dedupByKey.values()));
  } catch (err) {
    console.error(err);
    res.status(500).json({ msg: "Failed to fetch delivery users" });
  }
});

// ==============================
// UPDATE ORDER STATUS
// ==============================
router.put("/order/status/:id", auth, admin, async (req, res) => {
  try {
    const { status } = req.body;

    const allowed = ["placed","packed","shipped","picked","on-the-way","delivered"];

    if (!allowed.includes(status))
      return res.status(400).json({ msg: "Invalid status" });

    const order = await Order.findById(req.params.id);
    if (!order) return res.status(404).json({ msg: "Order not found" });

    order.orderStatus = status;
    await order.save();

    res.json({ msg: "Order status updated", order });
  } catch (err) {
    console.error(err);
    res.status(500).json({ msg: "Status update failed" });
  }
});

// ==============================
// ASSIGN DELIVERY BOY
// ==============================
router.put("/order/assign/:id", auth, admin, async (req, res) => {
  try {
    const { deliveryBoyId, source } = req.body;
    if (!deliveryBoyId) return res.status(400).json({ msg: "deliveryBoyId is required" });

    // Prefer DeliveryBoy IDs; fallback for legacy User(role=delivery) entries.
    const fromDeliveryBoy =
      source === "delivery_boy" || source == null ? await DeliveryBoy.findById(deliveryBoyId) : null;
    const fromLegacyUser =
      source === "legacy_user" ? await User.findOne({ _id: deliveryBoyId, role: "delivery" }) : null;

    if (!fromDeliveryBoy && !fromLegacyUser) {
      return res.status(404).json({ msg: "Delivery partner not found" });
    }

    const order = await Order.findById(req.params.id);
    if (!order) return res.status(404).json({ msg: "Order not found" });

    order.assignedDeliveryBoy = deliveryBoyId;
    await order.save();

    res.json({ msg: "Delivery boy assigned", order });
  } catch (err) {
    console.error(err);
    res.status(500).json({ msg: "Assignment failed" });
  }
});

// ==============================
// CANCEL ORDER + REFUND + RESTORE STOCK
// ==============================
router.put("/order/cancel/:id", auth, admin, async (req, res) => {
  try {
    const order = await Order.findById(req.params.id).populate("items.product");

    if (!order) return res.status(404).json({ msg: "Order not found" });
    if (order.orderStatus === "cancelled")
      return res.json({ msg: "Order already cancelled", order });

    // Restore stock
    for (let item of order.items) {
      item.product.stock += item.quantity;
      await item.product.save();
    }

    // Refund logic
    if (order.paymentStatus === "paid") {
      if (process.env.NODE_ENV !== "production") {
        console.log("DEV MODE: refund simulated");
        order.paymentStatus = "refunded";
      } else {
        await razorpay.payments.refund(order.razorpayPaymentId, {
          amount: order.totalAmount * 100
        });
        order.paymentStatus = "refunded";
      }
    }

    order.orderStatus = "cancelled";
    await order.save();

    res.json({ msg: "Order cancelled and refunded", order });

  } catch (err) {
    console.error(err);
    res.status(500).json({ msg: "Cancellation failed" });
  }
});

// ==============================
// ADMIN ANALYTICS DASHBOARD
// ==============================
router.get("/analytics", auth, admin, async (req, res) => {
  try {
    const orders = await Order.find()
      .populate("user", "name email")
      .sort({ createdAt: -1 });

    const isMoneyOrder = (order) =>
      order.paymentStatus === "paid" &&
      order.orderStatus !== "cancelled" &&
      order.paymentStatus !== "refunded";

    const now = new Date();

    const startOfDay = (date) => {
      const d = new Date(date);
      d.setHours(0, 0, 0, 0);
      return d;
    };

    const startOfWeek = (date) => {
      const d = startOfDay(date);
      const day = d.getDay();
      d.setDate(d.getDate() - day);
      return d;
    };

    const startOfMonth = (date) => {
      const d = new Date(date.getFullYear(), date.getMonth(), 1);
      d.setHours(0, 0, 0, 0);
      return d;
    };

    const startOfYear = (date) => {
      const d = new Date(date.getFullYear(), 0, 1);
      d.setHours(0, 0, 0, 0);
      return d;
    };

    const sumRevenue = (list) =>
      list.reduce((sum, order) => {
        if (!isMoneyOrder(order)) return sum;
        return sum + (Number(order.totalAmount) || 0);
      }, 0);

    const totalOrders = orders.length;
    const deliveredOrders = orders.filter((o) => o.orderStatus === "delivered").length;
    const cancelledOrders = orders.filter((o) => o.orderStatus === "cancelled").length;
    const activeOrders = orders.filter((o) => !["delivered", "cancelled"].includes(o.orderStatus)).length;
    const totalRevenue = sumRevenue(orders);

    const todayStart = startOfDay(now);
    const weekStart = startOfWeek(now);
    const monthStart = startOfMonth(now);
    const yearStart = startOfYear(now);

    const todayOrders = orders.filter((o) => new Date(o.createdAt) >= todayStart);
    const weekOrders = orders.filter((o) => new Date(o.createdAt) >= weekStart);
    const monthOrders = orders.filter((o) => new Date(o.createdAt) >= monthStart);
    const yearOrders = orders.filter((o) => new Date(o.createdAt) >= yearStart);

    const dailySales = [];
    for (let i = 6; i >= 0; i -= 1) {
      const start = startOfDay(new Date(now.getTime() - i * 24 * 60 * 60 * 1000));
      const end = new Date(start);
      end.setDate(end.getDate() + 1);

      const bucketOrders = orders.filter((o) => {
        const created = new Date(o.createdAt);
        return created >= start && created < end;
      });

      dailySales.push({
        key: start.toISOString().slice(0, 10),
        label: start.toLocaleDateString("en-IN", { day: "2-digit", month: "short" }),
        orders: bucketOrders.length,
        revenue: sumRevenue(bucketOrders),
      });
    }

    const weeklySales = [];
    for (let i = 7; i >= 0; i -= 1) {
      const start = startOfWeek(new Date(now.getTime() - i * 7 * 24 * 60 * 60 * 1000));
      const end = new Date(start);
      end.setDate(end.getDate() + 7);

      const bucketOrders = orders.filter((o) => {
        const created = new Date(o.createdAt);
        return created >= start && created < end;
      });

      weeklySales.push({
        key: start.toISOString().slice(0, 10),
        label: `Wk ${start.toLocaleDateString("en-IN", { day: "2-digit", month: "short" })}`,
        orders: bucketOrders.length,
        revenue: sumRevenue(bucketOrders),
      });
    }

    const monthlySales = [];
    for (let i = 11; i >= 0; i -= 1) {
      const start = new Date(now.getFullYear(), now.getMonth() - i, 1);
      start.setHours(0, 0, 0, 0);
      const end = new Date(start.getFullYear(), start.getMonth() + 1, 1);
      end.setHours(0, 0, 0, 0);

      const bucketOrders = orders.filter((o) => {
        const created = new Date(o.createdAt);
        return created >= start && created < end;
      });

      monthlySales.push({
        key: `${start.getFullYear()}-${String(start.getMonth() + 1).padStart(2, "0")}`,
        label: start.toLocaleDateString("en-IN", { month: "short", year: "2-digit" }),
        orders: bucketOrders.length,
        revenue: sumRevenue(bucketOrders),
      });
    }

    const yearlySales = [];
    for (let i = 4; i >= 0; i -= 1) {
      const start = new Date(now.getFullYear() - i, 0, 1);
      start.setHours(0, 0, 0, 0);
      const end = new Date(start.getFullYear() + 1, 0, 1);
      end.setHours(0, 0, 0, 0);

      const bucketOrders = orders.filter((o) => {
        const created = new Date(o.createdAt);
        return created >= start && created < end;
      });

      yearlySales.push({
        key: `${start.getFullYear()}`,
        label: `${start.getFullYear()}`,
        orders: bucketOrders.length,
        revenue: sumRevenue(bucketOrders),
      });
    }

    const recentOrders = orders.slice(0, 12).map((o) => ({
      _id: o._id,
      user: o.user
        ? {
            name: o.user.name || "Unknown",
            email: o.user.email || "",
          }
        : null,
      totalAmount: o.totalAmount || 0,
      paymentStatus: o.paymentStatus || "pending",
      orderStatus: o.orderStatus || "placed",
      createdAt: o.createdAt,
    }));

    res.json({
      totals: {
        orders: totalOrders,
        deliveredOrders,
        cancelledOrders,
        activeOrders,
        revenue: totalRevenue,
      },
      currentSales: {
        day: { orders: todayOrders.length, revenue: sumRevenue(todayOrders) },
        week: { orders: weekOrders.length, revenue: sumRevenue(weekOrders) },
        month: { orders: monthOrders.length, revenue: sumRevenue(monthOrders) },
        year: { orders: yearOrders.length, revenue: sumRevenue(yearOrders) },
      },
      trends: {
        day: dailySales,
        week: weeklySales,
        month: monthlySales,
        year: yearlySales,
      },
      recentOrders,
    });
  } catch (err) {
    console.error(err);
    res.status(500).json({ msg: "Failed to fetch analytics" });
  }
});

module.exports = router;
