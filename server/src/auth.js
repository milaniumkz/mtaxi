const crypto = require("crypto");
const { sendSmsCode } = require("./sms_provider");
const { reportAdminEvent, queueAdminEventInStore } = require("./admin_events");
const whatsapp = require("./whatsapp");
const sendingCodes = new Set();
const recentDeliveryFailures = new Map();

function smsCodeTtlMs() {
  const value = Number(process.env.MTAXI_SMS_CODE_TTL_SEC);
  return Number.isFinite(value) && value > 0 ? value * 1000 : 300000;
}

function smsResendCooldownMs() {
  const value = Number(process.env.MTAXI_SMS_RESEND_COOLDOWN_SEC ?? 30);
  return Number.isFinite(value) && value >= 0 ? value * 1000 : 30000;
}
const { readStoreAsync, withStoreAsync, newId, lookupUserByIdAsync } = require("./store");
const { normalizePhone, normalizeString } = require("./utils/values");
const { publicUser } = require("./users");
const { isPasswordHash, setUserPassword, verifyPassword } = require("./passwords");


function tokenSecret() {
  return process.env.MTAXI_TOKEN_SECRET || "mtaxi-local-dev-secret";
}

function smsAuthDisabled() {
  return { success: false, code: "SMS_AUTH_DISABLED", error: "Вход по SMS отключён. Используйте номер телефона и пароль." };
}

function base64url(input) {
  return Buffer.from(input).toString("base64url");
}

function sign(payload) {
  return crypto
    .createHmac("sha256", tokenSecret())
    .update(payload)
    .digest("base64url");
}

function hashSmsCode(phone, code) {
  return crypto
    .createHmac("sha256", tokenSecret())
    .update(`${normalizePhone(phone)}:${normalizeString(code)}`)
    .digest("hex");
}

