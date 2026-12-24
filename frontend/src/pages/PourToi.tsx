import { useEffect, useState, type ReactNode } from "react";
import { marquerLu, useMarquerLu, usePourToi, type LigneNotif, type PourToi } from "../api/myNotifications";
import { ilYa } from "../lib/dates";
import { openMailConversation, openMailReview, ouvrirRecording } from "../lib/v1";

// « Pour toi » : two blocks, every hub together, no tabs and no hub filter.
//   · « À toi de jouer » : waiting on a gesture. The line stays until « Fait »
//     (opening is not enough: reading is not answering).
//   · « Du nouveau » : for information. Opening a line marks it read, « Tout vu »
//     clears the block, and anything older than 7 days leaves on its own.
// Messagerie and reminders are elsewhere: they have their own place.
// The UI lives in the side panel (`PanneauPourToi`); there is no dedicated page.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white shadow-sm";

export function compterPourToi(d: PourToi | undefined): number {
  if (!d) return 0;
  return d.a_toi.length + d.du_nouveau.length;
}

export function ContenuPourToi() {
  const requete = usePourToi();
  const marquer = useMarquerLu();
  const [annonce, setAnnonce] = useState("");
  const [focusApres, setFocusApres] = useState<string | null>(null);
  const donnees = requete.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number | null) => (plusieursHubs && id ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);

  // After « Fait », the line disappears: focus moves to the next « Fait »,
  // otherwise to the block title, once the list has reloaded. On failure, focus
  // stays on the button.
  useEffect(() => {
    if (focusApres === null || marquer.isPending) return;
    const cible = document.querySelector<HTMLElement>(`[data-fait="${focusApres}"]`) ?? document.getElementById("t-a-toi");
    cible?.focus();
    setFocusApres(null);
  }, [donnees, focusApres, marquer.isPending]);

  const fait = (l: LigneNotif, suivante: LigneNotif | undefined) => {
    if (marquer.isPending) return;
    marquer.mutate(l.ids, {
      onSuccess: () => {
        setFocusApres(suivante ? cle(suivante) : "");
        setAnnonce(`${l.title ?? "Notification"} : fait.`);
      },
      onError: () => setAnnonce("Impossible de marquer cette ligne comme faite."),
    });
  };

  const toutVu = () => {
    if (marquer.isPending) return;
    marquer.mutate(undefined, {
      onSuccess: () => {
        setAnnonce("Tout le nouveau est marqué comme vu.");
        document.getElementById("t-du-nouveau")?.focus();
      },
      onError: () => setAnnonce("Impossible de tout marquer comme vu."),
    });
  };

  return (
    <div className="flex flex-col gap-5 pb-2">
      <p role="status" className="sr-only">
        {annonce}
      </p>

      {requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes notifications.</p>
          <button
            type="button"
            onClick={() => void requete.refetch()}
            className={`${bouton} bg-encre px-4 text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <section aria-labelledby="t-a-toi" className="flex flex-col gap-2">
            <h2 id="t-a-toi" tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
              À toi de jouer
            </h2>
            {donnees!.a_toi.length === 0 ? (
              <p className="m-0 text-encre-douce">Rien ne t'attend.</p>
            ) : (
              <ul className={`${carte} m-0 list-none p-0`}>
                {donnees!.a_toi.map((l, i) => (
                  <Ligne key={cle(l)} l={l} hub={nomDuHub(l.hub_id)}>
                    <button
                      type="button"
                      data-fait={cle(l)}
                      aria-disabled={marquer.isPending}
                      aria-label={`Fait : ${l.title ?? phraseComplete(l)}`}
                      onClick={() => fait(l, donnees!.a_toi[i + 1] ?? donnees!.a_toi[i - 1])}
                      className={`${bouton} relative z-10 flex-none border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:cursor-wait`}
                    >
                      Fait
                    </button>
                  </Ligne>
                ))}
              </ul>
            )}
          </section>

          <section aria-labelledby="t-du-nouveau" className="flex flex-col gap-2">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 id="t-du-nouveau" tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
                Du nouveau
              </h2>
              {donnees!.du_nouveau.length > 0 && (
                <button
                  type="button"
                  aria-disabled={marquer.isPending}
                  onClick={toutVu}
                  className={`${bouton} border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:cursor-wait`}
                >
                  Tout vu
                </button>
              )}
            </div>
            {donnees!.du_nouveau.length === 0 ? (
              <p className="m-0 text-encre-douce">Rien de neuf cette semaine.</p>
            ) : (
              <ul className={`${carte} m-0 list-none p-0`}>
                {donnees!.du_nouveau.map((l) => (
                  // Opening means seeing: the line leaves as read, even if the page changes.
                  <Ligne key={cle(l)} l={l} hub={nomDuHub(l.hub_id)} surOuvrir={() => void marquerLu(l.ids, true).catch(() => undefined)} />
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </div>
  );
}

const cle = (l: LigneNotif) => String(l.ids[0]);

// « Julie », « Julie et Tom », « Julie, Tom et 2 autres ».
function qui(l: LigneNotif) {
  if (l.acteurs.length === 0) return "";
  const reste = l.acteurs_total - l.acteurs.length;
  if (reste > 0) return `${l.acteurs.join(", ")} et ${reste} autre${reste > 1 ? "s" : ""}`;
  if (l.acteurs.length === 1) return l.acteurs[0]!;
  return `${l.acteurs.slice(0, -1).join(", ")} et ${l.acteurs[l.acteurs.length - 1]}`;
}

const phraseComplete = (l: LigneNotif) => [qui(l), l.phrase].filter(Boolean).join(" ");

function Ligne({ l, hub, surOuvrir, children }: { l: LigneNotif; hub: string | null; surOuvrir?: () => void; children?: ReactNode }) {
  const adresse = l.recording_id ? ouvrirRecording(l.recording_id) : l.mail_conversation_id ? openMailConversation(l.mail_conversation_id, l.kind) : l.mail_review_id ? openMailReview(l.mail_review_id) : null;
  const texte = (
    <>
      <span className="font-bold">{phraseComplete(l)}</span>
      {l.title && <> «{"\u00a0"}{l.title}{"\u00a0"}»</>}
      {l.complement && <> {l.complement}</>}
    </>
  );
  return (
    <li className="relative flex items-start gap-3 border-t border-encre/10 px-4 py-3 first:border-t-0">
      <div className="min-w-0 flex-1">
        <p className="m-0 text-[15px] leading-snug text-encre [overflow-wrap:anywhere]">
          {adresse ? (
            <a
              href={adresse}
              onClick={surOuvrir}
              className="text-encre no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
            >
              {texte}
            </a>
          ) : (
            texte
          )}
        </p>
        <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
          {l.project && <span>{l.project}</span>}
          {hub && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{hub}</span>}
          <span>{ilYa(l.created_at)}</span>
          {l.count > 1 && <span>{l.count} notifications</span>}
        </p>
      </div>
      {children}
    </li>
  );
}
