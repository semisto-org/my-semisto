import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../api/client";
import { useCongesScolaires, usePoserPeriode, useRetirerPeriode, type Periode } from "../api/congesScolaires";
import { useMe } from "../api/me";

// Les congés scolaires du hub, d'après l'écran v1 des Paramètres du hub
// `/hub_settings/school_holidays` (l'ancienne adresse d'Academy,
// `/academio/holidays`, y mène) : on pose une PÉRIODE (du, au, libellé), on
// retire une période entière après confirmation, on voit les périodes à venir
// et, repliées, les passées. Réservé aux admins du hub.

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline aria-disabled:opacity-60 ${focus}`;
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const champ = `min-h-11 w-full rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 ${focus}`;
const etiquette = "text-sm font-bold text-loam-800";
const lienDiscret = `inline-flex min-h-11 items-center text-[15px] text-loam-700 underline ${focus}`;

function jour(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1);
}
const jourCourt = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short" }).format(jour(iso));
const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(jour(iso));

// « 21 déc. – 3 janv. 2027 », ou « 15 févr. 2027 » pour un seul jour, comme la v1.
export const plage = (p: Periode) => (p.du === p.au ? jourLong(p.du) : `${jourCourt(p.du)} – ${jourLong(p.au)}`);
const nomPeriode = (p: Periode) => p.libelle ?? (p.du === p.au ? jourLong(p.du) : jourCourt(p.du));

const pluriel = (n: number, un: string, plusieurs: string) => (n === 1 ? un : plusieurs.replace("%n", String(n)));

export function CongesScolaires() {
  const me = useMe();
  const admin = me.data ? me.data.hubs.find((h) => h.id === me.data.current_hub?.id)?.role === "admin" : null;
  const conges = useCongesScolaires(admin === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const [cible, setCible] = useState<string | null>(null);
  const refuse = admin === false || (conges.error instanceof ApiError && conges.error.status === 403);
  const c = conges.data;

  // Après une suppression (la liste est déjà relue), la ligne n'est plus là : le
  // focus va au titre de sa liste.
  useEffect(() => {
    if (!cible) return;
    // La liste des passées peut disparaître avec sa dernière période : le titre « À venir », sinon celui de la page.
    const el = document.getElementById(cible) ?? document.getElementById("conges-a-venir") ?? titre.current;
    if (!el) return;
    const actif = document.activeElement;
    if (!actif || actif === document.body || !actif.isConnected) el.focus();
    setCible(null);
  }, [c, cible]);

  return (
    <div className="flex max-w-4xl flex-col gap-6">
      <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li className="flex items-center gap-x-2">
            <a href={c?.liens.parametres ?? "/hub_settings"} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Paramètres du hub
            </a>
          </li>
          <li className="flex items-center gap-x-2">
            <span aria-hidden="true">›</span>
            <span aria-current="page">Congés scolaires</span>
          </li>
        </ol>
      </nav>
      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-loam-900 focus:outline-none">
        Congés scolaires
      </h1>
      <p className="m-0 text-loam-700">Les vacances et congés scolaires du hub. Ils s'affichent sur le calendrier, et l'Academy les signale quand une séance tombe dessus.</p>
      <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
        {annonce}
      </p>
      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-brand-800">Accès réservé</h2>
          <p className="mb-0 mt-2 text-loam-700">Les congés scolaires se règlent par les admins du hub.</p>
        </div>
      ) : conges.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement des congés scolaires…
        </p>
      ) : conges.isError && !c ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les congés scolaires.</p>
          <button type="button" onClick={() => void conges.refetch().then(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : c ? (
        <>
          <Ajouter annoncer={setAnnonce} />
          {c.a_venir.length === 0 && c.passees.length === 0 ? (
            <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">
              Aucun congé scolaire pour l'instant. Ajoute les vacances de l'année pour les voir sur le calendrier.
            </p>
          ) : (
            <section aria-labelledby="conges-a-venir" className="flex flex-col gap-3">
              <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
                <h2 id="conges-a-venir" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
                  À venir
                </h2>
                {c.resume && <p className="m-0 text-sm text-loam-600">{c.resume}</p>}
              </div>
              {c.a_venir.length > 0 ? (
                <Liste periodes={c.a_venir} passees={false} retiree={(texte) => {
                    setAnnonce(texte);
                    setCible("conges-a-venir");
                  }} />
              ) : (
                <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-3 text-loam-700">Aucune période à venir.</p>
              )}
              {c.passees.length > 0 && (
                <details className="group mt-4">
                  <summary
                    id="conges-passees"
                    className={`inline-flex min-h-11 cursor-pointer list-none items-center gap-1.5 font-bold text-loam-700 ${focus} [&::-webkit-details-marker]:hidden`}
                  >
                    <span aria-hidden="true" className="transition group-open:rotate-90">
                      ›
                    </span>
                    {c.passees.length === 1 ? "Voir la période passée" : `Voir les ${c.passees.length} périodes passées`}
                  </summary>
                  <div className="mt-3">
                    <Liste periodes={c.passees} passees retiree={(texte) => {
                        setAnnonce(texte);
                        setCible("conges-passees");
                      }} />
                  </div>
                </details>
              )}
            </section>
          )}
        </>
      ) : null}
    </div>
  );
}

function Ajouter({ annoncer }: { annoncer: (s: string) => void }) {
  const poser = usePoserPeriode();
  const [v, setV] = useState({ du: "", au: "", libelle: "" });
  const [erreur, setErreur] = useState<{ champ: "du" | "au" | null; message: string } | null>(null);
  const du = useRef<HTMLInputElement>(null);
  const au = useRef<HTMLInputElement>(null);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (poser.isPending) return;
    if (!v.du) {
      setErreur({ champ: "du", message: "Du : à remplir." });
      du.current?.focus();
      return;
    }
    if (v.au && v.au < v.du) {
      setErreur({ champ: "au", message: "La date de fin doit suivre la date de début." });
      au.current?.focus();
      return;
    }
    // Arrondi : à travers un changement d'heure, l'écart entre deux minuits
    // locaux n'est pas un nombre entier de jours.
    if (v.au && Math.round((jour(v.au).getTime() - jour(v.du).getTime()) / 86_400_000) + 1 > 366) {
      setErreur({ champ: "au", message: "Une période ne dépasse pas 366 jours." });
      au.current?.focus();
      return;
    }
    setErreur(null);
    poser.mutate(
      { starts_on: v.du, ends_on: v.au, label: v.libelle.trim() },
      {
        onSuccess: (r) => {
          const n = r.created_count;
          annoncer(n === 0 ? "Ces jours étaient déjà posés." : `Période posée : ${pluriel(n, "1 jour ajouté", "%n jours ajoutés")}.`);
          setV({ du: "", au: "", libelle: "" });
        },
        onError: (x) =>
          setErreur({
            champ: null,
            message:
              x instanceof ApiError && x.code === "invalid_range"
                ? "Pas ajoutée : la date de fin doit suivre la date de début, et une période ne dépasse pas 366 jours."
                : "Pas ajoutée : la période n'a pas pu être posée. Réessaie.",
          }),
      },
    );
  };

  const invalide = (k: "du" | "au") => erreur?.champ === k;
  // Corriger le champ en erreur efface son erreur.
  const changer = (k: "du" | "au", valeur: string) => {
    setV({ ...v, [k]: valeur });
    if (erreur?.champ === k) setErreur(null);
  };
  return (
    <section aria-labelledby="conges-ajouter" className={`${carte} p-4 sm:p-5`}>
      <h2 id="conges-ajouter" className="m-0 mb-3 text-lg font-bold text-loam-900">
        Ajouter une période
      </h2>
      <form onSubmit={envoyer} noValidate aria-labelledby="conges-ajouter" className="flex flex-col gap-4">
        <div className="grid grid-cols-1 gap-4 min-[420px]:grid-cols-2 sm:grid-cols-[11rem_11rem_minmax(0,1fr)]">
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor="conges-du" className={etiquette}>
              Du
            </label>
            <input
              ref={du}
              id="conges-du"
              type="date"
              required
              aria-required="true"
              aria-invalid={invalide("du") || undefined}
              aria-describedby={invalide("du") ? "conges-du-erreur" : undefined}
              value={v.du}
              onChange={(e) => changer("du", e.target.value)}
              className={champ}
            />
            {invalide("du") && (
              <p id="conges-du-erreur" className="m-0 text-sm font-bold text-brand-700">
                {erreur?.message}
              </p>
            )}
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor="conges-au" className={etiquette}>
              Au
            </label>
            <input
              ref={au}
              id="conges-au"
              type="date"
              aria-invalid={invalide("au") || undefined}
              aria-describedby={invalide("au") ? "conges-au-erreur conges-au-aide" : "conges-au-aide"}
              value={v.au}
              onChange={(e) => changer("au", e.target.value)}
              className={champ}
            />
            <p id="conges-au-aide" className="m-0 text-sm text-loam-600">
              Vide = un seul jour
            </p>
            {invalide("au") && (
              <p id="conges-au-erreur" className="m-0 text-sm font-bold text-brand-700">
                {erreur?.message}
              </p>
            )}
          </div>
          <div className="flex min-w-0 flex-col gap-1 min-[420px]:col-span-2 sm:col-span-1">
            <label htmlFor="conges-libelle" className={etiquette}>
              Libellé
            </label>
            <input
              id="conges-libelle"
              placeholder="Vacances de Toussaint"
              value={v.libelle}
              onChange={(e) => setV({ ...v, libelle: e.target.value })}
              className={champ}
            />
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={poser.isPending || undefined} className={`${bouton} bg-brand-600 text-white`}>
            {poser.isPending ? "Ajout…" : "Ajouter la période"}
          </button>
          {erreur && erreur.champ === null && (
            <p role="alert" className="m-0 basis-full font-bold text-brand-800">
              {erreur.message}
            </p>
          )}
        </div>
      </form>
    </section>
  );
}

function Liste({ periodes, passees, retiree }: { periodes: Periode[]; passees: boolean; retiree: (annonce: string) => void }) {
  return (
    <ul className={`${carte} m-0 list-none divide-y divide-loam-900/10 p-0`}>
      {periodes.map((p) => (
        <Ligne key={p.id} p={p} passee={passees} retiree={retiree} />
      ))}
    </ul>
  );
}

function Ligne({ p, passee, retiree }: { p: Periode; passee: boolean; retiree: (annonce: string) => void }) {
  const retirer = useRetirerPeriode();
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const nom = nomPeriode(p);

  const lancer = () => {
    if (retirer.isPending) return;
    setErreur(null);
    retirer.mutate(p.id, {
      onSuccess: (r) => retiree(`Période supprimée : ${pluriel(r.deleted_count, "1 jour retiré", "%n jours retirés")}.`),
      onError: () => setErreur("Pas supprimée : la période n'a pas pu être retirée. Réessaie."),
    });
  };

  return (
    <li className="flex flex-col gap-3 px-4 py-3">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <span className="flex min-w-0 flex-1 basis-48 flex-col">
          <span className={`break-words font-bold ${passee ? "text-loam-600" : "text-loam-900"}`}>{plage(p)}</span>
          {p.libelle && <span className="break-words text-sm text-loam-600">{p.libelle}</span>}
        </span>
        <span className="flex-none text-sm tabular-nums text-loam-600">{p.jours_libelle}</span>
        {!confirmer && (
          <button
            ref={declencheur}
            type="button"
            onClick={() => {
              setConfirmer(true);
              setErreur(null);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            aria-label={`Supprimer ${nom}`}
            className={`${bouton} flex-none px-3 text-loam-700 hover:bg-loam-900/5`}
          >
            Supprimer
          </button>
        )}
      </div>
      {confirmer && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-loam-900/15 bg-loam-50 px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-loam-900 focus:outline-none">
            Supprimer « {nom} » ? {pluriel(p.jours, "1 jour sera retiré", "%n jours seront retirés")} du calendrier.
          </p>
          <button type="button" onClick={lancer} aria-disabled={retirer.isPending || undefined} className={`${bouton} bg-brand-600 text-white`}>
            {retirer.isPending ? "Suppression…" : "Supprimer"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              setErreur(null);
              window.requestAnimationFrame(() => declencheur.current?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
          {erreur && (
            <p role="alert" className="m-0 basis-full font-bold text-brand-800">
              {erreur}
            </p>
          )}
        </div>
      )}
    </li>
  );
}
