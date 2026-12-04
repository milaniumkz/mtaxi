const { readStoreAsync, withStoreAsync } = require("./store");
const { queueAdminEventInStore } = require("./admin_events");

const incidents = new Set(["WHATSAPP_DISCONNECTED", "LOGIN_CODE_SEND_FAILED", "LOGIN_CODE_VERIFY_FAILED", "PAYMENT_CANCELLED"]);
const escalationAfter = 15 * 60 * 1000;

function buildIncidents(store) {
  const groups = new Map();
  const notifications = new Map();
  for (const event of store.notifications || []) {
    notifications.set(event.id, event);
    if (!event.dataPayload?.adminOperational || !incidents.has(event.type)) continue;
    const paymentId = event.type === "PAYMENT_CANCELLED" ? String(event.body || "").split(" · ").at(-1) : "";
    const target = event.dataPayload.incidentTarget || (/^[\w-]{3,100}$/.test(paymentId) ? `payment/${paymentId}` : "");
    const id = `${event.type}:${target}`;
    const group = groups.get(id) || [];
    group.push(event);
    groups.set(id, group);
  }
  const audits = new Map();
  for (const row of store.auditLogs || []) {
    if (row.action !== "adminIncidentUpdate") continue;
    const list = audits.get(row.target) || [];
    list.push(row);
    audits.set(row.target, list);
  }
  const result = [];
  for (const [id, events] of groups) {
    events.sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
    const latest = events[0];
    const history = (audits.get(id) || []).sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
    const last = history[0];
    const updated = Date.parse(last?.createdAt || "");
    const active = events.filter((e) => Date.parse(e.createdAt) > updated);
    const began = (last ? active : events).at(-1);
    const repeated = last?.after?.status === "resolved" && latest.id !== last.extra?.occurrence;
    const critical = latest.type === "WHATSAPP_DISCONNECTED" || latest.type === "LOGIN_CODE_SEND_FAILED";
    result.push({
      id, type: latest.type, title: latest.title, body: latest.body, target: id.slice(latest.type.length + 1) || null,
      latestEventId: latest.id, updatedAt: latest.createdAt, count: events.length, critical,
      status: repeated ? "open" : last?.after?.status || "open",
      owner: last?.after?.owner || "",
      version: last?.id || "",
      since: began?.createdAt || latest.createdAt,
      history: history.map((row) => ({ time: row.createdAt, status: row.after?.status,
        note: row.extra?.note, owner: row.after?.owner, actor: row.adminId })),
    });
  }
  const failed = (store.notificationDeliveries || []).filter((d) => d.status === "failed" &&
    notifications.get(d.notificationId)?.dataPayload?.adminOperational);
  if (failed.length) {
    const id = "ADMIN_PUSH_FAILED:";
    const newest = [...failed].sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt))[0];
    const history = (audits.get(id) || []).sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
    const last = history[0];
    result.push({ id, type: "ADMIN_PUSH_FAILED", title: "Сбой доставки уведомлений", count: failed.length,
      updatedAt: newest.updatedAt, since: newest.updatedAt, latestEventId: newest.id, critical: false,
      status: latestDeliveryStatus(last, newest), version: last?.id || "", owner: last?.after?.owner || "",
      history: history.map((row) => ({ time: row.createdAt, status: row.after?.status, note: row.extra?.note, owner: row.after?.owner })) });
  }
  return result.sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
}

function latestDeliveryStatus(last, delivery) {
  if (!last || (last.after?.status === "resolved" && last.extra?.occurrence !== delivery.id)) return "open";
  return last.after?.status || "open";
}

function escalationCandidates(store) {
  const sent = new Set((store.notifications || []).filter((e) => e.type === "ADMIN_INCIDENT_ESCALATED").map((e) => e.dedupeKey));
  return buildIncidents(store).filter((i) => i.critical && i.status === "open" &&
    Date.now() - Date.parse(i.since) >= escalationAfter && !sent.has(`incident-escalation:${i.id}:${i.version || 'initial'}`));
}

async function escalateIncidents() {
  const snapshot = await readStoreAsync({ tables: {
    notifications: { where: "event_type IN ('WHATSAPP_DISCONNECTED','LOGIN_CODE_SEND_FAILED','ADMIN_INCIDENT_ESCALATED')", values: [] },
    audit_logs: { where: "action=$1", values: ["adminIncidentUpdate"] },
  } });
  if (!escalationCandidates(snapshot).length) return;
  await withStoreAsync((store) => {
    for (const i of escalationCandidates(store)) {
      queueAdminEventInStore(store, "ADMIN_INCIDENT_ESCALATED", `Требует реакции · ${i.title}`,
        "Откройте очередь инцидентов. Событие без реакции более 15 минут.",
        `incident-escalation:${i.id}:${i.version || 'initial'}`, "adminCrm");
    }
  });
}

module.exports = { buildIncidents, escalateIncidents };
