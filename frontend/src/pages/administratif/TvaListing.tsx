import { useId } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros } from "../../api/administratif";
import { useListingTva, type ClientListing, type ListingClients } from "../../api/administratifTva";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { jour } from "./PiecesCommunes";

// v2 : le listing annuel des clients assujettis (v1 `administratio/tva#listing`),
// à déposer sur Intervat pour le 31 mars : les clients belges assujettis qui
// atteignent 250 € hors TVA sur l'année, ce qu'il reste à compléter (une
// organisation sans numéro de TVA), les clients sous le seuil pour mémoire et le
// fichier XML. Lecture seule, comme la v1. Un client s'ouvre dans le tiroir des
// Fournisseurs, où son numéro de TVA se corrige.

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;
const th = "px-4 py-2 text-left text-xs font-bold text-texte-discret";
const td = "px-4 py-2 align-top";

const clientsLibelle = (n: number) => (n === 0 ? "aucun client" : n === 1 ? "1 client" : `${n.toLocaleString("fr-BE")} clients`);
const fournisseur = (contact: number | null) => (contact === null ? null : `/app/administratif/fournisseurs?contact=${contact}`);

export function TvaListing() {
  const [params] = useSearchParams();
  const lentille = useLentilleAdministratif();
  const requete = useListingTva(params, lentille === true);
  return (
    <CadreAdministratif
      titre={`Listing clients ${requete.data?.year ?? ""}`.trim()}
      ecran="tva"
      lentille={lentille}
      requete={requete}
      structureRequise
      sousTitre={(l) => `${l.structure?.nom ?? "Structure"} · clients assujettis à déclarer sur Intervat`}
    >
      {(l) => <Contenu listing={l} />}
    </CadreAdministratif>
  );
}

