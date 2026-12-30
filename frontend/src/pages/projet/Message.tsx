import { useCallback, useEffect, useRef, useState } from "react";
import { LecteurNoteVocale } from "../messagerie/Pieces";
import { GestesDeLElement } from "./GestesDeLElement";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useRangerDansLesMessages } from "../../api/hubMessages";
import {
  projectMessageKey,
  useArchiver,
  useEpingler,
  useMarquerLu,
  useMessageDuProjet,
  useMettreALaCorbeille,
  type MessageDuProjet,
} from "../../api/projectMessage";
import { LienCorbeille } from "./LienCorbeille";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { Abonnes, Commentaires, Lecteurs, corpsRiche, dateEtHeure, type Annoncer, type Cible } from "./FilDuRecording";

// La page d'un message, d'après la v1 (messages/show) : la catégorie, le titre,
// l'auteur et la date, le corps riche (pièces jointes comprises),
// les abonnés et le fil de commentaires. Ici on lit, on commente, on suit, et,
// dans un projet où l'on écrit, on modifie (auteur ou admin du hub), épingle,
// archive ou met à la corbeille, comme le menu ••• de la v1. Déplacer, copier, mettre en
// avant, lien public et historique viennent de `GestesDeLElement` (partagé) ;
// « Vu par » se lit ici ; chaque commentaire a son menu ••• (modifier, réagir, signet, lien,
// corbeille). Enregistrer une note vocale vient du fil.

const bouton =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";

// Le HTML rendu par ActionText, à la typographie de l'app. Ses titres arrivent
// déjà abaissés sous ceux de la page (h2 dans le corps, h3 dans un commentaire).
export function Message() {
  const { id, messageId } = useParams();
  const projetId = Number(id);
  const msgId = Number(messageId);
  const valide = [projetId, msgId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useMessageDuProjet(projetId, msgId);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [annonce, setAnnonce] = useState("");
  // Le commentaire en cours vit ici : un rechargement raté ne l'efface pas.
  const [texte, setTexte] = useState("");

  // Vider avant de reposer : la même phrase deux fois de suite est relue.
  const minuteur = useRef<number | undefined>(undefined);
  const annoncer: Annoncer = useCallback((t) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  // « Message publié. », « Message mis à jour. » : dit à l'arrivée, focus au titre.
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);

  // Ouvrir le message le marque lu, une fois par message affiché.
  const marquerLu = useMarquerLu(projetId);
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === donnees.message.id) return;
    marque.current = donnees.message.id;
    marquerLu.mutate({ id: donnees.message.id, hubId: donnees.projet.hub_id });
  }, [donnees, marquerLu]);

  // Un message rangé dans la section Discussions du collectif : l'ancien lien y mène.
  const navigateur = useNavigate();
  const range = requete.error instanceof ApiError && requete.error.code === "moved_to_hub_messages" ? (requete.error.details as { error?: { hub_message_id?: number } }).error?.hub_message_id : undefined;
  useEffect(() => {
    if (range) navigateur(`/messages/${range}`, { replace: true });
  }, [range, navigateur]);

  // Des données déjà là restent affichées si un rechargement échoue.
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  // Arriver sur la page, par un lien comme par l'adresse, pose le focus sur
  // son titre dès qu'il est là (chargé, introuvable ou en échec), une fois.
  const pret = Boolean(donnees) || introuvable || requete.isError;
  const focusPose = useRef(false);
  useEffect(() => {
    if (!pret || focusPose.current) return;
    focusPose.current = true;
    titre.current?.focus();
  }, [pret]);
  const retour = donnees && !donnees.tableau.premier ? `/projects/${projetId}/messages?tableau=${donnees.tableau.id}` : `/projects/${projetId}/messages`;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to={retour} className="inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
          <span aria-hidden="true">←</span>
          {donnees ? donnees.tableau.title : "Messages"}
        </Link>
        {donnees && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Message introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce message est introuvable, ou tu n'y as pas accès.{" "}
            <Link
              to={valide ? `/projects/${projetId}/messages` : "/projects"}
              className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              {valide ? "Voir les messages du projet" : "Voir les projets"}
            </Link>
          </p>
          {valide && <LienCorbeille projetId={projetId} classe="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune" />}
        </>
      ) : donnees ? (
        <Page donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Message
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le message.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du message…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  donnees: MessageDuProjet;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
};

