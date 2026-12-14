/** Normalized reviewer decision from the several accept_status spellings. */
export enum ReviewDecision {
  Pending = 'pending',
  Approved = 'approved',
  Rejected = 'rejected',
  Unknown = 'unknown'
}

export function reviewDecision(status: string): ReviewDecision {
  const normalized = status.trim().toLowerCase();
  if (normalized === 'true' || normalized === 'accept' || normalized === 'accepted'
    || normalized === 'approved') {
    return ReviewDecision.Approved;
  }
  if (normalized === 'reject' || normalized === 'rejected' || normalized === 'denied') {
    return ReviewDecision.Rejected;
  }
  if (normalized.length === 0 || normalized === 'false' || normalized === 'pending'
    || normalized === 'optional') {
    return ReviewDecision.Pending;
  }
  return ReviewDecision.Unknown;
}
