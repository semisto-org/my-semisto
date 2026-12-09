import { useEffect, useRef, useState, type ReactNode } from "react";
import { marquerLu, useMarquerLu, usePourToi, type LigneNotif } from "../api/myNotifications";
import { ilYa } from "../lib/dates";
import { Link } from "react-router";
import { ouvrirRecording } from "../lib/v1";

// « Pour toi », d'après la maquette adoptée le 2026-12-01 : deux blocs, tous
// hubs réunis, sans onglets ni filtre de hub.
//   · « À toi de jouer » : ce qui attend un geste. La ligne reste jusqu'à
//     « Fait » (ouvrir ne suffit pas : lire n'est pas répondre).
//   · « Du nouveau » : pour info. Ouvrir une ligne la marque lue, « Tout vu »
//     vide le bloc, et ce qui a plus de 7 jours s'en va seul.
// La Messagerie, les boosts et les rappels n'y sont pas : ils ont leur place.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const carte = "rounded-2xl border border-loam-900/10 bg-white shadow-sm";

export function PourToi() {
  const requete = usePourToi();
  const marquer = useMarquerLu();
  const [annonce, setAnnonce] = useState("");
  const [focusApres, setFocusApres] = useState<string | null>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number | null) => (plusieursHubs && id ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);

  // Après « Fait », la ligne disparaît : le focus passe au « Fait » suivant,
  // sinon au titre du bloc, une fois la liste rechargée. Si l'appel échoue, le
  // focus reste sur le bouton.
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
    <div className="flex max-w-[960px] flex-col gap-6 pb-10">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Pour toi
        </h1>
        <Link
          to="/notifications/historique"
          className="inline-flex min-h-11 items-center text-sm font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600"
        >
          Tout l'historique
        </Link>
      </header>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement…
        </p>
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes notifications.</p>
          <button
            type="button"
            onClick={() => void requete.refetch().finally(() => titre.current?.focus())}
            className={`${bouton} bg-brand-600 px-4 text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <section aria-labelledby="t-a-toi" className="flex flex-col gap-3">
            <h2 id="t-a-toi" tabIndex={-1} className="m-0 text-xl font-black text-brand-800 focus:outline-none">
              À toi de jouer
            </h2>
            {donnees!.a_toi.length === 0 ? (
              <p className="m-0 text-loam-700">Rien ne t'attend.</p>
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
                      className={`${bouton} relative z-10 flex-none border border-loam-900/15 bg-white text-loam-800 hover:bg-loam-100 aria-disabled:cursor-wait`}
                    >
                      Fait
                    </button>
                  </Ligne>
                ))}
              </ul>
            )}
          </section>

          <section aria-labelledby="t-du-nouveau" className="flex flex-col gap-3">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 id="t-du-nouveau" tabIndex={-1} className="m-0 text-xl font-black text-brand-800 focus:outline-none">
                Du nouveau
              </h2>
              {donnees!.du_nouveau.length > 0 && (
                <button
                  type="button"
                  aria-disabled={marquer.isPending}
                  onClick={toutVu}
                  className={`${bouton} border border-loam-900/15 bg-white text-loam-800 hover:bg-loam-100 aria-disabled:cursor-wait`}
                >
                  Tout vu
                </button>
              )}
            </div>
            {donnees!.du_nouveau.length === 0 ? (
              <p className="m-0 text-loam-700">Rien de neuf cette semaine.</p>
            ) : (
              <ul className={`${carte} m-0 list-none p-0`}>
                {donnees!.du_nouveau.map((l) => (
                  // Ouvrir, c'est voir : la ligne part lue, même si la page change.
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
  const texte = (
    <>
      <span className="font-bold">{phraseComplete(l)}</span>
      {l.title && <> «{"\u00a0"}{l.title}{"\u00a0"}»</>}
      {l.complement && <> {l.complement}</>}
    </>
  );
  return (
    <li className="relative flex items-start gap-3 border-t border-loam-900/10 px-4 py-3 first:border-t-0">
      <div className="min-w-0 flex-1">
        <p className="m-0 text-[15px] leading-snug text-loam-900 [overflow-wrap:anywhere]">
          {l.recording_id ? (
            <a
              href={ouvrirRecording(l.recording_id)}
              onClick={surOuvrir}
              className="text-loam-900 no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600"
            >
              {texte}
            </a>
          ) : (
            texte
          )}
        </p>
        <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-loam-600">
          {l.project && <span>{l.project}</span>}
          {hub && <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">{hub}</span>}
          <span>{ilYa(l.created_at)}</span>
          {l.count > 1 && <span>{l.count} notifications</span>}
        </p>
      </div>
      {children}
    </li>
  );
}