function createAccessToken(user) {
  const header = base64url(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const body = base64url(JSON.stringify({
    sub: user.id,
    phone: user.phone,
    pv: user.authVersion || "",
    exp: Math.floor(Date.now() / 1000) + 60 * 60 * 24 * 30,
  }));
  return `${header}.${body}.${sign(`${header}.${body}`)}`;
}

function verifyAccessToken(token) {
  try {
    const parts = normalizeString(token).split(".");
    if (parts.length !== 3) return null;
    const [header, body, signature] = parts;
    if (sign(`${header}.${body}`) !== signature) return null;
    const payload = JSON.parse(Buffer.from(body, "base64url").toString("utf8"));
    if (payload.exp && payload.exp < Math.floor(Date.now() / 1000)) return null;
    return payload;
  } catch (_) {
    return null;
  }
}

async function findUserByPhoneAsync(phone) {
  const normalized = normalizePhone(phone);
  const store = await readStoreAsync();
  return store.users.find((user) => normalizePhone(user.phone) === normalized) || null;
}

async function findUserByIdAsync(id) {
  if (lookupUserByIdAsync) return lookupUserByIdAsync(id);
  const store = await readStoreAsync();
  return store.users.find((user) => user.id === id) || null;
}

async function passwordLogin(data = {}) {
  const phone = normalizePhone(data.phone || data.uid);
  const password = normalizeString(data.password || data.driverPassword);
  return withStoreAsync(async (store) => {
    const user = store.users.find((item) => normalizePhone(item.phone) === phone);
    if (!user) {
      return { success: false, code: "PASSWORD_INVALID", error: "Неверный номер телефона или пароль" };
    }
    if (!verifyPassword(password, user.passwordHash || user.password)) {
      return { success: false, code: "PASSWORD_INVALID", error: "Неверный номер телефона или пароль" };
    }
    if (!user.passwordHash || !isPasswordHash(user.passwordHash)) {
      setUserPassword(user, password);
      user.updatedAt = new Date().toISOString();
    }
    return {
      success: true,
      token: createAccessToken(user),
      userId: user.id,
      userDocPath: `users/${user.id}`,
      user: publicUser(user),
    };
  });
}

async function lookupUserByPhone(data = {}) {
  const phone = normalizePhone(data.phone || data.uid || data.phoneNumber);
  if (!phone) {
    return { success: false, code: "PHONE_REQUIRED", error: "Введите номер телефона" };
  }
  const user = await findUserByPhoneAsync(phone);
  return {
    success: true,
    code: user ? "USER_FOUND" : "USER_NOT_FOUND",
    found: Boolean(user),

  };
}

async function registerWithPassword(data = {}) {
  const phone = normalizePhone(data.phone);
  const password = normalizeString(data.password);
  if (!/^\+7\d{10}$/.test(phone)) {
    return { success: false, code: "PHONE_INVALID", error: "Введите номер телефона в формате +7 и 10 цифр" };
  }
  if (password.length < 8 || password.length > 128) {
    return { success: false, code: "PASSWORD_LENGTH_INVALID", error: "Пароль должен содержать от 8 до 128 символов" };
  }
  if (["+70000000000", normalizePhone(process.env.MTAXI_ADMIN_PHONE)].includes(phone)) {
    return { success: false, code: "PHONE_RESERVED", error: "Для доступа с этим номером обратитесь к администратору." };
  }
  return withStoreAsync(async store => {
    if (store.users.some(user => normalizePhone(user.phone) === phone)) {
      return { success: false, code: "ACCOUNT_EXISTS", error: "Номер уже зарегистрирован. Войдите с паролем или обратитесь к администратору." };
    }
    const now = new Date().toISOString();
    const user = {
      id: newId("user"), phone, displayName: "", city: "",
      role: "passenger", roleState: "PASSENGER", activeMode: "passenger",
      preferredClientMode: "passenger", isDriver: false, balance: 0,
      phoneVerified: false, profileCompleted: false, registrationDraft: false,
      createdAt: now, updatedAt: now,
    };
    setUserPassword(user, password);
    store.users.push(user);
    // Only record an explicit acknowledgement; old installed clients do not
    // acquire a fabricated acceptance when they register without these fields.
    if (data.legalAccepted === true && data.legalVersion === "2026-11-02") {
      store.auditLogs ||= [];
      store.auditLogs.push({
        id: newId("audit"), action: "userLegalAcceptance",
        target: `users/${user.id}`, adminId: user.id,
        before: null,
        after: { version: data.legalVersion, acceptedAt: now,
          documents: ["terms", "offer", "privacy", "consent", "payments"] },
        createdAt: now,
      });
    }
    return { success: true, token: createAccessToken(user), userId: user.id,
      userDocPath: `users/${user.id}`, user: publicUser(user) };
  });
}

async function createSmsSession(data = {}) {
  if (!whatsapp.enabled()) return smsAuthDisabled();
  const phone = normalizePhone(data.phone);
  const proof = normalizeString(data.sessionProof);
  if (!proof || !/^\+7\d{10}$/.test(phone)) {
    return { success: false, code: "SMS_CODE_NOT_VERIFIED", error: "Подтвердите код входа" };
  }
  return withStoreAsync((store) => {
    const code = (store.smsCodes || []).find((item) => item.phone === phone &&
      item.provider === "whatsapp" && item.status === "verified" &&
      item.sessionProofHash === sign(proof) && Date.parse(item.expiresAt) > Date.now());
    if (!code) {
      return { success: false, code: "SMS_CODE_NOT_VERIFIED", error: "Подтвердите код входа" };
    }
    let user = store.users.find((item) => normalizePhone(item.phone) === phone);
    if (user?.role === "admin" || user?.roleState === "ADMIN" ||
        ["+70000000000", normalizePhone(process.env.MTAXI_ADMIN_PHONE)].includes(phone)) {
      return { success: false, code: "ADMIN_PASSWORD_REQUIRED", error: "Войдите с паролем администратора" };
    }
    if (user?.blocked) return { success: false, code: "USER_BLOCKED", error: "Аккаунт заблокирован" };
    const now = new Date().toISOString();
    if (!user) {
      if (data.legalAccepted !== true || data.legalVersion !== "2026-11-02") {
        return { success: false, code: "LEGAL_ACCEPTANCE_REQUIRED", error: "Для нового номера выберите регистрацию и примите пользовательское соглашение" };
      }
      user = {
        id: newId("user"), phone, displayName: "", city: "",
        role: "passenger", roleState: "PASSENGER", activeMode: "passenger",
        preferredClientMode: "passenger", isDriver: false, balance: 0,
        profileCompleted: false, registrationDraft: false, createdAt: now, updatedAt: now,
      };
      store.users.push(user);
      store.auditLogs ||= [];
      store.auditLogs.push({
        id: newId("audit"), action: "userLegalAcceptance",
        target: `users/${user.id}`, adminId: user.id, before: null,
        after: { version: data.legalVersion, acceptedAt: now,
          documents: ["terms", "offer", "privacy", "consent", "payments"] },
        createdAt: now,
      });
    }
    user.phoneVerified = true;
    code.status = "consumed";
    code.consumedAt = now;
    return { success: true, token: createAccessToken(user), userId: user.id,
      userDocPath: `users/${user.id}`, user: publicUser(user) };
  });
}

async function requestSmsCode(data = {}) {
  if (!whatsapp.enabled()) return smsAuthDisabled();
  const phone = normalizePhone(data.phone || data.uid || data.phoneNumber);
  if (!/^\+7\d{10}$/.test(phone)) {
    return { success: false, code: "PHONE_REQUIRED", error: "Введите номер телефона в формате +7XXXXXXXXXX" };
  }
  const nowMs = Date.now();
  const cooldownMs = smsResendCooldownMs();
  const store = await readStoreAsync();
  const recent = (store.smsCodes || []).find((item) => item.phone === phone && Date.parse(item.createdAt) + cooldownMs > nowMs);
  if (recent) {
    return { success: false, code: "SMS_RATE_LIMITED", error: "Код уже отправлен. Попробуйте позже." };
  }
  const failed = recentDeliveryFailures.get(phone);
  if (failed) return failed;
  if (sendingCodes.has(phone)) {
    return { success: false, code: "SMS_RATE_LIMITED", error: "Отправка кода уже выполняется" };
  }
  sendingCodes.add(phone);
  try {
    return await deliverLoginCode(phone, nowMs);
  } finally {
    sendingCodes.delete(phone);
  }
}

async function deliverLoginCode(phone, nowMs) {
  const smsCode = String(crypto.randomInt(1000, 10000));
  const expiresAtMs = nowMs + smsCodeTtlMs();
  const delivery = await sendSmsCode({ phone, code: smsCode });
  if (!delivery.ok) {
    await reportAdminEvent("LOGIN_CODE_SEND_FAILED", "Код входа не отправлен",
      "Ошибка отправки через WhatsApp.", `login-code-send-failed:${Math.floor(nowMs / 60000)}`);
    const failure = {
      success: false,
      code: "SMS_DELIVERY_FAILED",
      error: "Не удалось отправить код в WhatsApp.",
      supportTicket: require("./support").issueGuestSupportTicket(phone),
    };
    if (smsResendCooldownMs() > 0) {
      recentDeliveryFailures.set(phone, failure);
      setTimeout(() => recentDeliveryFailures.delete(phone), smsResendCooldownMs()).unref();
    }
    return failure;
  }
  return withStoreAsync((store) => {
    store.smsCodes = (store.smsCodes || []).filter((item) =>
      item.phone !== phone && Date.parse(item.expiresAt) > nowMs);
    store.smsCodes.push({
      id: newId("sms"), phone, smsCodeHash: hashSmsCode(phone, smsCode),
      provider: "whatsapp", status: "sent", providerMessageId: delivery.providerMessageId,
      createdAt: new Date(nowMs).toISOString(), expiresAt: new Date(expiresAtMs).toISOString(),
    });
    return { success: true, code: "SMS_CODE_CREATED", smsDeliveryProvider: "whatsapp" };
  });
}

async function verifySmsCode(data = {}) {
  if (!whatsapp.enabled()) return smsAuthDisabled();
  const phone = normalizePhone(data.phone || data.uid || data.phoneNumber);
  const smsCode = normalizeString(data.smsCode || data.code);
  if (!phone) {
    return { success: false, code: "PHONE_REQUIRED", error: "Введите номер телефона" };
  }
  if (!smsCode) {
    return { success: false, code: "SMS_CODE_REQUIRED", error: "Введите SMS-код" };
  }
  const nowMs = Date.now();
  return withStoreAsync(async (store) => {
    const latest = (store.smsCodes || [])
      .filter((item) => normalizePhone(item.phone) === phone)
      .sort((a, b) => new Date(b.createdAt || 0) - new Date(a.createdAt || 0))[0];
    if (!latest || latest.provider !== "whatsapp" || latest.status !== "sent") {
      return { success: false, code: "SMS_CODE_EXPIRED", error: "SMS-код истек. Отправьте новый код." };
    }
    if (new Date(latest.expiresAt || 0).getTime() < nowMs) {
      latest.status = "expired";
      return { success: false, code: "SMS_CODE_EXPIRED", error: "SMS-код истек. Отправьте новый код." };
    }
    if (latest.smsCodeHash !== hashSmsCode(phone, smsCode)) {
      if (latest.provider === "whatsapp") {
        latest.failedAttempts = (latest.failedAttempts || 0) + 1;
        if (latest.failedAttempts >= 5) {
          latest.status = "expired";
          queueAdminEventInStore(store, "LOGIN_CODE_VERIFY_FAILED", "Ошибка подтверждения входа",
            "Превышено число попыток ввода кода WhatsApp.",
            `login-code-verify-failed:${Math.floor(nowMs / 60000)}`);
        }
      }
      return { success: false, code: "SMS_CODE_INVALID", error: "Неверный SMS-код" };
    }
    const sessionProof = latest.provider === "whatsapp" ? crypto.randomBytes(32).toString("base64url") : null;
    if (sessionProof) latest.sessionProofHash = sign(sessionProof);
    latest.status = "verified";
    latest.verifiedAt = new Date(nowMs).toISOString();
    return {
      success: true,
      code: "SMS_CODE_VERIFIED",
      phone,
      ...(sessionProof ? { sessionProof } : {}),
    };
  });
}

async function verifyBearerToken(req) {
  const header = normalizeString(req?.get?.("authorization"));
  const match = header.match(/^Bearer\s+(.+)$/i);
  if (!match) return null;
  const payload = verifyAccessToken(match[1]);
  if (!payload?.sub) return null;
  const user = await findUserByIdAsync(payload.sub);
  return user && (payload.pv || "") === (user.authVersion || "")
    ? { uid: user.id, phone: user.phone, user } : null;
}

module.exports = {
  registerWithPassword,
  passwordLogin,
  lookupUserByPhone,
  requestSmsCode,
  verifySmsCode,
  createSmsSession,
  verifyBearerToken,
  findUserByIdAsync,
  findUserByPhoneAsync,
  hashSmsCode,
  tokenSecret,
};
