const encoder = new TextEncoder();
const ACCESS_TOKEN_SECONDS = 30 * 24 * 60 * 60;
const REFRESH_TOKEN_SECONDS = 30 * 24 * 60 * 60;

function bytesToBase64Url(bytes) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function base64UrlToBytes(value) {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized + "=".repeat((4 - normalized.length % 4) % 4);
  const binary = atob(padded);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

function base64ToBytes(value) {
  const binary = atob(value);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

function constantTimeEqual(left, right) {
  if (left.length !== right.length) return false;
  let mismatch = 0;
  for (let i = 0; i < left.length; i += 1) mismatch |= left[i] ^ right[i];
  return mismatch === 0;
}

async function hmacKey(secret, usages) {
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    usages,
  );
}

/**
 * Django PBKDF2-SHA256 encoded password verifier.
 * Uses WebCrypto so password hashing does not block the Worker event loop.
 * Unsupported Django hashers intentionally fail closed.
 */
export async function verifyDjangoPassword(password, encoded) {
  try {
    const [algorithm, iterationText, salt, expectedText, ...extra] = String(encoded).split("$");
    if (algorithm !== "pbkdf2_sha256" || extra.length || !salt || !expectedText) return false;
    const iterations = Number(iterationText);
    if (!Number.isSafeInteger(iterations) || iterations < 1 || iterations > 2_000_000) return false;

    const key = await crypto.subtle.importKey(
      "raw",
      encoder.encode(String(password)),
      "PBKDF2",
      false,
      ["deriveBits"],
    );
    const derived = new Uint8Array(await crypto.subtle.deriveBits(
      { name: "PBKDF2", hash: "SHA-256", salt: encoder.encode(salt), iterations },
      key,
      256,
    ));
    return constantTimeEqual(derived, base64ToBytes(expectedText));
  } catch {
    return false;
  }
}

export async function signSimpleJwt(userId, secret, tokenType, lifetimeSeconds) {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "HS256", typ: "JWT" };
  const payload = {
    token_type: tokenType,
    exp: now + lifetimeSeconds,
    iat: now,
    jti: crypto.randomUUID(),
    user_id: userId,
  };
  const head = bytesToBase64Url(encoder.encode(JSON.stringify(header)));
  const body = bytesToBase64Url(encoder.encode(JSON.stringify(payload)));
  const signingInput = head + "." + body;
  const signature = await crypto.subtle.sign(
    "HMAC",
    await hmacKey(secret, ["sign"]),
    encoder.encode(signingInput),
  );
  return signingInput + "." + bytesToBase64Url(new Uint8Array(signature));
}

export async function verifySimpleJwt(token, secret, expectedType = "access") {
  try {
    const parts = String(token).split(".");
    if (parts.length !== 3) return null;
    const [encodedHeader, encodedPayload, encodedSignature] = parts;
    const header = JSON.parse(new TextDecoder().decode(base64UrlToBytes(encodedHeader)));
    const payload = JSON.parse(new TextDecoder().decode(base64UrlToBytes(encodedPayload)));
    if (header.alg !== "HS256" || payload.token_type !== expectedType) return null;
    const signingInput = encodedHeader + "." + encodedPayload;
    const valid = await crypto.subtle.verify(
      "HMAC",
      await hmacKey(secret, ["verify"]),
      base64UrlToBytes(encodedSignature),
      encoder.encode(signingInput),
    );
    if (!valid || !Number.isFinite(Number(payload.exp)) || Number(payload.exp) <= Math.floor(Date.now() / 1000)) {
      return null;
    }
    const userId = Number(payload.user_id);
    if (!Number.isSafeInteger(userId) || userId <= 0) return null;
    return payload;
  } catch {
    return null;
  }
}

export async function readBearerUserId(request, env, client) {
  const authorization = request.headers.get("authorization") ?? "";
  if (!authorization.startsWith("Bearer ") || !env.SECRET_KEY) return null;
  const claims = await verifySimpleJwt(authorization.slice(7).trim(), env.SECRET_KEY, "access");
  if (!claims) return null;
  const result = await client.query(
    "SELECT id FROM auth_user WHERE id = $1 AND is_active = TRUE LIMIT 1",
    [claims.user_id],
  );
  return result.rows[0]?.id ?? null;
}

export async function getUserPayload(client, userId) {
  const result = await client.query(
    `SELECT u.id, u.username, u.email, u.first_name, u.last_name, u.is_staff,
            p.phone_number, p.preferred_languages, p.preferred_artists,
            p.onboarding_completed
       FROM auth_user u
       LEFT JOIN accounts_userprofile p ON p.user_id = u.id
      WHERE u.id = $1
      LIMIT 1`,
    [userId],
  );
  const row = result.rows[0];
  if (!row) return null;
  const jsonArray = (value) => {
    if (Array.isArray(value)) return value;
    if (typeof value === "string") {
      try {
        const parsed = JSON.parse(value);
        return Array.isArray(parsed) ? parsed : [];
      } catch { return []; }
    }
    return [];
  };
  return {
    id: row.id,
    username: row.username,
    email: row.email,
    first_name: row.first_name,
    last_name: row.last_name,
    phone_number: row.phone_number ?? "",
    is_staff: row.is_staff,
    preferred_languages: jsonArray(row.preferred_languages),
    preferred_artists: jsonArray(row.preferred_artists),
    onboarding_completed: Boolean(row.onboarding_completed),
  };
}

export const TOKEN_LIFETIMES = {
  access: ACCESS_TOKEN_SECONDS,
  refresh: REFRESH_TOKEN_SECONDS,
};
