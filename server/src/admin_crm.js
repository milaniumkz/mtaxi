const { commissionCash } = require("./commission_cash");
const { readStoreAsync, withStoreAsync } = require("./store");
const { requireAdmin, addAudit } = require("./admin");
const { asDate, asNumber, dateInRange, normalizeString } = require("./utils/values");
const { buildIncidents } = require("./admin_incidents");

const permissions = ["view", "balance", "moderation"];
const denied = () => ({ success: false, code: "ADMIN_PERMISSION_REQUIRED", error: "Недостаточно прав для этой операции" });
function canManage(auth, permission) {
  const user = auth?.user;
  return user?.role === "admin" && !user.blocked &&
    (!Array.isArray(user.adminPermissions) || user.adminPermissions.includes(permission));
}

const statusError = () => ({ success: false, code: "NOT_FOUND", error: "Запись не найдена" });
const asLimit = (value) => Math.min(200, Math.max(1, Math.trunc(asNumber(value) || 50)));
const asOffset = (value) => Math.max(0, Math.trunc(asNumber(value) || 0));
const scoped = (tables) => readStoreAsync({ tables });
const match = (where, ...values) => ({ where, values });
function allowed(auth, ...required) {
  return requireAdmin(auth) || (required.every((role) => canManage(auth, role)) ? null : denied());
}

async function profile(data, auth) {
  const gate = allowed(auth, "view");
  if (gate) return gate;
  const id = normalizeString(data.id);
  if (!id) return statusError();
  const actor = match("user_id=$1", id);
  const store = await scoped({
    users: match("id=$1", id), orders: match("user_id=$1 OR driver_id=$1", id),
    support_chats: actor, ledger: actor, fcm_tokens: actor,
  });
  const user = store.users.find((entry) => entry.id === id);
  if (!user) return statusError();
  const items = [
    ...store.orders.filter((o) => o.userId === id || o.driverId === id).map((o) => ({
      kind: "order", id: o.id, time: o.updatedAt || o.createdAt, status: o.status,
      title: [o.ot, o.kuda].filter(Boolean).join(" → "), amount: o.price,
    })),
    ...store.chats.filter((c) => c.userId === id).map((c) => ({
      kind: "support", id: c.id, time: c.updatedAt || c.createdAt, title: c.lastMessage,
    })),
    ...store.ledger.filter((e) => e.userId === id).map((e) => ({
      kind: "ledger", id: e.orderId || e.id, time: e.createdAt, title: e.type, amount: e.amount,
    })),
    ...store.fcmTokens.filter((t) => t.userId === id).map((t) => ({
      kind: "device", id: t.id, time: t.updatedAt || t.createdAt,
      title: t.deviceType, status: t.disabled ? "disabled" : "enabled",
    })),
  ].sort((a, b) => (Date.parse(b.time) || 0) - (Date.parse(a.time) || 0));
  const offset = asOffset(data.offset);
  return { success: true, profile: { id, name: user.displayName, city: user.city, phone: user.phone,
    balance: user.balance, blocked: user.blocked }, items: items.slice(offset, offset + asLimit(data.limit)), count: items.length };
}

async function order(data, auth) {
  const gate = allowed(auth, "view");
  if (gate) return gate;
  const id = normalizeString(data.id);
  if (!id) return statusError();
  const store = await scoped({ orders: match("id=$1", id), ledger: match("order_id=$1", id),
    audit_logs: match("target=$1 OR target=$2", `order/${id}`, `orders/${id}`) });
  const o = store.orders.find((entry) => entry.id === id);
  if (!o) return statusError();
  const history = [
    ...[["Создан", o.createdAt || o.date], ["Водитель назначен", o.acceptedAt],
      ["Водитель прибыл", o.driverArrivedAt || o.arrivedAt], ["Поездка начата", o.tripStartedAt || o.startedAt],
      ["Поездка завершена", o.completedAt], ["Заказ отменён", o.cancelledAt],
      ["Срок поиска истёк", o.expiredAt]].filter(([, time]) => time).map(([title, time]) => ({ title, time })),
    ...store.auditLogs.filter((e) => e.target === `order/${id}` || e.target === `orders/${id}`)
      .map((e) => ({ title: e.extra?.action, time: e.createdAt, status: e.after?.status, reason: e.extra?.reason })),
  ].sort((a, b) => Date.parse(b.time) - Date.parse(a.time));
  const commission = store.ledger.filter((e) => e.orderId === id && ["order_commission", "order_commission_refund"].includes(e.type))
    .map((e) => {
      const cash = commissionCash(e);
      return { time: e.createdAt, type: e.type, amount: e.amount, cash,
        bonus: e.bonusAmount ?? (cash == null ? null : Number(e.amount) - cash) };
    });
  return { success: true, order: { id, from: o.ot, to: o.kuda, status: o.status, price: o.price,
    passenger: o.userId, driver: o.driverId, cancelledBy: o.cancelledBy, cancelStage: o.cancelStage,
    reason: o.cancellationReason || o.cancelReason }, history, commission };
}

