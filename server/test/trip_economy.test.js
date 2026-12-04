const test = require("node:test"),
  assert = require("node:assert/strict"),
  fs = require("node:fs"),
  os = require("node:os"),
  path = require("node:path");
const dir = fs.mkdtempSync(path.join(os.tmpdir(), "mtaxi-economy-"));
process.env.MTAXI_DATA_DIR = dir;
process.env.MTAXI_STORE = process.env.MTAXI_TEST_POSTGRES_URL
  ? "postgres"
  : "json";
if (process.env.MTAXI_TEST_POSTGRES_URL)
  process.env.DATABASE_URL = process.env.MTAXI_TEST_POSTGRES_URL;
process.env.MTAXI_FCM_ENABLED = "false";
const { readStoreAsync: read, withStoreAsync: write } = require("../src/store");
const {
  createPassengerOrderAsync: create,
  acceptOrderAsync: accept,
  listAvailableDriverOrdersAsync: available,
  cancelPassengerOrderAsync: cancel,
  advanceDriverOrderStatusAsync: advance,
  expirePendingOrderIfNeededAsync: expire,
} = require("../src/orders");
const {
  submitOrderOfferAsync: offer,
  listOrderOffersAsync: list,
  respondOrderOfferAsync: respond,
  getTripTrackingAsync: track,
  rateTripDriverAsync: rate,
} = require("../src/order_offers");
const { adminManageOrderAsync: manage } = require("../src/admin");
const {
  createPassengerTopUpPaymentAsync: topup,
  createDriverTopUpPaymentAsync: driverTopup,
  confirmDriverTopUpPaymentAsync: confirm,
} = require("../src/payments");
const { observeDriverPosition } = require("../src/trip_automation");
const { updateUserPreferencesAsync: preferences } = require("../src/users");
const p = {
    id: "p",
    phone: "+77010000101",
    city: "Железинка",
    roleState: "PASSENGER",
    balance: 1000,
    passengerBonusBalance: 200,
  },
  d = {
    id: "d",
    phone: "+77010000102",
    isDriver: true,
    statusDriver: "approved",
    roleState: "DRIVER_ONLINE",
    driverOnLine: true,
    balance: 1000,
    bonusBalance: 1000,
    displayName: "Водитель",
  },
  a = { id: "a", role: "admin", isAdmin: true },
  x = { id: "x", phone: "+77010000103", balance: 0 };
const auth = (user) => ({ user }),
  u = (s, id) => s.users.find((v) => v.id === id);
const make = (extra = {}) =>
  create(
    {
      type: "taxi",
      city: "Железинка",
      ot: "Абая 1",
      kuda: "Абая 10",
      price: 500,
      ...extra,
    },
    auth(p),
  );
