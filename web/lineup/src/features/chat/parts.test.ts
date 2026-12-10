import { describe, expect, it } from 'vitest';
import { quoteText } from './parts';
import { message } from './testing';

describe('quoteText', () => {
  it('drops the markdown of the assistant’s words', () => {
    expect(quoteText(message(1, { text: 'The page asks for **two things**.' }))).toBe('The page asks for two things.');
  });

  it('keeps the user’s own words as written', () => {
    expect(quoteText(message(2, { role: 'user', text: 'Rename *draft* to **final**' }))).toBe('Rename *draft* to **final**');
  });
});
