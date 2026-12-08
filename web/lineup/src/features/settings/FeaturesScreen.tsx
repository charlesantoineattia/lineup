/**
 * Réglages › Fonctionnalités (docs/hub-api.md §2.5 and §2.6): what is still to connect at the top,
 * then every feature in the setup's groups, each with its own line and one clear state (on, off,
 * to connect, set on each phone). A switch holds for every device; the app reads `/about` again
 * right after, so what was turned off leaves the sidebar, Aujourd’hui and the palette at once.
 * Where the server's warden runs WhatsApp and the remote browser (deploy/hostinger.yml), their
 * rows also link WhatsApp (its QR code) and open the browser's page.
 */

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { featuresQuery, switchFeature, toConnectQuery, type FeatureState, type ToConnect } from '../../api/features';
import { hub } from '../../api/hub';
import { isHubError } from '../../api/errors';
import { browserDoor, whatsappLink } from '../../api/services';
import { refreshAbout } from '../../shared/AboutProvider';
import { useToast } from '../../shared/toast';
import { AssistantPage, AssistantProblem, FormSection, assistantErrorText } from './AssistantParts';
import { assistantCopy, featuresCopy as copy } from './copy';
import { docUrl, featureKind, groupFeatures, hasSwitch, setIn } from './featureList';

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

function GuideLink({ doc, label }: { doc: string | null | undefined; label: string }) {
  const url = docUrl(doc);
  if (!url) return null;
  return (
    <a className="feature-row__guide t-footnote" href={url} target="_blank" rel="noreferrer" aria-label={copy.guideFor(label)}>
      {copy.guide}
    </a>
  );
}

function ToConnectSection({ items }: { items: ToConnect[] }) {
  if (items.length === 0) return null;
  return (
    <FormSection title={copy.toConnect(items.length)} footer={copy.toConnectFooter}>
      {items.map((item) => (
        <div key={item.key} className="feature-row">
          <div className="feature-row__text">
            <span>{item.label}</span>
            <span className="t-footnote t-secondary">{item.group_label}</span>
          </div>
          <div className="feature-row__end">
            <GuideLink doc={item.doc} label={item.label} />
          </div>
        </div>
      ))}
    </FormSection>
  );
}

function FeatureRow({ feature, onTurn }: { feature: FeatureState; onTurn: (on: boolean) => void }) {
  const kind = featureKind(feature);
  const note = restartNote(feature);
  const withSwitch = hasSwitch(feature);
  const detail =
    kind === 'connect'
      ? feature.missing
      : kind === 'device'
        ? copy.perDevice
        : !withSwitch && setIn(feature) === 'server'
          ? copy.serverOnly
          : null;
  const running = feature.on && feature.served;
  return (
    <div className="feature-item">
      <div className={`feature-row feature-row--${kind}`} data-testid={`feature-${feature.name}`}>
        <div className="feature-row__text">
          <span>{feature.label}</span>
          {feature.description ? <span className="t-footnote t-secondary">{feature.description}</span> : null}
          {detail ? <span className="feature-row__detail t-footnote">{detail}</span> : null}
          {note ? <span className="feature-row__detail t-footnote">{note}</span> : null}
        </div>
        <div className="feature-row__end">
          {kind === 'connect' ? <GuideLink doc={feature.doc} label={feature.label} /> : null}
          {withSwitch ? (
            <label className="feature-row__switch">
              <span className="t-footnote t-secondary" aria-hidden="true">
                {copy.state[kind]}
              </span>
              <input type="checkbox" role="switch" aria-label={feature.label} checked={feature.on} onChange={(event) => onTurn(event.target.checked)} />
            </label>
          ) : (
            <span className={`chip feature-state feature-state--${kind}`}>{copy.state[kind]}</span>
          )}
        </div>
      </div>
      {feature.name === 'whatsapp' && running ? <WhatsAppLinkRow /> : null}
      {feature.name === 'browser' && running ? <BrowserDoorRow /> : null}
    </div>
  );
}

export function FeaturesScreen() {
  const queryClient = useQueryClient();
  const toast = useToast();
  const list = useQuery(featuresQuery(hub));
  const toConnect = useQuery(toConnectQuery(hub));
  const key = featuresQuery(hub).queryKey;

  const change = async (feature: FeatureState, on: boolean) => {
    const before = queryClient.getQueryData(key);
    queryClient.setQueryData(key, (old) =>
      old ? { features: old.features.map((entry) => (entry.name === feature.name ? { ...entry, on } : entry)) } : old,
    );
    try {
      const after = await switchFeature(hub, feature.name, on);
      queryClient.setQueryData(key, (old) =>
        old ? { features: old.features.map((entry) => (entry.name === after.name ? { ...entry, ...after } : entry)) } : old,
      );
      toast.show({ text: on ? copy.turnedOn(after.label) : copy.turnedOff(after.label) });
      await refreshAbout(queryClient);
    } catch (error) {
      queryClient.setQueryData(key, before);
      toast.show({ text: featureErrorText(error) });
    }
  };

  const groups = groupFeatures(list.data?.features ?? [], copy.other);

  return (
    <AssistantPage title={copy.title}>
      {list.data ? <p className="t-subheadline t-secondary">{copy.intro}</p> : null}
      {list.error ? <AssistantProblem text={featureErrorText(list.error)} onRetry={() => void list.refetch()} /> : null}
      {!list.error && list.isPending ? <p className="t-secondary">{assistantCopy.loading}</p> : null}
      <ToConnectSection items={toConnect.data?.items ?? []} />
      {groups.map((group, index) => (
        <FormSection key={group.key || 'other'} title={group.label ?? undefined} footer={index === groups.length - 1 ? copy.footer : undefined}>
          {group.features.map((feature) => (
            <FeatureRow key={feature.name} feature={feature} onTurn={(on) => void change(feature, on)} />
          ))}
        </FormSection>
      ))}
    </AssistantPage>
  );
}