const args = (o) => ({ orderDocPath: o.orderDocPath });
const status = (o, nextStatus) => advance({ ...args(o), nextStatus }, auth(d));
async function finish(o) {
  for (const n of [3, 4, 5]) assert.equal((await status(o, n)).success, true);
}
test.before(async () => {
  if (process.env.MTAXI_TEST_POSTGRES_URL)
    await require("../scripts/apply_schema").applySchema();
});
test.beforeEach(() =>
  write((s) => {
    s.users = structuredClone([p, d, a, x]);
    s.orders = [];
    s.ledger = [];
    s.payments = [];
    s.withdrawals = [];
    s.notifications = [];
    s.notificationDeliveries = [];
    s.fcmTokens = [];
    s.settings = {
      orderCommissionPercent: 10,
      passengerBonusPercent: 2,
      passengerBonusSpendPercent: 100,
      driverBonusEnabled: false,
    };
  }),
);
test.after(() => fs.rmSync(dir, { recursive: true, force: true }));
test("minimum fare and insufficient wallet are atomic", async () => {
  for (const price of [0, 499, -500, 500.5, "bad", 10000001])
    assert.equal((await make({ price })).code, "PRICE_MINIMUM");
  assert.equal(
    (
      await make({
        price: 1500,
        paymentMode: "wallet",
        usePassengerBonuses: true,
      })
    ).code,
    "PASSENGER_BALANCE_INSUFFICIENT",
  );
  const s = await read();
  assert.equal(u(s, "p").balance, 1000);
  assert.equal(u(s, "p").passengerBonusBalance, 200);
  assert.equal(s.orders.length, 0);
  assert.equal(s.ledger.length, 0);
});
test("mixed wallet and bonus payment credits driver cash and cashback exactly once", async () => {
  const o = await make({ paymentMode: "wallet", usePassengerBonuses: true });
  let s = await read();
  assert.equal(u(s, "p").balance, 700);
  assert.equal(u(s, "p").passengerBonusBalance, 0);
  assert.equal(s.orders[0].cashToDriver, 0);
  assert.equal((await accept(args(o), auth(d))).accepted, true);
  assert.equal((await status(o, 5)).code, "ORDER_STATUS_SEQUENCE_REQUIRED");
  await finish(o);
  s = await read();
  assert.equal(u(s, "d").balance, 1500);
  assert.equal(u(s, "d").bonusBalance, 950);
  assert.equal(u(s, "p").passengerBonusBalance, 10);
  assert.equal((await status(o, 5)).success, false);
  assert.equal(
    s.ledger.filter((v) => v.type === "passenger_trip_payment").length,
    1,
  );
});
test("full bonus fare is permitted and driver receives withdrawable cash", async () => {
  await write((s) => {
    u(s, "p").passengerBonusBalance = 500;
  });
  const o = await make({ usePassengerBonuses: true });
  await accept(args(o), auth(d));
  await finish(o);
  const s = await read();
  assert.equal(s.orders[0].cashToDriver, 0);
  assert.equal(u(s, "d").balance, 1500);
  assert.equal(u(s, "d").bonusBalance, 950);
  assert.equal(u(s, "p").balance, 1000);
});
test("only owner can cancel; reserve and commission refund once", async () => {
  const o = await make({ paymentMode: "wallet", usePassengerBonuses: true });
  await accept(args(o), auth(d));
  assert.equal((await cancel(args(o), auth(x))).code, "ORDER_FORBIDDEN");
  for (let i = 0; i < 2; i++)
    assert.equal((await cancel(args(o), auth(p))).success, true);
  const s = await read();
  assert.equal(u(s, "p").balance, 1000);
  assert.equal(u(s, "p").passengerBonusBalance, 200);
  assert.equal(u(s, "d").bonusBalance, 1000);
  assert.equal(
    s.ledger.filter((v) => v.type === "passenger_trip_refund").length,
    1,
  );
});
test("started trip cannot be cancelled, reopened or rolled back even by admin", async () => {
  const o = await make({ paymentMode: "wallet", usePassengerBonuses: true });
  await accept(args(o), auth(d));
  await status(o, 3);
  await status(o, 4);
  assert.equal((await cancel(args(o), auth(p))).code, "TRIP_ALREADY_STARTED");
  for (const action of ["cancel", "reopen", "setstatus"])
    assert.equal(
      (await manage({ ...args(o), action, targetStatus: 6 }, auth(a))).success,
      false,
    );
  const s = await read();
  assert.equal(s.orders[0].status, 4);
  assert.equal(u(s, "p").balance, 700);
  assert.equal(u(s, "d").bonusBalance, 950);
  assert.equal(s.ledger.filter((v) => v.type.includes("refund")).length, 0);
});
test("expiry returns funds and reopen reserves again", async () => {
  const o = await make({ paymentMode: "wallet", usePassengerBonuses: true });
  await expire({ ...args(o), ttlMinutes: 0 }, auth(p));
  assert.equal(u(await read(), "p").balance, 1000);
  assert.equal(
    (await manage({ ...args(o), action: "reopen" }, auth(a))).success,
    true,
  );
  assert.equal(u(await read(), "p").balance, 700);
  await cancel(args(o), auth(p));
  assert.equal(u(await read(), "p").balance, 1000);
});
test("counteroffer needs owner acceptance and atomically reprices reservation", async () => {
  const o = await make({ paymentMode: "wallet", usePassengerBonuses: true });
  const r = await offer({ ...args(o), price: 700 }, auth(d));
  assert.equal(r.success, true);
  assert.equal(r.offer.rating, null);
  assert.equal(r.offer.etaMinutes, null);
  assert.equal((await read()).orders[0].status, 0);
  assert.equal((await list(args(o), auth(x))).success, false);
  assert.equal(
    (await respond({ ...args(o), offerId: r.offer.id, accept: true }, auth(x)))
      .success,
    false,
  );
  for (let i = 0; i < 2; i++)
    assert.equal(
      (
        await respond(
          { ...args(o), offerId: r.offer.id, accept: true },
          auth(p),
        )
      ).accepted,
      true,
    );
  let s = await read();
  assert.equal(s.orders[0].price, 700);
  assert.equal(u(s, "p").balance, 500);
  assert.equal(u(s, "d").bonusBalance, 930);
  await finish(o);
  s = await read();
  assert.equal(u(s, "d").balance, 1700);
  assert.equal(u(s, "p").passengerBonusBalance, 14);
});
test("unaffordable counteroffer rolls back balances, price and ledger", async () => {
  const o = await make({ paymentMode: "wallet", usePassengerBonuses: true });
  const r = await offer({ ...args(o), price: 2000 }, auth(d)),
    before = await read();
  assert.equal(
    (await respond({ ...args(o), offerId: r.offer.id, accept: true }, auth(p)))
      .code,
    "PASSENGER_BALANCE_INSUFFICIENT",
  );
  const after = await read();
  assert.deepEqual(after.ledger, before.ledger);
  assert.equal(u(after, "p").balance, u(before, "p").balance);
  assert.equal(after.orders[0].price, 500);
  assert.equal(after.orders[0].status, 0);
});
test("expired offer cannot be accepted; direct accept closes proposals", async () => {
  const o = await make(),
    r = await offer({ ...args(o), price: 600 }, auth(d));
  await write((s) => {
    s.orders[0].offers[0].expiresAt = new Date(0).toISOString();
  });
  assert.equal(
    (await respond({ ...args(o), offerId: r.offer.id, accept: true }, auth(p)))
      .code,
    "OFFER_EXPIRED",
  );
  assert.equal((await accept(args(o), auth(d))).accepted, true);
  assert.deepEqual((await list(args(o), auth(p))).offers, []);
});
test("passenger Kaspi request credits cash only after admin confirms and only once", async () => {
  const params = {
    amount: 2000,
    kaspiPhone: "+77010000101",
    idempotencyKey: "passenger-topup",
  };
  assert.equal(
    (await driverTopup(params, auth(p))).code,
    "DRIVER_PROFILE_REQUIRED",
  );
  const r = await topup(params, auth(p));
  assert.equal(r.success, true);
  assert.equal(u(await read(), "p").balance, 1000);
  assert.equal(
    (await confirm({ paymentId: r.paymentId }, auth(p))).code,
    "ADMIN_REQUIRED",
  );
  for (let i = 0; i < 2; i++)
    assert.equal(
      (await confirm({ paymentId: r.paymentId }, auth(a))).success,
      true,
    );
  assert.equal(u(await read(), "p").balance, 3000);
});
test("tracking is private and fresh; rating is once after completion", async () => {
  const o = await make();
  await accept(args(o), auth(d));
  assert.equal((await track(args(o), auth(x))).success, false);
  await preferences(
    { coords: { latitude: 53, longitude: 75, accuracy: 10 } },
    auth(d),
  );
  assert.ok((await track(args(o), auth(p))).driverPosition);
  await write((s) => {
    u(s, "d").coordsUpdatedAt = new Date(0).toISOString();
  });
  assert.equal((await track(args(o), auth(p))).driverPosition, null);
  assert.equal((await rate({ ...args(o), stars: 5 }, auth(p))).success, false);
  await finish(o);
  for (let i = 0; i < 2; i++)
    assert.equal((await rate({ ...args(o), stars: 4 }, auth(p))).success, true);
  assert.equal(u(await read(), "d").ratingCount, 1);
  assert.equal(u(await read(), "d").ratingTotal, 4);
});
test("15 seconds of continuous accurate position triggers arrival then departure", () => {
  const driver = { id: "d", activeDriverOrderId: "t" },
    o = {
      id: "t",
      driverId: "d",
      status: 2,
      fromPoint: { latitude: 53, longitude: 75 },
    },
    s = { orders: [o] },
    changes = [];
  const apply = (status) => {
      o.status = status;
      changes.push(status);
      return { success: true };
    },
    near = { latitude: 53, longitude: 75, accuracy: 10 },
    far = { latitude: 53.0012, longitude: 75, accuracy: 10 };
  for (const ms of [0, 8000, 16000])
    observeDriverPosition(s, driver, near, apply, 100000 + ms);
  assert.deepEqual(changes, [3]);
  for (const ms of [24000, 32000, 40000])
    observeDriverPosition(s, driver, far, apply, 100000 + ms);
  assert.deepEqual(changes, [3, 4]);
});
test("bad GPS accuracy and teleport reset automatic status timers", () => {
  for (const bad of [
    { latitude: 53, longitude: 75, accuracy: 200 },
    { latitude: 54, longitude: 75, accuracy: 10 },
  ]) {
    const driver = { id: "d", activeDriverOrderId: "t" },
      o = {
        id: "t",
        driverId: "d",
        status: 2,
        fromPoint: { latitude: 53, longitude: 75 },
      },
      s = { orders: [o] },
      apply = () => {
        throw Error("must not transition");
      };
    observeDriverPosition(
      s,
      driver,
      { latitude: 53, longitude: 75, accuracy: 10 },
      apply,
      100000,
    );
    observeDriverPosition(s, driver, bad, apply, 108000);
    observeDriverPosition(s, driver, bad, apply, 116000);
    assert.equal(o.status, 2);
  }
});
test("manual arrival and start are available without a GPS fix", async () => {
  const o = await make({ from: { latitude: 53, longitude: 75 } });
  await accept(args(o), auth(d));
  assert.equal((await status(o, 3)).success, true);
  assert.equal((await status(o, 3)).success, true);
  assert.equal((await status(o, 4)).success, true);
});