function Contenu({ listing: l }: { listing: ListingClients }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const id = useId();
  const tardive = new Date(`${l.due_on}T00:00:00Z`).getTime() < Date.now();
  const retour = `/administratif/tva${l.structure_id ? `?structure_id=${l.structure_id}` : ""}`;
  const changerAnnee = (annee: string) => {
    const p = new URLSearchParams(params);
    p.set("annee", annee);
    naviguer(`/administratif/tva/listing?${p}`, { replace: true });
  };

  return (
    <div className="flex min-w-0 flex-col gap-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <Link to={retour} className={`inline-flex min-h-11 items-center ${lien}`}>
          <span aria-hidden="true">←</span>&nbsp;Retour à la TVA
        </Link>
        <label className="flex items-center gap-2 text-sm font-bold text-encre-douce">
          Année
          <select
            value={String(l.year)}
            onChange={(e) => changerAnnee(e.target.value)}
            className={`min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
            data-testid="listing-annee"
          >
            {l.years.map((a) => (
              <option key={a} value={a}>
                {a}
              </option>
            ))}
          </select>
        </label>
      </div>

      <dl className="m-0 grid gap-4 sm:grid-cols-3" data-testid="listing-kpis">
        <div className={`${carte} p-4`}>
          <dt className="text-xs font-bold text-texte-discret">À déposer pour le</dt>
          <dd className="m-0 mt-1 text-2xl font-black text-encre">{jour(l.due_on)}</dd>
          <dd className={`m-0 text-xs ${tardive ? "text-ton-erreur" : "text-texte-discret"}`}>{tardive ? "L'échéance est passée." : "Dépôt annuel, avant le 31 mars."}</dd>
        </div>
        <div className={`${carte} p-4`}>
          <dt className="text-xs font-bold text-texte-discret">Clients à déclarer</dt>
          <dd className="m-0 mt-1 text-2xl font-black tabular-nums text-encre" data-testid="listing-nombre">
            {l.clients.length}
          </dd>
          <dd className="m-0 text-xs text-texte-discret">À partir de 250 € hors TVA sur l'année.</dd>
        </div>
        <div className={`${carte} p-4`}>
          <dt className="text-xs font-bold text-texte-discret">Chiffre d'affaires déclaré</dt>
          <dd className="m-0 mt-1 text-2xl font-black tabular-nums text-encre">{euros(l.turnover_sum_cents)}</dd>
          <dd className="m-0 text-xs text-texte-discret">TVA portée en compte : {euros(l.vat_sum_cents)}</dd>
        </div>
      </dl>

      <section aria-labelledby={`${id}-clients`} className="flex min-w-0 flex-col gap-3">
        <h2 id={`${id}-clients`} className="m-0 text-lg font-black text-encre">
          Les clients à déclarer
        </h2>
        {l.nihil ? (
          <p className={`${carte} m-0 p-4 text-sm text-ton-succes`} data-testid="listing-nihil">
            Aucun client n'atteint le seuil en {l.year} : listing néant, rien à déposer.
          </p>
        ) : (
          <div className={`${carte} overflow-x-auto`}>
            <table className="min-w-full text-sm" data-testid="listing-clients">
              <caption className="sr-only">Clients à déclarer en {l.year}</caption>
              <thead>
                <tr className="border-b border-encre/7">
                  <th scope="col" className={th}>
                    N° de TVA
                  </th>
                  <th scope="col" className={th}>
                    Client
                  </th>
                  <th scope="col" className={`${th} text-right`}>
                    Chiffre d'affaires
                  </th>
                  <th scope="col" className={`${th} text-right`}>
                    TVA
                  </th>
                  <th scope="col" className={`${th} text-right`}>
                    Recettes
                  </th>
                </tr>
              </thead>
              <tbody className="divide-y divide-encre/7">
                {l.clients.map((c) => (
                  <Ligne key={c.vat_number} client={c} />
                ))}
              </tbody>
            </table>
          </div>
        )}
        <div data-testid="listing-fichier" className="flex flex-col gap-2">
          {l.ready && l.fichier ? (
            <>
              <a href={l.fichier} className={`${bouton} self-start bg-encre text-white`}>
                Télécharger le fichier Intervat
              </a>
              <p className="m-0 max-w-3xl text-sm text-texte-discret">Le fichier XML se charge sur Intervat, rubrique « Listing des clients assujettis ».</p>
            </>
          ) : (
            <p className={`m-0 text-sm ${l.nihil && l.blockers.length === 1 ? "text-texte-discret" : "text-ton-erreur"}`} data-testid="listing-blocages">
              {l.blocages.join(" ")}{" "}
              {!(l.nihil && l.blockers.length === 1) && (
                <Lien url="/app/administratif/structures" className={`inline-flex min-h-11 items-center ${lien}`}>
                  Compléter la structure
                </Lien>
              )}
            </p>
          )}
        </div>
      </section>

      <section aria-labelledby={`${id}-completer`} className="flex min-w-0 flex-col gap-3">
        <h2 id={`${id}-completer`} className="m-0 text-lg font-black text-encre">
          À compléter
        </h2>
        {l.missing.length === 0 ? (
          <p className="m-0 text-sm text-texte-discret" data-testid="listing-rien-a-completer">
            Rien à compléter : chaque recette taxée a un client identifié.
          </p>
        ) : (
          <>
            <p className="m-0 max-w-3xl text-sm text-texte-discret">
              Ces recettes sont taxées, mais leur client n'a pas de numéro de TVA belge : elles n'entrent pas dans le listing tant qu'il manque.
            </p>
            <ul className={`${carte} m-0 list-none divide-y divide-encre/7 p-0`} data-testid="listing-manques">
              {l.missing.map((m) => (
                <li key={`${m.contact_id ?? m.label}`} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 px-4 py-2 text-sm">
                  <span className="min-w-0 break-words font-bold text-encre">
                    {m.label} <span className="text-xs font-normal text-texte-discret">{m.revenue_ids.length === 1 ? "1 recette" : `${m.revenue_ids.length} recettes`}</span>
                  </span>
                  <span className="flex items-center gap-4">
                    <span className="tabular-nums text-encre-douce">{euros(m.turnover_cents)}</span>
                    {fournisseur(m.contact_id) ? (
                      <Lien url={fournisseur(m.contact_id)!} className={`inline-flex min-h-11 items-center ${lien}`}>
                        Ajouter le n° de TVA
                      </Lien>
                    ) : (
                      <span className="text-xs text-texte-discret">Sans contact : à rattacher à la recette</span>
                    )}
                  </span>
                </li>
              ))}
            </ul>
          </>
        )}
      </section>

      {l.below_threshold.length > 0 && (
        <details className="text-sm text-encre-douce" data-testid="listing-sous-seuil">
          <summary className={`inline-flex min-h-11 cursor-pointer items-center font-bold ${focus}`}>
            {clientsLibelle(l.below_threshold.length)} sous le seuil, pour mémoire
          </summary>
          <ul className="m-0 mt-2 list-none p-0">
            {l.below_threshold.map((c) => (
              <li key={c.vat_number} className="tabular-nums">
                <span className="font-mono text-xs">{c.vat_number}</span> · {c.name} · {euros(c.turnover_cents)}
              </li>
            ))}
          </ul>
        </details>
      )}
    </div>
  );
}

function Ligne({ client: c }: { client: ClientListing }) {
  const vers = fournisseur(c.contact_id);
  return (
    <tr data-testid="listing-client">
      <td className={`${td} whitespace-nowrap font-mono text-xs text-encre-douce`}>{c.vat_number}</td>
      <th scope="row" className={`${td} text-left font-normal`}>
        {vers ? (
          <Lien url={vers} className={`inline-flex min-h-11 items-center ${lien}`}>
            {c.name}
          </Lien>
        ) : (
          c.name
        )}
      </th>
      <td className={`${td} whitespace-nowrap text-right tabular-nums`}>{euros(c.turnover_cents)}</td>
      <td className={`${td} whitespace-nowrap text-right tabular-nums`}>{euros(c.vat_cents)}</td>
      <td className={`${td} whitespace-nowrap text-right tabular-nums text-texte-discret`}>{c.revenue_ids.length}</td>
    </tr>
  );
}