async function finance(data, auth) {
  const gate = allowed(auth, "view");
  if (gate) return gate;
  const from = asDate(data.from), to = asDate(data.to);
  if (!from || !to || from > to) return { success: false, error: "Укажите корректный период" };
  const store = await scoped({ orders: true, payments: true, withdrawals: true, ledger: true, users: true, audit_logs: match("action=$1", "adminCrmPaymentReconciled") });
  const city = normalizeString(data.city).toLowerCase(), method = normalizeString(data.method);
  const cities = new Map(store.users.map((u) => [u.id, u.city || ""]));
  const orders = new Map(store.orders.map((o) => [o.id, o]));
  const ledger = new Map();
  for (const e of store.ledger) {
    for (const id of [e.paymentId, e.withdrawalId].filter(Boolean)) {
      const list = ledger.get(id) || [];
      list.push(e);
      ledger.set(id, list);
    }
  }
  const evidence = new Map();
  for (const audit of store.auditLogs) {
    if (audit.action !== "adminCrmPaymentReconciled") continue;
    if (!evidence.has(audit.target) || Date.parse(audit.createdAt) > Date.parse(evidence.get(audit.target).createdAt)) {
      evidence.set(audit.target, audit);
    }
  }
  const paymentRows = store.payments.filter((p) => !String(p.provider).endsWith("_test")).map((p) => {
    const id = p.paymentId || p.id;
    const entries = ledger.get(id) || [];
    const total = entries.filter((e) => ["driver_top_up", "passenger_top_up"].includes(e.type))
      .reduce((sum, e) => sum + Number(e.amount || 0), 0);
    const confirmed = ["confirmed", "paid", "success"].includes(p.status);
    const proof = evidence.get(`payment/${id}`);
    const bank = p.kaspiPosBankState || (entries.some((e) => e.source === "kassa24_callback") ? "paid" : null);
    const verified = bank || proof;
    const recorded = Number(p.amount || 0);
    const mismatch = confirmed ? total !== recorded || (bank && bank !== "paid") :
      total !== 0 || bank === "paid";
    return { kind: "payment", id, userId: p.userId, city: cities.get(p.userId), method: p.provider,
      time: p.createdAt, state: p.status, bank: bank || (proof ? "paid" : null),
      checkedAt: p.kaspiPosCheckedAt || proof?.createdAt, reference: proof?.after?.reference,
      canRecord: confirmed && !bank,
      canCheck: ["kaspi_manual", "kaspi_qr"].includes(p.provider) && !!p.kaspiPosOperationId,
      amount: recorded, ledger: total, status: mismatch || (proof && asNumber(proof.after?.amount) !== recorded) ? "mismatch" : verified ? "matched" : "manual" };
  });
  const withdrawalRows = store.withdrawals.map((w) => {
    const id = w.withdrawalId || w.id;
    const total = (ledger.get(id) || []).filter((e) => e.type === "driver_withdrawal")
      .reduce((sum, e) => sum + Number(e.amount || 0), 0);
    const expected = ["success", "approved"].includes(w.status) ? Number(w.amount) : 0;
    const proof = evidence.get(`withdrawal/${id}`);
    return { kind: "withdrawal", id, userId: w.userId, city: cities.get(w.userId), method: "withdrawal",
      time: w.createdAt, state: w.status, amount: w.amount, ledger: total,
      canRecord: expected > 0, reference: proof?.after?.reference,
      checkedAt: proof?.createdAt, bank: proof ? "paid" : null,
      status: total !== expected || (proof && asNumber(proof.after?.amount) !== expected) ? "mismatch" : proof ? "matched" : "manual" };
  });
  const commissionRows = store.ledger.filter((e) => ["order_commission", "order_commission_refund"].includes(e.type)).map((e) => {
    const trip = orders.get(e.orderId);
    const cash = commissionCash(e);
    return { kind: "commission", id: e.id, orderId: e.orderId, userId: e.userId,
      city: trip?.city || cities.get(e.userId), method: trip?.paymentMode || "cash", time: e.createdAt,
      state: e.type, amount: e.amount, cash, status: cash == null ? "unknown_cash" : "matched" };
  });
  const configuredCities = [...new Set([...cities.values(), ...store.orders.map((o) => o.city)].filter(Boolean))].sort((a, b) => a.localeCompare(b, "ru"));
  const all = [...paymentRows, ...withdrawalRows, ...commissionRows];
  const methods = [...new Set(all.map((r) => r.method).filter(Boolean))].sort();
  const rows = all.filter((r) => dateInRange(r.time, from, to) &&
    (!city || r.city?.toLowerCase() === city) && (!method || r.method === method) &&
    (!data.kind || r.kind === data.kind) && (!data.status || r.status === data.status))
    .sort((a, b) => Date.parse(b.time) - Date.parse(a.time));
  const totals = rows.reduce((t, r) => {
    if (r.kind === "commission" && r.cash != null) t.cash += r.cash * (r.state === "order_commission_refund" ? -1 : 1);
    if (r.status === "mismatch") t.mismatches++;
    if (r.status === "unknown_cash") t.unknown++;
    if (r.kind === "payment") t.payments += r.ledger;
    if (r.kind === "withdrawal") t.withdrawals += r.ledger;
    return t;
  }, { cash: 0, mismatches: 0, unknown: 0, payments: 0, withdrawals: 0 });
  return { success: true, rows: rows.slice(asOffset(data.offset), asOffset(data.offset) + asLimit(data.limit)),
    count: rows.length, totals, cities: configuredCities, methods };
}