test("admin edits cashback percent; invalid percentages and non-admin changes are refused", async () => {
  const { updateRuntimeSettingsAsync: update } = require("../src/settings");
  assert.equal(
    (await update({ fields: { passengerBonusPercent: 5 } }, auth(p))).success,
    false,
  );
  assert.equal((await update({fields:{passengerBonusPercent:101}},auth(a))).code,'SETTING_INVALID');
  assert.equal(
    (
      await update(
        {
          fields: { passengerBonusPercent: 5, passengerBonusSpendPercent: 100 },
        },
        auth(a),
      )
    ).success,
    true,
  );
  const o = await make();
  await accept(args(o), auth(d));
  await finish(o);
  assert.equal(u(await read(), "p").passengerBonusBalance, 225);
});

test("account deletion cannot bypass an assigned trip or erase escrow", async () => {
  const { deleteCurrentAccountDeepAsync: remove } = require("../src/users");
  const o = await make({ paymentMode: "wallet" });
  await accept(args(o), auth(d));
  for (const who of [p, d])
    assert.equal(
      (await remove({}, auth(who))).code,
      "ACTIVE_TRIP_ACCOUNT_DELETE_DENIED",
    );
  assert.equal((await read()).orders.length, 1);
});

test('concurrent acceptances assign one driver and charge only one commission', async()=>{
  const o=await make({paymentMode:'wallet',usePassengerBonuses:true});
  await write(s=>s.users.push({...d,id:'d2',phone:'+77010000109'}));
  const one=await offer({...args(o),price:600},auth(d)),two=await offer({...args(o),price:700},auth({id:'d2'}));
  assert.equal((await read()).notifications.filter(n=>n.type==='DRIVER_PRICE_OFFER').length,2);
  const results=await Promise.all([one,two].map(r=>respond({...args(o),offerId:r.offer.id,accept:true},auth(p))));
  assert.equal(results.filter(r=>r.accepted).length,1);
  const s=await read();assert.equal(s.ledger.filter(e=>e.type==='order_commission').length,1);
  assert.equal(u(s,'p').balance,1000-(s.orders[0].price-200));
});
test('insufficient driver commission rolls back a repriced reservation',async()=>{
 const o=await make({paymentMode:'wallet',usePassengerBonuses:true});const r=await offer({...args(o),price:700},auth(d));
 await write(s=>{u(s,'d').balance=0;u(s,'d').bonusBalance=0;});const before=await read();
 const result = await respond({...args(o),offerId:r.offer.id,accept:true},auth(p));
 assert.equal(result.code,'OFFER_UNAVAILABLE');
 assert.equal(result.requiredBalance, undefined);
 assert.equal(result.balance, undefined);
 const after=await read();assert.equal(u(after,'p').balance,u(before,'p').balance);assert.equal(after.orders[0].price,500);assert.deepEqual(after.ledger,before.ledger);
});

