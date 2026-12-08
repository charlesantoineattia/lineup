/**
 * Portrait (docs/hub-api.md §21): what the assistant learned about the user, read whole. The
 * portrait the night proposes, line by line (kept, dropped or reworded, then adopted or
 * refused), the one adopted, the memory's facts, the facts a night would keep, how well the
 * night guesses the user's days, and the standing approvals. Every change is a tap of the
 * user's; the hub applies its own guards.
 */

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Fragment, useEffect, useState, type ReactElement, type ReactNode } from 'react';
import { Link } from 'react-router';
import { autonomyQuery, revokeStanding, type StandingGrant } from '../../api/autonomy';
import { answerFact, type Answer } from '../../api/dreams';
import { isHubError } from '../../api/errors';
import { hub } from '../../api/hub';
import {
  adoptPortrait,
  dropWaitingPortrait,
  forgetAdoptedPortrait,
  forgetFact,
  forgetPortraitLine,
  portraitQuery,
  rewordFact,
  rewordPortraitLine,
  type FactToKeep,
  type Guesses,
  type MemoryFact,
  type Portrait,
  type PortraitLine,
  type PortraitSection,
  type WaitingPortrait,
} from '../../api/portrait';
import { paths } from '../../app/links';
import { ConfirmDialog } from '../../design/Dialog';
import { offers } from '../../shared/assistant';
import { useToast } from '../../shared/toast';
import { AssistantProblem, FormSection, sentenceCased } from '../settings/AssistantParts';
import { nightCopy } from './copy';
import { NightPage, RewordDialog, nightErrorText, shortDay } from './parts';

const copy = nightCopy.portrait;
const LINE_MAX = 300;

type Ask =
  | { kind: 'refuse' }
  | { kind: 'forgetAll' }
  | { kind: 'forgetLine'; line: PortraitLine }
  | { kind: 'forgetFact'; fact: MemoryFact }
  | { kind: 'revoke'; grant: StandingGrant }
  | { kind: 'rewordWaiting'; line: PortraitLine }
  | { kind: 'rewordLine'; line: PortraitLine }
  | { kind: 'rewordFact'; fact: MemoryFact };

