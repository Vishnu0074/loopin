"""Django-compatible authentication helpers for the Cloudflare Worker.

Keeps existing auth_user rows, Django PBKDF2 hashes and SimpleJWT HS256 tokens.
"""
import base64
import hashlib
import hmac
import json
import time
import uuid


def _b64(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode("ascii")


def _unb64(value: str) -> bytes:
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))


def verify_django_password(password: str, encoded: str) -> bool:
    try:
        algorithm, iterations, salt, expected = encoded.split("$", 3)
        if algorithm != "pbkdf2_sha256":
            return False
        actual = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), int(iterations))
        return hmac.compare_digest(base64.b64encode(actual).decode(), expected)
    except (ValueError, TypeError):
        return False


def make_django_password(password: str, iterations: int = 870000) -> str:
    salt = _b64(hashlib.sha256(uuid.uuid4().bytes).digest())[:22]
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), iterations)
    return "pbkdf2_sha256$" + str(iterations) + "$" + salt + "$" + base64.b64encode(digest).decode()


def make_token(user_id: int, secret: str, token_type: str, lifetime: int) -> str:
    now = int(time.time())
    header = {"alg": "HS256", "typ": "JWT"}
    payload = {"token_type": token_type, "exp": now + lifetime, "iat": now,
               "jti": uuid.uuid4().hex, "user_id": user_id}
    signing_input = (
        _b64(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + _b64(json.dumps(payload, separators=(",", ":")).encode())
    )
    signature = hmac.new(secret.encode(), signing_input.encode(), hashlib.sha256).digest()
    return signing_input + "." + _b64(signature)


def verify_token(token: str, secret: str, expected_type: str = "access"):
    try:
        header_part, payload_part, signature_part = token.split(".")
        header = json.loads(_unb64(header_part))
        payload = json.loads(_unb64(payload_part))
        if header.get("alg") != "HS256" or payload.get("token_type") != expected_type:
            return None
        signing_input = header_part + "." + payload_part
        expected = hmac.new(secret.encode(), signing_input.encode(), hashlib.sha256).digest()
        if not hmac.compare_digest(expected, _unb64(signature_part)):
            return None
        if int(payload.get("exp", 0)) <= int(time.time()):
            return None
        return payload
    except Exception:
        return None


def _json_value(value, fallback):
    if value is None:
        return fallback
    if isinstance(value, str):
        try:
            return json.loads(value)
        except ValueError:
            return fallback
    return value


async def user_payload(conn, user_id: int):
    row = await conn.fetchrow(
        """
        SELECT u.id, u.username, u.email, u.first_name, u.last_name, u.is_staff,
               p.phone_number, p.preferred_languages, p.preferred_artists,
               p.onboarding_completed
        FROM auth_user u
        LEFT JOIN accounts_userprofile p ON p.user_id = u.id
        WHERE u.id = $1
        """,
        user_id,
    )
    if not row:
        return None
    return {
        "id": row["id"], "username": row["username"], "email": row["email"],
        "first_name": row["first_name"], "last_name": row["last_name"],
        "phone_number": row["phone_number"] or "", "is_staff": row["is_staff"],
        "preferred_languages": _json_value(row["preferred_languages"], []),
        "preferred_artists": _json_value(row["preferred_artists"], []),
        "onboarding_completed": bool(row["onboarding_completed"]),
    }


async def authenticate_request(request, env, conn):
    auth = request.headers.get("Authorization", "")
    if not auth.startswith("Bearer "):
        return None
    secret = getattr(env, "SECRET_KEY", None)
    if not secret:
        return None
    claims = verify_token(auth[7:].strip(), secret, "access")
    if not claims:
        return None
    try:
        user_id = int(claims["user_id"])
    except (KeyError, TypeError, ValueError):
        return None
    row = await conn.fetchrow("SELECT id, is_active FROM auth_user WHERE id = $1", user_id)
    if not row or not row["is_active"]:
        return None
    return user_id