test('driver counteroffer lasts 30 seconds and expiry never changes money or assigns the order', async () => {
  const o = await make();
  const before = await read();
  const result = await offer({...args(o),price:700},auth(d));
  assert.equal(result.success,true);
  const life=Date.parse(result.offer.expiresAt)-Date.parse(result.offer.createdAt);
  assert.ok(life>=30000&&life<=30005);
  const own=await list(args(o),auth(d));
  assert.equal(own.success,true);assert.equal(own.offers.length,1);assert.equal(own.offers[0].driverId,d.id);
  assert.equal((await list(args(o),auth(x))).code,'ORDER_FORBIDDEN');
  await write(s=>{s.orders.find(v=>v.id===o.orderDocPath.split('/').pop()).offers[0].expiresAt=new Date(Date.now()-1).toISOString();});
  assert.equal((await list(args(o),auth(d))).offers[0].status,'expired');
  assert.equal((await respond({...args(o),offerId:result.offer.id,accept:true},auth(p))).code,'OFFER_EXPIRED');
  const after=await read();
  const order=after.orders.find(v=>v.id===o.orderDocPath.split('/').pop());
  assert.equal(order.status,0);assert.equal(order.price,500);assert.ok(!order.driverId);
  assert.equal(u(after,d.id).balance,u(before,d.id).balance);
  assert.equal(u(after,d.id).bonusBalance,u(before,d.id).bonusBalance);
});

