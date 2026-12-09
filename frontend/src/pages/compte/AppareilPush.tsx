import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useDeposerAbonnement, useEssaiPush, useEtatPush, useRetirerAbonnement } from "../../api/pushAppareil";
import { abonnement, demanderPermission, installee, permission, probleme, seDesabonner } from "../../lib/pushNavigateur";
import { bouton } from "../hub/CadreReglages";
import { Announcement, useAnnouncement } from "../hub/SimpleSettings";

// « Sur cet appareil » (v2), d'après la section v1 de `/account/notifications` :
// l'état de CE navigateur (activé, pas encore, bloqué, non pris en charge,
// serveur non configuré), « Activer » qui demande la permission puis dépose
// l'abonnement, « Désactiver » qui le retire, et un essai (nouveau) qui envoie
// une notification à mes appareils. Comme en v1, un abonnement déjà accordé est
// renvoyé au serveur à chaque ouverture : un navigateur le renouvelle parfois.

type Etat = "checking" | "active" | "inactive" | "denied" | "unsupported" | "not_configured";

const TEXTES: Record<Etat, string> = {
  checking: "Vérification…",
  active: "Notifications activées sur cet appareil.",
  inactive: "Notifications pas encore activées sur cet appareil.",
  denied: "Notifications bloquées par le navigateur. Autorise-les dans les réglages du site, puis recharge la page.",
  unsupported: "Ce navigateur ne reçoit pas de notifications. Installe d'abord My Semisto comme une app (voir ci-dessous).",
  not_configured: "Les notifications push ne sont pas encore configurées sur le serveur.",
};

const bouton2 = `${bouton} bg-white text-brand-700 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 aria-disabled:opacity-60`;
const bouton1 = `${bouton} bg-brand-600 text-white aria-disabled:opacity-60`;

export function AppareilPush({ canalActif }: { canalActif: boolean }) {
  const serveur = useEtatPush();
  const cle = serveur.data?.vapid_public_key ?? null;
  const deposer = useDeposerAbonnement();
  const retirer = useRetirerAbonnement();
  const essai = useEssaiPush();
  const [etat, setEtat] = useState<Etat>("checking");
  const [occupe, setOccupe] = useState(false);
  const [message, annoncer, alertRef] = useAnnouncement();
  // Un geste (activer, désactiver, permission refusée) fait disparaître le bouton
  // cliqué : le focus passe alors à l'état, qui dit ce qui vient de se passer.
  const etatRef = useRef<HTMLParagraphElement>(null);
  const [geste, setGeste] = useState(0);
  useEffect(() => {
    if (geste === 0) return;
    const actif = document.activeElement;
    if (!actif || actif === document.body) etatRef.current?.focus();
  }, [geste]);

  // L'état se lit une fois l'état serveur connu, puis après chaque geste.
  const lire = async (renvoyer: boolean) => {
    const p = probleme(cle);
    if (p) return setEtat(p);
    if (permission() === "denied") return setEtat("denied");
    const sub = permission() === "granted" ? await abonnement() : null;
    setEtat(sub ? "active" : "inactive");
    if (sub && renvoyer) deposer.mutate(sub.toJSON(), { onError: () => undefined });
  };
  useEffect(() => {
    if (serveur.data) void lire(true);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [serveur.data?.vapid_public_key, serveur.isSuccess]);

  const activer = async () => {
    if (occupe || !cle) return;
    setOccupe(true);
    try {
      if ((await demanderPermission()) !== "granted") return void (await lire(false));
      const sub = await abonnement(cle);
      if (!sub) throw new Error("abonnement");
      await deposer.mutateAsync(sub.toJSON());
      setEtat("active");
      annoncer("Notifications activées sur cet appareil.");
    } catch {
      annoncer("L'activation a échoué. Réessaie dans un instant.", true);
    } finally {
      setOccupe(false);
      setGeste((n) => n + 1);
    }
  };

  const desactiver = async () => {
    if (occupe) return;
    setOccupe(true);
    try {
      const endpoint = await seDesabonner();
      if (endpoint) await retirer.mutateAsync(endpoint);
      setEtat("inactive");
      annoncer("Notifications désactivées sur cet appareil.");
    } catch {
      // Le navigateur est peut-être déjà désabonné alors que le serveur a refusé : on relit.
      await lire(false);
      annoncer("La désactivation a échoué. Réessaie dans un instant.", true);
    } finally {
      setOccupe(false);
      setGeste((n) => n + 1);
    }
  };

  const tester = () => {
    if (essai.isPending) return;
    essai.mutate(undefined, {
      onSuccess: () => annoncer("Notification d'essai envoyée : elle arrive dans quelques secondes."),
      onError: (e) => {
        const code = e instanceof ApiError ? e.code : "";
        annoncer(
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

  const [installe] = useState(() => installee());

  if (serveur.isPending) {
    return (
      <p role="status" className="m-0 text-loam-600">
        Chargement…
      </p>
    );
  }
  if (!serveur.data) {
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de lire l'état des notifications.</p>
        <button type="button" onClick={() => void serveur.refetch()} className={bouton2}>
          Réessayer
        </button>
      </div>
    );
  }

  return (
    <div className="flex min-w-0 flex-col gap-4">
      <Announcement message={message} alertRef={alertRef} />
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p ref={etatRef} tabIndex={-1} role="status" className="m-0 font-bold text-loam-800 focus:outline-none" data-testid="appareil-etat" data-etat={etat}>
          {TEXTES[etat]}
        </p>
        <div className="flex flex-wrap gap-2">
          {etat === "inactive" && (
            <button type="button" onClick={() => void activer()} aria-disabled={occupe || undefined} className={bouton1} data-testid="appareil-activer">
              Activer sur cet appareil
            </button>
          )}
          {etat === "active" && (
            <>
              <button type="button" onClick={tester} aria-disabled={essai.isPending || undefined} className={bouton1} data-testid="appareil-essai">
                Envoyer une notification d'essai
              </button>
              <button type="button" onClick={() => void desactiver()} aria-disabled={occupe || undefined} className={bouton2} data-testid="appareil-desactiver">
                Désactiver sur cet appareil
              </button>
            </>
          )}
        </div>
      </div>
      {etat === "active" && !canalActif && (
        <p className="m-0 text-sm text-loam-700" data-testid="appareil-canal-coupe">
          La case « Notifications push du navigateur » ci-dessous est décochée : rien ne sera envoyé tant qu'elle l'est.
        </p>
      )}
      {!installe && (
        <div className="flex flex-col gap-2 border-t border-loam-900/10 pt-4" data-testid="appareil-installer">
          <h4 className="m-0 text-base font-bold text-loam-900">Installer My Semisto comme une app</h4>
          <ul className="m-0 flex list-disc flex-col gap-1 pl-5 text-sm text-loam-700">
            <li>Mac ou PC, avec Chrome : clique sur l'icône « Installer » au bout de la barre d'adresse, puis sur « Installer ».</li>
            <li>Mac, avec Safari : menu Fichier, puis « Ajouter au Dock ».</li>
            <li>iPhone ou iPad, avec Safari : bouton Partager, puis « Sur l'écran d'accueil ».</li>
          </ul>
          <p className="m-0 text-sm text-loam-600">Ouvre ensuite My Semisto depuis le Dock ou l'écran d'accueil et reviens ici pour activer les notifications.</p>
        </div>
      )}
    </div>
  );
}
