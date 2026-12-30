import { type ReactNode } from "react";
import { Link } from "react-router";
import type { Essentiel, EvenementTenu, HeuresDeLaPersonne, MessagePublie, PastilleProjet, TacheTerminee } from "../../api/essentiel";
import type { LienActivite } from "../../api/projectActivity";
import { Avatar } from "../../ui/Avatar";

// L'essentiel d'une période, d'après `activity/_digest` (v1) : quatre questions,
// quatre sections, dans l'ordre où on se les pose. Qu'a-t-on dit (messages),
// qu'est-ce qui a eu lieu et avec qui (événements), qu'a-t-on terminé (tâches),
// combien a-t-on travaillé (heures). Rendu par la page du hub et par l'onglet
// « Activité » d'un projet (où la pastille de projet n'a plus de raison d'être).

const jourCourt = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "short" });
const jourLong = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "long", year: "numeric" });

const carte = "rounded-2xl border border-encre/10 bg-white";
const ligneLien =
  "flex min-h-11 gap-3.5 px-4 py-3 text-encre no-underline transition hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";
const lienSouligne = "font-bold underline focus-visible:outline-2 focus-visible:outline-prune";

function Lien({ lien, className, children }: { lien: LienActivite; className: string; children: ReactNode }) {
  return "app" in lien ? (
    <Link to={lien.app} className={className}>
      {children}
    </Link>
  ) : (
    <a href={lien.v1} className={className}>
      {children}
    </a>
  );
}

// La pastille d'un projet, au fond de son pôle. Un simple texte : elle se pose
// DANS une ligne déjà cliquable (un lien dans un lien est du HTML invalide).
function Pastille({ projet }: { projet: PastilleProjet }) {
  return (
    <span className="inline-flex max-w-52 items-center gap-1.5 rounded-full bg-fond-vide px-2 py-0.5 text-xs font-semibold text-encre-douce ring-1 ring-inset ring-encre/10">
      <span aria-hidden="true" className="h-2 w-2 flex-none rounded-full" style={{ background: projet.pole?.color ?? "#5b5781" }} />
      <span className="truncate">{projet.name}</span>
    </span>
  );
}

function Section({ id, titre, compte, children }: { id: string; titre: string; compte: ReactNode; children: ReactNode }) {
  return (
    <section id={`essentiel-${id}`} aria-labelledby={`essentiel-${id}-titre`} className="flex scroll-mt-24 flex-col gap-3" data-testid={`essentiel-${id}`}>
      <h2 id={`essentiel-${id}-titre`} tabIndex={-1} className="m-0 flex items-baseline gap-2 text-lg font-bold text-encre focus-visible:outline-2 focus-visible:outline-prune">
        {titre}
        {/* No count beside a section title (Michael, 2026-12-01): the list says it. */}
        <span className="sr-only">{compte}</span>
      </h2>
      {children}
    </section>
  );
}

const pluriel = (n: number, un: string, plusieurs: string) => (n === 1 ? un : plusieurs);

