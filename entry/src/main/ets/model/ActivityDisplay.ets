import { ActivityItem } from './CollaborationEntities';

export function activityActionLabel(item: ActivityItem): ResourceStr {
  const action = item.actionName.trim().toLowerCase();
  if (action === 'opened') {
    if (item.kind === 'issue') {
      return $r('app.string.activity_action_opened_issue');
    }
    if (item.kind === 'pull_request') {
      return $r('app.string.activity_action_opened_pull_request');
    }
    return $r('app.string.activity_action_opened_item');
  }
  if (action === 'commented on' || action === 'commented') {
    return $r('app.string.activity_action_commented');
  }
  if (action === 'pushed to' || action === 'pushed new') {
    return $r('app.string.activity_action_pushed');
  }
  if (action === 'merged') {
    return $r('app.string.activity_action_merged_pull_request');
  }
  if (action === 'closed') {
    return $r('app.string.activity_action_closed');
  }
  if (action === 'reopened') {
    return $r('app.string.activity_action_reopened');
  }
  if (action === 'approved') {
    return $r('app.string.activity_action_approved');
  }
  if (action === 'assigned') {
    return $r('app.string.activity_action_assigned');
  }
  if (action.length > 0) {
    return action;
  }
  return $r('app.string.activity_action_updated');
}

export function activityKindLabel(item: ActivityItem): ResourceStr {
  if (item.kind === 'issue') {
    return $r('app.string.kind_issue');
  }
  if (item.kind === 'pull_request') {
    return $r('app.string.kind_pull_request');
  }
  if (item.kind === 'push') {
    return $r('app.string.kind_commit');
  }
  if (item.kind === 'comment') {
    return $r('app.string.kind_comment');
  }
  return $r('app.string.kind_update');
}

export function activityDayLabel(key: string): ResourceStr {
  if (key === 'unknown') {
    return $r('app.string.activity_day_unknown');
  }
  const today = new Date();
  const yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1);
  if (key === dateKey(today)) {
    return $r('app.string.activity_day_today');
  }
  if (key === dateKey(yesterday)) {
    return $r('app.string.activity_day_yesterday');
  }
  const parts: string[] = key.split('-');
  if (parts.length !== 3) {
    return $r('app.string.activity_day_unknown');
  }
  const year = Number.parseInt(parts[0]);
  const month = Number.parseInt(parts[1]) - 1;
  const day = Number.parseInt(parts[2]);
  if (Number.isNaN(year) || month < 0 || month > 11 || Number.isNaN(day)) {
    return $r('app.string.activity_day_unknown');
  }
  switch (month) {
    case 0:
      return $r('app.string.activity_day_date_jan', day, year);
    case 1:
      return $r('app.string.activity_day_date_feb', day, year);
    case 2:
      return $r('app.string.activity_day_date_mar', day, year);
    case 3:
      return $r('app.string.activity_day_date_apr', day, year);
    case 4:
      return $r('app.string.activity_day_date_may', day, year);
    case 5:
      return $r('app.string.activity_day_date_jun', day, year);
    case 6:
      return $r('app.string.activity_day_date_jul', day, year);
    case 7:
      return $r('app.string.activity_day_date_aug', day, year);
    case 8:
      return $r('app.string.activity_day_date_sep', day, year);
    case 9:
      return $r('app.string.activity_day_date_oct', day, year);
    case 10:
      return $r('app.string.activity_day_date_nov', day, year);
    default:
      return $r('app.string.activity_day_date_dec', day, year);
  }
}

export function monthName(month: number): Resource {
  switch (month) {
    case 0:
      return $r('app.string.month_jan');
    case 1:
      return $r('app.string.month_feb');
    case 2:
      return $r('app.string.month_mar');
    case 3:
      return $r('app.string.month_apr');
    case 4:
      return $r('app.string.month_may');
    case 5:
      return $r('app.string.month_jun');
    case 6:
      return $r('app.string.month_jul');
    case 7:
      return $r('app.string.month_aug');
    case 8:
      return $r('app.string.month_sep');
    case 9:
      return $r('app.string.month_oct');
    case 10:
      return $r('app.string.month_nov');
    default:
      return $r('app.string.month_dec');
  }
}

export function actorInitial(item: ActivityItem): string {
  return item.actor.length > 0 ? item.actor.substring(0, 1).toUpperCase() : '?';
}

export function activityClock(value: string): string {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) {
    return '';
  }
  return twoDigits(date.getHours()) + ':' + twoDigits(date.getMinutes());
}

function twoDigits(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

function dateKey(date: Date): string {
  return date.getFullYear().toString() + '-' + twoDigits(date.getMonth() + 1) + '-'
    + twoDigits(date.getDate());
}
