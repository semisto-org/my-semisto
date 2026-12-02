import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type FormEvent, type KeyboardEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useAnciens, useEcrire, useFil, useMarquerLu, type Lieu, type Message } from "../../api/messagerie";
import { FUSEAU, dateLongue, heure, jourDe } from "../../lib/dates";
import { ouvrirProjet } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";

// Une conversation de la Messagerie : les derniers messages (relus toutes les
// 10 s), l'historique quand on remonte, le trait « Nouveaux messages » posé là
// où il était à l'ouverture, et le champ d'envoi. Ouvrir la conversation la
// marque lue, comme en v1 ; un message qui arrive pendant qu'on la lit aussi.
// Le brouillon se garde dans ce navigateur, par conversation (comme en v1).
// Fils, réactions, pièces jointes, édition : dans l'ancienne version.

export const lienMessagerie = (lieu: Lieu | null, id: number | null, hub: string | null) =>
  `/messagerie${lieu && id ? `/${lieu}/${id}` : ""}${hub ? `?hub=${hub}` : ""}`;

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";

const cleBrouillon = (hub: number | null, lieu: Lieu, id: number) => `messagerie:brouillon:${hub ?? "session"}:${lieu}:${id}`;

function lireBrouillon(cle: string): string {
  try {
    return window.localStorage.getItem(cle) ?? "";
  } catch {
    return "";
  }
}

function ecrireBrouillon(cle: string, texte: string) {
  try {
    if (texte) window.localStorage.setItem(cle, texte);
    else window.localStorage.removeItem(cle);
  } catch {
    // Navigation privée ou stockage plein : le brouillon ne survit pas, rien de plus.
  }
}

const parOrdre = (a: Message, b: Message) => a.created_at.localeCompare(b.created_at) || a.id - b.id;

