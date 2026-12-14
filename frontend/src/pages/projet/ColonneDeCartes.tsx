import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { colonneKey, tableauKey, usePageDeColonne, type CarteResume } from "../../api/projectCardTable";
import { useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { Abonnes, Boosts, Commentaires, type Cible } from "./FilDuRecording";
import { GestesDeLElement } from "./GestesDeLElement";
import { Assignes, champ, echeanceCourte, enRetard, etiquette, focus, principal, sansAccents } from "./cartes";
import { FUSEAU } from "../../lib/dates";

// La page d'une colonne (v1 card_columns/show), celle de Pas maintenant et de
// Terminé : ses cartes en lignes larges, un filtre, « Suivre cette colonne »,
// puis la discussion. Dans Terminé, les cartes sont groupées par jour
// d'achèvement, la plus récente d'abord.

// Une date illisible ne doit jamais faire planter la page (RangeError de Intl).
const jour = (iso: string) => {
  const d = new Date(iso);
  if (!iso || Number.isNaN(d.getTime())) return "Date inconnue";
  return new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", timeZone: FUSEAU }).format(d);
};

const finDe = (c: CarteResume) => c.termine_le ?? c.completed_at ?? "";

export function ColonneDeCartes() {
  const { id = "", colonneId = "" } = useParams();
  const valide = [id, colonneId].every((n) => /^[1-9]\d*$/.test(n));
  const requete = usePageDeColonne(valide ? id : "", valide ? colonneId : "");
  const donnees = requete.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  const [texte, setTexte] = useState("");
  const [filtre, setFiltre] = useState("");
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  const pose = useRef(false);
  useEffect(() => {
    if (pose.current || !(donnees || introuvable)) return;
    pose.current = true;
    titre.current?.focus();
  }, [donnees, introuvable]);

  const f = sansAccents(filtre.trim());
  const cartes = useMemo(() => (donnees?.colonne.cartes ?? []).filter((c) => !f || sansAccents(c.title).includes(f)), [donnees, f]);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={donnees ? `/projets/${id}/tableaux/${donnees.tableau.id}` : `/projets/${id}`} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {donnees ? donnees.tableau.title : "Projet"}
        </Link>
        {donnees && <span className="text-encre-douce">{donnees.projet.name}</span>}
      </nav>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Colonne introuvable
          </h1>
          <p className="m-0 text-encre-douce">Cette colonne est introuvable, ou tu n'y as pas accès.</p>
        </>
      ) : donnees ? (
        <>
          <h1 ref={titre} tabIndex={-1} className={`m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black focus:outline-none ${donnees.colonne.kind === "done" ? "text-ton-succes" : "text-encre"}`}>
            {donnees.colonne.name}
          </h1>
          <div className="flex flex-wrap items-end gap-3">
            {donnees.projet.writable && donnees.colonne.kind !== "done" && (
              <Link to={`/projets/${id}/tableaux/${donnees.tableau.id}/cartes/nouvelle?colonne=${donnees.colonne.id}`} className={principal}>
                Ajouter une carte
              </Link>
            )}
            <div className="flex flex-col gap-1">
              <label htmlFor="filtre-colonne" className={etiquette}>
                Filtrer les cartes
              </label>
              <input id="filtre-colonne" type="search" value={filtre} onChange={(e) => setFiltre(e.target.value)} className={`${champ} w-64`} />
            </div>
          </div>
          <section aria-labelledby="cartes-de-la-colonne" className="overflow-hidden rounded-xl border border-encre/10 bg-fond-vide/60">
            <h2 id="cartes-de-la-colonne" className="m-0 border-b border-encre/10 px-4 py-2 text-xs font-bold uppercase tracking-[0.12em] text-encre-douce">
              {cartes.length} carte{cartes.length > 1 ? "s" : ""}
            </h2>
            {cartes.length === 0 ? (
              <p className="m-0 px-4 py-10 text-center text-encre-douce">{filtre ? "Aucune carte ne correspond." : "Rien ici, pour l'instant."}</p>
            ) : donnees.colonne.kind === "done" ? (
              groupes(cartes).map(([date, liste]) => (
                <div key={date}>
                  <h3 className="m-0 border-b border-encre/7 bg-fond-vide px-4 py-1.5 text-center text-xs font-semibold uppercase tracking-[0.12em] text-encre-douce">{jour(date)}</h3>
                  <Lignes projetId={id} cartes={liste} date={donnees.date} termine />
                </div>
              ))
            ) : (
              <Lignes projetId={id} cartes={cartes} date={donnees.date} termine={false} />
            )}
          </section>
          <Fil donnees={donnees} projetId={id} annoncer={annoncer} texte={texte} setTexte={setTexte} />
        </>
      ) : echecInitial(requete) ? (
        <Echec quoi="la colonne" requete={requete} />
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de la colonne…
        </p>
      )}
    </div>
  );
}