export function ContenuEssentiel({
  donnees,
  lienPeriode,
  lienFil,
  avecProjets,
}: {
  donnees: Essentiel;
  lienPeriode: (jours: number) => string;
  lienFil: string;
  avecProjets: boolean;
}) {
  const c = donnees.compteurs;
  const tuiles = [
    { cle: "messages", valeur: String(c.messages), libelle: pluriel(c.messages, "message publié", "messages publiés"), vide: c.messages === 0 },
    { cle: "evenements", valeur: String(c.evenements), libelle: pluriel(c.evenements, "événement tenu", "événements tenus"), vide: c.evenements === 0 },
    { cle: "taches", valeur: String(c.taches), libelle: pluriel(c.taches, "tâche terminée", "tâches terminées"), vide: c.taches === 0 },
    { cle: "heures", valeur: c.heures_label, libelle: "prestées", vide: c.personnes_heures === 0 },
  ];
  // Les sections se nomment comme leurs tuiles : « heures » mène à `essentiel-heures`.
  return (
    <div className="flex flex-col gap-8" data-testid="essentiel">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-3">
        <nav aria-label="Période" className="inline-flex rounded-lg bg-encre/7 p-0.5" data-testid="essentiel-periodes">
          {donnees.periodes.map((jours) => {
            const courant = jours === donnees.periode;
            return (
              <Link
                key={jours}
                to={lienPeriode(jours)}
                replace
                aria-current={courant ? "true" : undefined}
                className={`inline-flex min-h-11 items-center rounded-md px-3 text-sm no-underline transition focus-visible:outline-2 focus-visible:outline-prune ${
                  courant ? "bg-white font-semibold text-encre shadow-xs" : "text-texte-discret hover:text-encre"
                }`}
              >
                {jours} jours
              </Link>
            );
          })}
        </nav>
        <span className="text-sm text-texte-discret" data-testid="essentiel-intervalle">
          Du {jourLong(donnees.du)} au {jourLong(donnees.au)}
        </span>
        <Link to={lienFil} className={`${lienSouligne} ml-auto inline-flex min-h-11 items-center text-prune`} title="Le fil complet garde tout le reste : créations, déplacements, réglages, commentaires.">
          Voir tout le fil
        </Link>
      </div>

      {donnees.vide ? (
        <section aria-label="Rien de marquant" className={`${carte} px-5 py-6`} data-testid="essentiel-vide">
          <h2 className="m-0 text-base font-bold text-encre">Rien de marquant sur cette période</h2>
          <p className="m-0 mt-1 text-sm text-texte-discret">Aucun message, événement, tâche terminée ni heure prestée. Élargis la période, ou ouvre tout le fil pour voir le détail.</p>
        </section>
      ) : (
        <>
          <ul className="m-0 grid list-none grid-cols-2 gap-3 p-0 lg:grid-cols-4" aria-label="La période en chiffres" data-testid="essentiel-chiffres">
            {tuiles.map((t) => (
              <li key={t.cle}>
                {t.vide ? (
                  <div className={`${carte} flex h-full min-h-11 flex-col justify-center px-4 py-3.5 opacity-70`}>
                    <span className="text-2xl font-bold leading-none tabular-nums text-encre">{t.valeur}</span>{" "}
                    <span className="mt-1 text-sm leading-tight text-texte-discret">{t.libelle}</span>
                  </div>
                ) : (
                  <a
                    href={`#essentiel-${t.cle}`}
                    onClick={(e) => {
                      // Le défilement par ancre ne déplace pas le focus : on le pose sur le titre.
                      const titre = document.getElementById(`essentiel-${t.cle}-titre`);
                      if (!titre) return;
                      e.preventDefault();
                      titre.scrollIntoView?.({ block: "start" });
                      titre.focus();
                    }}
                    className={`${carte} flex h-full min-h-11 flex-col justify-center px-4 py-3.5 text-encre no-underline transition hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune`}
                  >
                    <span className="text-2xl font-bold leading-none tabular-nums">{t.valeur}</span>{" "}
                    <span className="mt-1 text-sm leading-tight text-texte-discret">{t.libelle}</span>
                  </a>
                )}
              </li>
            ))}
          </ul>

          {donnees.messages.length > 0 && (
            <Section id="messages" titre="Messages publiés" compte={donnees.messages.length}>
              <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
                {donnees.messages.map((m) => (
                  <li key={m.recording_id}>
                    <LigneMessage message={m} avecProjets={avecProjets} />
                  </li>
                ))}
              </ul>
            </Section>
          )}

          {donnees.evenements.length > 0 && (
            <Section id="evenements" titre="Événements qui ont eu lieu" compte={donnees.evenements.length}>
              <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
                {donnees.evenements.map((e) => (
                  <li key={e.recording_id}>
                    <LigneEvenement evenement={e} avecProjets={avecProjets} />
                  </li>
                ))}
              </ul>
            </Section>
          )}

          {donnees.taches.length > 0 && (
            <Section id="taches" titre="Tâches terminées" compte={c.taches}>
              <div className={`grid gap-3 ${avecProjets && donnees.taches.length > 1 ? "lg:grid-cols-2" : ""}`}>
                {donnees.taches.map((g) => (
                  <GroupeTaches key={g.projet.id} groupe={g} max={donnees.taches_par_projet_max} avecProjets={avecProjets} />
                ))}
              </div>
            </Section>
          )}

          {donnees.heures.length > 0 && (
            <Section id="heures" titre="Heures prestées" compte={`${donnees.heures.length} ${pluriel(donnees.heures.length, "personne", "personnes")}`}>
              <HeuresParPersonne heures={donnees.heures} total={c.heures_label} avecProjets={avecProjets} />
            </Section>
          )}
        </>
      )}
    </div>
  );
}

