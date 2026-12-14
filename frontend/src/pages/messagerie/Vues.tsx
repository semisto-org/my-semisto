import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { useFils, useGardes, useGesteGarde, type Garde, type GesteGarde, type StatutGardes } from "../../api/messagerie";
import { FUSEAU, ilYa } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { lienFil, lienMessagerie, lienVersMessage, lienVue } from "./Fil";

// Les deux vues de la colonne de la Messagerie, d'après la v1 :
// « Fils » (`messagerie/fils`) et « Gardés de côté » (`messagerie/saved`).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-lg px-3 text-sm font-bold ${focus}`;
const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;
const nonLus = (n: number) => `${n} réponse${n > 1 ? "s" : ""} non lue${n > 1 ? "s" : ""}`;

function Retour({ hubId }: { hubId: number | null }) {
  return (
    <Link
      to={lienMessagerie(null, null, hubId)}
      className={`inline-flex min-h-11 items-center gap-1 self-start font-bold text-prune no-underline hover:underline md:hidden ${focus}`}
    >
      <span aria-hidden="true">‹</span> Conversations
    </Link>
  );
}

function EnTete({ titre, sousTitre, refTitre }: { titre: string; sousTitre: string; refTitre: React.RefObject<HTMLHeadingElement | null> }) {
  return (
    <div>
      <h2 id="vue-titre" ref={refTitre} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none md:text-2xl">
        {titre}
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">{sousTitre}</p>
    </div>
  );
}

// Au téléphone, la colonne est masquée : le focus va au titre de la vue.
function useFocusAuTitre(pret: boolean) {
  const titre = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (pret && typeof window.matchMedia === "function" && window.matchMedia("(max-width: 767px)").matches) titre.current?.focus();
  }, [pret]);
  return titre;
}

