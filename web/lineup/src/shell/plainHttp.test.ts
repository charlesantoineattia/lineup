import { describe, expect, it } from 'vitest';
import { plainHttp } from './Shell';

describe('the "not encrypted" badge', () => {
  it('shows for a home server reached in plain HTTP', () => {
    expect(plainHttp({ protocol: 'http:', hostname: '192.168.1.20' })).toBe(true);
    expect(plainHttp({ protocol: 'http:', hostname: 'lineup.local' })).toBe(true);
  });

  it('never shows over HTTPS, nor for a development server on this computer', () => {
    expect(plainHttp({ protocol: 'https:', hostname: '192.168.1.20' })).toBe(false);
    expect(plainHttp({ protocol: 'https:', hostname: 'lineup.example.ts.net' })).toBe(false);
    expect(plainHttp({ protocol: 'http:', hostname: 'localhost' })).toBe(false);
    expect(plainHttp({ protocol: 'http:', hostname: '127.0.0.1' })).toBe(false);
  });
});