export function Fil({ hubId, hub, lieu, id }: { hubId: number | null; hub: string | null; lieu: Lieu; id: number }) {
  const fil = useFil(hubId, lieu, id);
  const donnees = fil.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const defilement = useRef<HTMLDivElement>(null);
  const champ = useRef<HTMLTextAreaElement>(null);

  // Le trait « Nouveaux messages » et l'ancre de l'historique se lisent au
  // premier chargement : ensuite, la conversation est lue et le trait vaudrait nul.
  const [premier, setPremier] = useState<{ frontiere: number | null; ancre: number | null } | null>(null);
  useEffect(() => {
    if (donnees && premier === null) {
      setPremier({ frontiere: donnees.frontiere_id, ancre: donnees.plus_anciens ? (donnees.messages[0]?.id ?? null) : null });
    }
  }, [donnees, premier]);

  const anciens = useAnciens(hubId, lieu, id, premier?.ancre ?? null);
  const messages = useMemo(() => {
    const parId = new Map<number, Message>();
    for (const page of anciens.data?.pages ?? []) for (const m of page.messages) parId.set(m.id, m);
    for (const m of donnees?.messages ?? []) parId.set(m.id, m);
    return [...parId.values()].sort(parOrdre);
  }, [anciens.data, donnees]);
  const dernierePage = anciens.data?.pages[anciens.data.pages.length - 1];
  const resteDesAnciens = premier?.ancre != null && (dernierePage ? dernierePage.plus_anciens : true);

  // Marquer lu : à l'ouverture, puis chaque fois qu'un message nouveau arrive
  // pendant que l'onglet est visible.
  const marquer = useMarquerLu(hubId);
  const dernier = messages[messages.length - 1]?.id ?? 0;
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === dernier || document.visibilityState === "hidden") return;
    marque.current = dernier;
    marquer.mutate({ lieu, id });
  }, [donnees, dernier, lieu, id, marquer]);

  // Coller au bas : à l'ouverture, et quand un message arrive alors qu'on y était.
  const auBas = useRef(true);
  const hauteurAvant = useRef<number | null>(null);
  useLayoutEffect(() => {
    const zone = defilement.current;
    if (!zone) return;
    if (hauteurAvant.current !== null) {
      // L'historique s'ajoute en haut : on garde sous les yeux ce qu'on lisait.
      zone.scrollTop += zone.scrollHeight - hauteurAvant.current;
      hauteurAvant.current = null;
    } else if (auBas.current) {
      zone.scrollTop = zone.scrollHeight;
    }
  }, [messages]);

  const chargerAnciens = useCallback(() => {
    if (!resteDesAnciens || anciens.isFetching) return;
    hauteurAvant.current = defilement.current?.scrollHeight ?? null;
    void anciens.fetchNextPage();
  }, [resteDesAnciens, anciens]);

  const surDefilement = () => {
    const zone = defilement.current;
    if (!zone) return;
    auBas.current = zone.scrollHeight - zone.scrollTop - zone.clientHeight < 48;
    if (zone.scrollTop < 80) chargerAnciens();
  };

  // Le brouillon, gardé par conversation.
  const cle = cleBrouillon(hubId, lieu, id);
  const [texte, setTexte] = useState(() => lireBrouillon(cle));
  const [annonce, setAnnonce] = useState("");
  const [echec, setEchec] = useState<string | null>(null);
  const ecrire = useEcrire(hubId);

  const changer = (valeur: string) => {
    setTexte(valeur);
    ecrireBrouillon(cle, valeur);
  };

  const envoyer = (e?: FormEvent) => {
    e?.preventDefault();
    const corps = texte.trim();
    if (!corps || ecrire.isPending) return;
    setEchec(null);
    setAnnonce("");
    auBas.current = true;
    ecrire.mutate(
      { lieu, id, corps },
      {
        onSuccess: () => {
          changer("");
          setAnnonce("Message envoyé.");
        },
        onError: (erreur) =>
          setEchec(
            erreur instanceof ApiError && erreur.code === "read_only_project"
              ? "Ce canal est en lecture seule : ton message n'est pas parti."
              : "Ton message n'est pas parti. Réessaie.",
          ),
      },
    );
  };

  const surTouche = (e: KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
      e.preventDefault();
      envoyer();
    }
  };

  const retour = (
    <Link
      to={lienMessagerie(null, null, hub)}
      className="inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600 md:hidden"
    >
      <span aria-hidden="true">‹</span> Conversations
    </Link>
  );

  if (fil.isPending) {
    return (
      <div className="flex flex-col gap-3">
        {retour}
        <p role="status" className="m-0 text-loam-500">
          Chargement de la conversation…
        </p>
      </div>
    );
  }

  if (fil.isError && !donnees) {
    const introuvable = fil.error instanceof ApiError && fil.error.status === 404;
    return (
      <div className="flex flex-col gap-3">
        {retour}
        <h2 ref={titre} tabIndex={-1} className="m-0 text-xl font-black text-brand-800 focus:outline-none">
          {introuvable ? "Conversation introuvable" : "Conversation indisponible"}
        </h2>
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">
            {introuvable ? "Cette conversation n'existe pas, ou tu n'y as pas accès dans ce hub." : "Impossible de charger cette conversation."}
          </p>
          {!introuvable && (
            <button type="button" onClick={() => void fil.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          )}
        </div>
      </div>
    );
  }

  const c = donnees!.conversation;

  return (
    <section aria-labelledby="fil-titre" className="flex flex-col gap-3">
      {retour}
      <header className="flex flex-wrap items-start justify-between gap-x-4 gap-y-1">
        <div className="min-w-0">
          <h2 id="fil-titre" ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-800 [overflow-wrap:anywhere] focus:outline-none">
            <span aria-hidden="true" className="mr-1 opacity-60">
              {c.lieu === "canal" ? "#" : "@"}
            </span>
            {c.nom}
          </h2>
          {c.participants && c.participants.length > 1 && (
            <p className="m-0 text-sm text-loam-600 [overflow-wrap:anywhere]">Avec {c.participants.map((p) => p.name).join(", ")}</p>
          )}
        </div>
        <p className="m-0 flex flex-wrap gap-x-4 text-sm">
          {c.projet && (
            <a href={ouvrirProjet(c.projet.id)} className="inline-flex min-h-11 items-center font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
              Ouvrir le projet
            </a>
          )}
          <a href={c.v1} className="inline-flex min-h-11 items-center font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
            Ouvrir dans l'ancienne version
          </a>
        </p>
      </header>

      <div
        ref={defilement}
        onScroll={surDefilement}
        tabIndex={0}
        role="region"
        aria-label={`Messages de ${c.nom}`}
        className="h-[calc(100dvh-22rem)] min-h-64 overflow-y-auto rounded-2xl border border-loam-900/10 bg-white px-3 py-2 focus-visible:outline-2 focus-visible:outline-brand-600 md:h-[calc(100dvh-16rem)]"
      >
        {resteDesAnciens ? (
          <p className="m-0 flex justify-center py-2">
            <button
              type="button"
              onClick={chargerAnciens}
              aria-disabled={anciens.isFetching}
              className={`${bouton} text-brand-700 underline aria-disabled:cursor-wait`}
            >
              {anciens.isFetching ? "Chargement des messages plus anciens…" : "Afficher les messages plus anciens"}
            </button>
          </p>
        ) : (
          messages.length > 0 && <p className="m-0 py-2 text-center text-sm text-loam-600">Début de la conversation.</p>
        )}
        {anciens.isError && (
          <p role="alert" className="m-0 text-center text-sm text-loam-700">
            Impossible de charger les messages plus anciens.
          </p>
        )}
        {messages.length === 0 ? (
          <p className="m-0 py-6 text-center text-loam-600">Aucun message pour l'instant.</p>
        ) : (
          <ol className="m-0 list-none p-0">
            {messages.map((m, i) => {
              const precedent = messages[i - 1];
              const nouveauJour = !precedent || jourDe(precedent.created_at) !== jourDe(m.created_at);
              return (
                <li key={m.id}>
                  {nouveauJour && (
                    <p className="m-0 mt-3 text-center text-xs font-bold text-loam-600">{dateLongue(jourDe(m.created_at))}</p>
                  )}
                  {premier?.frontiere === m.id && (
                    <p className="m-0 my-2 flex items-center gap-2 text-xs font-bold text-humus-700">
                      <span aria-hidden="true" className="h-px flex-1 bg-humus-400" />
                      Nouveaux messages
                      <span aria-hidden="true" className="h-px flex-1 bg-humus-400" />
                    </p>
                  )}
                  <LigneDuFil m={m} v1={c.v1} />
                </li>
              );
            })}
          </ol>
        )}
      </div>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {c.lecture_seule ? (
        <p className="m-0 rounded-xl bg-humus-50 px-4 py-3 text-loam-800">
          {c.archive
            ? "Ce projet est archivé, son canal est en lecture seule. Pour y écrire à nouveau, un membre du projet doit le désarchiver."
            : "Tu n'es pas membre de ce projet : son canal est en lecture seule."}
        </p>
      ) : (
        <form onSubmit={envoyer} className="flex flex-col gap-2">
          {echec && (
            <p role="alert" className="m-0 text-sm font-bold text-humus-700">
              {echec}
            </p>
          )}
          <div className="flex items-end gap-2">
            <label className="min-w-0 flex-1">
              <span className="sr-only">Message à {c.nom}</span>
              <textarea
                ref={champ}
                rows={2}
                value={texte}
                onChange={(e) => changer(e.target.value)}
                onKeyDown={surTouche}
                placeholder={c.lieu === "canal" ? "Envoie un message à l'équipe…" : `Écris à ${c.nom}…`}
                className="block max-h-48 min-h-11 w-full resize-y rounded-lg border border-loam-900/15 bg-white px-3 py-2 text-[15px] text-loam-900 placeholder:text-loam-500 focus-visible:outline-2 focus-visible:outline-brand-600"
              />
            </label>
            <button type="submit" aria-disabled={ecrire.isPending || !texte.trim()} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {ecrire.isPending ? "Envoi…" : "Envoyer"}
            </button>
          </div>
          <p className="m-0 text-xs text-loam-600">Entrée envoie, Maj + Entrée passe à la ligne.</p>
        </form>
      )}
    </section>
  );
}

