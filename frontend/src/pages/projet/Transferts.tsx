import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { tailleLisible } from "../../api/envoiDirect";
import {
  lienDeLaBoite,
  lienDuTransfert,
  projectForwardKey,
  projectInboxKey,
  useBoiteDuProjet,
  useTransfertDuProjet,
  type BoiteDuProjet,
  type TransfertDuProjet,
} from "../../api/projectInbox";
import { RichText } from "../../components/RichText";
import { Avatar } from "../../ui/Avatar";
import { Echec, echecInitial } from "../../ui/Echec";
import { useAnnonceDArrivee, useFocusALArrivee } from "./annonceDArrivee";
import { boutonSecondaire, focus } from "./ecriture";
import { ArchiverEtCorbeille } from "./ArchiverEtCorbeille";
import { GestesDeLElement } from "./GestesDeLElement";
import { GestesDeLOutil } from "./GestesDeLOutil";
import { Abonnes, Boosts, Commentaires, dateEtHeure, type Annoncer, type Cible } from "./FilDuRecording";

// Les « Transferts d'e-mails » d'un projet, d'après la v1 (#47, ISC-21) :
//   · la boîte (`inboxes/show`) : l'adresse de transfert du projet et son
//     bouton « Copier », puis les e-mails transférés, le plus récent d'abord ;
//   · le lecteur (`inbox_forwards/show`) : « Transféré par », l'expéditeur, le
//     corps, les pièces jointes, puis le fil standard, où un commentaire peut
//     partir en réponse à l'expéditeur quand son adresse est connue.

function useAnnonce() {
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<number | undefined>(undefined);
  const annoncer: Annoncer = useCallback((t) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  return [annonce, annoncer] as const;
}

const titreH1 = "m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none";

function Ariane({ vers, libelle, projet }: { vers: string; libelle: string; projet?: string }) {
  return (
    <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
      <Link to={vers} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
        <span aria-hidden="true">←</span>
        <span className="[overflow-wrap:anywhere]">{libelle}</span>
      </Link>
      {projet && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{projet}</span>}
    </nav>
  );
}

function Introuvable({ titre, h1, phrase, projetId }: { titre: React.RefObject<HTMLHeadingElement | null>; h1: string; phrase: string; projetId: number | null }) {
  return (
    <>
      <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
        {h1}
      </h1>
      <p className="m-0 text-encre-douce">
        {phrase}{" "}
        <Link to={projetId ? `/projets/${projetId}` : "/projets"} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          {projetId ? "Revenir au projet" : "Voir les projets"}
        </Link>
      </p>
    </>
  );
}

const estIntrouvable = (e: unknown) => e instanceof ApiError && [403, 404].includes(e.status);

// ── La boîte ────────────────────────────────────────────────────────────────

export function BoiteDuProjetPage() {
  const { id, inboxId } = useParams();
  const projetId = Number(id);
  const boiteId = Number(inboxId);
  const valide = [projetId, boiteId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useBoiteDuProjet(valide ? projetId : 0, valide ? boiteId : 0);
  const donnees = requete.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnonce();
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);
  const introuvable = !valide || (!donnees && estIntrouvable(requete.error));
  const echec = !introuvable && echecInitial(requete);
  // Le titre prend le focus à l'arrivée, et quand un nouvel essai réussit
  // (le bouton « Réessayer » s'en va, le focus ne tombe pas sur la page).
  useFocusALArrivee(donnees ? `boite-${donnees.inbox.id}` : introuvable ? "introuvable" : echec ? "echec" : null, titre);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <Ariane vers={valide ? `/projets/${projetId}` : "/projets"} libelle={donnees ? donnees.project.name : "Le projet"} />
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {introuvable ? (
        <Introuvable titre={titre} h1="Transferts introuvables" phrase="Cette boîte est introuvable, ou tu n'y as pas accès." projetId={valide ? projetId : null} />
      ) : donnees ? (
        <Boite donnees={donnees} titre={titre} annoncer={annoncer} />
      ) : echec ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Transferts d'e-mails
          </h1>
          <Echec quoi="les e-mails transférés" requete={requete} testId="inbox-echec" />
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement des e-mails transférés…
        </p>
      )}
    </div>
  );
}

