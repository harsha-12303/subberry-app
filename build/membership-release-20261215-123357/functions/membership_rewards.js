const rewardSteps = 12;
const maximumRewardDiscount = 20;
const indiaOffsetMs = (5 * 60 + 30) * 60000;
const clampLevel = (level) => Math.max(0, Math.min(rewardSteps, level));

function validRewardTerms(terms) {
  return terms != null && Object.keys(terms).length === 3 && terms.version === 1 &&
    Number.isInteger(terms.totalValueWeight) && terms.totalValueWeight >= 0 && terms.totalValueWeight <= 100 &&
    Number.isInteger(terms.annualSpendingTargetPaise) &&
    terms.annualSpendingTargetPaise >= 100000 && terms.annualSpendingTargetPaise <= 12000000;
}

function membershipMonth(start, now) {
  if (!Number.isFinite(start) || now < start) return -1;
  const first = new Date(start + indiaOffsetMs);
  const current = new Date(now + indiaOffsetMs);
  return (current.getUTCFullYear() - first.getUTCFullYear()) * 12 +
    current.getUTCMonth() - first.getUTCMonth();
}

// Interpret legacy saved visit indexes until the payment history is recomputed.
function anniversaryMonth(start, now) {
  const date = new Date(start);
  if (!Number.isFinite(start) || now < start) return -1;
  for (let offset = 1; offset <= rewardSteps; offset++) {
    const lastDay = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth() + offset + 1, 0)).getUTCDate();
    const boundary = new Date(start);
    boundary.setUTCDate(1);
    boundary.setUTCMonth(date.getUTCMonth() + offset);
    boundary.setUTCDate(Math.min(date.getUTCDate(), lastDay));
    if (now < boundary.getTime()) return offset - 1;
  }
  return rewardSteps;
}

function loyaltyAtMonth(level, lastVisitMonth, month) {
  const missedMonths = Math.max(0, month - lastVisitMonth - 1);
  return clampLevel(level - missedMonths);
}

function combinedDiscount(terms, spendingPaise, loyaltyLevel) {
  const checkpoint = clampLevel(Math.floor(spendingPaise * rewardSteps / terms.annualSpendingTargetPaise));
  const {totalValueWeight} = terms;
  return maximumRewardDiscount *
    (checkpoint * totalValueWeight + clampLevel(loyaltyLevel) * (100 - totalValueWeight)) /
    (100 * rewardSteps);
}

function rewardDiscountAt(membership, now) {
  const start = membership.subscriptionDate?.toMillis();
  const expiry = membership.expiryDate?.toMillis();
  const month = membership.loyaltyCalendarMonths === true ?
    membershipMonth(start, Number.isFinite(expiry) ? Math.min(now, expiry - 1) : now) :
    anniversaryMonth(start, now);
  const level = loyaltyAtMonth(membership.loyaltyLevel ?? 0, membership.lastLoyaltyVisitMonth ?? -1, month);
  return combinedDiscount(membership.plan.rewardTerms, membership.totalSpendingPaise ?? 0, level);
}

module.exports = {validRewardTerms, membershipMonth, loyaltyAtMonth, combinedDiscount, rewardDiscountAt, rewardSteps};