function LigneDuFil({ m, v1 }: { m: Message; v1: string }) {
  const nom = m.auteur?.name ?? "Quelqu'un";
  return (
    <article className="flex gap-3 py-2">
      <span className="flex-none pt-0.5">
        <Avatar name={nom} size={32} />
      </span>
      <div className="min-w-0 flex-1">
        <p className="m-0 flex flex-wrap items-baseline gap-x-2">
          <span className="font-bold text-loam-900">{m.mien ? "Toi" : nom}</span>
          <time dateTime={m.created_at} className="text-xs text-loam-600" title={new Intl.DateTimeFormat("fr-BE", { dateStyle: "full", timeStyle: "short", timeZone: FUSEAU }).format(new Date(m.created_at))}>
            {heure(m.created_at)}
          </time>
        </p>
        {m.fil_de && <p className="m-0 text-xs text-loam-600">A répondu dans le fil de {m.fil_de}</p>}
        {m.corps && <p className="m-0 whitespace-pre-wrap text-[15px] text-loam-900 [overflow-wrap:anywhere]">{m.corps}</p>}
        {m.pieces && (
          <p className="m-0 text-sm text-loam-700">
            Pièce jointe ou note vocale :{" "}
            <a href={v1} className="font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
              à voir dans l'ancienne version
            </a>
          </p>
        )}
        {m.reponses > 0 && (
          <a href={`${v1}/threads/${m.id}`} className="inline-flex min-h-11 items-center text-sm font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
            {m.reponses} réponse{m.reponses > 1 ? "s" : ""} dans le fil
          </a>
        )}
      </div>
    </article>
  );
}
