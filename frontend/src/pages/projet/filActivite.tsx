import { type ReactNode, useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import type { JourActivite, LienActivite, LigneActivite, PointageDuJour } from "../../api/projectActivity";
import type { JourDuHub } from "../../api/hubActivity";
import { Avatar } from "../../ui/Avatar";

// Day-by-day activity feed shared by the hub activity view
// et au fil du hub : une section par journée, du plus récent au plus ancien,
// le silence entre deux journées, les personnes actives, l'encart de pointage,
// puis une ligne par objet touché (rangées par projet pour le hub). « Voir
// plus » ramène la tranche suivante par curseur.

export type JourDuFil = JourActivite | JourDuHub;
type JourCommun = { date: string; suite: boolean };

export const bouton =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const lienLigne =
  "flex min-h-11 min-w-0 flex-col justify-center rounded-lg px-2 py-1.5 no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";

// Deux tranches d'une même journée : les lignes se recollent, un objet touché
// des deux côtés de la frontière gardant sa première occurrence ; pour le hub,
// les projets se recollent par id.
function fusionner<J extends JourCommun>(precedent: J, jour: J): J {
  if ("projets" in precedent && "projets" in jour) {
    const p = precedent as unknown as JourDuHub;
    const j = jour as unknown as JourDuHub;
    const projets = p.projets.map((x) => ({ ...x }));
    for (const projet of j.projets) {
      const existant = projets.find((x) => x.id === projet.id);
      if (!existant) {
        projets.push(projet);
        continue;
      }
      const vus = new Set(existant.lignes.map((l) => l.id));
      existant.lignes = [...existant.lignes, ...projet.lignes.filter((l) => !vus.has(l.id))];
    }
    return { ...precedent, projets } as J;
  }
  const p = precedent as unknown as JourActivite;
  const j = jour as unknown as JourActivite;
  const vus = new Set(p.lignes.map((l) => l.id));
  return { ...precedent, lignes: [...p.lignes, ...j.lignes.filter((l) => !vus.has(l.id))] } as J;
}

// Une journée coupée par la frontière de tranche revient en « suite » : ses
// lignes rejoignent la journée déjà affichée, qui ne s'annonce qu'une fois. Un
// objet touché des deux côtés de la frontière revient avec le même id : on
// garde sa première occurrence.
export function recoller<J extends JourCommun>(jours: J[]): J[] {
  const resultat: J[] = [];
  for (const jour of jours) {
    const precedent = resultat[resultat.length - 1];
    if (jour.suite && precedent && precedent.date === jour.date) {
      resultat[resultat.length - 1] = fusionner(precedent, jour);
    } else {
      resultat.push(jour);
    }
  }
  return resultat;
}

export function FilDeJours({
  jours,
  etiquette,
  vide,
  suite,
  enCours,
  echec,
  voirPlus,
}: {
  jours: JourDuFil[];
  etiquette: string;
  vide: { titre: string; texte: string };
  suite: boolean;
  enCours: boolean;
  echec: boolean;
  voirPlus: () => Promise<number | null>; // le nombre de journées une fois la tranche arrivée, null en cas d'échec
}) {
  const liste = useRef<HTMLDivElement>(null);
  // Après « Voir plus », le focus va à la première journée arrivée (ou reste
  // sur la dernière si la tranche n'a fait que la prolonger), une fois la
  // liste rendue avec la tranche.
  const [aFocaliser, setAFocaliser] = useState<{ rang: number; attendu: number } | null>(null);
  useEffect(() => {
    if (aFocaliser === null || jours.length !== aFocaliser.attendu) return;
    const titres = liste.current?.querySelectorAll<HTMLElement>("h2[data-jour]");
    titres?.[Math.min(aFocaliser.rang, titres.length - 1)]?.focus();
    setAFocaliser(null);
  }, [aFocaliser, jours.length]);

  if (jours.length === 0) {
    return (
      <section aria-label={etiquette} className="rounded-2xl border border-encre/10 bg-white px-5 py-6">
        <h2 className="m-0 text-base font-bold text-encre">{vide.titre}</h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">{vide.texte}</p>
      </section>
    );
  }

  return (
    <section aria-label={etiquette} className="flex flex-col gap-8">
      <div ref={liste} className="flex flex-col gap-8">
        {jours.map((j) => (
          <Jour key={j.date} jour={j} />
        ))}
      </div>
      {echec && (
        <p role="alert" className="m-0 text-encre-douce">
          Impossible de charger la suite du fil.
        </p>
      )}
      {suite && (
        <p className="m-0">
          <button
            type="button"
            aria-disabled={enCours}
            onClick={() => {
              if (enCours) return;
              const avant = jours.length;
              // En cas d'échec, le focus reste sur « Voir plus ».
              void voirPlus().then((attendu) => attendu !== null && setAFocaliser({ rang: avant, attendu }));
            }}
            className={`${bouton} border border-encre/14 bg-white text-prune aria-disabled:cursor-wait`}
          >
            Voir plus
          </button>
        </p>
      )}
      <p role="status" className="sr-only">
        {enCours ? "Chargement de la suite du fil…" : ""}
      </p>
    </section>
  );
}

const dateLongue = (iso: string) =>
  new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric" });

function Jour({ jour }: { jour: JourDuFil }) {
  return (
    <div className="flex flex-col gap-3" data-testid="jour">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <h2 data-jour tabIndex={-1} className="m-0 text-lg font-bold text-encre first-letter:uppercase focus-visible:outline-2 focus-visible:outline-prune">
          {dateLongue(jour.date)}
        </h2>
        {jour.silence > 0 && (
          <span className="text-sm text-texte-discret">
            Aucune activité pendant {jour.silence} jour{jour.silence > 1 ? "s" : ""}
          </span>
        )}
        {jour.actifs > 0 && (
          <span className="ml-auto flex items-center gap-2">
            <span className="text-sm text-texte-discret">
              {jour.actifs} personne{jour.actifs > 1 ? "s" : ""} active{jour.actifs > 1 ? "s" : ""}
            </span>
            <span aria-hidden="true" className="flex -space-x-1.5">
              {jour.personnes.map((p) => (
                <Avatar key={p.id} name={p.name} size={24} />
              ))}
            </span>
          </span>
        )}
      </div>

      {jour.pointage && <Pointage pointage={jour.pointage} />}

      {"projets" in jour ? (
        jour.projets.length === 0 ? (
          <p className="m-0 text-sm text-texte-discret">Rien d'autre n'a bougé dans My Semisto ce jour-là.</p>
        ) : (
          jour.projets.map((p) => (
            <section key={p.id} aria-label={p.name} className="flex flex-col gap-1">
              <h3 className="m-0 text-sm font-bold text-encre [overflow-wrap:anywhere]">
                <Link to={`/projects/${p.id}`} className="inline-flex min-h-11 items-center gap-2 text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
                  <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ background: p.pole?.color ?? "#5b5781" }} />
                  {p.starred && (
                    <>
                      <span aria-hidden="true" className="flex-none text-ton-attention">★</span>
                      <span className="sr-only">Projet étoilé</span>
                    </>
                  )}
                  {p.name}
                </Link>
              </h3>
              <Lignes lignes={p.lignes} />
            </section>
          ))
        )
      ) : jour.lignes.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Rien d'autre n'a bougé dans My Semisto ce jour-là.</p>
      ) : (
        <Lignes lignes={jour.lignes} />
      )}
    </div>
  );
}

