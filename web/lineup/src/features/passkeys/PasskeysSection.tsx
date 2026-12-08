/** Réglages › Clés d’accès: every paired browser's passkey (docs/hub-api.md §2.6), to remove one. */

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { hub } from '../../api/hub';
import { deletePasskey, listPasskeys, type Passkey } from '../../api/passkeys';
import { useSession } from '../../auth/session';
import { ConfirmDialog } from '../../design/Dialog';
import { commonCopy } from '../../shared/copy';
import { shortDate } from '../../shared/format';
import { passkeyCopy } from './copy';

const copy = passkeyCopy.list;

export function PasskeysSection() {
  const { device } = useSession();
  const queryClient = useQueryClient();
  const query = useQuery({ queryKey: ['passkeys', 'all'], queryFn: () => listPasskeys(hub), retry: false });
  const [removing, setRemoving] = useState<Passkey | null>(null);
  const [error, setError] = useState<string | null>(null);

  // An older hub has no passkeys: nothing to list.
  if (query.isError) return null;
  const passkeys = query.data;

  const remove = async (passkey: Passkey) => {
    setRemoving(null);
    setError(null);
    try {
      await deletePasskey(hub, passkey.id);
    } catch {
      setError(copy.failed);
    }
    await queryClient.invalidateQueries({ queryKey: ['passkeys'] });
  };

  const owner = (passkey: Passkey) => (passkey.device === device?.id ? copy.thisBrowser : passkey.device_name);

  return (
    <div className="settings__group" data-testid="passkeys">
      <h2 className="t-section-header">{copy.title}</h2>
      <div className="settings__card">
        {passkeys === undefined ? <p className="t-subheadline">{copy.loading}</p> : null}
        {passkeys?.length === 0 ? <p className="t-subheadline">{copy.none}</p> : null}
        {passkeys?.map((passkey) => (
          <div key={passkey.id} className="settings__passkey">
            <div>
              <p className="t-headline">{owner(passkey)}</p>
              <p className="t-subheadline t-secondary">
                {copy.created(shortDate(new Date(passkey.created_at)))} ·{' '}
                {passkey.last_used_at ? copy.used(shortDate(new Date(passkey.last_used_at))) : copy.neverUsed}
              </p>
            </div>
            <button type="button" className="button button--plain" aria-label={copy.removeLabel(owner(passkey))} onClick={() => setRemoving(passkey)}>
              {copy.remove}
            </button>
          </div>
        ))}
      </div>
      {error ? (
        <p className="field__error" role="alert">
          {error}
        </p>
      ) : null}
      <p className="t-subheadline">{copy.footer}</p>
      {removing ? (
        <ConfirmDialog
          title={copy.removeConfirm}
          confirm={copy.remove}
          cancel={commonCopy.cancel}
          onCancel={() => setRemoving(null)}
          onConfirm={() => void remove(removing)}
        />
      ) : null}
    </div>
  );
}