test('driver waiting can observe acceptance without seeing competing driver offers', async () => {
  const o=await make();const result=await offer({...args(o),price:700},auth(d));
  assert.equal((await respond({...args(o),offerId:result.offer.id,accept:true},auth(p))).success,true);
  const state=await list(args(o),auth(d));
  assert.equal(state.assignedToCurrentDriver,true);assert.equal(state.orderStatus,2);
  assert.equal(state.offers.length,1);assert.equal(state.offers[0].id,result.offer.id);
});

test('trip chat is participant-only, idempotent under thirty retries and closes at completion', async () => {
  const {sendTripChatAsync:send,listTripChatAsync:listChat}=require('../src/trip_chat');
  const o=await make();await accept(args(o),auth(d));
  const data={...args(o),requestId:'audit-chat-00000001',text:'Я на месте'};
  assert.equal((await send(data,auth(x))).code,'TRIP_CHAT_FORBIDDEN');
  const replies=await Promise.all(Array.from({length:30},()=>send(data,auth(d))));
  assert.equal(replies.every(r=>r.success),true);
  assert.equal(new Set(replies.map(r=>r.messageId)).size,1);
  const history=await listChat(args(o),auth(p));
  assert.equal(history.messages.length,1);assert.equal(history.messages[0].text,data.text);
  await finish(o);
  assert.equal((await send({...data,requestId:'audit-chat-00000002'},auth(d))).code,'TRIP_CHAT_CLOSED');
  assert.equal((await listChat(args(o),auth(p))).code,'TRIP_CHAT_CLOSED');
});

test('thirty moderation and legacy session transitions preserve chosen role and one welcome reward', async () => {
  const {approveDriverAsync}=require('../src/admin');
  const {getSessionBootstrapAsync}=require('../src/session');
  await write(s=>{const driver=u(s,'d');driver.bonusBalance=0;driver.driverWelcomeBonusGranted=false;});
  for(let i=0;i<30;i++) {
    const mode=i%2?'passenger':'driver';
    await write(s=>{Object.assign(u(s,'d'),{statusDriver:'pending',roleState:i%3?'DRIVER_PENDING':'DRIVER_PENDING_REVIEW',driverApplicationId:`audit-application-${i}`,activeMode:mode,preferredClientMode:mode,driverOnLine:true});});
    const result=await approveDriverAsync({userDocPath:'users/d'},auth(a));
    assert.equal(result.success,true);
    const expected=mode==='passenger'?'PASSENGER':'DRIVER_OFFLINE';
    assert.equal(result.user.roleState,expected);
    assert.equal(result.user.driverOnLine,false);
    assert.equal(result.user.bonusBalance,1000);
    await write(s=>{u(s,'d').roleState='DRIVER_PENDING_REVIEW';});
    const session=await getSessionBootstrapAsync({},auth(d));
    assert.equal(session.roleState,expected);
    assert.equal(session.user.bonusBalance,1000);
  }
});