function Boite({ donnees, titre, annoncer }: { donnees: BoiteDuProjet; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: Annoncer }) {
  const { project, inbox, forwards } = donnees;
  const champ = useRef<HTMLInputElement>(null);
  const [copie, setCopie] = useState(false);
  const copier = async () => {
    try {
      await navigator.clipboard.writeText(inbox.address);
      setCopie(true);
      annoncer("Adresse copiée.");
    } catch {
      champ.current?.focus();
      champ.current?.select();
      annoncer("La copie automatique a échoué : l'adresse est sélectionnée, copie-la avec ton clavier.");
    }
  };
  return (
    <>
      <h1 ref={titre} tabIndex={-1} className={titreH1}>
        {inbox.title}
      </h1>
      <GestesDeLOutil recordingId={inbox.id} hubId={project.hub_id} annoncer={annoncer} />

      <section aria-labelledby="t-adresse" className="rounded-2xl border border-encre/10 bg-fond-vide p-4 sm:p-5">
        <h2 id="t-adresse" className="m-0 text-xs font-bold uppercase tracking-widest text-texte-discret">
          Adresse de transfert du projet
        </h2>
        <div className="mt-2 flex flex-wrap items-center gap-2">
          <input
            ref={champ}
            type="text"
            readOnly
            value={inbox.address}
            aria-labelledby="t-adresse"
            aria-describedby="aide-adresse"
            data-testid="inbox-address"
            className={`min-h-11 min-w-0 flex-1 basis-56 rounded-lg border border-filet-champ bg-white px-3 font-mono text-sm text-encre ${focus}`}
          />
          <button type="button" onClick={() => void copier()} className={boutonSecondaire}>
            {copie ? "Copiée" : "Copier"}
          </button>
        </div>
        <p id="aide-adresse" className="m-0 mt-2 text-xs text-texte-discret">
          Transfère un e-mail à cette adresse : il arrive ici, et l'équipe peut en discuter ou répondre à son expéditeur.
        </p>
      </section>

      {forwards.length === 0 ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">Aucun e-mail transféré pour l'instant.</p>
      ) : (
        <ul aria-label="E-mails transférés" className="m-0 flex list-none flex-col gap-2 p-0">
          {forwards.map((f) => {
            const de = f.from ?? "Expéditeur inconnu";
            return (
              <li key={f.id}>
                <Link
                  to={lienDuTransfert(project.id, f.id)}
                  className={`flex gap-3 rounded-xl border border-encre/10 bg-white p-4 text-encre no-underline hover:border-loam-300 hover:bg-survol-liste ${focus}`}
                >
                  <span aria-hidden="true" className="flex-none">
                    <Avatar name={de} size={36} />
                  </span>
                  <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                    <span className="flex flex-wrap items-baseline justify-between gap-x-2">
                      <span className="min-w-0 font-bold [overflow-wrap:anywhere]">{f.title}</span>
                      <time dateTime={f.created_at} className="flex-none text-xs text-texte-discret">
                        {dateEtHeure(f.created_at)}
                      </time>
                    </span>
                    <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">De {de}</span>
                    {f.snippet && <span className="line-clamp-2 text-sm text-texte-discret [overflow-wrap:anywhere]">{f.snippet}</span>}
                    <span className="mt-1 flex flex-wrap gap-x-3 text-xs text-texte-discret">
                      {f.forwarded_by && <span>Transféré par {f.forwarded_by}</span>}
                      {f.comments_count > 0 && (
                        <span>
                          {f.comments_count} commentaire{f.comments_count > 1 ? "s" : ""}
                        </span>
                      )}
                    </span>
                  </span>
                </Link>
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}

// ── Le lecteur ──────────────────────────────────────────────────────────────

export function TransfertDuProjetPage() {
  const { id, forwardId } = useParams();
  const projetId = Number(id);
  const transfertId = Number(forwardId);
  const valide = [projetId, transfertId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useTransfertDuProjet(valide ? projetId : 0, valide ? transfertId : 0);
  const donnees = requete.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnonce();
  const [texte, setTexte] = useState("");
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);
  const introuvable = !valide || (!donnees && estIntrouvable(requete.error));
  const echec = !introuvable && echecInitial(requete);
  useFocusALArrivee(donnees ? `transfert-${donnees.forward.id}` : introuvable ? "introuvable" : echec ? "echec" : null, titre);
  const retour = donnees?.inbox ? lienDeLaBoite(projetId, donnees.inbox.id) : valide ? `/projets/${projetId}` : "/projets";

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <Ariane vers={retour} libelle={donnees?.inbox?.title ?? "Le projet"} projet={donnees?.project.name} />
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {introuvable ? (
        <Introuvable titre={titre} h1="E-mail introuvable" phrase="Cet e-mail transféré est introuvable, ou tu n'y as pas accès." projetId={valide ? projetId : null} />
      ) : donnees ? (
        <Lecteur donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : echec ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            E-mail transféré
          </h1>
          <Echec quoi="l'e-mail" requete={requete} testId="forward-echec" />
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de l'e-mail…
        </p>
      )}
    </div>
  );
}

type PropsLecteur = {
  donnees: TransfertDuProjet;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
};

function Lecteur({ donnees, titre, annoncer, texte, setTexte }: PropsLecteur) {
  const { forward, project } = donnees;
  const cles = [projectForwardKey(project.id, forward.id), ...(donnees.inbox ? [projectInboxKey(project.id, donnees.inbox.id)] : [])];
  const cible: Cible = { ...donnees, projet: project, genre: "e-mail", recordingId: forward.id, cles };
  const de = forward.from_name ?? forward.from_email ?? "Expéditeur inconnu";
  return (
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {forward.forwarded_by && (
          <p className="m-0 mb-2">
            <span className="rounded-full bg-tuile-lavande px-3 py-1 text-xs font-bold text-encre-douce">Transféré par {forward.forwarded_by.name}</span>
          </p>
        )}
        <h1 ref={titre} tabIndex={-1} className={titreH1}>
          {forward.title}
        </h1>
        <div className="mt-3 flex items-center gap-3">
          <span aria-hidden="true" className="flex-none">
            <Avatar name={de} size={36} />
          </span>
          <p className="m-0 min-w-0 text-sm text-encre-douce">
            <span className="font-bold text-encre [overflow-wrap:anywhere]" data-testid="forward-from">
              {de}
              {forward.from_name && forward.from_email && <span className="font-normal text-texte-discret"> &lt;{forward.from_email}&gt;</span>}
            </span>
            <br />
            <time dateTime={forward.created_at} className="text-xs text-texte-discret">
              {dateEtHeure(forward.created_at)}
            </time>
          </p>
        </div>
        {forward.body_html ? (
          <div className="mt-5 overflow-x-auto">
            <RichText html={forward.body_html} level={2} className="text-[15px] text-encre" data-testid="forward-body" />
          </div>
        ) : (
          <p className="m-0 mt-5 text-texte-discret">Cet e-mail n'a pas de texte.</p>
        )}
        {forward.attachments.length > 0 && (
          <section aria-labelledby="t-pieces" className="mt-5">
            <h2 id="t-pieces" className="m-0 text-xs font-bold uppercase tracking-widest text-texte-discret">
              Pièces jointes
            </h2>
            <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0">
              {forward.attachments.map((a) => (
                <li key={a.id}>
                  <a
                    href={a.url}
                    className={`inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-encre/10 px-3 text-sm text-encre no-underline hover:bg-survol-liste ${focus}`}
                  >
                    <span className="min-w-0 [overflow-wrap:anywhere]">{a.name}</span>
                    <span className="flex-none text-xs text-texte-discret">{tailleLisible(a.size)}</span>
                  </a>
                </li>
              ))}
            </ul>
          </section>
        )}
        <Boosts boosts={donnees.boosts} cible={cible} annoncer={annoncer} />
        <Abonnes cible={cible} annoncer={annoncer} />
      </article>
      <ArchiverEtCorbeille
        recordingId={forward.id}
        hubId={project.hub_id}
        writable={project.writable}
        genre="e-mail"
        feminin={false}
        archive={forward.status === "archived"}
        page={projectForwardKey(project.id, forward.id)}
        listes={donnees.inbox ? [projectInboxKey(project.id, donnees.inbox.id)] : []}
        sortie={donnees.inbox ? lienDeLaBoite(project.id, donnees.inbox.id) : `/projets/${project.id}`}
        annoncer={annoncer}
      />
      <GestesDeLElement recordingId={forward.id} hubId={project.hub_id} annoncer={annoncer} nom="cet e-mail" />
      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} reponseA={donnees.can_reply ? forward.from_email : null} />
    </>
  );
}
