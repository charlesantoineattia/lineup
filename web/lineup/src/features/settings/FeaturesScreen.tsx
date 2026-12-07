/**
 * Réglages › Fonctionnalités (docs/hub-api.md §2.5): every optional feature of the hub, a
 * switch for those the app may turn off and on, and for the others what to set up on the
 * server. A change holds for every device; the app reads `/about` again right after, so
 * what was turned off leaves the sidebar, Aujourd’hui and the palette at once.
 */

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { featuresQuery, switchFeature, type FeatureState } from '../../api/features';
import { hub } from '../../api/hub';
import { isHubError } from '../../api/errors';
import { refreshAbout } from '../../shared/AboutProvider';
import { useToast } from '../../shared/toast';
import { AssistantPage, AssistantProblem, FormSection, SwitchRow, assistantErrorText } from './AssistantParts';
import { settingsCopy } from './copy';

const copy = settingsCopy.features;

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
      {!list.error && list.isPending ? <p className="t-secondary">{settingsCopy.assistant.loading}</p> : null}
      {switchable.length > 0 ? (
        <FormSection title={copy.switchable} footer={copy.footer}>
          {switchable.map((feature) => {
            const note = restartNote(feature);
            return (
              <div key={feature.name} className="feature-switch">
                <SwitchRow label={feature.label} checked={feature.on} onChange={(on) => void change(feature, on)} />
                {note ? <p className="assistant-row t-footnote t-secondary">{note}</p> : null}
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
