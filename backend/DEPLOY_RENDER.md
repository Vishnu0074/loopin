# Loopin API — Render deployment

1. In Render, create a Blueprint from this repository and select `render.yaml`.
2. The Blueprint creates `loopin-api` and `loopin-db`, runs migrations, and collects static files.
3. Set `ADMIN_EMAIL` and `ADMIN_PASSWORD` in the Render service environment. The build automatically creates or updates that account as a Django superuser/staff account. This avoids relying on a Shell, which is unavailable on Free web services.

4. The app is configured to use `https://loopin-api.onrender.com/api` by default. If Render gives the service a different hostname, build the Flutter app with `--dart-define=LOOPIN_API_URL=https://YOUR_HOST.onrender.com/api`.
5. For durable production data, upgrade the Render Postgres plan; Free Postgres expires after 30 days.

Email OTP is intentionally not enabled in the free deployment. Render blocks outbound SMTP ports 25/465/587 on Free web services, so the production registration flow uses email + phone + password. A paid Render service plus SMTP credentials can enable OTP later.