export function PortraitScreen() {
  const queryClient = useQueryClient();
  const toast = useToast();
  const query = useQuery(portraitQuery(hub));
  const approvals = useQuery({ ...autonomyQuery(hub), enabled: offers('autonomy') });
  const [dropped, setDropped] = useState<Set<string>>(new Set());
  const [edits, setEdits] = useState<Record<string, string>>({});
  const [ask, setAsk] = useState<Ask | null>(null);
  const data = query.data;
  const waiting = data?.portrait?.waiting ?? null;
  const waitingRev = waiting?.rev;

  // A new waiting portrait starts with every line kept as the night wrote it.
  useEffect(() => {
    setDropped(new Set());
    setEdits({});
  }, [waitingRev]);

  const failed = (error: unknown) => {
    toast.show({ text: nightErrorText(error, copy.off) });
    if (isHubError(error) && (error.code === 'changed_elsewhere' || error.code === 'not_found')) void query.refetch();
  };

  const write = async (call: () => Promise<Portrait>, done: string): Promise<boolean> => {
    try {
      queryClient.setQueryData(portraitQuery(hub).queryKey, await call());
      toast.show({ text: done });
      return true;
    } catch (error) {
      failed(error);
      return false;
    }
  };

  const answerToKeep = async (fact: FactToKeep, answer: Answer) => {
    try {
      await answerFact(hub, fact.night, fact.id, answer);
      toast.show({ text: answer === 'kept' ? nightCopy.dreams.factKept : nightCopy.dreams.factDropped });
    } catch (error) {
      failed(error);
    }
    void query.refetch();
    void queryClient.invalidateQueries({ queryKey: ['dreams'] });
  };

  const revoke = async (grant: StandingGrant) => {
    try {
      await revokeStanding(hub, grant.id);
      toast.show({ text: copy.revoked });
    } catch (error) {
      failed(error);
    }
    void approvals.refetch();
  };

  const toggle = (id: string) =>
    setDropped((current) => {
      const next = new Set(current);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });

  const confirm = () => {
    const current = ask;
    setAsk(null);
    if (!current) return;
    switch (current.kind) {
      case 'refuse':
        if (waiting) void write(() => dropWaitingPortrait(hub, waiting.rev), copy.refused);
        return;
      case 'forgetAll':
        void write(() => forgetAdoptedPortrait(hub), copy.forgotten);
        return;
      case 'forgetLine':
        void write(() => forgetPortraitLine(hub, current.line.id), copy.lineForgotten);
        return;
      case 'forgetFact':
        void write(() => forgetFact(hub, current.fact.id), copy.factForgotten);
        return;
      case 'revoke':
        void revoke(current.grant);
        return;
      default:
        return;
    }
  };

  return (
    <NightPage title={copy.title} intro={copy.intro}>
      {query.error ? <AssistantProblem text={nightErrorText(query.error, copy.off)} onRetry={() => void query.refetch()} /> : null}
      {!query.error && query.isPending ? <p className="t-secondary">{nightCopy.loading}</p> : null}
      {data ? (
        <>
          {waiting ? (
            <WaitingSection
              waiting={waiting}
              dropped={dropped}
              edits={edits}
              onToggle={toggle}
              onReword={(line) => setAsk({ kind: 'rewordWaiting', line })}
              onRefuse={() => setAsk({ kind: 'refuse' })}
              onAdopt={() => {
                const total = waiting.sections.reduce((n, section) => n + section.items.length, 0);
                if (dropped.size >= total) {
                  toast.show({ text: copy.allDropped });
                  return;
                }
                void write(() => adoptPortrait(hub, waiting.rev, [...dropped], edits), copy.adopted);
              }}
            />
          ) : null}
          {data.portrait ? (
            <FormSection
              title={copy.mine}
              footer={data.portrait.adopted?.since ? copy.since(shortDay(data.portrait.adopted.since)) : undefined}
            >
              {data.portrait.adopted ? (
                <>
                  <Lines
                    sections={data.portrait.adopted.sections}
                    render={(line) => (
                      <LineRow key={line.id} id={line.id} text={line.text}>
                        <button type="button" className="button button--plain" onClick={() => setAsk({ kind: 'rewordLine', line })}>
                          {nightCopy.reword}
                        </button>
                        <button
                          type="button"
                          className="button button--plain assistant-row__destructive"
                          onClick={() => setAsk({ kind: 'forgetLine', line })}
                        >
                          {nightCopy.forget}
                        </button>
                      </LineRow>
                    )}
                  />
                  <div className="night__bar">
                    <button type="button" className="button button--plain assistant-row__destructive" onClick={() => setAsk({ kind: 'forgetAll' })}>
                      {copy.forgetAll}
                    </button>
                  </div>
                </>
              ) : (
                <p className="assistant-row t-secondary">{copy.noPortrait}</p>
              )}
            </FormSection>
          ) : null}
          {data.to_keep.length > 0 ? (
            <FormSection title={copy.toKeep} footer={copy.toKeepFooter}>
              {data.to_keep.map((fact) => (
                <div key={fact.id} className="assistant-row" data-testid={`keep-${fact.id}`}>
                  <div className="assistant-row__text">
                    <p className="t-body">{fact.text}</p>
                    <p className="t-footnote t-secondary">{copy.proposedOn(shortDay(fact.night))}</p>
                  </div>
                  <div className="assistant-row__actions" role="group" aria-label={fact.text}>
                    <button type="button" className="button button--plain" onClick={() => void answerToKeep(fact, 'dropped')}>
                      {nightCopy.drop}
                    </button>
                    <button type="button" className="button button--primary" onClick={() => void answerToKeep(fact, 'kept')}>
                      {copy.retain}
                    </button>
                  </div>
                </div>
              ))}
            </FormSection>
          ) : null}
          {data.memory ? (
            <FormSection title={copy.memory} footer={copy.memoryFooter}>
              {data.memory.unavailable ? <p className="assistant-row assistant-row__pending">{copy.memoryUnavailable}</p> : null}
              {!data.memory.unavailable && data.memory.facts.length === 0 ? (
                <p className="assistant-row t-secondary">{copy.memoryEmpty}</p>
              ) : null}
              {data.memory.facts.map((fact) => (
                <LineRow key={fact.id} id={fact.id} text={fact.text} note={factNote(fact)}>
                  <button type="button" className="button button--plain" onClick={() => setAsk({ kind: 'rewordFact', fact })}>
                    {nightCopy.reword}
                  </button>
                  <button
                    type="button"
                    className="button button--plain assistant-row__destructive"
                    onClick={() => setAsk({ kind: 'forgetFact', fact })}
                  >
                    {nightCopy.forget}
                  </button>
                </LineRow>
              ))}
            </FormSection>
          ) : null}
          {data.guesses ? <GuessesSection guesses={data.guesses} /> : null}
          {offers('autonomy') && approvals.data ? (
            <FormSection title={copy.approvals}>
              {approvals.data.grants.length === 0 ? <p className="assistant-row t-secondary">{copy.approvalsEmpty}</p> : null}
              {approvals.data.grants.map((grant) => (
                <div key={grant.id} className="assistant-row" data-testid={`grant-${grant.id}`}>
                  <div className="assistant-row__text">
                    <p className="t-body">{sentenceCased(grant.rule)}</p>
                    <p className="t-footnote t-secondary">{grant.label}</p>
                  </div>
                  <div className="assistant-row__actions">
                    <button
                      type="button"
                      className="button button--plain assistant-row__destructive"
                      onClick={() => setAsk({ kind: 'revoke', grant })}
                    >
                      {copy.revoke}
                    </button>
                  </div>
                </div>
              ))}
              <div className="night__bar">
                <Link className="button button--plain" to={paths.approvals()}>
                  {copy.approvalsAll}
                </Link>
              </div>
            </FormSection>
          ) : null}
        </>
      ) : null}

      {ask?.kind === 'refuse' ? (
        <ConfirmDialog title={copy.refuseTitle} message={copy.refuseMessage} confirm={copy.refuse} cancel={nightCopy.cancel} onCancel={() => setAsk(null)} onConfirm={confirm} />
      ) : null}
      {ask?.kind === 'forgetAll' ? (
        <ConfirmDialog title={copy.forgetAllTitle} message={copy.forgetAllMessage} confirm={nightCopy.forget} cancel={nightCopy.cancel} onCancel={() => setAsk(null)} onConfirm={confirm} />
      ) : null}
      {ask?.kind === 'forgetLine' ? (
        <ConfirmDialog
          title={copy.forgetLineTitle}
          message={copy.forgetLineMessage(ask.line.text)}
          confirm={nightCopy.forget}
          cancel={nightCopy.cancel}
          onCancel={() => setAsk(null)}
          onConfirm={confirm}
        />
      ) : null}
      {ask?.kind === 'forgetFact' ? (
        <ConfirmDialog title={copy.forgetFactTitle} message={copy.forgetFactMessage} confirm={nightCopy.forget} cancel={nightCopy.cancel} onCancel={() => setAsk(null)} onConfirm={confirm} />
      ) : null}
      {ask?.kind === 'revoke' ? (
        <ConfirmDialog title={copy.revokeTitle} message={copy.revokeMessage} confirm={copy.revoke} cancel={nightCopy.cancel} onCancel={() => setAsk(null)} onConfirm={confirm} />
      ) : null}
      {ask?.kind === 'rewordWaiting' ? (
        <RewordDialog
          title={nightCopy.reword}
          initial={edits[ask.line.id] ?? ask.line.text}
          max={LINE_MAX}
          onClose={() => setAsk(null)}
          onSave={async (text) => {
            const id = ask.line.id;
            setEdits((current) => ({ ...current, [id]: text }));
            setDropped((current) => {
              const next = new Set(current);
              next.delete(id);
              return next;
            });
            return true;
          }}
        />
      ) : null}
      {ask?.kind === 'rewordLine' ? (
        <RewordDialog
          title={nightCopy.reword}
          initial={ask.line.text}
          max={LINE_MAX}
          onClose={() => setAsk(null)}
          onSave={(text) => write(() => rewordPortraitLine(hub, ask.line.id, text), copy.lineReworded)}
        />
      ) : null}
      {ask?.kind === 'rewordFact' ? (
        <RewordDialog
          title={nightCopy.reword}
          initial={ask.fact.text}
          max={LINE_MAX}
          onClose={() => setAsk(null)}
          onSave={(text) => write(() => rewordFact(hub, ask.fact.id, text), copy.factReworded)}
        />
      ) : null}
    </NightPage>
  );
}

