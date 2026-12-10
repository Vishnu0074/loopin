import test from "node:test";
import assert from "node:assert/strict";
import { pbkdf2Sync } from "node:crypto";
import {
  signSimpleJwt,
  verifySimpleJwt,
  verifyDjangoPassword,
} from "./auth.js";

test("verifies Django pbkdf2_sha256 password hashes", async () => {
  const password = "loopin-test-password";
  const salt = "test-salt-value";
  const iterations = 12_000;
  const digest = pbkdf2Sync(password, salt, iterations, 32, "sha256").toString("base64");
  const encoded = `pbkdf2_sha256$${iterations}$${salt}$${digest}`;

  assert.equal(await verifyDjangoPassword(password, encoded), true);
  assert.equal(await verifyDjangoPassword("incorrect", encoded), false);
  assert.equal(await verifyDjangoPassword(password, "md5$1$salt$hash"), false);
});

test("issues and verifies SimpleJWT-compatible HS256 access and refresh tokens", async () => {
  const secret = "test-only-secret";
  const access = await signSimpleJwt(42, secret, "access", 300);
  const refresh = await signSimpleJwt(42, secret, "refresh", 600);

  assert.equal((await verifySimpleJwt(access, secret, "access")).user_id, 42);
  assert.equal(await verifySimpleJwt(access, "wrong-secret", "access"), null);
  assert.equal(await verifySimpleJwt(access, secret, "refresh"), null);
  assert.equal((await verifySimpleJwt(refresh, secret, "refresh")).user_id, 42);
});

test("rejects malformed and tampered JWTs", async () => {
  const token = await signSimpleJwt(7, "secret", "access", 300);
  assert.equal(await verifySimpleJwt("not-a-token", "secret"), null);
  assert.equal(await verifySimpleJwt(token + "tampered", "secret"), null);
});