function Page({ donnees, titre, annoncer, texte, setTexte }: PropsPage) {
  const { message } = donnees;
  const auteur = message.auteur?.name ?? "Quelqu'un";
  const cible: Cible = {
    ...donnees,
    genre: "message",
    recordingId: message.id,
    cles: [["project-messages", donnees.projet.id], projectMessageKey(donnees.projet.id, message.id)],
  };
  return (
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        <div className="flex flex-wrap items-center gap-2">
          {message.category && (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune [overflow-wrap:anywhere]">{message.category.label}</span>
          )}
          {message.epingle && <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">Épinglé</span>}
          {message.status === "archived" && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivé</span>}
        </div>
        <h1 ref={titre} tabIndex={-1} className="m-0 mt-2 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
          {message.title}
        </h1>
        <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true">
            <Avatar name={auteur} size={28} />
          </span>
          <span className="[overflow-wrap:anywhere]">
            <span className="font-bold text-encre">{auteur}</span> · <time dateTime={message.created_at}>{dateEtHeure(message.created_at)}</time>
          </span>
        </p>

        {message.body_html ? (
          <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: message.body_html }} />
        ) : (
          <p className="m-0 mt-4 italic text-texte-discret">Ce message n'a pas de texte.</p>
        )}
        {message.note_vocale && <LecteurNoteVocale note={message.note_vocale} />}

        <Abonnes cible={cible} annoncer={annoncer} />

        <Lecteurs lecteurs={donnees.lecteurs} />
      </article>

      {donnees.projet.writable && <Gestes donnees={donnees} titre={titre} annoncer={annoncer} />}

      <GestesDeLElement recordingId={message.id} hubId={donnees.projet.hub_id} annoncer={annoncer} nom="ce message" />

      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </>
  );
}

const PIN_CAP = "Dix messages épinglés au maximum par tableau : désépingle d'abord.";