async function recordReconciliation(data, auth) {
  const gate = allowed(auth, "view", "balance");
  if (gate) return gate;
  const id = normalizeString(data.id);
  const kind = data.kind;
  const reference = normalizeString(data.reference);
  const amount = asNumber(data.amount);
  if (!id || !["payment", "withdrawal"].includes(kind) ||
      reference.length < 3 || reference.length > 120 || amount == null || amount <= 0) {
    return { success: false, error: "Укажите сумму по выписке и номер банковской операции" };
  }
  return withStoreAsync((store) => {
    const record = kind === "payment" ? store.payments.find((p) => (p.paymentId || p.id) === id) :
      store.withdrawals.find((w) => (w.withdrawalId || w.id) === id);
    if (!record || !["paid", "success", "approved", "confirmed"].includes(record.status)) return statusError();
    const target = `${kind}/${id}`;
    const previous = store.auditLogs.filter((entry) => entry.action === "adminCrmPaymentReconciled" && entry.target === target)
      .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt))[0];
    if (previous?.after?.reference === reference && previous.after.amount === amount) return { success: true };
    addAudit(store, auth, "adminCrmPaymentReconciled", target, previous?.after || null, { amount, reference });
    return { success: true };
  });
}

async function checkPayment(data, auth) {
  const gate = allowed(auth, "view");
  if (gate) return gate;
  const id = normalizeString(data.id);
  if (!id) return statusError();
  const store = await scoped({ payments: match("payment_id=$1", id) });
  const payment = store.payments.find((p) => p.paymentId === id);
  const service = require("./kaspi_pos").kaspiService();
  if (payment?.provider === "kaspi_qr") return service.checkPaymentLink({ paymentId: id }, auth);
  if (payment?.provider === "kaspi_manual") return service.checkInvoice({ paymentId: id }, auth);
  return { success: false, error: "Для этой оплаты доступна ручная сверка" };
}

