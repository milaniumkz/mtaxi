const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { after, test } = require("node:test");

const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), "mtaxi-whatsapp-test-"));
process.env.MTAXI_DATA_DIR = dataDir;
process.env.MTAXI_STORE = "json";
process.env.MTAXI_SMS_PROVIDER = "whatsapp";
process.env.MTAXI_SMS_RESEND_COOLDOWN_SEC = "0";
const whatsapp = require("../src/whatsapp");
const { dispatchCall } = require("../src/call_router");
const { requestSmsCode, verifySmsCode, createSmsSession, passwordLogin } = require("../src/auth");
const { listAdminEvents } = require("../src/admin_events");
const { setUserPassword } = require("../src/passwords");
const { readStoreAsync, withStoreAsync } = require("../src/store");
const { adminSendSupportChatMessageAsync } = require("../src/support");

after(() => fs.rmSync(dataDir, { recursive: true, force: true }));

test("WhatsApp code signs in once and only from the client that proved possession", async (t) => {
  let code;
  const phone = "+77000008901";
  t.mock.method(whatsapp, "sendCode", async (recipient, message) => {
    assert.equal(recipient, phone);
    code = message.match(/\b\d{4}\b/)[0];
    return "message-id";
  });
  const requested = await requestSmsCode({ phone });
  assert.equal(requested.success, true);
  assert.equal(requested.devCode, undefined);
  assert.equal((await createSmsSession({ phone })).success, false);
  const verified = await verifySmsCode({ phone, code });
  assert.equal(verified.success, true);
  assert.equal((await createSmsSession({ phone })).success, false);
  assert.equal((await createSmsSession({ phone, sessionProof: "wrong" })).success, false);
  assert.equal((await createSmsSession({ phone, sessionProof: verified.sessionProof, legalAccepted: true, legalVersion: "2026-11-02" })).success, true);
  assert.equal((await createSmsSession({ phone, sessionProof: verified.sessionProof })).success, false);
  assert.equal((await verifySmsCode({ phone, code })).success, false);
});

test("WhatsApp failure offers a private chat and alerts the admin only", async (t) => {
  t.mock.method(whatsapp, "sendCode", async () => { throw new Error("offline"); });
  const failed = await requestSmsCode({ phone: "+77000008902" });
  assert.equal(failed.code, "SMS_DELIVERY_FAILED");
  assert.equal(failed.devCode, undefined);
  const ticket = failed.supportTicket;
  assert.ok(ticket);
  assert.equal((await dispatchCall("adminWhatsAppStatus", {}, {})).code, "ADMIN_REQUIRED");
  assert.equal((await dispatchCall("openGuestLoginSupport", { ticket: "bad" }, {})).success, false);
  assert.equal((await dispatchCall("openGuestLoginSupport", { ticket }, {})).success, true);
  assert.equal((await dispatchCall("openGuestLoginSupport", { ticket }, {})).success, true);
  assert.equal((await dispatchCall("sendGuestLoginSupport", { ticket, text: "Нужна помощь" }, {})).success, true);
  const store = await readStoreAsync();
  assert.equal(store.chats.filter((chat) => chat.guest).length, 1);
  const admin = store.users.find((user) => user.role === "admin");
  const password = "test-admin-password-2";
  await withStoreAsync((state) => {
    setUserPassword(state.users.find((user) => user.id === admin.id), password);
  });
  const login = await passwordLogin({ phone: admin.phone, password });
  assert.equal(login.success, true);
  const req = { get: () => `Bearer ${login.token}` };
  assert.equal((await dispatchCall("adminWhatsAppStatus", {}, req)).success, true);
  const auth = { user: admin };
  assert.equal((await adminSendSupportChatMessageAsync({
    chatDocPath: `chats/${store.chats[0].id}`,
    text: "Поможем",
  }, auth)).success, true);
  const conversation = await dispatchCall("listGuestLoginSupport", { ticket }, {});
  assert.deepEqual(conversation.messages.at(-1), { text: "Поможем", fromSupport: true });
  const events = await listAdminEvents(auth);
  assert.equal(events.events.filter((event) => event.type === "LOGIN_SUPPORT_OPENED").length, 1);
  assert.equal(events.events.filter((event) => event.type === "LOGIN_CODE_SEND_FAILED").length, 1);
  assert.equal((await listAdminEvents({ user: store.users.find((user) => user.role !== "admin") })).success, false);
});

test("Registration and payment state changes queue one notification for administrators", async () => {
  const { submitPassengerRegistrationAsync, submitDriverRegistrationAsync } = require("../src/users");
  const { createDriverTopUpPaymentAsync, confirmDriverTopUpPaymentAsync,
    failDriverTopUpPaymentAsync } = require("../src/payments");
  process.env.MTAXI_PAYMENT_PROVIDER = "local";
  process.env.MTAXI_ALLOW_LOCAL_PAYMENT = "true";
  process.env.MTAXI_PUBLIC_BASE_URL = "http://127.0.0.1:18080";
  process.env.MTAXI_ALLOW_LOCAL_PUBLIC_BASE_URL = "true";
  const store = await readStoreAsync();
  const user = store.users.find((item) => item.phone === "+77000008901");
  const admin = { user: store.users.find((item) => item.role === "admin") };
  const auth = { user };
  await withStoreAsync((state) => {
    state.fcmTokens = [
      { id: "admin-device", userId: admin.user.id, fcmToken: "admin-test-token" },
      { id: "passenger-device", userId: user.id, fcmToken: "passenger-test-token" },
    ];
  });
  const passenger = { displayName: "Test Rider", city: "Test City", password: "local-pass" };
  const driver = { firstName: "Test", lastName: "Driver", city: "Test City",
    password: "local-pass", gosNomer: "000AAA00" };
  for (let retry = 0; retry < 2; retry++) {
    assert.equal((await submitPassengerRegistrationAsync(passenger, auth)).success, true);
  }
  for (let retry = 0; retry < 2; retry++) {
    assert.equal((await submitDriverRegistrationAsync(driver, auth)).success, true);
  }
  for (const [key, transition] of [["paid", confirmDriverTopUpPaymentAsync],
    ["cancelled", failDriverTopUpPaymentAsync]]) {
    const created = await createDriverTopUpPaymentAsync({ amount: 100, idempotencyKey: key }, auth);
    assert.equal(created.success, true);
    const reused = await createDriverTopUpPaymentAsync({ amount: 100, idempotencyKey: key }, auth);
    assert.equal(reused.paymentId, created.paymentId);
    for (let retry = 0; retry < 2; retry++) {
      assert.equal((await transition({ paymentId: created.paymentId }, admin)).success, true);
    }
  }
  const { events } = await listAdminEvents(admin);
  const count = (type) => events.filter((event) => event.type === type).length;
  assert.equal(count("PASSENGER_REGISTERED"), 1);
  assert.equal(count("DRIVER_REGISTERED"), 1);
  assert.equal(count("PAYMENT_CREATED"), 2);
  assert.equal(count("PAYMENT_RECEIVED"), 1);
  assert.equal(count("PAYMENT_CANCELLED"), 1);
  const finalState = await readStoreAsync();
  const deliveries = finalState.notificationDeliveries.filter((delivery) =>
    events.some((event) => event.id === delivery.notificationId));
  assert.equal(deliveries.length, 6);
  assert.ok(deliveries.every((delivery) => delivery.tokenId === "admin-device"));
});
