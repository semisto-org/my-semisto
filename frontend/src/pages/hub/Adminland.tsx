import { useAdminland } from "../../api/hubSettings";
import { Lien } from "../academy/CadreAcademy";
import { CadreReglages, carte, focus, useAdminDuHub } from "./CadreReglages";

// « Adminland », d'après le tableau de bord v1 `/adminland` : ce qui concerne le
// hub entier ou le réseau. Les chiffres du hub, les portes (réglages du hub,
// consommation de Nova, fusion de personnes, réseau des hubs pour un·e
// superadmin) et la liste des administrateurs. Admins du hub, comme la v1.
// La fusion de personnes s'ouvre encore dans l'écran v1 (un·e admin de hub peut
// fusionner deux comptes d'un seul hub, ce que l'écran du réseau, réservé aux
// superadmins, ne permet pas).

const tuile = `${carte} flex min-h-16 min-w-0 flex-col justify-center gap-0.5 px-4 py-3 no-underline hover:shadow ${focus}`;

export function Adminland() {
  const admin = useAdminDuHub();
  const query = useAdminland(admin === true);
  return (
    <CadreReglages titre="Adminland" ecran="adminland" admin={admin} requete={query}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-loam-700">
            L'administration de {d.hub.nom} : ce qui concerne le hub entier ou le réseau. Le détail des réglages se trouve dans les réglages du hub.
          </p>
          <p className="m-0 flex flex-wrap gap-x-6 gap-y-1 text-loam-800" data-testid="adminland-chiffres">
            <span>
              <strong>{d.members_count}</strong> {d.members_count > 1 ? "membres" : "membre"}
            </span>
            <span>
              <strong>{d.projects_count}</strong> {d.projects_count > 1 ? "projets" : "projet"}
            </span>
          </p>
          <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2 xl:grid-cols-3" aria-label="Portes d'Adminland">
            <li className="min-w-0">
              <Lien url="/app/hub/settings" className={tuile} data-testid="adminland-hub-settings-link">
                <span className="font-bold text-loam-900">Réglages du hub</span>
                <span className="text-sm text-loam-600">Personnes, projets, outils, intégrations : tout ce qui ne concerne que ce hub.</span>
              </Lien>
            </li>
            <li className="min-w-0">
              <Lien url="/app/hub/settings/nova-usage" className={tuile} data-testid="adminland-nova-usage-link">
                <span className="font-bold text-loam-900">Consommation de Nova</span>
                <span className="text-sm text-loam-600">Ce que Nova a consommé dans ce hub.</span>
              </Lien>
            </li>
            <li className="min-w-0">
              <Lien url="/app/hub/settings/people-merges" className={tuile} data-testid="adminland-people-merge-link">
                <span className="font-bold text-loam-900">Fusionner des personnes</span>
                <span className="text-sm text-loam-600">Réunir deux comptes qui désignent la même personne.</span>
              </Lien>
            </li>
            {d.superadmin && (
              <li className="min-w-0">
                <Lien url="/app/network/hubs" className={tuile} data-testid="adminland-network-link">
                  <span className="font-bold text-loam-900">Réseau des hubs</span>
                  <span className="text-sm text-loam-600">Les hubs du réseau, leurs administrateurs et leurs accès.</span>
                </Lien>
              </li>
            )}
          </ul>

          <section aria-labelledby="adminland-admins-titre" className="flex min-w-0 flex-col gap-3" data-testid="adminland-admins">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 id="adminland-admins-titre" className="m-0 text-lg font-black text-loam-900">
                Administrateurs ({d.admins.length})
              </h2>
              <Lien url="/app/hub/reglages/personnes" className={`inline-flex min-h-11 items-center text-sm font-bold text-brand-700 underline ${focus}`}>
                Gérer les rôles
              </Lien>
            </div>
            {d.admins.length === 0 ? (
              <p className="m-0 text-loam-700">Aucun administrateur.</p>
            ) : (
              <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
                {d.admins.map((a) => (
                  <li key={a.id} className="rounded-full border border-loam-200 bg-white px-3 py-1.5 text-sm text-loam-700" data-testid="adminland-admin">
                    {a.display_name}
                  </li>
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </CadreReglages>
  );
}
