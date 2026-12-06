import type { Platform } from '../../api/devices';

/** Codes are typed or read aloud: spaces and dashes are dropped, letters upper-cased. */
export function normalizeCode(code: string): string {
  return code.replace(/[\s-]/g, '').toUpperCase();
}

/** As the native `PairingLink`: a little looser than the server, which answers the rest. */
export function isPlausibleCode(code: string): boolean {
  return /^[A-Z0-9]{6,32}$/.test(code);
}

export type ParsedPairing = { code: string; host: string | null } | { error: 'invalid' };

/** A pasted `hub://pair?host=…&code=…` link, a `/lineup/pair?…` URL, or a bare code. */
export function parsePairingInput(text: string): ParsedPairing {
  const value = text.trim();
  if (/^(hub:\/\/pair|https?:\/\/)/i.test(value)) {
    let params: URLSearchParams;
    try {
      params = new URL(value.replace(/^hub:\/\/pair/i, 'https://pair.invalid/')).searchParams;
    } catch {
      return { error: 'invalid' };
    }
    const code = normalizeCode(params.get('code') ?? '');
    if (!isPlausibleCode(code)) return { error: 'invalid' };
    return { code, host: params.get('host')?.trim() || null };
  }
  const code = normalizeCode(value);
  return isPlausibleCode(code) ? { code, host: null } : { error: 'invalid' };
}

/** The platform the server records (`docs/hub-api.md` §2.2), from the browser. */
export function detectPlatform(nav: Pick<Navigator, 'userAgent'> & { userAgentData?: { platform?: string } }): Platform {
  const hint = `${nav.userAgentData?.platform ?? ''} ${nav.userAgent}`.toLowerCase();
  if (/iphone|ipad|ios/.test(hint)) return 'ios';
  if (/mac/.test(hint)) return 'macos';
  if (/linux|x11|cros/.test(hint) && !/android/.test(hint)) return 'linux';
  return 'windows';
}

/** The computer's sync name the native apps use (`~/.claude-sync/.machine`). */
export function defaultMachine(platform: Platform): string | null {
  if (platform === 'windows') return 'windows';
  if (platform === 'macos') return 'mac';
  return null;
}
