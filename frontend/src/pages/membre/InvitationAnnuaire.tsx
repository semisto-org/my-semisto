import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { useInvitationAnnuaire } from "../../api/memberHome";

// L'invitation à l'annuaire, puis ce que la v1 dit après le geste (son avis
// flash) : la réponse remplace l'invitation et prend le focus.
export function InvitationAnnuaire({ ouverte }: { ouverte: boolean }) {
  const [fait, setFait] = useState<"join" | "snooze" | null>(null);
  const retour = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (fait) retour.current?.focus();
  }, [fait]);
  return (
    <>
      {ouverte && !fait && <Invitation onFait={setFait} />}
      {/* Le focus y est posé après le rendu (effet) : la phrase est lue une fois, à l'arrivée. */}
      {fait && (
        <p
          ref={retour}
          tabIndex={-1}
          className="m-0 mt-6 rounded-2xl border border-encre/10 bg-white p-5 text-sm text-encre-douce focus:outline-2 focus:outline-prune"
          data-testid="directory-invite-done"
        >
          {fait === "join" ? (
            <>
              Tu apparais maintenant dans l'annuaire. Ajoute une photo, ta ville et tes compétences pour qu'on te trouve facilement.{" "}
              <Link to="/member/profile" className="font-semibold text-prune underline">
                Compléter ma fiche
              </Link>
            </>
          ) : (
            "C'est noté, on te le reproposera dans un mois."
          )}
        </p>
      )}
    </>
  );
}

// L'invitation à rejoindre l'annuaire : s'y ajouter d'un clic, ou dans un mois.
function Invitation({ onFait }: { onFait: (geste: "join" | "snooze") => void }) {
  const geste = useInvitationAnnuaire(onFait);
  return (
    <section
      className="mt-6 flex flex-col gap-4 rounded-2xl border border-l-4 border-encre/10 border-l-feuille-600 bg-white p-5 sm:flex-row sm:items-center"
      data-testid="directory-invite"
    >
      <div className="min-w-0 flex-1">
        <h2 className="m-0 text-base font-semibold text-encre">Tu n'es pas encore dans l'annuaire</h2>
        <p className="m-0 mt-0.5 text-sm text-texte-discret">
          Ajoute-toi pour que les autres membres te trouvent par tes compétences et ta région. Tu pourras compléter ta fiche ou te retirer à tout moment depuis
          Mon Profil.
        </p>
        {geste.isError && (
          <p role="alert" className="m-0 mt-2 text-sm font-bold text-ton-erreur">
            Ça n'a pas marché. Réessaie dans un instant.
          </p>
        )}
      </div>
      <div className="flex flex-none flex-wrap items-center gap-2">
        <button
          type="button"
          aria-disabled={geste.isPending || undefined}
          onClick={() => !geste.isPending && geste.mutate("snooze")}
          className="min-h-11 rounded-xl px-4 text-sm font-semibold text-texte-discret hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune"
          data-testid="directory-invite-snooze"
        >
          Plus tard
        </button>
        <button
          type="button"
          aria-disabled={geste.isPending || undefined}
          onClick={() => !geste.isPending && geste.mutate("join")}
          className="min-h-11 rounded-xl bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-prune"
          data-testid="directory-invite-join"
        >
          M'ajouter à l'annuaire
        </button>
      </div>
    </section>
  );
}
