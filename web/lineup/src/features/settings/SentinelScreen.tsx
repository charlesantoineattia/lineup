/**
 * Sentinelle: the home's fixed rules with their switches and what each lacks to run, the
 * latest alerts (read only), and the devices the router saw, to mark known or unknown,
 * rename or forget. Device names are their owners' and alerts may quote them: text only.
 */

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { hub } from '../../api/hub';
import {
  LABEL_LIMIT,
  forgetNetworkDevice,
  sentinelDevicesQuery,
  sentinelQuery,
  setSentinelRule,
  updateNetworkDevice,
  type NetworkDevice,
  type SentinelRule,
} from '../../api/sentinel';
import { ConfirmDialog, Dialog } from '../../design/Dialog';
import { commonCopy } from '../../shared/copy';
import { agoAge, parseInstant, shortDate, clock } from '../../shared/format';
import { useToast } from '../../shared/toast';
import { settingsCopy } from './copy';
import { FormSection, AssistantPage, AssistantProblem, SwitchRow, assistantErrorText } from './AssistantParts';

const copy = settingsCopy.sentinel;

const shownName = (device: NetworkDevice) => device.label ?? device.name;

function ruleNote(rule: SentinelRule, now: Date): { text: string; pending: boolean } | null {
  if (!rule.available && rule.missing) return { text: copy.missing[rule.missing] ?? copy.missing.unknown, pending: true };
  if (!rule.available) return { text: copy.missing.unknown, pending: true };
  if (rule.last_error) return { text: copy.ruleFailed, pending: true };
  const checked = parseInstant(rule.last_check);
  return checked ? { text: copy.checked(agoAge(checked, now)), pending: false } : null;
}

function where(device: NetworkDevice, now: Date): string {
  const seen = parseInstant(device.last_seen);
  return [device.connection ? copy.connection[device.connection] : null, device.ip, seen ? copy.seen(agoAge(seen, now)) : null]
    .filter(Boolean)
    .join(' · ');
}

