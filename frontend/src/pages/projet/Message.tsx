import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useCommenter,
  useMarquerLu,
  useMessageDuProjet,
  useSuivre,
  type CommentaireDuMessage,
  type MessageDuProjet,
} from "../../api/projectMessage";
import { FUSEAU } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";

// La page d'un message, d'après la v1 (messages/show) : la catégorie, le titre,
// l'auteur et la date, le corps riche (pièces jointes comprises), les boosts,
// les abonnés et le fil de commentaires. Ici on lit, on commente et on suit ;
// modifier, épingler, archiver, déplacer, booster et la note vocale restent
// dans l'ancienne version.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";

// Le HTML rendu par ActionText, à la typographie de l'app.
const corpsRiche =
  "min-w-0 text-[15px] leading-relaxed text-loam-800 [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-brand-700 [&_a]:underline [&_blockquote]:border-l-4 [&_blockquote]:border-loam-200 [&_blockquote]:pl-3 [&_h1]:text-lg [&_h1]:font-bold [&_h2]:font-bold [&_h3]:font-bold [&_img]:h-auto [&_img]:max-w-full [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:rounded-lg [&_pre]:bg-loam-50 [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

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

const refus = (e: unknown, defaut: string) =>
  e instanceof ApiError && e.code === "read_only_project"
    ? "Tu lis ce projet sans pouvoir y écrire."
    : e instanceof ApiError && e.status === 422
      ? "Les commentaires sont clos."
      : defaut;

export function Message() {
  const { id, messageId } = useParams();
  const projetId = Number(id);
  const msgId = Number(messageId);
  const valide = [projetId, msgId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useMessageDuProjet(projetId, msgId);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [annonce, setAnnonce] = useState("");

  // Ouvrir le message le marque lu, une fois par message affiché.
  const marquerLu = useMarquerLu(projetId);
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === donnees.message.id) return;
    marque.current = donnees.message.id;
    marquerLu.mutate({ id: donnees.message.id, hubId: donnees.projet.hub_id });
  }, [donnees, marquerLu]);

  const introuvable = !valide || (requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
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
            <Link to={valide ? `/projets/${projetId}/messages` : "/projets"} className="font-bold text-brand-700 underline">
              {valide ? "Voir les messages du projet" : "Voir les projets"}
            </Link>
          </p>
        </>
      ) : requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement du message…
        </p>
      ) : requete.isError || !donnees ? (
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
        <Page donnees={donnees} titre={titre} annoncer={setAnnonce} />
      )}
    </div>
  );
}

function Page({ donnees, titre, annoncer }: { donnees: MessageDuProjet; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: (t: string) => void }) {
  const { message, projet } = donnees;
  const auteur = message.auteur?.name ?? "Quelqu'un";
  const ecrire = projet.writable;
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
        {message.note_vocale && (
          <p className="m-0 mt-3 text-sm text-loam-700">
            Ce message porte une note vocale : écoute-la dans l'ancienne version.
          </p>
        )}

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

      <p className="m-0 flex justify-end">
        <a href={ouvrirRecording(message.id)} className="inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600">
          Ouvrir dans l'ancienne version
        </a>
      </p>

      <Commentaires donnees={donnees} ecrire={ecrire} annoncer={annoncer} />
    </>
  );
}

function Abonnes({ donnees, annoncer }: { donnees: MessageDuProjet; annoncer: (t: string) => void }) {
  const suivre = useSuivre(donnees.projet.id, donnees.message.id);
  const [erreur, setErreur] = useState<string | null>(null);
  const basculer = () => {
    if (suivre.isPending) return;
    setErreur(null);
    const voulu = !donnees.abonne;
    suivre.mutate(
      { hubId: donnees.projet.hub_id, suivre: voulu },
      {
        onSuccess: () => annoncer(voulu ? "Tu suis ce message." : "Tu ne suis plus ce message."),
        onError: (e) => setErreur(refus(e, "Le changement n'a pas pu être enregistré.")),
      },
    );
  };
  return (
    <div className="mt-5 flex flex-col gap-2 border-t border-loam-900/10 pt-4">
      <div className="flex flex-wrap items-center gap-3">
        {donnees.projet.writable && (
          <button
            type="button"
            aria-pressed={donnees.abonne}
            aria-disabled={suivre.isPending || undefined}
            onClick={basculer}
            className={`${bouton} ${donnees.abonne ? "bg-brand-600 text-white" : "bg-white text-brand-800 ring-1 ring-inset ring-brand-300"} aria-disabled:opacity-60`}
          >
            {donnees.abonne ? "Suivi" : "Suivre"}
          </button>
        )}
        <p className="m-0 text-sm text-loam-700">{prevenus(donnees.abonnes.length)}</p>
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
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}

function Commentaires({ donnees, ecrire, annoncer }: { donnees: MessageDuProjet; ecrire: boolean; annoncer: (t: string) => void }) {
  const commenter = useCommenter(donnees.projet.id, donnees.message.id);
  const [texte, setTexte] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [focusDernier, setFocusDernier] = useState(false);
  const liste = useRef<HTMLOListElement>(null);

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
        onError: (err) => setErreur(refus(err, "Le commentaire n'a pas pu être publié. Ton texte est gardé.")),
      },
    );
  };

  return (
    <section aria-labelledby="t-commentaires" className="flex flex-col gap-3">
      <h2 id="t-commentaires" className="m-0 text-lg font-bold text-loam-900">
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
        <p className="m-0 rounded-lg border border-loam-200 bg-loam-50 px-3 py-2 text-sm text-loam-700">Les commentaires sont clos.</p>
      ) : (
        <form onSubmit={envoyer} className="flex flex-col gap-2" noValidate>
          <label htmlFor="nouveau-commentaire" className="text-sm font-bold text-loam-800">
            Ajouter un commentaire
          </label>
          <textarea
            id="nouveau-commentaire"
            value={texte}
            onChange={(e) => setTexte(e.target.value)}
            rows={4}
            aria-describedby="aide-commentaire"
            aria-invalid={erreur ? true : undefined}
            className="w-full rounded-lg border border-loam-300 bg-white p-3 text-[15px] focus-visible:outline-2 focus-visible:outline-brand-600"
          />
          <p id="aide-commentaire" className="m-0 text-xs text-loam-600">
            Une ligne vide sépare les paragraphes ; les adresses web deviennent des liens.
          </p>
          {erreur && (
            <p role="alert" className="m-0 text-sm font-bold text-red-700">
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
      </div>
    </li>
  );
}
