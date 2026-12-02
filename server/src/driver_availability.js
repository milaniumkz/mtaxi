const MIN_DRIVER_BALANCE = 100;

function hasMinimumDriverBalance(user) {
  return Number(user?.balance) >= MIN_DRIVER_BALANCE;
}

function isDriverOffDuty(user) {
  return user.roleState === "PASSENGER" || user.roleState === "DRIVER_OFFLINE";
}

function enforceDriverMinimumBalance(user) {
  if (user?.isDriver !== true || hasMinimumDriverBalance(user)) return;
  user.driverOnLine = false;
  if (user.roleState === "DRIVER_ONLINE") user.roleState = "DRIVER_OFFLINE";
}

function driverMinimumBalanceError() {
  return {
    success: false,
    code: "DRIVER_MINIMUM_BALANCE",
    error: `Пополните баланс до ${MIN_DRIVER_BALANCE} ₸, чтобы получать заказы`,
    minimumBalance: MIN_DRIVER_BALANCE,
  };
}

module.exports = {
  hasMinimumDriverBalance,
  isDriverOffDuty,
  enforceDriverMinimumBalance,
  driverMinimumBalanceError,
};
