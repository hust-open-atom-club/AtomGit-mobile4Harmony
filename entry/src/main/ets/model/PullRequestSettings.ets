/** Repository-level pull request approval requirements. */
export class PullRequestPolicy {
  readonly requiredReviewers: number;
  readonly requiredApprovers: number;
  readonly requiredTesters: number;

  constructor(requiredReviewers: number = 0, requiredApprovers: number = 0,
    requiredTesters: number = 0) {
    this.requiredReviewers = requiredReviewers;
    this.requiredApprovers = requiredApprovers;
    this.requiredTesters = requiredTesters;
  }

  reviewersEnabled(): boolean {
    return this.requiredReviewers > 0;
  }
}

/** Partial update sent to the repository pull request settings endpoint. */
export class PullRequestPolicyUpdate {
  readonly requiredReviewers: number;
  readonly requiredApprovers: number;
  readonly requiredTesters: number;

  constructor(requiredReviewers: number, requiredApprovers: number, requiredTesters: number) {
    this.requiredReviewers = requiredReviewers;
    this.requiredApprovers = requiredApprovers;
    this.requiredTesters = requiredTesters;
  }
}

export enum CollaborationRole {
  Assignee = 'assignee',
  Reviewer = 'reviewer',
  Tester = 'tester'
}