function Lignes({ lignes }: { lignes: LigneActivite[] }) {
  return (
    <ul className="m-0 flex list-none flex-col gap-1 rounded-xl border border-encre/10 bg-white p-2">
      {lignes.map((l) => (
        <li key={l.id}>
          <Ligne ligne={l} />
        </li>
      ))}
    </ul>
  );
}

function Pointage({ pointage }: { pointage: PointageDuJour }) {
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-2 rounded-2xl border border-ton-attention/20 bg-tuile-ble/60 px-4 py-3">
      <span className="text-xs font-bold uppercase tracking-[0.12em] text-ton-attention">Pointage</span>
      <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
        {pointage.lignes.map((l) => (
          <li key={l.id} title={l.name} className="inline-flex items-center gap-1.5 rounded-full bg-white/80 py-1 pl-1 pr-2.5 text-sm ring-1 ring-inset ring-ton-attention/20">
            <span aria-hidden="true">
              <Avatar name={l.name} size={24} />
            </span>
            <span className="font-medium text-encre-douce [overflow-wrap:anywhere]">{l.first_name}</span>
            <span className="font-bold text-ton-attention">{l.heures_label}</span>
          </li>
        ))}
      </ul>
      <p className="m-0 flex items-baseline gap-1.5 sm:ml-auto">
        <span className="text-2xl font-bold leading-none text-ton-attention">{pointage.total_label}</span>
        <span className="text-xs font-semibold uppercase tracking-[0.1em] text-texte-discret">au total</span>
      </p>
    </div>
  );
}

function Lien({ lien, children }: { lien: LienActivite; children: ReactNode }) {
  return "app" in lien ? (
    <Link to={lien.app} className={lienLigne}>
      {children}
    </Link>
  ) : (
    <a href={lien.v1} className={lienLigne}>
      {children}
    </a>
  );
}

function Ligne({ ligne }: { ligne: LigneActivite }) {
  if (ligne.genre === "geste") {
    return (
      <p className="m-0 flex min-h-11 items-center px-2 py-1.5 text-sm text-encre [overflow-wrap:anywhere]">
        <span>
          {ligne.acteur && <strong className="font-semibold">{ligne.acteur} </strong>}
          {ligne.texte}
        </span>
      </p>
    );
  }
  if (ligne.genre === "repli") {
    return (
      <Lien lien={ligne.lien}>
        <span className="text-sm font-bold text-encre [overflow-wrap:anywhere]">{ligne.texte}</span>
        <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">{ligne.acteurs}</span>
      </Lien>
    );
  }
  const detail = [ligne.resume, ligne.acteurs && `par ${ligne.acteurs}`].filter(Boolean).join(", ");
  return (
    <Lien lien={ligne.lien}>
      <span className="text-sm [overflow-wrap:anywhere]">
        <span className="font-bold text-encre">{ligne.titre ?? ligne.type}</span>
        {ligne.titre && (
          <>
            {" "}
            <span className="text-xs text-texte-discret">· {ligne.type}</span>
          </>
        )}
      </span>
      {detail && <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">{detail}</span>}
    </Lien>
  );
}