export function VueFils({ hubId }: { hubId: number | null }) {
  const fils = useFils(hubId);
  const titre = useFocusAuTitre(!fils.isPending);
  return (
    <section aria-labelledby="vue-titre" className="flex flex-col gap-3">
      <Retour hubId={hubId} />
      <EnTete titre="Fils de discussion" sousTitre="Ceux que tu as démarrés, où tu as répondu, ou où l'on t'a cité." refTitre={titre} />
      {fils.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des fils…
        </p>
      ) : fils.isError && !fils.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes fils.</p>
          <button type="button" onClick={() => void fils.refetch()} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : fils.data.length === 0 ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-6 text-encre-douce">
          Aucun fil pour l'instant. Réponds à un message avec «&nbsp;Répondre dans le fil&nbsp;» pour en démarrer un.
        </p>
      ) : (
        <ol className="m-0 list-none divide-y divide-encre/10 rounded-2xl border border-encre/10 bg-white p-0">
          {fils.data.map((f) => (
            <li key={`${f.lieu}-${f.racine_id}`}>
              <Link
                to={lienFil(f.lieu, f.conversation_id, f.racine_id, hubId)}
                data-fil={f.racine_id}
                className={`flex items-start gap-3 rounded-2xl px-4 py-3 text-encre no-underline hover:bg-survol-liste ${focus}`}
              >
                <span aria-hidden="true" className="flex-none">
                  <Avatar name={f.auteur?.name ?? "?"} size={32} />
                </span>
                <span className="min-w-0 flex-1">
                  <span className="flex items-baseline gap-2">
                    <span className="min-w-0 truncate text-sm font-bold text-texte-discret">
                      <span aria-hidden="true">{f.lieu === "canal" ? "# " : "@ "}</span>
                      {f.nom}
                    </span>
                    {f.non_lus > 0 && (
                      <span className="flex-none rounded-full bg-encre px-1.5 text-xs font-bold leading-5 text-white">
                        <span aria-hidden="true">{f.non_lus}</span>
                        <span className="sr-only">{nonLus(f.non_lus)}</span>
                      </span>
                    )}
                  </span>
                  <span className={`mt-0.5 block [overflow-wrap:anywhere] ${f.non_lus > 0 ? "font-bold text-encre" : "text-encre-douce"}`}>
                    <span className="font-semibold">{f.auteur_court ?? "Quelqu'un"}</span> · {f.extrait}
                  </span>
                  <span className="mt-1 block text-xs text-texte-discret">
                    {pluriel(f.reponses, "réponse", "réponses")} · dernière {ilYa(f.derniere)}
                  </span>
                </span>
              </Link>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}

const quandMessage = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(new Date(iso));
const jourMois = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", timeZone: FUSEAU }).format(new Date(iso));

export function VueGardes({ hubId, statut }: { hubId: number | null; statut: StatutGardes }) {
  const gardes = useGardes(hubId, statut);
  const geste = useGesteGarde(hubId);
  const titre = useFocusAuTitre(!gardes.isPending);
  const [annonce, setAnnonce] = useState("");
  const dire = (phrase: string) => setAnnonce((a) => (a === phrase ? `${phrase} ` : phrase));
  const liste = useRef<HTMLOListElement>(null);
  // Après un geste, la ligne quitte l'onglet (« Créer une tâche » la range
  // aussi dans les traités) : le focus va à la ligne voisine, ou au titre.
  const [focusApres, setFocusApres] = useState<number | "titre" | null>(null);
  useEffect(() => {
    if (focusApres === null || gardes.isFetching) return;
    const ligne = focusApres === "titre" ? null : liste.current?.querySelector<HTMLElement>(`[data-garde="${focusApres}"] [data-garde-lien]`);
    (ligne ?? titre.current)?.focus();
    setFocusApres(null);
  }, [focusApres, gardes.isFetching, gardes.data, titre]);

  const agir = (g: Garde, i: number, quoi: GesteGarde["quoi"], reussite: string) => {
    if (geste.isPending) return;
    const voisin = gardes.data?.[i + 1] ?? gardes.data?.[i - 1] ?? null;
    geste.mutate({ quoi, garde: g.id } as GesteGarde, {
      onSuccess: () => {
        dire(reussite);
        setFocusApres(voisin?.id ?? "titre");
      },
      onError: () => dire("Ça n'a pas marché. Réessaie."),
    });
  };

  const onglets: [StatutGardes, string, string][] = [
    ["open", "À traiter", lienVue("gardes", hubId)],
    ["completed", "Traités", lienVue("gardes", hubId, "statut=traites")],
  ];

  return (
    <section aria-labelledby="vue-titre" className="flex flex-col gap-3">
      <Retour hubId={hubId} />
      <EnTete titre="Gardés de côté" sousTitre="Les messages que tu as mis de côté pour y revenir. Tu es seul·e à les voir." refTitre={titre} />
      <nav aria-label="Gardés de côté" className="flex gap-1 self-start rounded-lg border border-encre/14 bg-white p-0.5">
        {onglets.map(([cle, libelle, chemin]) => (
          <Link
            key={cle}
            to={chemin}
            aria-current={cle === statut ? "page" : undefined}
            className={`inline-flex min-h-11 items-center rounded-md px-3 text-sm no-underline ${focus} ${cle === statut ? "bg-tuile-lavande font-bold text-encre" : "text-texte-discret hover:text-encre"}`}
          >
            {libelle}
          </Link>
        ))}
      </nav>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {gardes.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des messages gardés…
        </p>
      ) : gardes.isError && !gardes.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes messages gardés.</p>
          <button type="button" onClick={() => void gardes.refetch()} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : gardes.data.length === 0 ? (
        <div className="rounded-2xl border border-encre/10 bg-white p-6 text-center">
          <p className="m-0 font-bold text-encre-douce">{statut === "completed" ? "Aucun message traité pour l'instant." : "Aucun message à traiter."}</p>
          {statut === "open" && (
            <p className="mx-auto mb-0 mt-1 max-w-sm text-sm text-texte-discret">
              Dans un canal ou un message direct, ouvre le menu ··· d'un message et choisis «&nbsp;Garder de côté&nbsp;».
            </p>
          )}
        </div>
      ) : (
        <ol ref={liste} className="m-0 list-none divide-y divide-encre/10 rounded-2xl border border-encre/10 bg-white p-0">
          {gardes.data.map((g, i) => {
            const lieu = g.kind === "campfire" ? "canal" : "direct";
            const chemin =
              g.channel_id === null
                ? null
                : g.thread_root_id
                  ? lienFil(lieu, g.channel_id, g.thread_root_id, hubId, `message=${g.message_id}`)
                  : lienVersMessage(lieu, g.channel_id, g.message_id, hubId);
            return (
              <li key={g.id} data-garde={g.id} className="flex flex-col gap-2 px-4 py-3 sm:flex-row sm:items-center">
                <div className="flex min-w-0 flex-1 items-start gap-3">
                  <span aria-hidden="true" className="flex-none">
                    <Avatar name={g.author ?? "?"} size={32} />
                  </span>
                  <div className="min-w-0 flex-1">
                    <p className="m-0 flex flex-wrap items-baseline gap-x-2 text-sm">
                      <span className="min-w-0 truncate font-bold text-texte-discret">
                        <span aria-hidden="true">{g.kind === "campfire" ? "# " : "@ "}</span>
                        {g.channel_name}
                      </span>
                      {g.message_created_at && <span className="flex-none text-xs text-texte-discret">{quandMessage(g.message_created_at)}</span>}
                    </p>
                    <p className={`m-0 mt-0.5 [overflow-wrap:anywhere] ${g.completed ? "text-texte-discret" : "text-encre"}`}>
                      <span className="font-semibold">{g.author ?? "Quelqu'un"}</span> · {g.excerpt || "un fichier"}
                    </p>
                    {g.personal_reminder_id ? (
                      <p className="m-0 mt-1 text-xs font-bold text-ton-succes">
                        <span aria-hidden="true">✓ </span>Devenu une tâche dans Mes tâches
                      </p>
                    ) : (
                      g.completed &&
                      g.completed_at && <p className="m-0 mt-1 text-xs text-texte-discret">Traité le {jourMois(g.completed_at)}</p>
                    )}
                    {chemin && (
                      <Link to={chemin} data-garde-lien className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
                        Voir le message
                      </Link>
                    )}
                  </div>
                </div>
                <div className="flex flex-none flex-wrap items-center gap-1 pl-11 sm:pl-0">
                  {g.completed ? (
                    <>
                      <button
                        type="button"
                        onClick={() => agir(g, i, "rouvrir", "Message remis à traiter.")}
                        aria-disabled={geste.isPending}
                        className={`${bouton} text-encre-douce hover:bg-survol-liste`}
                      >
                        Remettre à traiter
                      </button>
                      <button
                        type="button"
                        onClick={() => agir(g, i, "retirer", "Message retiré des gardés de côté.")}
                        aria-disabled={geste.isPending}
                        aria-label="Ne plus garder de côté"
                        title="Ne plus garder de côté"
                        className={`${bouton} min-w-11 text-texte-discret hover:bg-survol-liste`}
                      >
                        <span aria-hidden="true">✕</span>
                      </button>
                    </>
                  ) : (
                    <>
                      {!g.personal_reminder_id && (
                        <button
                          type="button"
                          onClick={() => agir(g, i, "tache", "Tâche créée dans Mes tâches.")}
                          aria-disabled={geste.isPending}
                          title="En faire un rappel dans Mes tâches, avec un lien vers ce message"
                          className={`${bouton} text-encre-douce hover:bg-survol-liste`}
                        >
                          <span aria-hidden="true">+</span> Créer une tâche
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => agir(g, i, "fait", "Message rangé dans les traités.")}
                        aria-disabled={geste.isPending}
                        title="Ranger ce message dans les traités"
                        className={`${bouton} border border-encre/14 bg-white text-encre hover:border-ton-succes`}
                      >
                        <span aria-hidden="true">✓</span> Fait
                      </button>
                    </>
                  )}
                </div>
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}