// Les gestes du menu ••• de la v1, à plat : chacun dit son résultat au lecteur
// d'écran. Un refus qui retire les gestes (projet passé en lecture seule entre
// deux clics) rend le focus au titre du message.
function Gestes({ donnees, titre, annoncer }: { donnees: MessageDuProjet; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: Annoncer }) {
  const { projet, message, tableau } = donnees;
  const navigate = useNavigate();
  const epingler = useEpingler(projet.id, message.id);
  const archiver = useArchiver(projet.id, message.id);
  const corbeille = useMettreALaCorbeille(projet.id, message.id);
  const ranger = useRangerDansLesMessages(projet.id);
  const [deplacer, setDeplacer] = useState(false);
  const declencheurDeplacer = useRef<HTMLButtonElement>(null);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const declencheur = useRef<HTMLButtonElement>(null);
  const occupe = epingler.isPending || archiver.isPending || corbeille.isPending || ranger.isPending;
  const archive = message.status === "archived";
  const retour = tableau.premier ? `/projects/${projet.id}/messages` : `/projects/${projet.id}/messages?tableau=${tableau.id}`;

  const echec = (e: unknown, defaut: string) => {
    const texte =
      e instanceof ApiError && e.code === "read_only_project"
        ? "Tu lis ce projet sans pouvoir y écrire."
        : e instanceof ApiError && e.code === "pin_cap"
          ? PIN_CAP
          : defaut;
    if (e instanceof ApiError && e.code === "read_only_project") {
      // La page rechargée n'a plus de gestes (ni d'alerte ici) : la phrase passe
      // par la zone d'annonce, et le focus ne reste pas sur un bouton parti.
      annoncer(texte);
      window.setTimeout(() => titre.current?.focus());
      return;
    }
    setErreur(texte);
    setNErreur((n) => n + 1);
  };
  const reussi = (t: string) => {
    setErreur(null);
    annoncer(t);
  };

  return (
    <div className="flex flex-col gap-2 print:hidden">
      <ul aria-label="Gestes sur le message" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {donnees.edit && (
          <li>
            <Link to={`/projects/${projet.id}/messages/${message.id}/edit`} className={`${bouton} bg-white text-encre no-underline ring-1 ring-inset ring-prune/40`}>
              Modifier
            </Link>
          </li>
        )}
        <li>
          <button
            type="button"
            aria-disabled={occupe || undefined}
            onClick={() => {
              if (occupe) return;
              const voulu = !message.epingle;
              epingler.mutate(voulu, {
                onSuccess: () => reussi(voulu ? "Message épinglé en tête du tableau." : "Message désépinglé."),
                onError: (e) => echec(e, "L'épinglage n'a pas pu être enregistré."),
              });
            }}
            className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
          >
            {message.epingle ? "Désépingler" : "Épingler"}
          </button>
        </li>
        <li>
          <button
            type="button"
            aria-disabled={occupe || undefined}
            onClick={() => {
              if (occupe) return;
              archiver.mutate(
                { hubId: projet.hub_id, archiver: !archive },
                {
                  onSuccess: () => reussi(archive ? "Message restauré." : "Message archivé."),
                  onError: (e) => echec(e, archive ? "Le message n'a pas pu être restauré." : "Le message n'a pas pu être archivé."),
                },
              );
            }}
            className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
          >
            {archive ? "Restaurer" : "Archiver"}
          </button>
        </li>
        <li>
          <button
            ref={declencheurDeplacer}
            type="button"
            aria-expanded={deplacer}
            onClick={() => setDeplacer(true)}
            className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40`}
          >
            Déplacer vers Discussions
          </button>
        </li>
        <li>
          <button
            ref={declencheur}
            type="button"
            aria-expanded={confirmer}
            onClick={() => setConfirmer(true)}
            className={`${bouton} bg-white text-alerte ring-2 ring-inset ring-alerte`}
          >
            Mettre à la corbeille
          </button>
        </li>
      </ul>
      {deplacer && (
        <ConfirmationEnLigne
          texte="Déplacer ce message vers la section Discussions du collectif ? Il y sera visible par tous les membres actifs, avec ses commentaires. L'ancien lien y mènera."
          libelle="Déplacer vers Discussions"
          nommeeParLaQuestion
          envoi={ranger.isPending}
          onConfirmer={() =>
            ranger.mutate(
              { recordingIds: [message.id], hubId: projet.hub_id },
              {
                onSuccess: () => navigate(`/messages/${message.id}`, { state: { annonce: "Message déplacé vers la section Discussions." } }),
                onError: (e) => {
                  setDeplacer(false);
                  echec(e, "Le message n'a pas pu être déplacé.");
                  window.setTimeout(() => declencheurDeplacer.current?.focus());
                },
              },
            )
          }
          onAnnuler={() => {
            setDeplacer(false);
            window.setTimeout(() => declencheurDeplacer.current?.focus());
          }}
        />
      )}
      {confirmer && (
        <ConfirmationEnLigne
          texte="Mettre ce message à la corbeille ?"
          libelle="Mettre à la corbeille"
          nommeeParLaQuestion
          danger
          envoi={corbeille.isPending}
          onConfirmer={() =>
            corbeille.mutate(projet.hub_id, {
              onSuccess: () => navigate(retour, { state: { annonce: "Message mis à la corbeille." } }),
              onError: (e) => {
                setConfirmer(false);
                echec(e, "Le message n'a pas pu être mis à la corbeille.");
                window.setTimeout(() => declencheur.current?.focus());
              },
            })
          }
          onAnnuler={() => {
            setConfirmer(false);
            window.setTimeout(() => declencheur.current?.focus());
          }}
        />
      )}
      {erreur && (
        <p key={nErreur} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

