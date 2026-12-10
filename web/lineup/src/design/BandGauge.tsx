/**
 * A value against a target band (DESIGN §12.1 `gauge.*`): the band drawn behind, the fill
 * secondary under it, green in it, amber over it. `mini` is the Today line's size.
 */

import type { CSSProperties } from 'react';

export type GaugeState = 'under' | 'within' | 'over';

export function gaugeState(value: number, low: number, high: number): GaugeState {
  if (value < low) return 'under';
  if (value > high) return 'over';
  return 'within';
}

export function BandGauge({
  value,
  low,
  high,
  label,
  size = 'mini',
}: {
  value: number;
  low: number;
  high: number;
  /** What a screen reader says ("Protéines, 68 g, sous la cible de 100 à 125."). */
  label: string;
  size?: 'mini' | 'regular';
}) {
  const max = Math.max(high * 1.25, value, 1);
  const pct = (n: number) => `${Math.min(100, Math.max(0, (n / max) * 100))}%`;
  const state = gaugeState(value, low, high);
  return (
    <span className={`gauge gauge--${size}`} role="img" aria-label={label}>
      <span className="gauge__band" style={{ left: pct(low), width: `calc(${pct(high)} - ${pct(low)})` }} />
      <span className={`gauge__fill gauge__fill--${state}`} style={{ '--gauge-value': pct(value) } as CSSProperties} />
    </span>
  );
}
