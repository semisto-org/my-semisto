import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import {
  useEcrire,
  useFilDeDiscussion,
  useGeste,
  useGesteGarde,
  useLireFil,
  useMentionnables,
  signalerEcriture,
  useSuivreFil,
  type Geste,
  type Lieu,
  type Message,
} from "../../api/messagerie";
import { ecrireBrouillon, lireBrouillon } from "./brouillon";
import { EditeurRiche, type EditeurHandle } from "./EditeurRiche";
import { annonceDesNouveaux, centrer, correspond, lienMessagerie } from "./Fil";
import { LigneDuFil, type Actions } from "./LigneDuFil";
import { BoutonEnvoyer, FournisseurVisionneuse, OutilsComposer, PiecesDuComposer, useDepot, useNoteVocale, usePiecesAEnvoyer, pasPret } from "./Pieces";
import { texteDe } from "./riche";
import { Icon } from "../../ui/Icon";
import { useStayAtBottom } from "./useStayAtBottom";

// Le panneau d'un fil de discussion, d'après `messagerie/_panneau_fil` de la v1 :
// la racine en tête, ses réponses dans l'ordre, le composer au pied (sans barre
// de mise en forme, case « Envoyer aussi dans … » cochée par défaut). À droite
// de la conversation sur un grand écran, à sa place sur un petit, avec un lien
// de retour. « Ne plus suivre » / « Suivre le fil » pour soi seulement, et le
// bandeau qui le dit tant que le fil n'est pas suivi.

// La clé du brouillon de fil de la v1 : `messaging_draft_key("thread-#{champ}", racine)`.
export const cleBrouillonFil = (userId: number, lieu: Lieu, racine: number) =>
  `my-semisto:messaging-draft:${userId}:thread-${lieu === "canal" ? "campfire_line" : "ping_message"}:${racine}`;

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;

// `cible` : une réponse à montrer en arrivant (« Voir le message » d'un gardé).
type Props = { hubId: number | null; userId: number; lieu: Lieu; id: number; racine: number; cible?: number | null };