function factNote(fact: MemoryFact): string | undefined {
  const parts = [fact.since ? copy.factSince(shortDay(fact.since)) : null, fact.until ? copy.factUntil(shortDay(fact.until)) : null];
  const text = parts.filter(Boolean).join(' · ');
  return text || undefined;
}

function Lines({ sections, render }: { sections: PortraitSection[]; render: (line: PortraitLine) => ReactElement }) {
  return (
    <>
      {sections.map((section, index) => (
        <Fragment key={`${index}-${section.title ?? ''}`}>
          {section.title ? <p className="night__subhead">{section.title}</p> : null}
          {section.items.map(render)}
        </Fragment>
      ))}
    </>
  );
}

function LineRow({
  id,
  text,
  note,
  className = '',
  children,
}: {
  id: string;
  text: string;
  note?: string | undefined;
  className?: string;
  children: ReactNode;
}) {
  return (
    <div className={`assistant-row ${className}`} data-testid={`line-${id}`}>
      <div className="assistant-row__text">
        <p className="t-body">{text}</p>
        {note ? <p className="t-footnote t-secondary">{note}</p> : null}
      </div>
      <div className="assistant-row__actions" role="group" aria-label={text}>
        {children}
      </div>
    </div>
  );
}

function WaitingSection({
  waiting,
  dropped,
  edits,
  onToggle,
  onReword,
  onRefuse,
  onAdopt,
}: {
  waiting: WaitingPortrait;
  dropped: Set<string>;
  edits: Record<string, string>;
  onToggle: (id: string) => void;
  onReword: (line: PortraitLine) => void;
  onRefuse: () => void;
  onAdopt: () => void;
}) {
  const total = waiting.sections.reduce((n, section) => n + section.items.length, 0);
  const changed = dropped.size > 0 || Object.keys(edits).length > 0;
  return (
    <FormSection title={copy.waiting} footer={waiting.night ? copy.waitingFooter(shortDay(waiting.night)) : undefined}>
      {waiting.what_moved ? (
        <div className="night__moved">
          <p className="night-card__label">{copy.whatMoved}</p>
          <p className="t-body">{waiting.what_moved}</p>
        </div>
      ) : null}
      <Lines
        sections={waiting.sections}
        render={(line) => {
          const isDropped = dropped.has(line.id);
          const edited = edits[line.id];
          return (
            <LineRow
              key={line.id}
              id={line.id}
              text={edited ?? line.text}
              className={isDropped ? 'night__line--dropped' : edited ? 'night__line--edited' : ''}
            >
              <button type="button" className="button button--plain" onClick={() => onReword(line)} disabled={isDropped}>
                {nightCopy.reword}
              </button>
              <button type="button" className="button button--plain" aria-pressed={isDropped} onClick={() => onToggle(line.id)}>
                {isDropped ? nightCopy.keep : nightCopy.drop}
              </button>
            </LineRow>
          );
        }}
      />
      <div className="night__bar">
        <button type="button" className="button button--plain assistant-row__destructive" onClick={onRefuse}>
          {copy.refuse}
        </button>
        <button type="button" className="button button--primary" onClick={onAdopt}>
          {changed ? copy.adoptCount(total - dropped.size, total) : copy.adopt}
        </button>
      </div>
    </FormSection>
  );
}