test('accepted counteroffer survives thirty lost driver references and session reloads without another commission', async () => {
 const {getSessionBootstrapAsync}=require('../src/session');
 const o=await make();const proposed=await offer({...args(o),price:700},auth(d));
 assert.equal((await respond({...args(o),offerId:proposed.offer.id,accept:true},auth(p))).accepted,true);
 const initial=await read();const money=u(initial,'d').balance,bonus=u(initial,'d').bonusBalance;
 for(let i=0;i<30;i++) {
  await write(s=>Object.assign(u(s,'d'),{activeDriverOrderId:null,hasActiveDriverOrder:false,roleState:'DRIVER_ONLINE'}));
  const session=await getSessionBootstrapAsync({},auth(d));
  assert.equal(session.activeDriverOrderRef,o.orderDocPath);
  assert.equal(session.roleState,'DRIVER_ON_TRIP');
  assert.equal(session.user.balance,money);assert.equal(session.user.bonusBalance,bonus);
  const state=await list(args(o),auth(d));assert.equal(state.assignedToCurrentDriver,true);
 }
 const final=await read();assert.equal(final.orders[0].driverId,d.id);
 assert.equal(final.ledger.filter(x=>x.type==='order_commission').length,1);
});

test("a dual-role account cannot see, take or bid on its own ride", async () => {
  await write((s) => Object.assign(u(s, p.id), {
    isDriver: true, statusDriver: "approved", driverOnLine: true,
    roleState: "DRIVER_ONLINE",
  }));
  const passenger = await preferences({ targetRoleState: "PASSENGER" }, auth(p));
  assert.equal(passenger.user.driverOnLine, false);
  const order = await make();
  assert.equal(order.success, true);
  const notification = (await read()).notifications.find((n) =>
    n.type === "ORDER_CREATED" && n.orderId === order.orderDocPath.split("/").pop());
  assert.ok(notification.excludeUserIds.includes(p.id));
  await preferences({ targetRoleState: "DRIVER_ONLINE" }, auth(p));
  assert.ok(!(await available({}, auth(p))).orders.some((entry) => entry.id === order.orderDocPath.split("/").pop()));
  assert.equal((await accept(args(order), auth(p))).code, "OWN_ORDER_FORBIDDEN");
  assert.equal((await offer({ ...args(order), price: 600 }, auth(p))).success, false);
  const stored = await read();
  assert.equal(stored.orders.find((entry) => entry.id === order.orderDocPath.split("/").pop()).status, 0);
  assert.equal(stored.ledger.filter((entry) => entry.type === "order_commission").length, 0);
});

test("a new session goes offline unless the driver has an assigned trip", async () => {
  await preferences({ targetRoleState: "DRIVER_ONLINE" }, auth(d));
  const entry = await preferences({ resetDriverAvailabilityOnEntry: true }, auth(d));
  assert.equal(entry.user.driverOnLine, false);
  assert.equal(entry.user.roleState, "DRIVER_OFFLINE");
  await preferences({ targetRoleState: "DRIVER_ONLINE" }, auth(d));
  const order = await make();
  assert.equal((await accept(args(order), auth(d))).accepted, true);
  const resuming = await preferences({ resetDriverAvailabilityOnEntry: true }, auth(d));
  assert.equal(resuming.user.roleState, "DRIVER_ON_TRIP");
});


test("cash balance below 100 removes driver availability and blocks orders until top-up", async () => {
  const order = await make({ price: 600 });
  await write((s) => Object.assign(u(s, d.id), {
    balance: 53, bonusBalance: 1000, driverOnLine: true, roleState: "DRIVER_ONLINE",
  }));
  assert.equal((await preferences({ targetRoleState: "DRIVER_ONLINE" }, auth(d))).code,
    "DRIVER_MINIMUM_BALANCE");
  let driver = u(await read(), d.id);
  assert.equal(driver.driverOnLine, false);
  assert.equal(driver.roleState, "DRIVER_OFFLINE");
  assert.deepEqual((await available({}, auth(d))).orders, []);
  assert.equal((await accept(args(order), auth(d))).code, "DRIVER_MINIMUM_BALANCE");
  assert.equal((await offer({ ...args(order), price: 900 }, auth(d))).success, false);
  const payment = await driverTopup({ amount: 500, method: "kaspi_manual",
    kaspiPhone: "87011234567", idempotencyKey: "availability-topup" }, auth(d));
  assert.equal((await confirm({ paymentId: payment.paymentId }, auth(a))).success, true);
  driver = u(await read(), d.id);
  assert.equal(driver.balance, 553);
  assert.equal(driver.driverOnLine, false);
  assert.equal((await preferences({ targetRoleState: "DRIVER_ONLINE" }, auth(d))).success, true);
  assert.equal((await accept(args(order), auth(d))).accepted, true);
});

