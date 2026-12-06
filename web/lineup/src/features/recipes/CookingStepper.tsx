/**
 * The cooking stepper (DESIGN §7.7, native `CookingStepperView`): over the whole window, the
 * screen kept awake. "Étape 3 sur 8", a segmented progress, the step's title and text read at
 * arm's length, its image and timer, "Précédent" and "Suivant" (← →). The step reached is saved
 * per guide; the last step's "Terminé" clears it, toasts "Bon appétit !" and closes.
 */

import { useEffect, useRef, useState } from 'react';
import type { StepsGuide } from '../../api/guides';
import { guideImagePath } from '../../api/images';
import { Dialog } from '../../design/Dialog';
import { HubImage } from '../../design/HubImage';
import { Icon } from '../../design/Icon';
import { isTyping } from '../../shared/keys';
import { clearCookingStep, cookingStore, saveCookingStep } from '../../shared/persoState';
import { useToast } from '../../shared/toast';
import { recipesCopy as copy } from './copy';
import { stepLabel } from './model';
import { ChecklistCard } from './RecipeOverview';
import { TimerButton } from './TimerButton';

type WakeLockSentinelLike = { release: () => Promise<void> };
type WakeLockLike = { request: (type: 'screen') => Promise<WakeLockSentinelLike> };

/** Keeps the display awake while the stepper is open, where the browser can. */
function useWakeLock() {
  useEffect(() => {
    const wakeLock = (navigator as Navigator & { wakeLock?: WakeLockLike }).wakeLock;
    if (!wakeLock) return;
    let sentinel: WakeLockSentinelLike | null = null;
    let released = false;
    const acquire = () => {
      if (document.visibilityState !== 'visible') return;
      wakeLock
        .request('screen')
        .then((lock) => {
          if (released) void lock.release();
          else sentinel = lock;
        })
        .catch(() => undefined);
    };
    acquire();
    // The lock goes when the tab is hidden; it is asked again on return.
    document.addEventListener('visibilitychange', acquire);
    return () => {
      released = true;
      document.removeEventListener('visibilitychange', acquire);
      void sentinel?.release().catch(() => undefined);
    };
  }, []);
}

export function CookingStepper({
  guide,
  startStep,
  factor,
  onClose,
}: {
  guide: StepsGuide;
  startStep: number | null;
  factor: number;
  onClose: () => void;
}) {
  const toast = useToast();
  const saved = cookingStore.get()[guide.id]?.index ?? null;
  const count = guide.steps.length;
  const clamp = (value: number) => Math.min(Math.max(value, 0), Math.max(count - 1, 0));
  const [index, setIndex] = useState(() => clamp(startStep ?? saved ?? 0));
  const [showsChecklist, setShowsChecklist] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  useWakeLock();

  const save = (target: number) =>
    saveCookingStep(guide.id, { index: target, total: count, title: guide.title, kind: guide.kind, updated: Date.now() });

  // Opening at the first step is not cooking yet: the step is saved from the first move.
  useEffect(() => {
    if (index > 0 && cookingStore.get()[guide.id]?.index !== index) save(index);
    root.current?.focus();
  }, []);

  const go = (target: number) => {
    if (target < 0 || target >= count || target === index) return;
    setIndex(target);
    save(target);
  };

  const finish = () => {
    clearCookingStep(guide.id);
    toast.show({ text: copy.stepper.done(guide.kind) });
    onClose();
  };

  const isLast = index === count - 1;

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey) return;
      if (isTyping(event.target)) return;
      if (document.querySelector('.dialog[aria-modal="true"]')) return;
      if (event.key === 'ArrowLeft') go(index - 1);
      else if (event.key === 'ArrowRight') go(index + 1);
      else if (event.key === 'Escape') onClose();
      else if (event.key === 'Enter' && isLast && !(event.target instanceof HTMLButtonElement)) finish();
      else return;
      event.preventDefault();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  });

  const step = guide.steps[index];

  return (
    <div className="stepper" role="dialog" aria-modal="true" aria-label={guide.title} ref={root} tabIndex={-1}>
      <header className="stepper__bar">
        <button type="button" className="button button--plain" onClick={onClose}>
          <Icon name="close" size={14} />
          {copy.stepper.close}
        </button>
        <span className="stepper__guide t-headline">{guide.title}</span>
        {guide.ingredients.length > 0 ? (
          <button type="button" className="button button--plain stepper__checklist-button" onClick={() => setShowsChecklist(true)}>
            <Icon name="list" size={14} />
            {copy.checklistTitle(guide.kind)}
          </button>
        ) : (
          <span />
        )}
      </header>
      {!step ? (
        <p className="stepper__empty t-secondary">{copy.stepper.noSteps}</p>
      ) : (
        <>
          <div className="stepper__progress">
            <p className="t-subheadline t-secondary stepper__position" aria-live="polite">
              {copy.stepPosition(index + 1, count)}
            </p>
            <div className="stepper__segments" role="group" aria-label={copy.stepper.progress}>
              {guide.steps.map((_, i) => (
                <button
                  key={i}
                  type="button"
                  className={`stepper__segment${i < index ? ' is-past' : i === index ? ' is-current' : ''}`}
                  aria-label={copy.stepper.goTo(i + 1)}
                  aria-current={i === index ? 'step' : undefined}
                  onClick={() => go(i)}
                />
              ))}
            </div>
          </div>
          <div className="stepper__content" key={index}>
            <div className="stepper__text">
              {step.title ? <h2 className="stepper__title t-rounded">{step.title}</h2> : null}
              <p className="stepper__body">{step.text}</p>
            </div>
            <aside className="stepper__side">
              {step.image ? <HubImage path={guideImagePath(step.image)} alt="" className="stepper__image" /> : null}
              {step.timer > 0 ? (
                <TimerButton guideId={guide.id} guideTitle={guide.title} step={index} seconds={step.timer} label={stepLabel(step, index)} large />
              ) : null}
            </aside>
          </div>
          <footer className="stepper__controls">
            <button type="button" className="button stepper__button" disabled={index === 0} onClick={() => go(index - 1)}>
              <Icon name="back" size={16} />
              {copy.stepper.previous}
            </button>
            <button type="button" className="button stepper__button stepper__button--next" onClick={() => (isLast ? finish() : go(index + 1))}>
              {isLast ? (
                <>
                  <Icon name="check" size={16} />
                  {copy.stepper.finish}
                </>
              ) : (
                <>
                  {copy.stepper.next}
                  <Icon name="chevronRight" size={16} />
                </>
              )}
            </button>
          </footer>
        </>
      )}
      {showsChecklist ? (
        <Dialog
          title={copy.checklistTitle(guide.kind)}
          onClose={() => setShowsChecklist(false)}
          footer={
            <button type="button" className="button button--primary" onClick={() => setShowsChecklist(false)}>
              {copy.stepper.close}
            </button>
          }
        >
          <ChecklistCard guide={guide} factor={factor} />
        </Dialog>
      ) : null}
    </div>
  );
}