export function PanneauFil({ hubId, userId, lieu, id, racine, cible = null }: Props) {
  const fil = useFilDeDiscussion(hubId, lieu, id, racine);
  const donnees = fil.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const zone = useRef<HTMLDivElement>(null);
  const champ = useRef<EditeurHandle>(null);
  const [annonce, setAnnonce] = useState("");
  const dire = (phrase: string) => setAnnonce((a) => (a === phrase ? `${phrase} ` : phrase));

  // Les fichiers et la note vocale de la réponse à venir, comme au canal.
  const pj = usePiecesAEnvoyer(hubId, dire);
  const note = useNoteVocale(hubId, dire);
  const depot = useDepot(pj.ajouter, Boolean(donnees && !donnees.conversation.lecture_seule));
  // Un fichier en cours, en échec, ou un enregistrement ouvert : rien ne part.
  const bloque = pasPret(pj, note);
  const attente = bloque !== null;

  // Le focus va au titre du panneau dès qu'il a de quoi s'afficher ; au
  // composer si l'on vient de « Répondre dans le fil » ; à la réponse visée
  // par « Voir le message », ramenée au milieu de la zone qui défile.
  const { state } = useLocation();
  const versComposer = Boolean((state as { composer?: boolean } | null)?.composer);
  const pret = Boolean(donnees) || fil.isError;
  useEffect(() => {
    if (!pret) return;
    const z = zone.current;
    const vise = cible && z ? z.querySelector<HTMLElement>(`[data-message-fil="${cible}"]`) : null;
    if (z && vise) {
      centrer(z, vise);
      vise.focus({ preventScroll: true });
    } else if (versComposer && champ.current) champ.current.focus();
    else titre.current?.focus({ preventScroll: true });
  }, [pret]); // eslint-disable-line react-hooks/exhaustive-deps

  // Une réponse d'autrui arrivée à la relecture se dit, comme dans la
  // conversation. Celles du premier chargement se taisent.
  const vues = useRef<Set<number> | null>(null);
  const [annonceNouvelles, setAnnonceNouvelles] = useState("");
  useEffect(() => {
    if (!donnees) return;
    const ids = donnees.reponses.map((m) => m.id);
    if (!vues.current) {
      vues.current = new Set(ids);
      return;
    }
    const nouvelles = donnees.reponses.filter((m) => !vues.current!.has(m.id) && !m.mien);
    for (const i of ids) vues.current.add(i);
    if (nouvelles.length === 0 || document.visibilityState === "hidden") return;
    setAnnonceNouvelles("");
    const phrase = annonceDesNouveaux(nouvelles);
    const t = window.setTimeout(() => setAnnonceNouvelles(phrase), 50);
    return () => window.clearTimeout(t);
  }, [donnees]);

  // Échap, quand ni menu, ni liste de mentions, ni modification ne l'a pris, ferme le fil.
  const naviguer = useNavigate();

  // Lu : à l'ouverture, puis à chaque nouvelle réponse, onglet visible.
  const lire = useLireFil(hubId);
  const nbReponses = donnees?.reponses.length ?? -1;
  const lu = useRef(-1);
  const lireSiVisible = useCallback(() => {
    if (nbReponses < 0 || lu.current === nbReponses || document.visibilityState === "hidden") return;
    lu.current = nbReponses;
    lire.mutate({ lieu, id, racine });
  }, [nbReponses, lieu, id, racine, lire]);
  useEffect(() => {
    lireSiVisible();
    document.addEventListener("visibilitychange", lireSiVisible);
    return () => document.removeEventListener("visibilitychange", lireSiVisible);
  }, [lireSiVisible]);

  // À l'ouverture, la racine en tête (comme en v1) ; ensuite, une réponse qui
  // arrive fait descendre si l'on était déjà en bas, ou si on vient d'envoyer.
  const auBas = useRef(false);
  const premiereFois = useRef(true);
  useEffect(() => {
    const z = zone.current;
    if (!z || nbReponses < 0) return;
    if (!premiereFois.current && auBas.current) z.scrollTop = z.scrollHeight;
    premiereFois.current = false;
    // Tout tient sans défiler : la prochaine réponse se montrera.
    auBas.current = z.scrollHeight - z.scrollTop - z.clientHeight < 48;
  }, [nbReponses]);
  useStayAtBottom(zone, auBas, nbReponses >= 0);

  // Le brouillon de fil de la v1.
  const cle = cleBrouillonFil(userId, lieu, racine);
  const [initial] = useState(() => lireBrouillon(cle));
  const [html, setHtml] = useState(initial);
  const htmlCourant = useRef(html);
  const changer = (valeur: string) => {
    if (valeur !== htmlCourant.current && texteDe(valeur)) signalerEcriture(hubId, lieu, id);
    htmlCourant.current = valeur;
    setHtml(valeur);
    ecrireBrouillon(cle, valeur);
  };
  const [aussi, setAussi] = useState(true);
  const [veutMentions, setVeutMentions] = useState(false);
  const mentionnables = useMentionnables(hubId, lieu, id, veutMentions);
  const chargerMentions = useCallback(() => setVeutMentions(true), []);
  const [echec, setEchec] = useState<string | null>(null);
  // Le motif du blocage, une fois Envoyer pressé, tant qu'il dure.
  const [blocageDit, setBlocageDit] = useState(false);
  useEffect(() => {
    if (!bloque) setBlocageDit(false);
  }, [bloque]);
  const alerte = echec ?? (blocageDit ? bloque : null);
  const ecrire = useEcrire(hubId);
  const tactile = correspond("(pointer: coarse)");

  const envoyer = (e?: FormEvent) => {
    e?.preventDefault();
    const envoye = champ.current?.html() ?? html;
    if (ecrire.isPending) return;
    if (bloque) {
      setEchec(null);
      return setBlocageDit(true);
    }
    const fichiers = pj.signedIds;
    const voix = note.signedId;
    if (!texteDe(envoye) && fichiers.length === 0 && !voix) return;
    setEchec(null);
    auBas.current = true;
    ecrire.mutate(
      { lieu, id, html: texteDe(envoye) ? envoye : "", fil: { racine, aussiDansLeCanal: aussi }, fichiers, note: voix },
      {
        onSuccess: () => {
          pj.vider();
          note.vider();
          if (htmlCourant.current === envoye) {
            champ.current?.vider();
            changer("");
          }
          dire(aussi ? "Réponse envoyée dans le fil et dans la conversation." : "Réponse envoyée dans le fil.");
          champ.current?.focus();
        },
        onError: (erreur) =>
          setEchec(
            erreur instanceof ApiError && erreur.code === "read_only_project"
              ? "Ce canal est en lecture seule : ta réponse n'est pas partie."
              : "Ta réponse n'est pas partie. Réessaie.",
          ),
      },
    );
  };

  // Suivre / ne plus suivre.
  const suivre = useSuivreFil(hubId);
  const basculerSuivi = () => {
    if (!donnees || suivre.isPending) return;
    const versSuivi = !donnees.suivi;
    suivre.mutate(
      { lieu, id, racine, suivre: versSuivi },
      {
        onSuccess: () => dire(versSuivi ? "Tu suis de nouveau ce fil." : "Tu ne suis plus ce fil."),
        onError: () => dire("Ça n'a pas marché. Réessaie."),
      },
    );
  };

  // Les gestes sur la racine et les réponses : ceux du fil de la conversation
  // (la clé du panneau se range sous la sienne, tout se relit d'un coup).
  const geste = useGeste(hubId);
  const [focusApres, setFocusApres] = useState<{ id: number | null; menu: boolean } | null>(null);
  useEffect(() => {
    const z = zone.current;
    if (!focusApres || !z || fil.isFetching) return;
    const li = focusApres.id ? z.querySelector<HTMLElement>(`[data-message-fil="${focusApres.id}"]`) : null;
    const cible = li && focusApres.menu ? li.querySelector<HTMLElement>("[data-menu-message]") : li;
    (cible ?? titre.current)?.focus({ preventScroll: true });
    setFocusApres(null);
  }, [focusApres, fil.isFetching, donnees]);

  const lancer = (m: Message, g: Geste, reussite: string, apres: { id: number | null; menu: boolean }) =>
    new Promise<boolean>((fini) => {
      if (geste.isPending) return fini(false);
      geste.mutate(
        { cible: { lieu, conversation: id, message: m.id }, geste: g },
        {
          onSuccess: () => {
            dire(reussite);
            setFocusApres(apres);
            fini(true);
          },
          onError: (erreur) => {
            dire(
              erreur instanceof ApiError && erreur.code === "read_only_project"
                ? "Ce canal est en lecture seule : rien n'a changé."
                : "Ça n'a pas marché. Réessaie.",
            );
            fini(false);
          },
        },
      );
    });

  const gesteGarde = useGesteGarde(hubId);
  const garder = (m: Message) =>
    gesteGarde.mutate(m.garde_id !== null ? { quoi: "retirer", garde: m.garde_id } : { quoi: "garder", lieu, message: m.id }, {
      onSuccess: () => {
        dire(m.garde_id !== null ? "Message retiré des gardés de côté." : "Message gardé de côté.");
        setFocusApres({ id: m.id, menu: true });
      },
      onError: () => dire("Ça n'a pas marché. Réessaie."),
    });

  const tous = donnees ? [donnees.racine, ...donnees.reponses] : [];
  const actionsPour = (m: Message, i: number): Actions => ({
    garder: () => garder(m),
    reagir: (emoji) => {
      // Le même emoji déjà posé par moi se retire, comme un clic sur sa pastille chez Slack.
      const mienne = m.boosts.find((b) => b.mien && b.contenu === emoji);
      void lancer(
        m,
        mienne ? { quoi: "retirer_reaction", reaction: mienne.id } : { quoi: "reagir", emoji },
        mienne ? `Réaction ${emoji} retirée.` : `Réaction ${emoji} ajoutée.`,
        { id: m.id, menu: true },
      );
    },
    masquer: () => {
      if (!window.confirm("L'aperçu disparaîtra pour tout le monde. Le lien reste dans le message.")) return;
      void lancer(m, { quoi: "masquer" }, "Aperçu retiré.", { id: m.id, menu: true });
    },
    modifier: (html) => lancer(m, { quoi: "modifier", html }, "Message modifié.", { id: m.id, menu: true }),
    supprimer: () => {
      const question = m.mien
        ? "Supprimer ce message pour tout le monde ?"
        : `Supprimer définitivement le message de ${m.auteur?.name ?? "quelqu'un"} ? Il disparaîtra pour tout le monde, sans corbeille ni rattrapage.`;
      if (!window.confirm(question)) return;
      const voisin = tous[i + 1] ?? tous[i - 1] ?? null;
      void lancer(m, { quoi: "supprimer" }, "Message supprimé.", { id: i === 0 ? null : (voisin?.id ?? null), menu: false });
    },
    allerA: (cite) => {
      const z = zone.current;
      const li = z?.querySelector<HTMLElement>(`[data-message-fil="${cite}"]`);
      if (z && li) {
        centrer(z, li);
        li.focus({ preventScroll: true });
        return true;
      }
      dire("Le message cité n'est pas dans ce fil : retrouve-le dans la conversation.");
      return false;
    },
  });

  const fermer = lienMessagerie(lieu, id, hubId);
  const enTete = (nom: string | null) => (
    <div className="flex shrink-0 items-center gap-2 border-b border-encre/8 px-4 py-2 lg:min-h-[60px] lg:pl-5">
      <Link to={fermer} className={`inline-flex min-h-11 flex-none items-center gap-1 font-bold text-prune no-underline hover:underline lg:hidden ${focus}`}>
        <span aria-hidden="true">‹</span> Retour
      </Link>
      <div className="min-w-0 flex-1">
        <h2 id="panneau-fil-titre" ref={titre} tabIndex={-1} className="m-0 text-[17px] font-black leading-tight text-encre focus:outline-none">
          Fil
        </h2>
        {nom && (
          <p className="m-0 mt-0.5 truncate text-pastille text-texte-discret">
            {lieu === "canal" ? <span aria-hidden="true"># </span> : "Avec "}
            {nom}
          </p>
        )}
      </div>
      {donnees?.concerne && (
        <button
          type="button"
          onClick={basculerSuivi}
          aria-disabled={suivre.isPending}
          data-suivi={donnees.suivi}
          title={donnees.suivi ? "Ne plus être notifié·e des réponses de ce fil, sauf si l'on te mentionne" : "Être de nouveau notifié·e des réponses de ce fil"}
          className={`inline-flex min-h-11 flex-none items-center gap-1.5 rounded-icone px-2 text-pastille font-bold hover:bg-survol-liste aria-disabled:cursor-wait lg:min-h-[29px] ${focus} ${donnees.suivi ? "text-texte-discret" : "text-prune"}`}
        >
          <Icon name={donnees.suivi ? "sourdine" : "cloche"} size={14} />
          {donnees.suivi ? "Ne plus suivre" : "Suivre le fil"}
        </button>
      )}
      <Link
        to={fermer}
        aria-label="Fermer le fil"
        title="Fermer le fil"
        className={`hidden h-[29px] w-[29px] flex-none items-center justify-center rounded-icone border border-encre/20 bg-white text-prune no-underline hover:bg-canevas lg:inline-flex ${focus}`}
      >
        <Icon name="fermer" size={14} />
      </Link>
    </div>
  );

  const cadre = "flex h-full min-h-0 min-w-0 flex-col bg-white";

  if (fil.isPending) {
    return (
      <aside aria-labelledby="panneau-fil-titre" className={cadre}>
        {enTete(null)}
        <p role="status" className="m-0 p-4 text-texte-discret">
          Chargement du fil…
        </p>
      </aside>
    );
  }

  if (fil.isError && !donnees) {
    const introuvable = fil.error instanceof ApiError && fil.error.status === 404;
    return (
      <aside aria-labelledby="panneau-fil-titre" className={cadre}>
        {enTete(null)}
        <div role="alert" className="flex flex-wrap items-center gap-3 p-4">
          <p className="m-0">{introuvable ? "Ce fil n'existe plus, ou tu n'y as pas accès." : "Impossible de charger ce fil."}</p>
          {!introuvable && (
            <button type="button" onClick={() => void fil.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          )}
        </div>
      </aside>
    );
  }

  const d = donnees!;
  const c = d.conversation;
  const ligne = (m: Message, i: number) => (
    <LigneDuFil
      m={m}
      ecriture={!c.lecture_seule}
      occupe={geste.isPending}
      actions={actionsPour(m, i)}
      mentionnables={mentionnables.data}
      chargerMentionnables={chargerMentions}
      dansLeFil
    />
  );

  return (
    <aside
      aria-labelledby="panneau-fil-titre"
      {...depot.props}
      className={`relative ${cadre}`}
      data-panneau-fil={racine}
      onKeyDown={(e) => {
        if (e.key !== "Escape" || e.defaultPrevented) return;
        e.preventDefault();
        naviguer(fermer);
      }}
    >
      <FournisseurVisionneuse fichiers={tous.flatMap((m) => m.fichiers)}>
      {depot.voile}
      {enTete(c.nom)}
      {!d.suivi && (
        <p className="m-0 border-b border-encre/10 bg-fond-vide px-4 py-2 text-sm text-encre-douce">
          Tu ne suis plus ce fil. Ses réponses ne te notifient plus, sauf si l'on te mentionne. Y répondre te le fait suivre à nouveau.
        </p>
      )}
      <div
        ref={zone}
        tabIndex={0}
        role="region"
        aria-label={`Fil de ${d.racine.mien ? "ton message" : `${d.racine.auteur?.name ?? "quelqu'un"}`}`}
        onScroll={() => {
          const z = zone.current;
          if (z) auBas.current = z.scrollHeight - z.scrollTop - z.clientHeight < 48;
        }}
        className={`relative min-h-0 flex-1 overflow-y-auto px-2 py-3 [overflow-anchor:none] ${focus}`}
      >
        <div data-message-fil={d.racine.id} tabIndex={-1} className={focus}>
          {ligne(d.racine, 0)}
        </div>
        {d.reponses.length > 0 && (
          <p aria-hidden="true" className="m-0 my-2 flex items-center gap-3 px-3 text-pastille font-bold text-texte-discret">
            {d.reponses.length} réponse{d.reponses.length > 1 ? "s" : ""}
            <span className="h-px flex-1 bg-encre/8" />
          </p>
        )}
        {d.reponses.length === 0 ? (
          <p className="m-0 py-4 text-center text-sm text-texte-discret">Aucune réponse pour l'instant.</p>
        ) : (
          <ol aria-label="Réponses" className="m-0 list-none p-0 pt-1">
            {d.reponses.map((m, i) => (
              <li key={m.id} data-message-fil={m.id} tabIndex={-1} className={focus}>
                {ligne(m, i + 1)}
              </li>
            ))}
          </ol>
        )}
      </div>

      <p role="status" className="sr-only">
        {annonce}
      </p>
      <p role="status" className="sr-only" data-testid="annonce-fil-nouvelles">
        {annonceNouvelles}
      </p>

      {c.lecture_seule ? (
        <p className="m-0 border-t border-encre/10 bg-tuile-ble px-4 py-3 text-encre">
          {c.archive ? "Ce projet est archivé, son canal est en lecture seule." : "Tu n'es pas membre de ce projet : son canal est en lecture seule."}
        </p>
      ) : (
        <form onSubmit={envoyer} className="flex flex-col gap-1 px-4 pb-3 pt-1">
          {alerte && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {alerte}
            </p>
          )}
          <PiecesDuComposer pj={pj} note={note} />
          <EditeurRiche
            emojis
            ref={champ}
            conversation
            onFichiers={pj.ajouter}
            id={`fil-${racine}`}
            label="Répondre dans le fil"
            placeholder="Répondre…"
            initial={initial}
            onChange={changer}
            onEntree={() => envoyer()}
            describedBy={`aide-fil-${racine}`}
            mentionnables={mentionnables.data}
            chargerMentionnables={chargerMentions}
            sansBarre
            pied={() => (
              <>
                <OutilsComposer pj={pj} note={note} editeur={champ} />
                <BoutonEnvoyer
                  inactif={ecrire.isPending || attente || (!texteDe(html) && pj.signedIds.length === 0 && !note.signedId)}
                  envoi={ecrire.isPending}
                  aide={tactile ? undefined : "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste."}
                />
              </>
            )}
          />
          <label className="flex min-h-11 items-center gap-2 text-pastille text-encre-douce lg:min-h-8">
            <input
              type="checkbox"
              checked={aussi}
              onChange={(e) => setAussi(e.target.checked)}
              className={`h-4 w-4 flex-none rounded border-filet-champ accent-prune ${focus}`}
            />
            <span className="min-w-0 [overflow-wrap:anywhere]">{c.lieu === "canal" ? `Envoyer aussi dans # ${c.nom}` : "Envoyer aussi dans la conversation"}</span>
          </label>
          <p id={`aide-fil-${racine}`} className="sr-only">
            {tactile ? "Le bouton Envoyer envoie ta réponse ; Entrée passe à la ligne." : "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste."}
          </p>
        </form>
      )}
      </FournisseurVisionneuse>
    </aside>
  );
}
