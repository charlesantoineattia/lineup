/**
 * Réglages › Fonctionnalités (docs/hub-api.md §2.5): every optional feature of the hub, a
 * switch for those the app may turn off and on, and for the others what to set up on the
 * server. A change holds for every device; the app reads `/about` again right after, so
 * what was turned off leaves the sidebar, Aujourd’hui and the palette at once. Where the
 * server's warden runs WhatsApp and the remote browser (deploy/hostinger.yml), their rows
 * also link WhatsApp (its QR code) and open the browser's page.
 */

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { featuresQuery, switchFeature, type FeatureState } from '../../api/features';
import { hub } from '../../api/hub';
import { isHubError } from '../../api/errors';
import { browserDoor, whatsappLink } from '../../api/services';
import { refreshAbout } from '../../shared/AboutProvider';
import { useToast } from '../../shared/toast';
import { AssistantPage, AssistantProblem, FormSection, SwitchRow, assistantErrorText } from './AssistantParts';
import { assistantCopy, featuresCopy as copy } from './copy';

export function featureErrorText(error: unknown): string {
  if (isHubError(error) && error.body?.code === 'not_set_up') return copy.notSetUp;
  return assistantErrorText(error, copy.off);
}

/** What waits for the server's next start, if anything. */
export function restartNote(feature: FeatureState): string | null {
  if (!feature.restart_needed) return null;
  if (!feature.on) return copy.restartOff;
  return feature.served ? copy.restartAssistant : copy.restartOn;
}

/** WhatsApp on and running: the QR code that links it, read again until it is linked. */
function WhatsAppLinkRow() {
  const link = useQuery({
    queryKey: ['whatsapp-link'],
    queryFn: () => whatsappLink(hub),
    refetchInterval: (query) => (query.state.data?.state === 'linked' ? false : 5000),
  });
  const data = link.data;
  if (link.error || data?.state === 'failed') {
    return <p className="assistant-row t-footnote t-secondary">{copy.whatsappFailed}</p>;
  }
  if (!data || data.state === 'starting') {
    return <p className="assistant-row t-footnote t-secondary">{copy.whatsappStarting}</p>;
  }
  if (data.state === 'linked') {
    return <p className="assistant-row t-footnote t-secondary">{copy.whatsappLinked}</p>;
  }
  return (
    <div className="assistant-row feature-qr">
      {data.qr ? <img src={data.qr} alt={copy.whatsappQr} width={240} height={240} /> : null}
      <p className="t-footnote t-secondary">{copy.whatsappScan}</p>
    </div>
  );
}

/** The remote browser on and running: its page, through a link that opens it once. */
function BrowserDoorRow() {
  const toast = useToast();
  const open = async () => {
    // Opened at once, filled once the link is there: a window opened later is blocked.
    const opened = window.open('', '_blank');
    try {
      const link = await browserDoor(hub);
      if (opened) {
        opened.opener = null;
        opened.location.href = link;
      } else {
        window.location.href = link;
      }
    } catch {
      opened?.close();
      toast.show({ text: copy.browserFailed });
    }
  };
  return (
    <div className="assistant-row">
      <button type="button" className="button button--plain" onClick={() => void open()}>
        {copy.browserOpen}
      </button>
      <p className="t-footnote t-secondary">{copy.browserFooter}</p>
    </div>
  );
}

export function FeaturesScreen() {
  const queryClient = useQueryClient();
  const toast = useToast();
  const list = useQuery(featuresQuery(hub));
  const key = featuresQuery(hub).queryKey;

  const change = async (feature: FeatureState, on: boolean) => {
    const before = queryClient.getQueryData(key);
    queryClient.setQueryData(key, (old) =>
      old ? { features: old.features.map((entry) => (entry.name === feature.name ? { ...entry, on } : entry)) } : old,
    );
    try {
      const after = await switchFeature(hub, feature.name, on);
      queryClient.setQueryData(key, (old) =>
        old ? { features: old.features.map((entry) => (entry.name === after.name ? after : entry)) } : old,
      );
      toast.show({ text: on ? copy.turnedOn(after.label) : copy.turnedOff(after.label) });
      await refreshAbout(queryClient);
    } catch (error) {
      queryClient.setQueryData(key, before);
      toast.show({ text: featureErrorText(error) });
    }
  };

  const features = list.data?.features ?? [];
  const switchable = features.filter((feature) => feature.switchable);
  const serverSide = features.filter((feature) => !feature.switchable);

  return (
    <AssistantPage title={copy.title}>
      {list.error ? <AssistantProblem text={featureErrorText(list.error)} onRetry={() => void list.refetch()} /> : null}
      {!list.error && list.isPending ? <p className="t-secondary">{assistantCopy.loading}</p> : null}
      {switchable.length > 0 ? (
        <FormSection title={copy.switchable} footer={copy.footer}>
          {switchable.map((feature) => {
            const note = restartNote(feature);
            return (
              <div key={feature.name} className="feature-switch">
                <SwitchRow label={feature.label} checked={feature.on} onChange={(on) => void change(feature, on)} />
                {note ? <p className="assistant-row t-footnote t-secondary">{note}</p> : null}
                {feature.name === 'whatsapp' && feature.on && feature.served ? <WhatsAppLinkRow /> : null}
                {feature.name === 'browser' && feature.on && feature.served ? <BrowserDoorRow /> : null}
              </div>
            );
          })}
        </FormSection>
      ) : null}
      {serverSide.length > 0 ? (
        <FormSection title={copy.serverSide}>
          {serverSide.map((feature) => (
            <div key={feature.name} className="assistant-row feature-server">
              <span className="t-headline">{feature.label}</span>
              <span className="t-subheadline t-secondary">{feature.missing ?? copy.perDevice}</span>
            </div>
          ))}
        </FormSection>
      ) : null}
    </AssistantPage>
  );
}
