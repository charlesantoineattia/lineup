/** "Nouveau minuteur" (DESIGN §7.8): hours, minutes, seconds, common durations, an optional name. */

import { useId, useState } from 'react';
import { Dialog } from '../../design/Dialog';
import { commonCopy } from '../../shared/copy';
import { timersCopy as copy } from './copy';
import { clockText, durationText, NEW_PRESETS } from './timersModel';

export function NewTimerDialog({
  onClose,
  onStart,
}: {
  onClose: () => void;
  onStart: (seconds: number, label: string) => void;
}) {
  const [hours, setHours] = useState(0);
  const [minutes, setMinutes] = useState(5);
  const [seconds, setSeconds] = useState(0);
  const [name, setName] = useState('');
  const nameId = useId();
  const total = hours * 3600 + minutes * 60 + seconds;

  const set = (preset: number) => {
    setHours(Math.floor(preset / 3600));
    setMinutes(Math.floor((preset % 3600) / 60));
    setSeconds(preset % 60);
  };

  const start = () => {
    if (total <= 0) return;
    const label = name.trim();
    onStart(total, label || copy.defaultLabel(durationText(total)));
  };

  const field = (label: string, value: number, max: number, onChange: (n: number) => void) => (
    <label className="new-timer__unit">
      <input
        className="field__input new-timer__number"
        type="number"
        inputMode="numeric"
        min={0}
        max={max}
        value={value}
        aria-label={label}
        onChange={(event) => {
          const next = Math.floor(Number(event.target.value));
          onChange(Number.isFinite(next) ? Math.min(max, Math.max(0, next)) : 0);
        }}
      />
      <span className="t-secondary">{label}</span>
    </label>
  );

  return (
    <Dialog
      title={copy.newTimer}
      onClose={onClose}
      footer={
        <>
          <button type="button" className="button" onClick={onClose}>
            {commonCopy.cancel}
          </button>
          <button type="button" className="button button--primary" disabled={total <= 0} onClick={start}>
            {copy.start}
          </button>
        </>
      }
    >
      <form
        className="dialog-form"
        onSubmit={(event) => {
          event.preventDefault();
          start();
        }}
      >
        <section className="form-section">
          <h3 className="t-section-header form-section-title">{copy.duration}</h3>
          <div className="form-card new-timer__duration">
            <p className="new-timer__clock" aria-hidden="true">
              {clockText(total * 1000)}
            </p>
            <div className="new-timer__units">
              {field(copy.unit.hours, hours, 23, setHours)}
              {field(copy.unit.minutes, minutes, 59, setMinutes)}
              {field(copy.unit.seconds, seconds, 59, setSeconds)}
            </div>
          </div>
        </section>
        <section className="form-section">
          <h3 className="t-section-header form-section-title">{copy.presets}</h3>
          <div className="form-row form-chips" role="group" aria-label={copy.presets}>
            {NEW_PRESETS.map((preset) => (
              <button
                key={preset}
                type="button"
                className={`chip chip--button timer-preset${preset === total ? ' is-on' : ''}`}
                aria-pressed={preset === total}
                onClick={() => set(preset)}
              >
                {durationText(preset)}
              </button>
            ))}
          </div>
        </section>
        <section className="form-section">
          <label className="t-section-header form-section-title" htmlFor={nameId}>
            {copy.name}
          </label>
          <div className="form-card">
            <div className="form-field">
              <input
                id={nameId}
                className="form-input"
                value={name}
                maxLength={80}
                placeholder={copy.namePlaceholder}
                onChange={(event) => setName(event.target.value)}
                onKeyDown={(event) => {
                  if (event.key === 'Enter') {
                    event.preventDefault();
                    start();
                  }
                }}
              />
            </div>
          </div>
        </section>
      </form>
    </Dialog>
  );
}
