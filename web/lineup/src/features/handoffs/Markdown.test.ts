import { describe, expect, it } from 'vitest';
import { plainText } from './Markdown';

describe('plainText', () => {
  it('drops the marks a reader never sees (a reply quote, #173 R6)', () => {
    expect(plainText('On va au **marché de Noël** _samedi_, voir [le plan](https://example.com/plan).')).toBe(
      'On va au marché de Noël samedi, voir le plan.',
    );
    expect(plainText('# Liste\n\n- `pain`\n- **lait**')).toBe('Liste pain lait');
  });

  it('keeps text without marks as it is', () => {
    expect(plainText('2 * 3 = 6, file_name_here')).toBe('2 * 3 = 6, file_name_here');
  });
});
