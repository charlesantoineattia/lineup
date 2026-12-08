/**
 * Réglages (DESIGN §9.3): this device and "Déconnecter", the features, the main chats, then
 * the assistant's three screens.
 */

import { useState } from 'react';
import { Link, useNavigate } from 'react-router';
import { paths } from '../../app/links';
import { useSession } from '../../auth/session';
import { Icon } from '../../design/Icon';
import { offers } from '../../shared/assistant';
import { settingsCopy as copy } from './copy';
import { MainChannelsSection } from './MainChannelsSection';
import './settings.css';

export function SettingsScreen() {
  const { device, signOut } = useSession();
  const navigate = useNavigate();
  const [working, setWorking] = useState(false);

  const links = [
    { feature: 'followups' as const, to: paths.followUps(), title: copy.assistant.followUps, footer: copy.assistant.followUpsFooter },
    { feature: 'sentinel' as const, to: paths.sentinel(), title: copy.assistant.sentinel, footer: copy.assistant.sentinelFooter },
    { feature: 'autonomy' as const, to: paths.approvals(), title: copy.assistant.approvals, footer: copy.assistant.approvalsFooter },
  ].filter((link) => offers(link.feature));

  const onSignOut = async () => {
    if (!window.confirm(copy.signOutConfirm)) return;
    setWorking(true);
    await signOut();
    navigate(paths.pair(), { replace: true });
  };

  return (
    <section className="settings" aria-labelledby="settings-title">
      <h1 className="t-large-title" id="settings-title">
        {copy.title}
      </h1>
      <div className="settings__group">
        <h2 className="t-section-header">{copy.thisDevice}</h2>
        <div className="settings__card">
          <p className="t-headline">{device?.name}</p>
          <p className="t-subheadline">{device?.machine ? copy.machine(device.machine) : copy.noMachine}</p>
          <p className="t-subheadline">{copy.version(__APP_VERSION__)}</p>
        </div>
        <button type="button" className="button settings__sign-out" onClick={onSignOut} disabled={working}>
          <Icon name="signOut" size={15} />
          {working ? copy.signingOut : copy.signOut}
        </button>
        <p className="t-subheadline">{copy.signOutFooter}</p>
      </div>
      <div className="settings__group">
        <h2 className="t-section-header">{copy.features.title}</h2>
        <nav className="settings__links" aria-label={copy.features.title}>
          <Link to={paths.features()} className="settings__link">
            <span className="t-headline">{copy.features.title}</span>
            <span className="t-subheadline t-secondary">{copy.features.linkFooter}</span>
            <Icon name="chevronRight" size={14} />
          </Link>
        </nav>
      </div>
      <MainChannelsSection />
      {links.length > 0 ? (
        <div className="settings__group">
          <h2 className="t-section-header">{copy.assistant.title}</h2>
          <nav className="settings__links" aria-label={copy.assistant.title}>
            {links.map((link) => (
              <Link key={link.to} to={link.to} className="settings__link">
                <span className="t-headline">{link.title}</span>
                <span className="t-subheadline t-secondary">{link.footer}</span>
                <Icon name="chevronRight" size={14} />
              </Link>
            ))}
          </nav>
        </div>
      ) : null}
      <p className="t-secondary">{copy.rest}</p>
    </section>
  );
}
