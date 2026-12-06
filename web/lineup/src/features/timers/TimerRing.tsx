/** The draining ring of a timer (the native `TimerRing`): what is left, orange once it rings. */

export function TimerRing({
  left,
  ringing = false,
  paused = false,
  size = 40,
  stroke = 4,
}: {
  /** The share of the time left, 0 to 1. */
  left: number;
  ringing?: boolean;
  paused?: boolean;
  size?: number;
  stroke?: number;
}) {
  const radius = (size - stroke) / 2;
  const circumference = 2 * Math.PI * radius;
  const shown = ringing ? 1 : Math.min(1, Math.max(0, left));
  const tone = ringing ? 'ringing' : paused ? 'paused' : 'running';
  return (
    <svg className={`timer-ring timer-ring--${tone}`} width={size} height={size} viewBox={`0 0 ${size} ${size}`} aria-hidden="true">
      <circle className="timer-ring__track" cx={size / 2} cy={size / 2} r={radius} strokeWidth={stroke} fill="none" />
      <circle
        className="timer-ring__fill"
        cx={size / 2}
        cy={size / 2}
        r={radius}
        strokeWidth={stroke}
        fill="none"
        strokeLinecap="round"
        strokeDasharray={circumference}
        strokeDashoffset={circumference * (1 - shown)}
        transform={`rotate(-90 ${size / 2} ${size / 2})`}
      />
    </svg>
  );
}
