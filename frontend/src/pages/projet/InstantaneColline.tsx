import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { collineKey, instantaneKey, useInstantaneDeColline, type InstantaneDeColline } from "../../api/projectHillChart";
import { useMarquerDocumentLu } from "../../api/projectDocument";
import { Avatar } from "../../ui/Avatar";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { Colline } from "./Colline";
import { bouton, focus } from "./ecriture";
import { Abonnes, Boosts, Commentaires, corpsRiche, dateEtHeure, type Annoncer, type Cible } from "./FilDuRecording";

// La page de discussion d'un instantané du Hill Chart, d'après la v1
// (hill_chart_snapshots/show, ISC-142/145) : la colline telle qu'elle était,
// l'auteur et la date, la note, « Suivre », les abonnés, puis le fil de
// commentaires et son composeur en texte simple (celui de toutes les pages
// React). Un instantané n'est jamais modifié ni jeté (c'est de l'histoire) :
// seuls les commentaires s'écrivent.

export function InstantaneColline() {
  const { id, instantaneId } = useParams();
  const projetId = Number(id);
  const snapId = Number(instantaneId);
  const valide = [projetId, snapId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useInstantaneDeColline(projetId, snapId);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [annonce, setAnnonce] = useState("");
  const [texte, setTexte] = useState("");

  const minuteur = useRef<number | undefined>(undefined);
  const annoncer: Annoncer = useCallback((t) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);

  const marquerLu = useMarquerDocumentLu();
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === donnees.instantane.id) return;
    marque.current = donnees.instantane.id;
    marquerLu.mutate({ id: donnees.instantane.id, hubId: donnees.projet.hub_id });
  }, [donnees, marquerLu]);

  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  const pret = Boolean(donnees) || introuvable || requete.isError;
  const focusPose = useRef(false);
  useEffect(() => {
    if (!pret || focusPose.current) return;
    focusPose.current = true;
    titre.current?.focus();
  }, [pret]);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link
          to={valide ? `/projets/${projetId}/taches/hill-chart` : "/projets"}
          className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}
        >
          <span aria-hidden="true">←</span>
          Hill Chart
        </Link>
        {donnees && <span className="min-w-0 text-loam-600 [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Mise à jour introuvable
          </h1>
          <p className="m-0 text-loam-700">
            Cette mise à jour du Hill Chart est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valide ? `/projets/${projetId}/taches/hill-chart` : "/projets"} className={`font-bold text-brand-700 underline ${focus}`}>
              {valide ? "Voir le Hill Chart du projet" : "Voir les projets"}
            </Link>
          </p>
        </>
      ) : donnees ? (
        <Page donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Hill Chart
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger cette mise à jour.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-loam-500">
          Chargement de la mise à jour…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  donnees: InstantaneDeColline;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
};

function Page({ donnees, titre, annoncer, texte, setTexte }: PropsPage) {
  const { instantane: s, projet } = donnees;
  const auteur = s.auteur?.name ?? "Quelqu'un";
  const cible: Cible = {
    ...donnees,
    genre: "instantané",
    recordingId: s.id,
    // Le fil se recharge, et le compteur « Discuter (n) » de la colline avec lui.
    cles: [instantaneKey(projet.id, s.id), collineKey(projet.id)],
  };
  return (
    <>
      <article className="rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-loam-900 focus:outline-none">
          Hill Chart
        </h1>
        <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-loam-600">
          <span aria-hidden="true">
            <Avatar name={auteur} size={28} />
          </span>
          <span className="[overflow-wrap:anywhere]">
            <span className="font-bold text-loam-800">{auteur}</span> · <time dateTime={s.created_at}>{dateEtHeure(s.created_at)}</time>
          </span>
        </p>
        {s.points.length > 0 && (
          <div className="mt-4">
            <Colline points={s.points.map((p) => ({ id: p.liste_id, position: p.position, label: p.title, couleur: p.couleur }))} />
          </div>
        )}
        {s.note_html && <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: s.note_html }} />}

        <Boosts boosts={donnees.boosts} cible={cible} annoncer={annoncer} />

        <Abonnes cible={cible} annoncer={annoncer} />
      </article>

      <p className="m-0">
        <Link to={`/projets/${projet.id}/taches/hill-chart`} className={`inline-flex min-h-11 items-center text-sm font-bold text-brand-700 underline ${focus}`}>
          Historique de la progression
        </Link>
      </p>

      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </>
  );
}
