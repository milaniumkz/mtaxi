const { asNumber } = require("./utils/values");

function commissionCash(entry) {
  const amount = asNumber(entry.amount) || 0;
  const direct = asNumber(entry.cashAmount);
  const bonus = asNumber(entry.bonusAmount);
  const before = asNumber(entry.balanceBefore);
  const after = asNumber(entry.balanceAfter);
  const sign = entry.type === "order_commission_refund" ? 1 : -1;
  const cash = direct ?? (bonus == null ? (before == null || after == null ? null : (after - before) * sign) : amount - bonus);
  return cash == null ? null : Math.max(0, Math.min(amount, cash));
}

module.exports = { commissionCash };
