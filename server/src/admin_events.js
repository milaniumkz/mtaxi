const { readStoreAsync, withStoreAsync } = require("./store");

function queueAdminEventInStore(store, type, title, body, dedupeKey, page = "adminNotifications", incidentTarget = "") {
  const targetUserIds = store.users.filter((user) => user.role === "admin" && !user.blocked)
    .map((user) => user.id);
  if (!targetUserIds.length) return;

  // Push also uses the admin and payment modules.
  const { createPushNotificationInStore } = require("./push");
  const queued = createPushNotificationInStore(store, {
    type, title, body, dedupeKey, targetRole: "admin", targetUserIds, initialPageName: page,
    dataPayload: { adminOperational: true, ...(incidentTarget ? { incidentTarget } : {}), targetRole: "admin", type, initialPageName: page, title, body },
  });
  if (queued.notification) queued.notification.dataPayload.notificationId = queued.notificationId;
  return queued;
}

async function reportAdminEvent(...event) {
  try {
    await withStoreAsync((store) => {
      queueAdminEventInStore(store, ...event);
    });
  } catch (error) {
    console.error("Failed to queue admin event", event[0], error.name);
  }
}

async function listAdminEvents(auth) {
  if (auth?.user?.role !== "admin") {
    return { success: false, code: "ADMIN_REQUIRED", error: "Недостаточно прав администратора" };
  }
  const store = await readStoreAsync({ tables: { notifications: true } });
  const events = (store.notifications || []).filter((item) =>
    item.dataPayload?.adminOperational === true && item.targetUserIds?.includes(auth.user.id))
    .sort((a, b) => b.sentAtMs - a.sentAtMs).slice(0, 30)
    .map(({ id, type, title, body, createdAt }) => ({ id, type, title, body, createdAt }));
  return { success: true, events };
}

module.exports = { queueAdminEventInStore, reportAdminEvent, listAdminEvents };
