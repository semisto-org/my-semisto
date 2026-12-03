import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useArchiver,
  useCommenter,
  useEpingler,
  useMarquerLu,
  useMessageDuProjet,
  useMettreALaCorbeille,
  useSuivre,
  type CommentaireDuMessage,
  type MessageDuProjet,
} from "../../api/projectMessage";
import { FUSEAU } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { useAnnonceDArrivee } from "./annonceDArrivee";

// La page d'un message, d'après la v1 (messages/show) : la catégorie, le titre,
// l'auteur et la date, le corps riche (pièces jointes comprises), les boosts,
// les abonnés et le fil de commentaires. Ici on lit, on commente, on suit, et,
// dans un projet où l'on écrit, on modifie (auteur ou admin du hub), épingle,
// archive ou met à la corbeille, comme le menu ••• de la v1. Déplacer, copier,
// booster, clore les commentaires et les notes vocales restent dans l'ancienne
// version.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const lienDiscret =
  "inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600";

// Le HTML rendu par ActionText, à la typographie de l'app. Ses titres arrivent
// déjà abaissés sous ceux de la page (h2 dans le corps, h3 dans un commentaire).
const corpsRiche =
  "min-w-0 text-[15px] leading-relaxed text-loam-800 [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-brand-700 [&_a]:underline [&_blockquote]:border-l-4 [&_blockquote]:border-loam-200 [&_blockquote]:pl-3 [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_img]:h-auto [&_img]:max-w-full [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:rounded-lg [&_pre]:bg-loam-50 [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

// « 19 juil. 2026 à 14:05 », à Bruxelles comme le reste de l'app.
const dateEtHeure = (iso: string) => {
  const d = new Date(iso);
  const jour = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(d);
  const heure = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(d);
  return `${jour} à ${heure}`;
};

const prevenus = (n: number) =>
  n === 0
    ? "Personne ne sera prévenu quand quelqu'un commentera."
    : `${n} personne${n > 1 ? "s seront prévenues" : " sera prévenue"} quand quelqu'un commentera.`;

// Un refus du serveur (projet passé en lecture seule, fil clos entre-temps) :
// la page rechargée ne propose plus le geste.
const estUnRefus = (e: unknown) => e instanceof ApiError && (e.code === "read_only_project" || e.status === 422);

const refus = (e: unknown, defaut: string) =>
  e instanceof ApiError && e.code === "read_only_project"
    ? "Tu lis ce projet sans pouvoir y écrire."
    : e instanceof ApiError && e.status === 422
      ? "Les commentaires sont clos."
      : defaut;

type Annoncer = (t: string) => void;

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

  // Des données déjà là restent affichées si un rechargement échoue.
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  const retour = donnees && !donnees.tableau.premier ? `/projets/${projetId}/messages?tableau=${donnees.tableau.id}` : `/projets/${projetId}/messages`;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={retour} className="inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600">
          <span aria-hidden="true">←</span>
          {donnees ? donnees.tableau.title : "Messages"}
        </Link>
        {donnees && <span className="min-w-0 text-loam-600 [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Message introuvable
          </h1>
          <p className="m-0 text-loam-700">
            Ce message est introuvable, ou tu n'y as pas accès.{" "}
            <Link
              to={valide ? `/projets/${projetId}/messages` : "/projets"}
              className="font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              {valide ? "Voir les messages du projet" : "Voir les projets"}
            </Link>
          </p>
          {valide && (
            <p className="m-0">
              <a href={ouvrirRecording(msgId)} className={lienDiscret}>
                Ouvrir dans l'ancienne version
              </a>
            </p>
          )}
        </>
      ) : donnees ? (
        <Page donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Message
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le message.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-loam-500">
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
  return (
    <>
      <article className="rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
        <div className="flex flex-wrap items-center gap-2">
          {message.category && (
            <span className="rounded-full bg-brand-50 px-2 py-0.5 text-xs font-bold text-brand-700 [overflow-wrap:anywhere]">{message.category.label}</span>
          )}
          {message.epingle && <span className="rounded-full bg-humus-50 px-2 py-0.5 text-xs font-bold text-humus-700">Épinglé</span>}
          {message.status === "archived" && <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Archivé</span>}
        </div>
        <h1 ref={titre} tabIndex={-1} className="m-0 mt-2 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-loam-900 [overflow-wrap:anywhere] focus:outline-none">
          {message.title}
        </h1>
        <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-loam-600">
          <span aria-hidden="true">
            <Avatar name={auteur} size={28} />
          </span>
          <span className="[overflow-wrap:anywhere]">
            <span className="font-bold text-loam-800">{auteur}</span> · <time dateTime={message.created_at}>{dateEtHeure(message.created_at)}</time>
          </span>
        </p>

        {message.body_html ? (
          <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: message.body_html }} />
        ) : (
          <p className="m-0 mt-4 italic text-loam-500">Ce message n'a pas de texte.</p>
        )}
        {message.note_vocale && <p className="m-0 mt-3 text-sm text-loam-700">Ce message porte une note vocale : écoute-la dans l'ancienne version.</p>}

        {donnees.boosts.length > 0 && (
          <ul aria-label="Boosts" className="m-0 mt-5 flex list-none flex-wrap gap-2 p-0">
            {donnees.boosts.map((b) => (
              <li key={b.id} className="inline-flex items-center gap-1 rounded-full bg-loam-50 px-2.5 py-1 text-sm ring-1 ring-inset ring-loam-200">
                <span>{b.content}</span>
                <span className="text-xs text-loam-700 [overflow-wrap:anywhere]">{b.auteur?.name ?? "Quelqu'un"}</span>
              </li>
            ))}
          </ul>
        )}

        <Abonnes donnees={donnees} annoncer={annoncer} />
      </article>

      {donnees.projet.writable && <Gestes donnees={donnees} titre={titre} annoncer={annoncer} />}

      <p className="m-0 flex justify-end">
        <a href={ouvrirRecording(message.id)} className={lienDiscret}>
          Ouvrir dans l'ancienne version
        </a>
      </p>

      <Commentaires donnees={donnees} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </>
  );
}

