import { randomInt } from 'node:crypto';

const CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

export function generateInviteCode(length = 6): string {
  return Array.from({ length }, () => CODE_CHARS[randomInt(CODE_CHARS.length)]).join('');
}