export function SentinelScreen() {
  const queryClient = useQueryClient();
  const toast = useToast();
  const overview = useQuery(sentinelQuery(hub));
  const devices = useQuery(sentinelDevicesQuery(hub));
  const [renaming, setRenaming] = useState<NetworkDevice | null>(null);
  const [forgetting, setForgetting] = useState<NetworkDevice | null>(null);
  const now = new Date();

  const failed = (error: unknown) => toast.show({ text: assistantErrorText(error, copy.off) });
  const devicesKey = sentinelDevicesQuery(hub).queryKey;
  const putDevice = (next: NetworkDevice) =>
    queryClient.setQueryData(devicesKey, (old) => (old ? { devices: old.devices.map((d) => (d.mac === next.mac ? next : d)) } : old));

  const setRule = async (rule: SentinelRule, enabled: boolean) => {
    const key = sentinelQuery(hub).queryKey;
    const swap = (next: SentinelRule) =>
      queryClient.setQueryData(key, (old) => (old ? { ...old, rules: old.rules.map((r) => (r.id === next.id ? next : r)) } : old));
    swap({ ...rule, enabled });
    try {
      swap((await setSentinelRule(hub, rule.id, enabled)).rule);
    } catch (error) {
      swap(rule);
      failed(error);
    }
  };

  const update = async (device: NetworkDevice, change: { status?: 'known' | 'flagged'; label?: string }) => {
    try {
      putDevice((await updateNetworkDevice(hub, device.mac, change)).device);
      return true;
    } catch (error) {
      failed(error);
      return false;
    }
  };

  const forget = async (device: NetworkDevice) => {
    try {
      await forgetNetworkDevice(hub, device.mac);
      queryClient.setQueryData(devicesKey, (old) => (old ? { devices: old.devices.filter((d) => d.mac !== device.mac) } : old));
      toast.show({ text: copy.forgotten });
    } catch (error) {
      failed(error);
    }
  };

  const error = overview.error ?? devices.error;
  const away = overview.data?.away;

  return (
    <AssistantPage title={settingsCopy.assistant.sentinel}>
      {error ? (
        <AssistantProblem
          text={assistantErrorText(error, copy.off)}
          onRetry={() => {
            void overview.refetch();
            void devices.refetch();
          }}
        />
      ) : null}
      {!error && overview.isPending ? <p className="t-secondary">{settingsCopy.assistant.loading}</p> : null}
      {overview.data ? (
        <>
          <FormSection title={copy.rules} footer={away === true ? copy.away : away === false ? copy.home : copy.awayUnknown}>
            {overview.data.rules.map((rule) => {
              const note = ruleNote(rule, now);
              return (
                <div key={rule.id} className="assistant-rule">
                  <SwitchRow label={rule.title} checked={rule.enabled} onChange={(on) => void setRule(rule, on)} />
                  {note ? <p className={`assistant-rule__note t-footnote ${note.pending ? 'assistant-row__pending' : 't-secondary'}`}>{note.text}</p> : null}
                </div>
              );
            })}
          </FormSection>
          <FormSection title={copy.alerts}>
            {overview.data.alerts.length === 0 ? <p className="assistant-row t-secondary">{copy.alertsEmpty}</p> : null}
            {overview.data.alerts.map((alert) => {
              const at = parseInstant(alert.at);
              return (
                <div key={alert.id} className="assistant-row">
                  <div className="assistant-row__text">
                    <p className="t-subheadline">{alert.text}</p>
                    {at ? <p className="t-footnote t-secondary">{`${shortDate(at, now)} ${clock(at)}`}</p> : null}
                  </div>
                </div>
              );
            })}
          </FormSection>
        </>
      ) : null}
      {devices.data ? (
        <FormSection title={copy.devices} footer={copy.devicesFooter}>
          {devices.data.devices.length === 0 ? <p className="assistant-row t-secondary">{copy.devicesEmpty}</p> : null}
          {devices.data.devices.map((device) => (
            <div key={device.mac} className="assistant-row" data-testid={`device-${device.mac}`}>
              <div className="assistant-row__text">
                <p className="t-headline">
                  {shownName(device)} <span className={`assistant-status assistant-status--${device.status}`}>{copy.status[device.status] ?? copy.status.flagged}</span>
                </p>
                {device.label ? <p className="t-subheadline t-secondary">{device.name}</p> : null}
                <p className="t-footnote t-secondary">{where(device, now)}</p>
              </div>
              <div className="assistant-row__actions" role="group" aria-label={settingsCopy.assistant.actions(shownName(device))}>
                {device.status !== 'known' ? (
                  <button type="button" className="button button--plain" onClick={() => void update(device, { status: 'known' })}>
                    {copy.markKnown}
                  </button>
                ) : null}
                {device.status !== 'flagged' ? (
                  <button type="button" className="button button--plain" onClick={() => void update(device, { status: 'flagged' })}>
                    {copy.markFlagged}
                  </button>
                ) : null}
                <button type="button" className="button button--plain" onClick={() => setRenaming(device)}>
                  {copy.rename}
                </button>
                <button type="button" className="button button--plain assistant-row__destructive" onClick={() => setForgetting(device)}>
                  {copy.forget}
                </button>
              </div>
            </div>
          ))}
        </FormSection>
      ) : null}
      {renaming ? (
        <RenameDialog
          device={renaming}
          onClose={() => setRenaming(null)}
          onSave={async (label) => {
            if (await update(renaming, { label })) setRenaming(null);
          }}
        />
      ) : null}
      {forgetting ? (
        <ConfirmDialog
          title={copy.forgetTitle(shownName(forgetting))}
          message={copy.forgetMessage}
          confirm={copy.forget}
          cancel={commonCopy.cancel}
          onCancel={() => setForgetting(null)}
          onConfirm={() => {
            const device = forgetting;
            setForgetting(null);
            void forget(device);
          }}
        />
      ) : null}
    </AssistantPage>
  );
}

function RenameDialog({ device, onClose, onSave }: { device: NetworkDevice; onClose: () => void; onSave: (label: string) => Promise<void> }) {
  const [label, setLabel] = useState(device.label ?? '');
  const [busy, setBusy] = useState(false);
  const save = async () => {
    setBusy(true);
    await onSave(label.trim());
    setBusy(false);
  };
  return (
    <Dialog
      title={copy.rename}
      onClose={onClose}
      footer={
        <>
          <button type="button" className="button" onClick={onClose}>
            {commonCopy.cancel}
          </button>
          <button type="button" className="button button--primary" onClick={() => void save()} disabled={busy}>
            {settingsCopy.followUps.save}
          </button>
        </>
      }
    >
      <form
        className="dialog-form"
        onSubmit={(event) => {
          event.preventDefault();
          void save();
        }}
      >
        <p className="t-secondary">{copy.renameMessage(device.name)}</p>
        <div className="form-card">
          <div className="form-field">
            <input
              className="form-input"
              aria-label={copy.renameField}
              placeholder={copy.renameField}
              maxLength={LABEL_LIMIT}
              value={label}
              onChange={(event) => setLabel(event.target.value)}
              data-autofocus
            />
          </div>
        </div>
      </form>
    </Dialog>
  );
}