function LigneMessage({ message: m, avecProjets }: { message: MessagePublie; avecProjets: boolean }) {
  return (
    <Lien lien={m.lien} className={`${ligneLien} items-start`}>
      {m.auteur && (
        <span aria-hidden="true" className="flex-none">
          <Avatar name={m.auteur.name} size={36} />
        </span>
      )}
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="font-semibold [overflow-wrap:anywhere]">{m.titre}</span>
        <span className="mt-0.5 text-sm text-texte-discret">
          {m.auteur ? `Par ${m.auteur.name} · ` : ""}
          {jourCourt(m.date)}
        </span>
        {m.extrait && <span className="mt-1.5 line-clamp-2 text-sm leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{m.extrait}</span>}
      </span>
      <span className="flex flex-none flex-col items-end gap-2">
        {avecProjets && <Pastille projet={m.projet} />}
        {m.commentaires > 0 && (
          <span className="text-xs text-texte-discret">
            {m.commentaires} {pluriel(m.commentaires, "commentaire", "commentaires")}
          </span>
        )}
      </span>
    </Lien>
  );
}

function LigneEvenement({ evenement: e, avecProjets }: { evenement: EvenementTenu; avecProjets: boolean }) {
  const quand = e.toute_la_journee ? "Toute la journée" : [e.debut, e.fin].filter(Boolean).join(" à ");
  return (
    <Lien lien={e.lien} className={`${ligneLien} items-center`}>
      <span aria-hidden="true" className="flex w-12 flex-none flex-col items-center rounded-lg bg-tuile-lavande py-1 text-prune">
        <span className="text-lg font-bold leading-none">{new Date(`${e.date}T12:00:00`).getDate()}</span>
        <span className="text-xs uppercase">{new Date(`${e.date}T12:00:00`).toLocaleDateString("fr-BE", { month: "short" })}</span>
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="font-semibold [overflow-wrap:anywhere]">{e.titre}</span>
        <span className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
          <span className="sr-only">{jourLong(e.date)}. </span>
          <span>{quand}</span>
          {e.lieu && <span className="[overflow-wrap:anywhere]">· {e.lieu}</span>}
          {avecProjets && <Pastille projet={e.projet} />}
        </span>
      </span>
      <span className="flex flex-none flex-col items-end gap-1">
        {e.personnes.length > 0 ? (
          <>
            <span aria-hidden="true" className="flex -space-x-1.5">
              {e.personnes.slice(0, 5).map((p) => (
                <Avatar key={p.id} name={p.name} size={28} />
              ))}
            </span>
            <span className="text-xs text-texte-discret" title={e.personnes.map((p) => p.name).join(", ")}>
              {e.personnes.length} {e.presents ? pluriel(e.personnes.length, "présent", "présents") : pluriel(e.personnes.length, "invité", "invités")}
            </span>
            <ul className="sr-only" aria-label={e.presents ? "Présents" : "Invités"}>
              {e.personnes.map((p) => (
                <li key={p.id}>{p.name}</li>
              ))}
            </ul>
          </>
        ) : (
          <span className="text-xs text-texte-discret">Personne n'était inscrit</span>
        )}
      </span>
    </Lien>
  );
}

function GroupeTaches({ groupe, max, avecProjets }: { groupe: { projet: PastilleProjet; taches: TacheTerminee[] }; max: number; avecProjets: boolean }) {
  const visibles = groupe.taches.slice(0, max);
  const reste = groupe.taches.slice(max);
  return (
    <div className={`${carte} px-4 py-3`} data-testid="essentiel-taches-projet">
      {avecProjets && (
        <p className="m-0 mb-2 flex items-center gap-2">
          <Link to={`/projects/${groupe.projet.id}`} className="inline-flex min-h-11 items-center no-underline focus-visible:outline-2 focus-visible:outline-prune">
            <Pastille projet={groupe.projet} />
          </Link>
          <span className="text-xs tabular-nums text-texte-discret">{groupe.taches.length}</span>
        </p>
      )}
      <ul className="m-0 list-none p-0">
        {visibles.map((t) => (
          <LigneTache key={t.recording_id} tache={t} />
        ))}
      </ul>
      {reste.length > 0 && (
        <details className="group">
          <summary className="inline-flex min-h-11 cursor-pointer list-none items-center gap-2 px-1.5 text-sm font-bold text-prune focus-visible:outline-2 focus-visible:outline-prune">
            <span aria-hidden="true" className="transition-transform group-open:rotate-90">›</span>
            <span className="group-open:hidden">{reste.length === 1 ? "Voir l'autre tâche" : `Voir les ${reste.length} autres`}</span>
            <span className="hidden group-open:inline">Masquer</span>
          </summary>
          <ul className="m-0 list-none p-0">
            {reste.map((t) => (
              <LigneTache key={t.recording_id} tache={t} />
            ))}
          </ul>
        </details>
      )}
    </div>
  );
}

function LigneTache({ tache: t }: { tache: TacheTerminee }) {
  return (
    <li>
      <Lien lien={t.lien} className="flex min-h-11 items-start gap-2.5 rounded-lg px-1.5 py-1.5 text-encre no-underline transition hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune">
        <span aria-hidden="true" className="mt-0.5 flex h-4 w-4 flex-none items-center justify-center rounded bg-encre text-xs text-white">
          ✓
        </span>
        <span className="min-w-0 flex-1 text-sm leading-snug [overflow-wrap:anywhere]">{t.titre}</span>
        <span className="flex-none text-xs text-texte-discret">
          <span className="sr-only">Terminée {t.par ? `par ${t.par.name}, ` : ""}le </span>
          {jourCourt(t.terminee_le)}
          {t.par && <span className="sr-only">.</span>}
        </span>
        {t.par && (
          <span aria-hidden="true" className="flex-none">
            <Avatar name={t.par.name} size={20} />
          </span>
        )}
      </Lien>
    </li>
  );
}

function HeuresParPersonne({ heures, total, avecProjets }: { heures: HeuresDeLaPersonne[]; total: string; avecProjets: boolean }) {
  const max = heures[0]?.heures || 1;
  return (
    <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
      {heures.map((l) => (
        <li key={l.personne.id} className="flex flex-col gap-2 px-4 py-2.5 lg:flex-row lg:items-center lg:gap-4" data-testid="essentiel-heures-personne">
          <span className="flex min-w-0 items-center gap-2.5 lg:w-48 lg:flex-none">
            <span aria-hidden="true">
              <Avatar name={l.personne.name} size={28} />
            </span>
            <span className="truncate text-sm font-medium text-encre">{l.personne.name}</span>
          </span>
          <span className="flex min-w-0 flex-1 items-center gap-3">
            <span aria-hidden="true" className="h-2 flex-1 overflow-hidden rounded-full bg-encre/7">
              <span className="block h-full rounded-full bg-data-recettes" style={{ width: `${Math.round((l.heures / max) * 1000) / 10}%` }} />
            </span>
            <span className="w-20 flex-none text-right text-sm font-bold tabular-nums text-encre">{l.heures_label}</span>
          </span>
          {avecProjets && (
            <span className="flex flex-wrap gap-1.5 lg:w-96 lg:flex-none">
              {l.projets.slice(0, 3).map((p) => (
                <span key={p.id} className="inline-flex items-center gap-1 rounded-full bg-fond-vide px-2 py-0.5 text-xs text-texte-discret ring-1 ring-inset ring-encre/10">
                  <span className="max-w-40 truncate">{p.name}</span>
                  <span className="font-semibold tabular-nums text-encre-douce">{p.heures_label}</span>
                </span>
              ))}
              {l.projets.length > 3 && <span className="self-center text-xs text-texte-discret">+{l.projets.length - 3}</span>}
            </span>
          )}
        </li>
      ))}
      <li className="flex items-baseline justify-end gap-1.5 bg-fond-vide px-4 py-2.5" data-testid="essentiel-heures-total">
        <span className="text-lg font-bold tabular-nums text-encre">{total}</span>
        <span className="text-xs font-semibold uppercase tracking-[0.1em] text-texte-discret">au total</span>
      </li>
    </ul>
  );
}
