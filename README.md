# ApnaCart Monorepo

Production-style ecommerce system with three apps:

- `ecommerce-backend` (Node.js + Express + MongoDB)
- `ecommerce_user_app` (Flutter user app)
- `ecommerce_delivery_app` (Flutter delivery app)

This repository is organized as a monorepo so backend and both clients can be developed together.

## Project Structure

```text
EcommerceApps/
  ecommerce-backend/        # REST API, auth, products, cart, orders, payments, admin
  ecommerce_user_app/       # Customer-facing Flutter app
  ecommerce_delivery_app/   # Delivery partner Flutter app
```

## Core Features

- JWT-based authentication and role-based access (`user`, `admin`, `delivery`)
- Product listing, cart, address, order placement
- Admin product management (create/update/delete/stock updates)
- Admin order management (status update, delivery assignment, cancel/refund flow)
- Admin analytics dashboard (daily/weekly/monthly/yearly sales + recent orders)
- Delivery-side order handling and tracking hooks

## Tech Stack

- Backend: Node.js, Express, Mongoose, MongoDB Atlas, Razorpay
- Frontend: Flutter (Web/Mobile)
- Realtime: Socket.IO (for tracking updates)

## Prerequisites

- Node.js 18+ and npm
- Flutter SDK (stable)
- MongoDB Atlas connection string
- Razorpay keys (for payment flow)

## Environment Setup

Create `ecommerce-backend/.env`:

```env
PORT=5000
MONGO_URI=your_mongodb_connection_string
JWT_SECRET=your_jwt_secret
RAZORPAY_KEY=your_razorpay_key
RAZORPAY_SECRET=your_razorpay_secret
NODE_ENV=development
```

Do not commit `.env` to Git.

## Install Dependencies

### Backend

```bash
cd ecommerce-backend
npm install
```

### User App

```bash
cd ecommerce_user_app
flutter pub get
```

### Delivery App

```bash
cd ecommerce_delivery_app
flutter pub get
```

## Run Locally

### 1) Start backend

```bash
cd ecommerce-backend
node server.js
```

Expected log:

```text
Server running on 5000
MongoDB Connected
```

### 2) Start user app (web)

```bash
cd ecommerce_user_app
flutter run -d chrome
```

Or for mobile browser preview on same Wi-Fi:

```bash
flutter run -d web-server --web-hostname 0.0.0.0 --web-port 8080
```

Open on phone:

```text
http://<YOUR_LAPTOP_IPV4>:8080
```

### 3) Start delivery app

```bash
cd ecommerce_delivery_app
flutter run -d chrome
```

## API Base URL (Flutter)

In Flutter apps, ensure API base URL points to backend:

- Web/mobile browser preview: `http://<YOUR_LAPTOP_IPV4>:5000`
- Local desktop app: `http://localhost:5000`

## Admin Access

- Login with an account having `role: "admin"`.
- Admin sections are available from sidebar:
  - Admin Dashboard
  - Admin Products
  - Admin Orders

## Useful Backend Endpoints

- Auth: `/api/auth/*`
- Products: `/api/products/*`
- Cart: `/api/cart/*`
- Orders: `/api/order/*`
- Admin:
  - `GET /api/admin/orders`
  - `PUT /api/admin/order/status/:id`
  - `PUT /api/admin/order/assign/:id`
  - `PUT /api/admin/order/cancel/:id`
  - `GET /api/admin/analytics`

## Troubleshooting

### `Cannot GET /api/admin/analytics`

- Old backend process is still running. Kill port `5000` PID and restart backend from this repo.

### `FormatSyntaxError ... <!DOCTYPE ... is not valid JSON`

- Frontend hit HTML instead of API JSON.
- Check API base URL and confirm backend is running on `:5000`.

### Mobile browser cannot open `:8080`

- Phone and laptop must be on same Wi-Fi.
- Run Flutter web-server with `--web-hostname 0.0.0.0`.
- Allow firewall for ports `8080` and `5000`.

## Security Notes

- Keep `.env` secret.
- Rotate leaked keys immediately.
- Use HTTPS and proper CORS restrictions in production.
- Disable dev-only routes in production.

## License

Set your preferred license for distribution/use.

