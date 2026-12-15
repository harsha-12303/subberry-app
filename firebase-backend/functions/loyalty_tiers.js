// Tier progress is measured in qualifying visits, with thresholds cumulative.
const dayMs = 86400000;
const tierNames = ["bronze", "silver", "gold", "platinum"];

function tierDiscounts(start, maximum) {
  return [0, 1, 2, 3].map((level) => Math.round(start + (maximum - start) * level / 3));
}

function thresholds(visits) {
  return [0, visits.silver, visits.silver + visits.gold,
    visits.silver + visits.gold + visits.platinum];
}

function tierAt(progress, visits) {
  const levels = thresholds(visits);
  let tier = 0;
  while (tier < 3 && progress >= levels[tier + 1]) tier++;
  return tier;
}

function decayProgress(progress, plan, lastActivity, now) {
  if (!Number.isFinite(lastActivity) || !Number.isFinite(now) ||
      !plan.inactivityDays || now <= lastActivity) return progress;
  const periods = Math.floor((now - lastActivity) / (plan.inactivityDays * dayMs));
  if (periods < 1) return progress;
  const level = tierAt(progress, plan.tierVisits);
  // A downgrade clears progress towards the next tier.
  return thresholds(plan.tierVisits)[Math.max(0, level - periods)];
}

function discountForProgress(progress, plan) {
  return tierDiscounts(plan.startingDiscount, plan.maximumDiscount)[tierAt(progress, plan.tierVisits)];
}

module.exports = {tierNames, tierDiscounts, thresholds, tierAt, decayProgress, discountForProgress};
