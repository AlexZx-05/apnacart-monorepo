const User = require("../models/User");
const bcrypt = require("bcryptjs");
const jwt = require("jsonwebtoken");
const crypto = require("crypto");
const { OAuth2Client } = require("google-auth-library");

const googleClient = new OAuth2Client();

const signToken = (user) =>
  jwt.sign({ id: user._id, role: user.role }, process.env.JWT_SECRET, { expiresIn: "7d" });

exports.registerUser = async (req, res) => {
  try {
    const { name, email, password, role } = req.body;

    let user = await User.findOne({ email });
    if (user) return res.status(400).json({ msg: "User already exists" });

    const hashPassword = await bcrypt.hash(password, 10);

    user = new User({
      name,
      email,
      password: hashPassword,
      role
    });

    await user.save();

    res.json({ msg: "User Registered Successfully" });

  } catch (err) {
    res.status(500).json({ error: err.message });
  }
};


exports.loginUser = async (req, res) => {
  try {
    const { email, password } = req.body;

    const user = await User.findOne({ email });
    if (!user) return res.status(400).json({ msg: "User not found" });

    const isMatch = await bcrypt.compare(password, user.password);
    if (!isMatch) return res.status(400).json({ msg: "Invalid credentials" });

    const token = signToken(user);

    res.json({
      msg: "Login Success",
      token,
      user
    });

  } catch (err) {
    res.status(500).json({ error: err.message });
  }
};

exports.googleLoginUser = async (req, res) => {
  try {
    const { idToken } = req.body;
    if (!idToken) {
      return res.status(400).json({ msg: "Google ID token is required" });
    }

    const verifyPayload = { idToken };
    if (process.env.GOOGLE_CLIENT_ID) {
      verifyPayload.audience = process.env.GOOGLE_CLIENT_ID;
    }

    const ticket = await googleClient.verifyIdToken(verifyPayload);
    const payload = ticket.getPayload();
    if (!payload || !payload.email || !payload.sub) {
      return res.status(400).json({ msg: "Invalid Google account payload" });
    }

    const email = String(payload.email).toLowerCase().trim();
    let user = await User.findOne({ email });

    if (user && user.role !== "user") {
      return res.status(403).json({ msg: "Google login is allowed only for user accounts." });
    }

    if (!user) {
      const randomPassword = crypto.randomBytes(32).toString("hex");
      const hashPassword = await bcrypt.hash(randomPassword, 10);
      user = new User({
        name: payload.name || email.split("@")[0],
        email,
        password: hashPassword,
        role: "user",
        googleId: payload.sub,
        authProvider: "google",
      });
      await user.save();
    } else {
      let hasChanges = false;
      if (!user.googleId) {
        user.googleId = payload.sub;
        hasChanges = true;
      }
      if (user.authProvider !== "google") {
        user.authProvider = "google";
        hasChanges = true;
      }
      if (hasChanges) {
        await user.save();
      }
    }

    const token = signToken(user);
    return res.json({
      msg: "Google login success",
      token,
      user,
    });
  } catch (err) {
    return res.status(500).json({ error: err.message || "Google login failed" });
  }
};

// DEV ONLY: reset password by email
exports.resetPasswordDev = async (req, res) => {
  try {
    if (process.env.NODE_ENV === "production") {
      return res.status(403).json({ msg: "Not allowed in production" });
    }

    const { email, newPassword } = req.body;
    if (!email || !newPassword || newPassword.length < 6) {
      return res.status(400).json({ msg: "Email and valid newPassword are required" });
    }

    const user = await User.findOne({ email });
    if (!user) return res.status(404).json({ msg: "User not found" });

    user.password = await bcrypt.hash(newPassword, 10);
    await user.save();

    res.json({ msg: "Password reset successful" });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
};

// DEV ONLY: promote user to admin by email
exports.makeAdminDev = async (req, res) => {
  try {
    if (process.env.NODE_ENV === "production") {
      return res.status(403).json({ msg: "Not allowed in production" });
    }

    const { email } = req.body;
    if (!email) return res.status(400).json({ msg: "Email is required" });

    const user = await User.findOne({ email });
    if (!user) return res.status(404).json({ msg: "User not found" });

    user.role = "admin";
    await user.save();

    res.json({ msg: "User promoted to admin", email: user.email });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
};
