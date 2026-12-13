import { useAccueilAcademy, type SessionAcademy } from "../../api/academy";
import { euros, useAccueilAdministratif, type LigneATraiter } from "../../api/administratif";
import { useMe } from "../../api/me";
import { jourDe, moisCourt, numeroDuJour, plageCourte } from "../../lib/dates";
import { Lien } from "../academy/CadreAcademy";

// Les blocs de coordination de l'accueil, d'après la maquette « 4 · Coordination » :
// « Sessions Academy à venir » pour qui a la lentille Academy, « Administratif à
// traiter » pour qui a la lentille Administratif. Chacun lit l'API de l'accueil
// de sa lentille (mêmes chiffres que là-bas, mêmes droits) et ne s'affiche que
// s'il a quelque chose à dire : jamais de bloc vide.

const SESSIONS_MAX = 3;
const LIGNES_MAX = 4;

const carte = "rounded-2xl border border-loam-900/10 bg-white p-6 shadow-sm";
const tete = "mb-3 flex items-baseline justify-between gap-3";
const titre = "m-0 text-xl font-black text-brand-800";
const lienTete = "inline-flex min-h-11 items-center text-[13px] font-bold text-brand-600 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600";
const item = "border-t border-loam-900/10 first:border-t-0";
const ligne = "flex min-h-11 items-center gap-4 py-3 text-loam-900 no-underline hover:bg-loam-50 focus-visible:outline-2 focus-visible:outline-brand-600";

export function BlocsCoordination() {
  const me = useMe();
  const grants = me.data?.grants ?? [];
  const academy = useAccueilAcademy(null, grants.includes("academio"));
  const administratif = useAccueilAdministratif({}, grants.includes("administratio"));

  // « À venir » côté serveur veut dire « ni terminée ni annulée » : une session
  // passée qu'on n'a pas clôturée y reste. L'accueil ne garde que celles qui
  // finissent aujourd'hui ou plus tard ; les sessions sans date viennent après.
  const aujourdhui = jourDe(new Date());
  const toutes = (academy.data?.a_venir ?? []).filter((s) => !s.annulee);
  const sessions = [...toutes.filter((s) => s.du && (s.au ?? s.du) >= aujourdhui), ...toutes.filter((s) => !s.du)].slice(0, SESSIONS_MAX);
  // Le serveur range les lignes dans l'ordre du geste ; l'accueil met l'urgent
  // en tête pour ne jamais le couper, et compte ce qu'il ne montre pas.
  const toutesLignes = administratif.data?.a_traiter?.lignes ?? [];
  const rangees = [...toutesLignes.filter((l) => l.ton === "urgent"), ...toutesLignes.filter((l) => l.ton !== "urgent")];
  const lignes = rangees.slice(0, LIGNES_MAX);
  const autres = rangees.length - lignes.length;
  if (sessions.length === 0 && lignes.length === 0) return null;

  return (
    <div className="grid gap-5 lg:grid-cols-2">
      {sessions.length > 0 && <SessionsAVenir sessions={sessions} />}
      {lignes.length > 0 && <AdministratifATraiter lignes={lignes} autres={autres} />}
    </div>
  );
}

function SessionsAVenir({ sessions }: { sessions: SessionAcademy[] }) {
  return (
    <section aria-labelledby="t-sessions" className={carte}>
      <div className={tete}>
        <h2 id="t-sessions" className={titre}>
          Sessions Academy à venir
        </h2>
        <Lien url="/app/academy" className={lienTete}>
          Toute l'Academy
        </Lien>
      </div>
      <ul className="m-0 list-none p-0">
        {sessions.map((s) => (
          <li key={s.id} className={item}>
            <Lien url={s.url} className={ligne}>
              {s.du ? (
                <span aria-hidden="true" className="flex size-12 flex-none flex-col items-center justify-center rounded-xl text-loam-900" style={{ background: `${s.couleur}26` }}>
                  <b className="text-lg leading-none font-black">{String(numeroDuJour(s.du)).padStart(2, "0")}</b>
                  <span className="text-xs">{moisCourt(s.du).replace(".", "")}</span>
                </span>
              ) : (
                <span aria-hidden="true" className="size-12 flex-none rounded-xl bg-loam-100" />
              )}
              <span className="min-w-0 flex-1">
                {s.du && <span className="sr-only">{plageCourte(s.du, s.au)} : </span>}
                <b className="block truncate text-[15px] font-black">{s.nom}</b>
                <span className="block truncate text-sm text-loam-600">{s.lieu ?? "Lieu à préciser"}</span>
                {s.capacite ? <Remplissage inscrits={s.inscrits} capacite={s.capacite} /> : null}
              </span>
              <span className="flex-none text-right text-sm text-loam-600">
                {s.capacite ? `${s.inscrits} sur ${s.capacite} places` : `${s.inscrits} inscrit${s.inscrits > 1 ? "s" : ""}`}
              </span>
            </Lien>
          </li>
        ))}
      </ul>
    </section>
  );
}

function Remplissage({ inscrits, capacite }: { inscrits: number; capacite: number }) {
  const part = Math.min(100, Math.round((inscrits / capacite) * 100));
  return (
    <span aria-hidden="true" className="mt-2 block h-1.5 w-full overflow-hidden rounded-full bg-loam-100">
      <span className="block h-full rounded-full bg-brand-600" style={{ width: `${part}%` }} />
    </span>
  );
}

const TON: Record<LigneATraiter["ton"], string> = {
  urgent: "bg-danger-100 text-danger-700",
  a_faire: "bg-humus-100 text-humus-700",
  association: "bg-brand-100 text-brand-800",
};

function AdministratifATraiter({ lignes, autres }: { lignes: LigneATraiter[]; autres: number }) {
  return (
    <section aria-labelledby="t-administratif" className={carte}>
      <div className={tete}>
        <h2 id="t-administratif" className={titre}>
          Administratif à traiter
        </h2>
        <Lien url="/app/administratif" className={lienTete}>
          Tout l'Administratif
        </Lien>
      </div>
      <ul className="m-0 list-none p-0">
        {lignes.map((l) => (
          <li key={l.cle} className={item}>
            <Lien url={l.url} className={ligne}>
              <span className={`flex h-10 min-w-10 flex-none items-center justify-center rounded-xl px-2 text-lg font-black ${TON[l.ton]}`}>{l.nombre}</span>{" "}
              <span className="min-w-0 flex-1">
                <b className="block truncate text-[15px] font-black">{l.libelle}</b>
                {(l.montant_cents || l.indice) && (
                  <span className="block truncate text-sm text-loam-600">{[l.montant_cents ? euros(l.montant_cents) : null, l.indice].filter(Boolean).join(" · ")}</span>
                )}
              </span>
            </Lien>
          </li>
        ))}
      </ul>
      {autres > 0 && (
        <p className="m-0 mt-2 text-sm text-loam-600">
          Et {autres} autre{autres > 1 ? "s" : ""} chose{autres > 1 ? "s" : ""} à traiter dans l'Administratif.
        </p>
      )}
    </section>
  );
}
