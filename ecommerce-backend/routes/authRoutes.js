const express = require("express");
const router = express.Router();
const { registerUser, loginUser, googleLoginUser, resetPasswordDev, makeAdminDev } = require("../controllers/authController");

router.post("/register", registerUser);
router.post("/login", loginUser);
router.post("/google", googleLoginUser);
router.post("/dev/reset-password", resetPasswordDev);
router.post("/dev/make-admin", makeAdminDev);

module.exports = router;