function Abonnes({ donnees, annoncer }: { donnees: MessageDuProjet; annoncer: Annoncer }) {
  const suivre = useSuivre(donnees.projet.id, donnees.message.id);
  const [erreur, setErreur] = useState<string | null>(null);
  const phrase = useRef<HTMLParagraphElement>(null);
  const basculer = () => {
    if (suivre.isPending) return;
    setErreur(null);
    const voulu = !donnees.abonne;
    suivre.mutate(
      { hubId: donnees.projet.hub_id, suivre: voulu },
      {
        onSuccess: () => annoncer(voulu ? "Tu suis ce message." : "Tu ne suis plus ce message."),
        onError: (e) => {
          const texte = refus(e, "Le changement n'a pas pu être enregistré.");
          setErreur(texte);
          if (!estUnRefus(e)) return; // l'alerte suffit, une seule annonce
          annoncer(texte);
          // La page rechargée n'a plus le bouton : le focus va à la phrase voisine.
          window.setTimeout(() => {
            if (!document.querySelector("[data-suivre]")) phrase.current?.focus();
          });
        },
      },
    );
  };
  return (
    <div className="mt-5 flex flex-col gap-2 border-t border-loam-900/10 pt-4">
      <div className="flex flex-wrap items-center gap-3">
        {donnees.projet.writable && (
          <button
            type="button"
            data-suivre
            aria-pressed={donnees.abonne}
            aria-disabled={suivre.isPending || undefined}
            onClick={basculer}
            className={`${bouton} gap-2 ${donnees.abonne ? "bg-brand-600 text-white" : "bg-white text-brand-800 ring-1 ring-inset ring-brand-300"} aria-disabled:opacity-60`}
          >
            {donnees.abonne && <span aria-hidden="true">✓</span>}
            Suivre ce message
          </button>
        )}
        <p ref={phrase} tabIndex={-1} className="m-0 text-sm text-loam-700 focus:outline-none">
          {prevenus(donnees.abonnes.length)}
        </p>
      </div>
      {donnees.abonnes.length > 0 && (
        <details className="text-sm">
          <summary className="inline-flex min-h-11 cursor-pointer items-center text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
            Voir les abonnés
          </summary>
          <ul className="m-0 flex list-none flex-wrap gap-x-4 gap-y-1 p-0">
            {donnees.abonnes.map((a, i) => (
              <li key={a.id ?? i} className="text-loam-700 [overflow-wrap:anywhere]">
                {a.name}
              </li>
            ))}
          </ul>
        </details>
      )}
      {erreur && donnees.projet.writable && (
        <p role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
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
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const declencheur = useRef<HTMLButtonElement>(null);
  const occupe = epingler.isPending || archiver.isPending || corbeille.isPending;
  const archive = message.status === "archived";
  const retour = tableau.premier ? `/projets/${projet.id}/messages` : `/projets/${projet.id}/messages?tableau=${tableau.id}`;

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
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur le message" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {donnees.edit && (
          <li>
            <Link to={`/projets/${projet.id}/messages/${message.id}/modifier`} className={`${bouton} bg-white text-brand-800 no-underline ring-1 ring-inset ring-brand-300`}>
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
            className={`${bouton} bg-white text-brand-800 ring-1 ring-inset ring-brand-300 aria-disabled:opacity-60`}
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
            className={`${bouton} bg-white text-brand-800 ring-1 ring-inset ring-brand-300 aria-disabled:opacity-60`}
          >
            {archive ? "Restaurer" : "Archiver"}
          </button>
        </li>
        <li>
          <button
            ref={declencheur}
            type="button"
            aria-expanded={confirmer}
            onClick={() => setConfirmer(true)}
            className={`${bouton} bg-white text-red-800 ring-1 ring-inset ring-red-200`}
          >
            Mettre à la corbeille
          </button>
        </li>
      </ul>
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
        <p key={nErreur} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}

type PropsCommentaires = { donnees: MessageDuProjet; annoncer: Annoncer; texte: string; setTexte: (t: string) => void };

function Commentaires({ donnees, annoncer, texte, setTexte }: PropsCommentaires) {
  const commenter = useCommenter(donnees.projet.id, donnees.message.id);
  const [erreur, setErreur] = useState<string | null>(null);
  const [focusDernier, setFocusDernier] = useState(false);
  const liste = useRef<HTMLOListElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const clos = useRef<HTMLParagraphElement>(null);
  const ecrire = donnees.projet.writable;

  // Le commentaire publié, une fois la page rechargée : le focus va sur lui.
  useEffect(() => {
    if (!focusDernier) return;
    liste.current?.querySelector<HTMLElement>("li:last-child")?.focus();
    setFocusDernier(false);
  }, [focusDernier, donnees.commentaires.length]);

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (commenter.isPending) return;
    if (!texte.trim()) {
      setErreur("Écris ton commentaire avant de le publier.");
      return;
    }
    setErreur(null);
    commenter.mutate(
      { hubId: donnees.projet.hub_id, texte },
      {
        onSuccess: () => {
          setTexte("");
          annoncer("Commentaire publié.");
          setFocusDernier(true);
        },
        onError: (err) => {
          const phrase = refus(err, "Le commentaire n'a pas pu être publié. Ton texte est gardé.");
          setErreur(phrase);
          if (!estUnRefus(err)) return; // l'alerte suffit, une seule annonce
          annoncer(phrase);
          // La page est déjà rechargée : si le formulaire a disparu, le focus
          // va à la phrase « clos » ou au titre du fil ; sinon il reste en place.
          window.setTimeout(() => {
            if (document.getElementById("nouveau-commentaire")) return;
            (clos.current ?? titre.current)?.focus();
          });
        },
      },
    );
  };

  return (
    <section aria-labelledby="t-commentaires" className="flex flex-col gap-3">
      <h2 ref={titre} id="t-commentaires" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Commentaires
      </h2>
      {donnees.commentaires.length === 0 ? (
        <p className="m-0 text-loam-600">Aucun commentaire.</p>
      ) : (
        <ol ref={liste} className="m-0 flex list-none flex-col gap-3 p-0">
          {donnees.commentaires.map((c) => (
            <Commentaire key={c.id} c={c} />
          ))}
        </ol>
      )}

      {!ecrire ? null : donnees.commentaires_clos ? (
        <p ref={clos} tabIndex={-1} className="m-0 rounded-lg border border-loam-200 bg-loam-50 px-3 py-2 text-sm text-loam-700 focus-visible:outline-2 focus-visible:outline-brand-600">
          Les commentaires sont clos.
        </p>
      ) : (
        <form onSubmit={envoyer} className="flex flex-col gap-2" noValidate>
          <label htmlFor="nouveau-commentaire" className="text-sm font-bold text-loam-800">
            Ajouter un commentaire
          </label>
          <textarea
            id="nouveau-commentaire"
            value={texte}
            onChange={(e) => setTexte(e.target.value)}
            readOnly={commenter.isPending}
            rows={4}
            aria-describedby={erreur ? "aide-commentaire erreur-commentaire" : "aide-commentaire"}
            aria-invalid={erreur ? true : undefined}
            className="w-full rounded-lg border border-loam-300 bg-white p-3 text-base focus-visible:outline-2 focus-visible:outline-brand-600 sm:text-[15px]"
          />
          <p id="aide-commentaire" className="m-0 text-xs text-loam-600">
            Une ligne vide sépare les paragraphes ; les adresses web deviennent des liens. Pour citer quelqu'un, écris @ suivi de son identifiant (le début
            de son e-mail, avant le @), ou cite-le depuis l'ancienne version.
          </p>
          {erreur && (
            <p id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-red-700">
              {erreur}
            </p>
          )}
          <div>
            <button type="submit" aria-disabled={commenter.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {commenter.isPending ? "Publication…" : "Commenter"}
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

function Commentaire({ c }: { c: CommentaireDuMessage }) {
  const auteur = c.auteur?.name ?? "Quelqu'un";
  return (
    <li tabIndex={-1} className="flex gap-3 rounded-xl border border-loam-200 bg-white p-4 focus-visible:outline-2 focus-visible:outline-brand-600">
      <span aria-hidden="true" className="flex-none">
        <Avatar name={auteur} size={32} />
      </span>
      <div className="min-w-0 flex-1">
        <p className="m-0 text-xs text-loam-600 [overflow-wrap:anywhere]">
          <span className="font-bold text-loam-800">{auteur}</span> · <time dateTime={c.created_at}>{dateEtHeure(c.created_at)}</time>
          {c.nature === "inbound" && <span className="ml-2 rounded bg-brand-100 px-1.5 py-0.5 font-bold text-brand-700">Réponse reçue par e-mail</span>}
          {c.nature === "reply" && <span className="ml-2 rounded bg-humus-100 px-1.5 py-0.5 font-bold text-humus-700">Envoyé par e-mail</span>}
        </p>
        {c.body_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: c.body_html }} />}
        {c.note_vocale && <p className="m-0 mt-2 text-sm text-loam-700">Ce commentaire porte une note vocale : écoute-la dans l'ancienne version.</p>}
      </div>
    </li>
  );
}