test("commission can take a driver off duty while the assigned trip continues", async () => {
  await write((s) => Object.assign(u(s, d.id), {
    balance: 100, bonusBalance: 0, driverOnLine: true, roleState: "DRIVER_ONLINE",
  }));
  const order = await make({ price: 600 });
  assert.equal((await offer({ ...args(order), price: 1100 }, auth(d))).code,
    "INSUFFICIENT_DRIVER_BALANCE");
  assert.equal((await accept(args(order), auth(d))).accepted, true);
  const driver = u(await read(), d.id);
  assert.equal(driver.driverOnLine, false);
  assert.equal(driver.roleState, "DRIVER_ON_TRIP");
  await finish(order);
  assert.equal(u(await read(), d.id).roleState, "DRIVER_OFFLINE");
});

test("admin dashboard counts monetary commission and only commission refunds in range", async () => {
  const { getMoneyStatsAsync } = require("../src/payments");
  const day = new Date().toISOString();
  await write((s) => {
    u(s, p.id).createdAt = day;
    u(s, d.id).createdAt = day;
    u(s, x.id).createdAt = day;
    s.ledger = [
      { id: "money-charge", type: "order_commission", amount: 100, cashAmount: 40, createdAt: day },
      { id: "bonus-charge", type: "order_commission", amount: 60, cashAmount: 0, createdAt: day },
      { id: "legacy-cash", type: "order_commission", amount: 50, balanceBefore: 100, balanceAfter: 80, createdAt: day },
      { id: "money-refund", type: "order_commission_refund", amount: 80, balanceBefore: 50, balanceAfter: 65, createdAt: day },
      { id: "passenger-refund", type: "passenger_trip_refund", amount: 200, cashAmount: 200, createdAt: day },
      { id: "top-up", type: "driver_top_up", amount: 1000, createdAt: day },
      { id: "out-of-range", type: "order_commission", amount: 1000, cashAmount: 1000, createdAt: new Date(Date.now() - 86400000).toISOString() },
    ].map((entry) => ({ ...entry, userId: d.id }));
  });
  const dates = {
    from: new Date(Date.now() - 3600000).toISOString(),
    to: new Date(Date.now() + 3600000).toISOString(),
  };
  const result = await getMoneyStatsAsync({ ...dates, summaryOnly: true }, auth(a));
  assert.equal(result.totals.cashCommissionCharged, 60);
  assert.equal(result.totals.cashCommissionRefunded, 15);
  assert.equal(result.totals.netCashCommission, 45);
  assert.equal(result.totals.topUps, 1000);
  assert.equal(result.dashboard.newDrivers, 1);
  assert.equal(result.dashboard.newPassengers, 2);
  assert.equal(result.ledger, undefined);
  assert.equal((await getMoneyStatsAsync(dates, auth(p))).success, false);
});

test("administrator can end driver sessions without cancelling an active order", async () => {
  const { adminEndUserSessionsAsync, adminListUsersAsync } = require("../src/admin");
  await preferences({ targetRoleState: "DRIVER_ONLINE" }, auth(d));
  const order = await make();
  assert.equal((await accept(args(order), auth(d))).accepted, true);
  const input = { userDocPath: `users/${d.id}` };
  assert.equal((await adminEndUserSessionsAsync(input, auth(p))).success, false);
  assert.equal((await adminEndUserSessionsAsync(input, auth(a))).success, true);
  const snapshot = await read();
  const driver = u(snapshot, d.id);
  assert.ok(driver.authVersion);
  assert.equal(driver.driverOnLine, false);
  assert.equal(driver.roleState, "DRIVER_ON_TRIP");
  assert.ok(driver.activeDriverOrderId);
  assert.ok(snapshot.auditLogs.some((entry) =>
    entry.action === "adminEndUserSessions" && entry.target === input.userDocPath));
  const found = await adminListUsersAsync({ query: "8 (701) 000-01-02", role: "driver" }, auth(a));
  assert.equal(found.users[0].id, d.id);
});

