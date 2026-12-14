import { useEffect, useRef, useState } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  jourCourt,
  jourLong,
  jourSemaine,
  mois,
  useCalendrier,
  useDeuxiemesSamedis,
  useOuvrirDate,
  type Calendrier,
  type DateDuCalendrier,
} from "../../api/academyExperience";
import { useMe } from "../../api/me";
import { ACCENT, Lien, AccesReserve, Ariane, bouton, carte, ErreurChargement, FormulaireDate, focus, heures, majuscule, messagesErreur, Onglets } from "./ExperienceCommun";

// Semisto Experience, le calendrier des dates ouvertes aux formateur·rices,
// d'après l'écran v1 `/academio/experience` : les années, l'ouverture d'une
// date (repliée derrière le bouton d'en-tête), les deuxièmes samedis d'un
// geste, et une ligne par date regroupée par mois. Les volets formateur·rices,
// convention, répartition et messages ont leur page.

export type EtatRetour = { annonce?: string; date?: number };

export function Experience() {
  const [params, setParams] = useSearchParams();
  const lue = params.get("year");
  const annee = lue && /^\d{4}$/.test(lue) ? Number(lue) : null;
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const calendrier = useCalendrier(annee, lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const location = useLocation();
  const navigate = useNavigate();
  const retour = (location.state ?? {}) as EtatRetour;
  const [annonce, setAnnonce] = useState(retour.annonce ?? "");
  const [ouvert, setOuvert] = useState(false);
  const [aFocaliser, setAFocaliser] = useState<number | "titre" | null>(retour.date ?? (retour.annonce ? "titre" : null));
  const declencheur = useRef<HTMLButtonElement>(null);
  const lignes = useRef(new Map<number, HTMLAnchorElement>());

  // Une annonce venue d'une autre page est lue une fois, puis oubliée.
  useEffect(() => {
    if (retour.annonce) navigate(`${location.pathname}${location.search}`, { replace: true, state: null });
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Le focus voulu après un geste : la ligne de la date, une fois chargée.
  useEffect(() => {
    if (aFocaliser === null || !calendrier.data) return;
    const el = aFocaliser === "titre" ? titre.current : lignes.current.get(aFocaliser);
    if (el) {
      el.focus();
      setAFocaliser(null);
    }
  });

  const refuse = lentille === false || (calendrier.error instanceof ApiError && calendrier.error.status === 403);
  const c = calendrier.data;

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <Ariane miettes={[{ libelle: "Academy", vers: "/academy" }, { libelle: "Experience" }]} />
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
          Semisto Experience
        </h1>
        {c && c.types.length > 0 && (
          <button
            ref={declencheur}
            type="button"
            aria-expanded={ouvert}
            aria-controls="experience-ouvrir"
            onClick={() => setOuvert(!ouvert)}
            className={`${bouton} bg-encre text-white`}
          >
            Ouvrir une date
          </button>
        )}
      </header>

      {/* Vide, la ligne ne prend pas de place mais reste dans l'arbre : un lecteur
          d'écran n'annonce un role=status que s'il y était avant son texte. */}
      <p role="status" className="m-0 font-bold text-encre empty:sr-only">
        {annonce}
      </p>

      {refuse ? (
        <AccesReserve />
      ) : calendrier.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de Semisto Experience…
        </p>
      ) : calendrier.isError && !c ? (
        <ErreurChargement quoi="Semisto Experience" reessayer={() => void calendrier.refetch().then(() => titre.current?.focus())} />
      ) : c ? (
        <>
          <Onglets onglets={c.onglets} sous={c.sous_onglets} volets={c.volets} actif="dates" />
          {c.types.length === 0 ? (
            <section aria-labelledby="experience-sans-type" className={`${carte} p-6`}>
              <h2 id="experience-sans-type" className="m-0 text-xl font-black text-encre">
                Aucun type d'activité Semisto Experience
              </h2>
              <p className="mb-3 mt-2 text-encre-douce">Coche « Semisto Experience » dans le type d'activité concerné pour ouvrir ses dates aux formateur·rices.</p>
              <Lien url={c.liens.types} className={`${bouton} border border-encre/20 text-encre`}>
                Voir les types d'activité
              </Lien>
            </section>
          ) : (
            <>
              {ouvert && (
                <Ouvrir
                  calendrier={c}
                  fermer={(cree) => {
                    setOuvert(false);
                    if (!cree) {
                      declencheur.current?.focus();
                      return;
                    }
                    setAnnonce(`Date du ${jourLong(cree.date)} ouverte.`);
                    const an = Number(cree.date.slice(0, 4));
                    if (an !== c.annee) setParams({ year: String(an) });
                    setAFocaliser(cree.id);
                  }}
                />
              )}
              <Annees calendrier={c} />
              {c.deuxiemes_samedis && <DeuxiemesSamedis calendrier={c} annoncer={setAnnonce} focaliserTitre={() => titre.current?.focus()} />}
              {c.dates.length > 0 ? (
                <Dates dates={c.dates} lignes={lignes.current} />
              ) : (
                <section aria-labelledby="experience-vide" className={`${carte} p-6`}>
                  <h2 id="experience-vide" className="m-0 text-xl font-black text-encre">
                    Aucune date ouverte en {c.annee}
                  </h2>
                  <p className="mb-3 mt-2 text-encre-douce">Ouvre une date par mois : jour, horaire, lieu et thème de saison.</p>
                  {!ouvert && (
                    <button type="button" onClick={() => setOuvert(true)} className={`${bouton} bg-encre text-white`}>
                      Ouvrir une date
                    </button>
                  )}
                </section>
              )}
            </>
          )}
        </>
      ) : null}
    </div>
  );
}

function Ouvrir({ calendrier: c, fermer }: { calendrier: Calendrier; fermer: (cree?: { id: number; date: string }) => void }) {
  const ouvrir = useOuvrirDate();
  const [erreurs, setErreurs] = useState<string[]>([]);
  const titre = useRef<HTMLHeadingElement>(null);
  useEffect(() => titre.current?.focus(), []);
  const m = c.modele;
  return (
    <section id="experience-ouvrir" aria-labelledby="experience-ouvrir-titre" className={`${carte} max-w-3xl p-4 sm:p-6`}>
      <h2 id="experience-ouvrir-titre" ref={titre} tabIndex={-1} className="m-0 mb-4 text-xl font-black text-encre focus:outline-none">
        Ouvrir une date
      </h2>
      <FormulaireDate
        depart={{ date: m.date ?? "", debut: m.debut, fin: m.fin, type_id: m.type_id, lieu_id: m.lieu_id, theme: "", date_limite: "", notes: "", fermee: false }}
        types={c.types}
        lieux={c.lieux}
        fermable={false}
        libelle="Ouvrir une date"
        enregistrer="Ouvrir la date"
        enCours={ouvrir.isPending}
        erreurs={erreurs}
        envoyer={(d) => {
          setErreurs([]);
          ouvrir.mutate(d, {
            onSuccess: (r) => fermer({ id: r.experience_slot.id, date: String(r.experience_slot.date) }),
            onError: (e) => setErreurs(messagesErreur(e, "La date n'a pas pu être ouverte. Réessaie.")),
          });
        }}
        secondaire={
          <button type="button" onClick={() => fermer()} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
            Annuler
          </button>
        }
      />
    </section>
  );
}

function Annees({ calendrier: c }: { calendrier: Calendrier }) {
  return (
    <nav aria-label="Années">
      <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
        {c.annees.map((a) => (
          <li key={a}>
            <Link
              to={`/academy/experience?year=${a}`}
              aria-current={a === c.annee ? "page" : undefined}
              className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full px-3 text-sm font-bold tabular-nums no-underline ${focus} ${
                a === c.annee ? "bg-encre text-white" : "border border-encre/14 bg-white text-encre-douce"
              }`}
            >
              {a}
            </Link>
          </li>
        ))}
      </ul>
    </nav>
  );
}

// Le rendez-vous fixe : un geste ouvre tous les deuxièmes samedis à venir de l'année.
function DeuxiemesSamedis({ calendrier: c, annoncer, focaliserTitre }: { calendrier: Calendrier; annoncer: (s: string) => void; focaliserTitre: () => void }) {
  const ouvrir = useDeuxiemesSamedis();
  const [confirmer, setConfirmer] = useState(false);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const libelle = `Ouvrir les deuxièmes samedis de ${c.annee}`;
  const lancer = () => {
    if (ouvrir.isPending) return;
    setErreurs([]);
    const m = c.modele;
    ouvrir.mutate(
      { annee: c.annee, modele: { training_type_id: m.type_id, training_location_id: m.lieu_id, start_time: m.debut, end_time: m.fin } },
      {
        onSuccess: (r) => {
          const n = r.experience_slots.length;
          setConfirmer(false);
          annoncer(
            n === 0
              ? `Aucun deuxième samedi de ${c.annee} à ouvrir : ils ont déjà leur date, ou sont trop proches pour recevoir des propositions.`
              : n === 1
                ? `Un deuxième samedi de ${c.annee} est ouvert.`
                : `${n} deuxièmes samedis de ${c.annee} sont ouverts.`,
          );
          focaliserTitre();
        },
        onError: (e) => setErreurs(messagesErreur(e, "Les dates n'ont pas pu être ouvertes. Réessaie.")),
      },
    );
  };
  return (
    <div className="flex max-w-3xl flex-col gap-2">
      {confirmer ? (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-white px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            {libelle} ?
          </p>
          <button type="button" onClick={lancer} aria-disabled={ouvrir.isPending || undefined} className={`${bouton} bg-encre text-white`}>
            {ouvrir.isPending ? "Ouverture…" : "Ouvrir"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              window.requestAnimationFrame(() => declencheur.current?.focus());
            }}
            className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}
          >
            Annuler
          </button>
        </div>
      ) : (
        <button
          ref={declencheur}
          type="button"
          onClick={() => {
            setConfirmer(true);
            window.requestAnimationFrame(() => question.current?.focus());
          }}
          aria-describedby="experience-samedis-aide"
          className={`${bouton} self-start border border-encre/20 text-encre`}
        >
          {libelle}
        </button>
      )}
      <p id="experience-samedis-aide" className="m-0 text-sm text-texte-discret">
        Une date par deuxième samedi encore ouvrable (au moins trois mois devant soi, le temps des propositions), aux Jardins d'ici, avec les heures du
        formulaire. Les mois qui ont déjà une date restent tels quels.
      </p>
      {erreurs.length > 0 && (
        <p role="alert" className="m-0 font-bold text-encre">
          {erreurs.join(" ")}
        </p>
      )}
    </div>
  );
}

function Dates({ dates, lignes }: { dates: DateDuCalendrier[]; lignes: Map<number, HTMLAnchorElement> }) {
  const parMois = new Map<string, DateDuCalendrier[]>();
  dates.forEach((d) => {
    const cle = d.date.slice(0, 7);
    parMois.set(cle, [...(parMois.get(cle) ?? []), d]);
  });
  return (
    <div className="flex max-w-3xl flex-col gap-5">
      <p className="m-0 text-sm text-texte-discret">{dates.length > 1 ? `${dates.length} dates` : "1 date"}</p>
      {[...parMois.entries()].map(([cle, liste]) => (
        <section key={cle} aria-labelledby={`mois-${cle}`} className="flex flex-col gap-2">
          <h2 id={`mois-${cle}`} className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">
            {mois(`${cle}-01`)}
          </h2>
          <ul className={`${carte} m-0 list-none overflow-hidden p-0`}>
            {liste.map((d) => (
              <li key={d.id} className="border-b border-encre/10 last:border-0">
                <Ligne d={d} refLien={(el) => (el ? lignes.set(d.id, el) : lignes.delete(d.id))} />
              </li>
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}

function Ligne({ d, refLien }: { d: DateDuCalendrier; refLien: (el: HTMLAnchorElement | null) => void }) {
  const attribuee = d.etat === "assigned";
  const eteinte = d.etat === "closed" || d.etat === "past";
  return (
    <Link
      ref={refLien}
      to={d.url.slice(4)}
      data-testid="date"
      aria-labelledby={`date-${d.id}-jour date-${d.id}-etat`}
      aria-describedby={[`date-${d.id}-heures`, d.propositions > 0 && `date-${d.id}-propositions`, `date-${d.id}-theme`, (d.session || d.date_limite) && `date-${d.id}-suite`]
        .filter(Boolean)
        .join(" ")}
      className={`flex min-h-11 items-center gap-x-4 px-4 py-3 text-encre no-underline sm:px-5 ${focus} ${
        attribuee ? "bg-tuile-pousse hover:bg-tuile-pousse" : "hover:bg-survol-liste"
      } ${eteinte ? "text-texte-discret" : ""}`}
    >
      {/* Le nom de la ligne reste court (le jour et son état) ; les heures, le thème,
          le lieu et les propositions suivent en description. */}
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
          <span id={`date-${d.id}-jour`} className="font-bold">{majuscule(jourSemaine(d.date))}</span>
          <span id={`date-${d.id}-heures`} className="text-sm tabular-nums text-texte-discret">{heures(d.debut, d.fin)}</span>
          <span
            id={`date-${d.id}-etat`}
            className={`rounded-full px-2 py-0.5 text-xs font-bold ring-1 ring-inset ${
              attribuee ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-encre/7 text-encre-douce ring-encre/10"
            }`}
          >
            {d.etat_libelle}
          </span>
          {d.propositions > 0 && (
            <span id={`date-${d.id}-propositions`} className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune ring-1 ring-inset ring-prune/15">
              {d.propositions > 1 ? `${d.propositions} propositions` : "1 proposition"}
            </span>
          )}
        </div>
        <p id={`date-${d.id}-theme`} className="m-0 mt-0.5 break-words text-sm text-texte-discret">
          {d.theme ? <span className="text-encre">{d.theme}</span> : "Thème libre"}
          {d.lieu ? ` · ${d.lieu}` : ""}
        </p>
        {d.session ? (
          <p id={`date-${d.id}-suite`} className="m-0 mt-0.5 break-words text-xs text-texte-discret">{d.session.nom}</p>
        ) : d.date_limite ? (
          <p id={`date-${d.id}-suite`} className="m-0 mt-0.5 text-xs tabular-nums text-texte-discret">propositions jusqu'au {jourCourt(d.date_limite)}</p>
        ) : null}
      </div>
      <span aria-hidden="true" className="flex-none text-texte-discret">
        ›
      </span>
    </Link>
  );
}
