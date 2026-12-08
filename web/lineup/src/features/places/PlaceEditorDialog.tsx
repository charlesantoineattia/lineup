/**
 * A place's form: its name, its centre as latitude and longitude, the radius. A place of the
 * app's own is deleted here too, after a question.
 */

import { useId, useState } from 'react';
import { RADIUS, type PlaceForm } from '../../api/location';
import { ConfirmDialog, Dialog } from '../../design/Dialog';
import { commonCopy } from '../../shared/copy';
import { AssistantProblem } from '../settings/AssistantParts';
import { placesCopy } from './copy';
import { placeForm, type PlaceDraft } from './placesModel';

const copy = placesCopy.place;

export function PlaceEditorDialog({
  initial,
  onClose,
  onSave,
  onDelete,
}: {
  initial: PlaceDraft;
  onClose: () => void;
  /** The failure in French, or null once saved. */
  onSave: (form: PlaceForm) => Promise<string | null>;
  onDelete?: () => Promise<string | null>;
}) {
  const ids = useId();
  const [draft, setDraft] = useState(initial);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const form = placeForm(draft);
  const coordinatesTyped = draft.latitude.trim() !== '' && draft.longitude.trim() !== '';
  const badCoordinates = coordinatesTyped && draft.name.trim() !== '' && form === null;

  const perform = async (action: () => Promise<string | null>) => {
    setBusy(true);
    const failed = await action();
    setBusy(false);
    if (failed) setProblem(failed);
    else onClose();
  };

  const update = (change: Partial<PlaceDraft>) => setDraft((current) => ({ ...current, ...change }));

  return (
    <>
      <Dialog
        title={initial.zoneId === null ? copy.new : copy.edit}
        onClose={onClose}
        footer={
          <>
            <button type="button" className="button" onClick={onClose}>
              {commonCopy.cancel}
            </button>
            <button type="submit" form={`${ids}-form`} className="button button--primary" disabled={busy || form === null}>
              {placesCopy.save}
            </button>
          </>
        }
      >
        <form
          id={`${ids}-form`}
          className="dialog-form"
          noValidate
          onSubmit={(event) => {
            event.preventDefault();
            if (form) void perform(() => onSave(form));
          }}
        >
          {problem ? <AssistantProblem text={problem} /> : null}
          <div className="form-card">
            <div className="form-field">
              <label className="visually-hidden" htmlFor={`${ids}-name`}>
                {copy.name}
              </label>
              <input
                id={`${ids}-name`}
                className="form-input form-input--title"
                placeholder={copy.name}
                value={draft.name}
                maxLength={80}
                onChange={(event) => update({ name: event.target.value.replace(/[\r\n]/g, '') })}
                data-autofocus
              />
            </div>
          </div>
          <section className="form-section">
            <div className="form-card">
              <div className="form-row">
                <label htmlFor={`${ids}-latitude`}>{copy.latitude}</label>
                <input
                  id={`${ids}-latitude`}
                  className="field__input form-input--end places-coordinate"
                  type="number"
                  inputMode="decimal"
                  step="any"
                  min={-90}
                  max={90}
                  value={draft.latitude}
                  aria-invalid={badCoordinates ? true : undefined}
                  onChange={(event) => update({ latitude: event.target.value })}
                />
              </div>
              <div className="form-row">
                <label htmlFor={`${ids}-longitude`}>{copy.longitude}</label>
                <input
                  id={`${ids}-longitude`}
                  className="field__input form-input--end places-coordinate"
                  type="number"
                  inputMode="decimal"
                  step="any"
                  min={-180}
                  max={180}
                  value={draft.longitude}
                  aria-invalid={badCoordinates ? true : undefined}
                  onChange={(event) => update({ longitude: event.target.value })}
                />
              </div>
              <div className="form-row">
                <label htmlFor={`${ids}-radius`}>{copy.radius}</label>
                <output htmlFor={`${ids}-radius`} className="t-secondary places-radius__value">
                  {copy.radiusValue(draft.radius)}
                </output>
              </div>
              <div className="form-field">
                <input
                  id={`${ids}-radius`}
                  className="places-range"
                  type="range"
                  min={RADIUS.min}
                  max={RADIUS.max}
                  step={RADIUS.step}
                  value={draft.radius}
                  aria-valuetext={copy.radiusValue(draft.radius)}
                  onChange={(event) => update({ radius: Number(event.target.value) })}
                />
              </div>
            </div>
            <p className="form-footnote t-footnote t-secondary">
              {badCoordinates ? placesCopy.error.coordinates : copy.coordinatesFooter}
            </p>
          </section>
          {onDelete ? (
            <div className="form-card">
              <button
                type="button"
                className="places-action places-action--destructive"
                disabled={busy}
                onClick={() => setConfirming(true)}
              >
                {copy.delete}
              </button>
            </div>
          ) : null}
        </form>
      </Dialog>
      {confirming && onDelete ? (
        <ConfirmDialog
          title={copy.deleteTitle(draft.name.trim() || initial.name)}
          message={copy.deleteMessage}
          confirm={copy.delete}
          cancel={commonCopy.cancel}
          onCancel={() => setConfirming(false)}
          onConfirm={() => {
            setConfirming(false);
            void perform(onDelete);
          }}
        />
      ) : null}
    </>
  );
}
