import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useDropSubscription, usePushAttempt, usePushState, useRemoveSubscription } from "../../api/pushDevice";
import { subscription, requestPermission, isInstalled, permission, problem, unsubscribeSelf } from "../../lib/browserPush";
import { buttonClass } from "../hub/SettingsLayout";
import { Announcement, useAnnouncement } from "../hub/SimpleSettings";

// « Sur cet appareil » (v2), d'après la section v1 de `/account/notifications` :
// l'état de CE navigateur (activé, pas encore, bloqué, non pris en charge,
// serveur non configuré), « Activer » qui demande la permission puis dépose
// l'abonnement, « Désactiver » qui le retire, et un essai (nouveau) qui envoie
// une notification à mes appareils. Comme en v1, un abonnement déjà accordé est
// renvoyé au serveur à chaque ouverture : un navigateur le renouvelle parfois.

type State = "checking" | "active" | "inactive" | "denied" | "unsupported" | "not_configured";

const TEXTS: Record<State, string> = {
  checking: "Vérification…",
  active: "Notifications activées sur cet appareil.",
  inactive: "Notifications pas encore activées sur cet appareil.",
  denied: "Notifications bloquées par le navigateur. Autorise-les dans les réglages du site, puis recharge la page.",
  unsupported: "Ce navigateur ne reçoit pas de notifications. Installe d'abord My Semisto comme une app (voir ci-dessous).",
  not_configured: "Les notifications push ne sont pas encore configurées sur le serveur.",
};

const button2Class = `${buttonClass} bg-white text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60`;
const button1Class = `${buttonClass} bg-encre text-white aria-disabled:opacity-60`;

export function PushDevice({ activeChannel }: { activeChannel: boolean }) {
  const server = usePushState();
  const key = server.data?.vapid_public_key ?? null;
  const drop = useDropSubscription();
  const remove = useRemoveSubscription();
  const attempt = usePushAttempt();
  const [state, setState] = useState<State>("checking");
  const [busy, setBusy] = useState(false);
  const [message, announce, alertRef] = useAnnouncement();
  // Un geste (activer, désactiver, permission refusée) fait disparaître le bouton
  // cliqué : le focus passe alors à l'état, qui dit ce qui vient de se passer.
  const stateRef = useRef<HTMLParagraphElement>(null);
  const [action, setAction] = useState(0);
  useEffect(() => {
    if (action === 0) return;
    const active = document.activeElement;
    if (!active || active === document.body) stateRef.current?.focus();
  }, [action]);

  // L'état se lit une fois l'état serveur connu, puis après chaque geste.
  const read = async (resend: boolean) => {
    const p = problem(key);
    if (p) return setState(p);
    if (permission() === "denied") return setState("denied");
    const sub = permission() === "granted" ? await subscription() : null;
    setState(sub ? "active" : "inactive");
    if (sub && resend) drop.mutate(sub.toJSON(), { onError: () => undefined });
  };
  useEffect(() => {
    if (server.data) void read(true);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [server.data?.vapid_public_key, server.isSuccess]);

  const enable = async () => {
    if (busy || !key) return;
    setBusy(true);
    try {
      if ((await requestPermission()) !== "granted") return void (await read(false));
      const sub = await subscription(key);
      if (!sub) throw new Error("abonnement");
      await drop.mutateAsync(sub.toJSON());
      setState("active");
      announce("Notifications activées sur cet appareil.");
    } catch {
      announce("L'activation a échoué. Réessaie dans un instant.", true);
    } finally {
      setBusy(false);
      setAction((n) => n + 1);
    }
  };

  const disable = async () => {
    if (busy) return;
    setBusy(true);
    try {
      const endpoint = await unsubscribeSelf();
      if (endpoint) await remove.mutateAsync(endpoint);
      setState("inactive");
      announce("Notifications désactivées sur cet appareil.");
    } catch {
      // Le navigateur est peut-être déjà désabonné alors que le serveur a refusé : on relit.
      await read(false);
      announce("La désactivation a échoué. Réessaie dans un instant.", true);
    } finally {
      setBusy(false);
      setAction((n) => n + 1);
    }
  };

  const test = () => {
    if (attempt.isPending) return;
    attempt.mutate(undefined, {
      onSuccess: () => announce("Notification d'essai envoyée : elle arrive dans quelques secondes."),
      onError: (e) => {
        const code = e instanceof ApiError ? e.code : "";
        announce(
          code === "not_configured"
            ? "Le serveur n'est pas encore configuré pour envoyer des notifications."
            : code === "no_device"
              ? "Aucun appareil n'est encore activé : active-le d'abord."
              : "L'essai n'a pas pu partir. Réessaie dans un instant.",
          true,
        );
      },
    });
  };

  const [installed] = useState(() => isInstalled());

  if (server.isPending) {
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement…
      </p>
    );
  }
  if (!server.data) {
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de lire l'état des notifications.</p>
        <button type="button" onClick={() => void server.refetch()} className={button2Class}>
          Réessayer
        </button>
      </div>
    );
  }

  return (
    <div className="flex min-w-0 flex-col gap-4">
      <Announcement message={message} alertRef={alertRef} />
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p ref={stateRef} tabIndex={-1} role="status" className="m-0 font-bold text-encre focus:outline-none" data-testid="appareil-etat" data-condition={state}>
          {TEXTS[state]}
        </p>
        <div className="flex flex-wrap gap-2">
          {state === "inactive" && (
            <button type="button" onClick={() => void enable()} aria-disabled={busy || undefined} className={button1Class} data-testid="appareil-activer">
              Activer sur cet appareil
            </button>
          )}
          {state === "active" && (
            <>
              <button type="button" onClick={test} aria-disabled={attempt.isPending || undefined} className={button1Class} data-testid="appareil-essai">
                Envoyer une notification d'essai
              </button>
              <button type="button" onClick={() => void disable()} aria-disabled={busy || undefined} className={button2Class} data-testid="appareil-desactiver">
                Désactiver sur cet appareil
              </button>
            </>
          )}
        </div>
      </div>
      {state === "active" && !activeChannel && (
        <p className="m-0 text-sm text-encre-douce" data-testid="appareil-canal-coupe">
          La case « Notifications push du navigateur » ci-dessous est décochée : rien ne sera envoyé tant qu'elle l'est.
        </p>
      )}
      {!installed && (
        <div className="flex flex-col gap-2 border-t border-encre/10 pt-4" data-testid="appareil-installer">
          <h4 className="m-0 text-base font-bold text-encre">Installer My Semisto comme une app</h4>
          <ul className="m-0 flex list-disc flex-col gap-1 pl-5 text-sm text-encre-douce">
            <li>Mac ou PC, avec Chrome : clique sur l'icône « Installer » au bout de la barre d'adresse, puis sur « Installer ».</li>
            <li>Mac, avec Safari : menu Fichier, puis « Ajouter au Dock ».</li>
            <li>iPhone ou iPad, avec Safari : bouton Partager, puis « Sur l'écran d'accueil ».</li>
          </ul>
          <p className="m-0 text-sm text-texte-discret">Ouvre ensuite My Semisto depuis le Dock ou l'écran d'accueil et reviens ici pour activer les notifications.</p>
        </div>
      )}
    </div>
  );
}