async function incidents(_data, auth) {
  const gate = allowed(auth, "view");
  if (gate) return gate;
  const store = await scoped({ users: match("role=$1", "admin"), notifications: match("data->'dataPayload'->>'adminOperational'='true'"), audit_logs: match("action=$1", "adminIncidentUpdate"), notification_deliveries: match("status=$1", "failed") });
  const admins = store.users.filter((u) => u.role === "admin" && !u.blocked).map((u) => ({ id: u.id, name: u.displayName || u.phone || u.id }));
  return { success: true, incidents: buildIncidents(store), admins };
}

async function updateIncident(data, auth) {
  const gate = allowed(auth, "view", "moderation");
  if (gate) return gate;
  const status = normalizeString(data.status);
  const note = normalizeString(data.note);
  const owner = normalizeString(data.owner);
  if (!["open", "working", "resolved"].includes(status) || note.length < 3 || note.length > 1000) {
    return { success: false, error: "Укажите статус и комментарий от 3 до 1000 символов" };
  }
  return withStoreAsync((store) => {
    const current = buildIncidents(store).find((item) => item.id === data.id);
    if (!current) return statusError();
    if (owner && !store.users.some((u) => u.id === owner && u.role === "admin" && !u.blocked)) return statusError();
    if (current.version !== (data.version || "")) return { success: false, error: "Инцидент изменился. Обновите список." };
    addAudit(store, auth, "adminIncidentUpdate", current.id, { status: current.status, owner: current.owner },
      { status, owner }, { note, occurrence: current.latestEventId });
    return { success: true };
  });
}

async function setPermissions(data, auth) {
  const gate = requireAdmin(auth) || (Array.isArray(auth?.user?.adminPermissions) ? denied() : null);
  if (gate) return gate;
  if (auth.user.id === data.id) return { success: false, error: "Свои права можно изменить из другой полной учётной записи" };
  const requested = data.permissions;
  if (requested !== null && (!Array.isArray(requested) || requested.some((p) => !permissions.includes(p)))) return denied();
  return withStoreAsync((store) => {
    const target = store.users.find((u) => u.id === data.id && u.role === "admin");
    if (!target) return statusError();
    const before = target.adminPermissions ?? null;
    if (requested === null) delete target.adminPermissions;
    else target.adminPermissions = [...new Set(requested)];
    addAudit(store, auth, "adminCrmPermissions", `users/${target.id}`, before, target.adminPermissions ?? null);
    return { success: true };
  });
}

async function health(_data, auth) {
  const gate = allowed(auth, "view");
  if (gate) return gate;
  const [store, database, kaspi] = await Promise.all([
    scoped({ notification_deliveries: match("created_at >= now() - interval '24 hours' OR status = 'queued'") }),
    require("./store").storeHealth(),
    require("./kaspi_pos").kaspiService().getStatus({}, auth),
  ]);
  const now = Date.now();
  const recent = store.notificationDeliveries.filter((d) => now - Date.parse(d.createdAt) <= 86400000);
  const pending = store.notificationDeliveries.filter((d) => d.status === "queued");
  const oldest = pending.map((d) => Date.parse(d.createdAt)).filter(Number.isFinite)
    .reduce((minimum, stamp) => Math.min(minimum, stamp), now);
  return { success: true, checkedAt: new Date(now).toISOString(), database: database.ok === true,
    whatsapp: require("./whatsapp").status().state, kaspi: {
      enabled: kaspi.status?.enabled, connected: kaspi.status?.connected,
      active: kaspi.status?.connectionActive, checkedAt: kaspi.status?.lastCheckedAt,
    }, push: { pending: pending.length, failed: recent.filter((d) => d.status === "failed").length,
      sent: recent.filter((d) => d.status === "sent").length,
      oldest: pending.length ? new Date(oldest).toISOString() : null } };
}

async function access(_data, auth) {
  const gate = requireAdmin(auth);
  if (gate) return gate;
  const full = !Array.isArray(auth.user.adminPermissions);
  const admins = full ? (await scoped({ users: match("role=$1", "admin") })).users
    .filter((u) => u.role === "admin" && u.id !== auth.user.id)
    .map((u) => ({ id: u.id, name: u.displayName || u.phone || u.id, permissions: u.adminPermissions ?? null })) : [];
  return { success: true, full, permissions: permissions.filter((p) => canManage(auth, p)), admins };
}

module.exports = { profile, order, finance, checkPayment, recordReconciliation, incidents, updateIncident, setPermissions, health, access, canManage, denied };
