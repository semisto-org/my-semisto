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
          className="m-0 mt-6 rounded-2xl border border-loam-900/10 bg-white p-5 text-sm text-loam-700 focus:outline-2 focus:outline-brand-600"
          data-testid="directory-invite-done"
        >
          {fait === "join" ? (
            <>
              Tu apparais maintenant dans l'annuaire. Ajoute une photo, ta ville et tes compétences pour qu'on te trouve facilement.{" "}
              <Link to="/member/profile" className="font-semibold text-brand-700 underline">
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
      className="mt-6 flex flex-col gap-4 rounded-2xl border border-l-4 border-loam-900/10 border-l-feuille-600 bg-white p-5 sm:flex-row sm:items-center"
      data-testid="directory-invite"
    >
      <div className="min-w-0 flex-1">
        <h2 className="m-0 text-base font-semibold text-loam-900">Tu n'es pas encore dans l'annuaire</h2>
        <p className="m-0 mt-0.5 text-sm text-loam-600">
          Ajoute-toi pour que les autres membres te trouvent par tes compétences et ta région. Tu pourras compléter ta fiche ou te retirer à tout moment depuis
          Mon Profil.
        </p>
        {geste.isError && (
          <p role="alert" className="m-0 mt-2 text-sm font-bold text-danger-700">
            Ça n'a pas marché. Réessaie dans un instant.
          </p>
        )}
      </div>
      <div className="flex flex-none flex-wrap items-center gap-2">
        <button
          type="button"
          aria-disabled={geste.isPending || undefined}
          onClick={() => !geste.isPending && geste.mutate("snooze")}
          className="min-h-11 rounded-xl px-4 text-sm font-semibold text-loam-600 hover:bg-loam-100 focus-visible:outline-2 focus-visible:outline-brand-600"
          data-testid="directory-invite-snooze"
        >
          Plus tard
        </button>
        <button
          type="button"
          aria-disabled={geste.isPending || undefined}
          onClick={() => !geste.isPending && geste.mutate("join")}
          className="min-h-11 rounded-xl bg-brand-600 px-4 text-sm font-semibold text-white hover:bg-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600"
          data-testid="directory-invite-join"
        >
          M'ajouter à l'annuaire
        </button>
      </div>
    </section>
  );
}