function GuessesSection({ guesses }: { guesses: Guesses }) {
  return (
    <FormSection title={copy.guesses} footer={guesses.told_in_the_briefing ? copy.told : copy.notTold}>
      <div className="night__score">
        <p className="t-title3">{guesses.checked > 0 ? copy.record(guesses.came_true, guesses.checked, guesses.days) : copy.noRecord}</p>
        {guesses.sure_checked > 0 ? (
          <p className="t-footnote t-secondary">{copy.sure(guesses.sure_came_true, guesses.sure_checked, guesses.sure_from)}</p>
        ) : null}
      </div>
      <p className="night__subhead">{copy.today}</p>
      {guesses.today.length === 0 ? <p className="assistant-row t-secondary">{copy.todayEmpty}</p> : null}
      {guesses.today.map((guess, index) => (
        <div key={`today-${index}`} className="assistant-row">
          <p className="t-body assistant-row__text">{guess.what}</p>
          <span className="night__state">{copy.confidence(guess.confidence)}</span>
        </div>
      ))}
      {guesses.recent.length > 0 ? <p className="night__subhead">{copy.recent}</p> : null}
      {guesses.recent.map((guess, index) => (
        <div key={`recent-${index}`} className="assistant-row" data-testid={`guess-${guess.day}-${index}`}>
          <div className="assistant-row__text">
            <p className="t-body">{guess.what}</p>
            <p className="t-footnote t-secondary">
              {shortDay(guess.day)} · {copy.confidence(guess.confidence)}
            </p>
          </div>
          <span className={`night__state ${guess.came_true === true ? 'night__good' : guess.came_true === false ? 'night__bad' : ''}`}>
            {guess.came_true === true ? copy.cameTrue : guess.came_true === false ? copy.missed : copy.unchecked}
          </span>
        </div>
      ))}
    </FormSection>
  );
}
