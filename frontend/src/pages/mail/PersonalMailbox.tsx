import { useState, type ReactNode } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useConnectPersonalMailbox, useRemovePersonalMailbox } from "../../api/mail";
import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { ModaleConfirmation } from "../../ui/ModaleConfirmation";
import { useToast } from "../../ui/Retours";
import { GOOGLE } from "../../mail/google";
import { Popover, popoverItem } from "./Popover";

// One's own mailbox: nobody else sees it, not even the admins.

function useGoToGoogle() {
  const connect = useConnectPersonalMailbox();
  const toast = useToast();
  return { leaving: connect.isPending || connect.isSuccess, go: () => connect.mutate(undefined, { onSuccess: (url) => window.location.assign(url), onError: () => toast("Impossible d'ouvrir Google pour l'instant. Réessaie.", undefined, "mail") }) };
}

/** « Connecter ma boîte » : says what happens, then leaves for Google. */
export function ConnectPersonal({ className, children }: { className: string; children: ReactNode }) {
  const [asking, setAsking] = useState(false);
  const { leaving, go } = useGoToGoogle();
  return (
    <>
      <button type="button" className={className} onClick={() => setAsking(true)}>{children}</button>
      {asking && (
        <ModaleConfirmation titre="Connecter ta boîte personnelle ?" libelle={leaving ? "Ouverture de Google…" : "Continuer avec Google"} primary envoi={leaving} onAnnuler={() => setAsking(false)} onConfirmer={go}>
          <p className="m-0 text-courant text-encre-douce">
            Tes emails sont copiés dans My Semisto. Toi seul·e les vois, pas même les admins du hub. L'équipe ne lira que ceux que tu transfères vers une boîte partagée.
          </p>
        </ModaleConfirmation>
      )}
    </>
  );
}

export function ReconnectPersonal() {
  const { leaving, go } = useGoToGoogle();
  return <Button icone={GOOGLE} className="mt-2.5 max-md:h-11" aria-disabled={leaving || undefined} onClick={() => !leaving && go()}>Reconnecter</Button>;
}

/** Beside the title of its list. */
export function PersonalMenu({ address }: { address: string }) {
  const [asking, setAsking] = useState(false);
  const remove = useRemovePersonalMailbox();
  const toast = useToast();
  const navigate = useNavigate();
  const onRemove = () =>
    remove.mutate(undefined, {
      onSuccess: () => { navigate("/mail"); toast("Ta boîte est déconnectée", undefined, "mail"); },
      onError: (e) => { setAsking(false); toast(e instanceof ApiError && e.code === "being_moved" ? "Un transfert est en cours. Réessaie dans un instant." : "Ta boîte n'a pas été déconnectée. Réessaie.", undefined, "mail"); },
    });
  return (
    <>
      <Popover label="Réglages de ma boîte" className={`inline-flex h-10 w-10 items-center justify-center rounded-full text-encre-douce hover:bg-survol-liste hover:text-encre @min-[44rem]/mail:-my-1 @min-[44rem]/mail:h-8 @min-[44rem]/mail:w-8`} width="w-64" trigger={<Icon name="points" size={16} />}>
        {(close) => (
          <button type="button" className={popoverItem} onClick={() => { close(); setAsking(true); }}>
            <Icon name="fermer" size={16} />
            Déconnecter ma boîte
          </button>
        )}
      </Popover>
      {asking && (
        <ModaleConfirmation titre="Déconnecter ta boîte ?" libelle={remove.isPending ? "Déconnexion…" : "Déconnecter"} danger envoi={remove.isPending} onAnnuler={() => setAsking(false)} onConfirmer={onRemove}>
          <p className="m-0 text-courant text-encre-douce">
            La copie de {address} est effacée de My Semisto. Rien ne change dans Gmail, et ce que tu as transféré reste dans les boîtes partagées.
          </p>
        </ModaleConfirmation>
      )}
    </>
  );
}