test("CRM reconciles cash commission, provider differences and manual payouts", async () => {
  const crm = require("../src/admin_crm");
  const now = new Date().toISOString();
  const dates = { from: new Date(Date.now() - 3600000).toISOString(), to: new Date(Date.now() + 3600000).toISOString() };
  const trip = await make();
  const tripId = trip.orderDocPath.split("/").pop();
  await write((s) => {
    u(s, d.id).city = "Железинка";
    s.payments.push({ id: "crm-payment", paymentId: "crm-payment", userId: d.id, status: "pending",
      provider: "kaspi_qr", amount: 600, kaspiPosBankState: "paid", createdAt: now });
    s.withdrawals.push({ id: "crm-withdrawal", withdrawalId: "crm-withdrawal", userId: d.id,
      status: "success", amount: 150, createdAt: now });
    s.ledger.push(
      { id: "crm-cash", type: "order_commission", userId: d.id, orderId: tripId, amount: 40, cashAmount: 30, createdAt: now },
      { id: "crm-unknown", type: "order_commission", userId: d.id, orderId: tripId, amount: 20, createdAt: now },
      { id: "crm-payout", type: "driver_withdrawal", userId: d.id, withdrawalId: "crm-withdrawal", amount: 150, createdAt: now },
    );
  });
  const first = await crm.finance({ ...dates, city: "Железинка" }, auth(a));
  assert.equal(first.totals.mismatches, 1);
  assert.equal(first.totals.unknown, 1);
  assert.equal(first.totals.cash, 30);
  assert.equal((await crm.recordReconciliation({ id: "crm-withdrawal", kind: "withdrawal",
    amount: 150, reference: "OP-456" }, auth(a))).success, true);
  const after = await crm.finance({ ...dates, kind: "withdrawal" }, auth(a));
  assert.equal(after.rows[0].status, "matched");
  assert.equal(after.rows[0].reference, "OP-456");
  assert.equal((await crm.profile({ id: d.id }, auth(a))).count, 3);
  assert.equal((await crm.order({ id: tripId }, auth(a))).commission.length, 2);
});

test("CRM groups failures and guards incident and balance mutations", async () => {
  const crm = require("../src/admin_crm");
  const { queueAdminEventInStore } = require("../src/admin_events");
  const { adminTopUpDriverBalanceAsync } = require("../src/admin");
  const delegated = { ...a, adminPermissions: ["view"] };
  await write((s) => {
    queueAdminEventInStore(s, "LOGIN_CODE_SEND_FAILED", "Ошибка входа", "Ошибка", "crm-fail-1");
    queueAdminEventInStore(s, "LOGIN_CODE_SEND_FAILED", "Ошибка входа", "Ошибка", "crm-fail-2");
  });
  const { incidents } = await crm.incidents({}, auth(delegated));
  const incident = incidents.find((i) => i.type === "LOGIN_CODE_SEND_FAILED");
  assert.equal(incident.count, 2);
  const update = { id: incident.id, status: "working", version: incident.version, owner: a.id, note: "Проверяем канал" };
  assert.equal((await crm.updateIncident(update, auth(delegated))).code, "ADMIN_PERMISSION_REQUIRED");
  assert.equal((await crm.updateIncident(update, auth(a))).success, true);
  assert.equal((await crm.updateIncident(update, auth(a))).success, false);
  const changed = (await crm.incidents({}, auth(a))).incidents.find((i) => i.id === incident.id);
  assert.equal(changed.status, "working");
  assert.equal(changed.history[0].note, "Проверяем канал");
  const balance = { userDocPath: "users/d", targetBalance: 1200 };
  assert.equal((await adminTopUpDriverBalanceAsync(balance, auth(a))).code, "BALANCE_REASON_REQUIRED");
  assert.equal((await adminTopUpDriverBalanceAsync({ ...balance, reason: "Сверено по выписке", expectedBalance: 100 }, auth(a))).code, "BALANCE_CHANGED");
  assert.equal((await adminTopUpDriverBalanceAsync({ ...balance, reason: "Сверено по выписке", expectedBalance: 1000 }, auth(a))).success, true);
});

test("overdue critical CRM incidents escalate once until an administrator reacts", async () => {
  const { escalateIncidents } = require("../src/admin_incidents");
  const { queueAdminEventInStore } = require("../src/admin_events");
  await write((s) => {
    const queued = queueAdminEventInStore(s, "WHATSAPP_DISCONNECTED", "Связь прервалась", "Проверьте канал", "crm-disconnect");
    queued.notification.createdAt = new Date(Date.now() - 16 * 60000).toISOString();
  });
  await escalateIncidents();
  await escalateIncidents();
  const notifications = (await read()).notifications.filter((e) => e.type === "ADMIN_INCIDENT_ESCALATED");
  assert.equal(notifications.length, 1);
  assert.equal(notifications[0].dataPayload.initialPageName, "adminCrm");
});
