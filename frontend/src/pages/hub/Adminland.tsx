import { useAdminland } from "../../api/hubSettings";
import { AppLink } from "../academy/AcademyLayout";
import { SettingsFrame, cardClass, focus, useHubAdmin } from "./SettingsLayout";

// « Adminland », d'après le tableau de bord v1 `/adminland` : ce qui concerne le
// hub entier ou le réseau. Les chiffres du hub, les portes (réglages du hub,
// consommation de Nova, fusion de personnes, réseau des hubs et prise
// d'identité pour un·e superadmin) et la liste des administrateurs. Admins du
// hub, comme la v1. La fusion de personnes s'ouvre encore dans l'écran v1 (un·e
// admin de hub peut fusionner deux comptes d'un seul hub, ce que l'écran du
// réseau, réservé aux superadmins, ne permet pas).

const tileClass = `${cardClass} flex min-h-16 min-w-0 flex-col justify-center gap-0.5 px-4 py-3 no-underline hover:shadow ${focus}`;

export function Adminland() {
  const admin = useHubAdmin();
  const query = useAdminland(admin === true);
  return (
    <SettingsFrame title="Adminland" screen="adminland" admin={admin} query={query}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-encre-douce">
            L'administration de {d.hub.name} : ce qui concerne le hub entier ou le réseau. Le détail des réglages se trouve dans les réglages du hub.
          </p>
          <p className="m-0 flex flex-wrap gap-x-6 gap-y-1 text-encre" data-testid="adminland-chiffres">
            <span>
              <strong>{d.members_count}</strong> {d.members_count > 1 ? "membres" : "membre"}
            </span>
            <span>
              <strong>{d.projects_count}</strong> {d.projects_count > 1 ? "projets" : "projet"}
            </span>
          </p>
          <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2 xl:grid-cols-3" aria-label="Portes d'Adminland">
            <li className="min-w-0">
              <AppLink url="/app/hub/settings" className={tileClass} data-testid="adminland-hub-settings-link">
                <span className="font-bold text-encre">Réglages du hub</span>
                <span className="text-sm text-texte-discret">Personnes, projets, outils, intégrations : tout ce qui ne concerne que ce hub.</span>
              </AppLink>
            </li>
            <li className="min-w-0">
              <AppLink url="/app/hub/settings/nova-usage" className={tileClass} data-testid="adminland-nova-usage-link">
                <span className="font-bold text-encre">Consommation de Nova</span>
                <span className="text-sm text-texte-discret">Ce que Nova a consommé dans ce hub.</span>
              </AppLink>
            </li>
            <li className="min-w-0">
              <AppLink url="/app/hub/settings/people-merges" className={tileClass} data-testid="adminland-people-merge-link">
                <span className="font-bold text-encre">Fusionner des personnes</span>
                <span className="text-sm text-texte-discret">Réunir deux comptes qui désignent la même personne.</span>
              </AppLink>
            </li>
            <li className="min-w-0">
              <AppLink url="/app/design-system" className={tileClass} data-testid="adminland-design-system-link">
                <span className="font-bold text-encre">Design system</span>
                <span className="text-sm text-texte-discret">Les couleurs, la typographie et les pièces de l'app, en direct : une retouche faite là se voit partout.</span>
              </AppLink>
            </li>
            {d.superadmin && (
              <>
                <li className="min-w-0">
                  <AppLink url="/app/network/hubs" className={tileClass} data-testid="adminland-network-link">
                    <span className="font-bold text-encre">Réseau des hubs</span>
                    <span className="text-sm text-texte-discret">Les hubs du réseau, leurs administrateurs et leurs accès.</span>
                  </AppLink>
                </li>
                <li className="min-w-0">
                  <AppLink url="/app/network/impersonations" className={tileClass} data-testid="adminland-impersonations-link">
                    <span className="font-bold text-encre">Prendre l'identité</span>
                    <span className="text-sm text-texte-discret">Voir My Semisto exactement comme la personne qui signale un problème.</span>
                  </AppLink>
                </li>
              </>
            )}
          </ul>

          <section aria-labelledby="adminland-admins-titre" className="flex min-w-0 flex-col gap-3" data-testid="adminland-admins">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 id="adminland-admins-titre" className="m-0 text-lg font-black text-encre">
                Administrateurs ({d.admins.length})
              </h2>
              <AppLink url="/app/hub/settings/people" className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
                Gérer les rôles
              </AppLink>
            </div>
            {d.admins.length === 0 ? (
              <p className="m-0 text-encre-douce">Aucun administrateur.</p>
            ) : (
              <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
                {d.admins.map((a) => (
                  <li key={a.id} className="rounded-full border border-encre/10 bg-white px-3 py-1.5 text-sm text-encre-douce" data-testid="adminland-admin">
                    {a.display_name}
                  </li>
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </SettingsFrame>
  );
}