// Terminé : par jour d'achèvement, du plus récent au plus ancien.
function groupes(cartes: CarteResume[]): [string, CarteResume[]][] {
  const tri = [...cartes].sort((a, b) => finDe(b).localeCompare(finDe(a)));
  const par = new Map<string, CarteResume[]>();
  for (const c of tri) {
    const cle = finDe(c);
    const d = new Date(cle);
    const j = cle && !Number.isNaN(d.getTime()) ? new Intl.DateTimeFormat("sv-SE", { timeZone: FUSEAU }).format(d) : "";
    par.set(j, [...(par.get(j) ?? []), c]);
  }
  return [...par.entries()].map(([j, l]) => [j ? `${j}T12:00:00Z` : "", l]);
}

function Lignes({ projetId, cartes, date, termine }: { projetId: string; cartes: CarteResume[]; date: string; termine: boolean }) {
  return (
    <ul className="m-0 list-none divide-y divide-encre/7 p-0">
      {cartes.map((c) => (
        <li key={c.id} className="flex flex-wrap items-center gap-3 px-4 py-1">
          <div className="min-w-0 flex-1">
            <Link to={`/projets/${projetId}/cartes/${c.id}`} className={`inline-flex min-h-11 items-center text-[15px] [overflow-wrap:anywhere] ${termine ? "text-encre-douce" : "text-encre"} hover:underline ${focus}`}>
              {c.title}
            </Link>
            <p className="m-0 text-xs text-encre-douce">
              {c.auteur ? `Ajoutée par ${c.auteur.name}` : ""}
              {c.due_on && (
                <>
                  {c.auteur ? " · " : ""}
                  <span className={!termine && enRetard(c.due_on, date) ? "font-bold text-alerte" : ""}>
                    <span className="sr-only">échéance le </span>
                    <time dateTime={c.due_on}>{echeanceCourte(c.due_on)}</time>
                  </span>
                </>
              )}
            </p>
          </div>
          <Assignes personnes={c.assignees} />
        </li>
      ))}
    </ul>
  );
}

function Fil({ donnees, projetId, annoncer, texte, setTexte }: { donnees: NonNullable<ReturnType<typeof usePageDeColonne>["data"]>; projetId: string; annoncer: (t: string) => void; texte: string; setTexte: (t: string) => void }) {
  const cible: Cible = {
    ...donnees,
    genre: "colonne",
    recordingId: donnees.colonne.id,
    cles: [colonneKey(projetId, donnees.colonne.id), tableauKey(projetId, donnees.tableau.id)],
  };
  return (
    <section aria-label="Discussion de la colonne" className="flex flex-col gap-4">
      <Boosts boosts={donnees.boosts} cible={cible} annoncer={annoncer} />
      <Abonnes cible={cible} annoncer={annoncer} />
      {/* Le signet et « Copier le lien » de la barre de la v1 (le reste, selon ce que le serveur offre pour une colonne). */}
      <GestesDeLElement recordingId={donnees.colonne.id} hubId={donnees.projet.hub_id} annoncer={annoncer} nom="cette colonne" />
      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </section>
  );
}

