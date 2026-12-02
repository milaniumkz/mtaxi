const { enforceDriverMinimumBalance } = require("./driver_availability");
const { isDeepStrictEqual } = require("node:util");
const { withStoreAsync, readStoreAsync } = require("./store");
const { sessionScope } = require("./store/scopes");
const { compactOrder, ORDER_STATUS } = require("./orders");
const { publicUser } = require("./users");
const { bonusStatus } = require("./driver_bonuses");

function isActiveOrder(order) {
  return order && [0, 1, 2, 3, 4].includes(Number(order.status));
}

async function getSessionBootstrapAsync(_data, auth) {
  if (!auth?.user) {
    return {
      success: false,
      code: "UNAUTHENTICATED",
      error: "Пользователь не авторизован",
    };
  }

  const snapshot = await readStoreAsync(sessionScope(auth.user.id));
  const user = snapshot.users.find(item => item.id === auth.user.id);
  const before = user ? structuredClone(user) : null;
  const result = buildSessionBootstrap(snapshot, auth.user);
  if (isDeepStrictEqual(before, user || null)) return result;
  // Stale active references and day rollover still need an atomic fresh write.
  return withStoreAsync(async (store) => buildSessionBootstrap(store, auth.user), sessionScope(auth.user.id));
}

function buildSessionBootstrap(store, authUser) {
  const user = store.users.find((item) => item.id === authUser.id);
  if (!user) {
    return {
      success: false,
      code: "USER_NOT_FOUND",
      error: "Пользователь не найден",
    };
  }

  enforceDriverMinimumBalance(user);
  const passengerOrder = store.orders.find(
    (order) => order.id === user.activePassengerOrderId && isActiveOrder(order),
  );
  let driverOrder = store.orders.find(
    order => order.id === user.activeDriverOrderId && order.driverId === user.id && [2,3,4].includes(Number(order.status)),
  );
  if (!driverOrder) {
    driverOrder = store.orders.filter(order => order.driverId === user.id && [2,3,4].includes(Number(order.status)))
      .sort((a,b) => (Date.parse(b.acceptedAt || b.updatedAt || b.createdAt) || 0) - (Date.parse(a.acceptedAt || a.updatedAt || a.createdAt) || 0))[0];
  }
  if (driverOrder) {
    user.activeDriverOrderId = driverOrder.id;
    user.hasActiveDriverOrder = true;
    user.roleState = 'DRIVER_ON_TRIP';
  }

  if (!passengerOrder && user.activePassengerOrderId) {
    user.activePassengerOrderId = null;
    user.hasActivePassengerOrder = false;
  }
  if (!driverOrder && user.activeDriverOrderId) {
    user.activeDriverOrderId = null;
    user.hasActiveDriverOrder = false;
  }

  if (!passengerOrder && !driverOrder && user.roleState === "DRIVER_ON_TRIP") {
    user.roleState = user.driverOnLine === false ? "DRIVER_OFFLINE" : "DRIVER_ONLINE";
  }
  if (!passengerOrder && !driverOrder && !user.isDriver) {
    user.roleState = "PASSENGER";
  }

  // Heal accounts approved before the moderation role transition was fixed.
  if (!driverOrder && user.isDriver && user.statusDriver === 'approved' && ['DRIVER_PENDING', 'DRIVER_PENDING_REVIEW'].includes(user.roleState)) {
    const passengerMode = user.preferredClientMode === 'passenger' || user.activeMode === 'passenger';
    user.roleState = passengerMode ? 'PASSENGER' : 'DRIVER_OFFLINE';
    user.driverOnLine = false;
  }

  const driverBonus = user.isDriver ? bonusStatus(store, user) : null;
  const publicSessionUser = publicUser(user);

  return {
    success: true,
    user: publicSessionUser,
    driverBonus,
    passengerBonus: { balance: Number(user.passengerBonusBalance) || 0, percent: Number(store.settings?.passengerBonusPercent ?? 2), maxSpendPercent: Number(store.settings?.passengerBonusSpendPercent ?? 100) },
    userDocPath: `users/${user.id}`,
    roleState: publicSessionUser.roleState || "PASSENGER",
    activePassengerOrderRef: passengerOrder ? `order/${passengerOrder.id}` : null,
    activeDriverOrderRef: driverOrder ? `order/${driverOrder.id}` : null,
    activePassengerOrder: compactOrder(passengerOrder),
    activeDriverOrder: compactOrder(driverOrder),
    activePassengerOrderStatus: passengerOrder ? Number(passengerOrder.status) : null,
    activeDriverOrderStatus: driverOrder ? Number(driverOrder.status) : null,
    hasActivePassengerOrder: Boolean(passengerOrder),
    hasActiveDriverOrder: Boolean(driverOrder),
    closedStatusThreshold: ORDER_STATUS.COMPLETED,
    userServerTime: Date.now(),
  };
}

module.exports = {
  getSessionBootstrapAsync,
};
