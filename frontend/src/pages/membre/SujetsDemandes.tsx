import { useRef, useState } from "react";
import { Link } from "react-router";
import { refusCarnet, useDemander, useDemandes, useGesteDemande, type DemandeOuverte } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { CarnetsFermes, carte, lienDiscret, RetourAuxCarnets, TitreDeCarnets, useFocusApresRendu } from "./carnetsCommun";
import { FormulaireSujet } from "./FormulaireSujet";

// Les sujets demandés, d'après l'écran My Semisto (my_semisto/carnet_requests/index) :
// les sujets sur lesquels des membres aimeraient lire un carnet. Chacun vote
// pour ceux qui l'intéressent, les plus demandés montent ; on retire sa demande
// tant que personne d'autre n'a voté. En bas, ceux déjà réalisés.

export function SujetsDemandes() {
  const requete = useDemandes();
  const demander = useDemander();
  const titre = useRef<HTMLHeadingElement>(null);
  const resume = useRef<HTMLElement>(null);
  const replie = useRef<HTMLDetailsElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const [cleFormulaire, setCleFormulaire] = useState(0);
  const [succes, setSucces] = useState<string | null>(null);
  const [annonce, annoncer] = useAnnouncer();
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const d = requete.data;
  useFocusALArrivee(d ? "demandes" : echecInitial(requete) ? "erreur" : null, titre);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="carnet-requests">
      <RetourAuxCarnets />
      <TitreDeCarnets
        titre="Sujets demandés"
        h1={titre}
        intro="Les sujets sur lesquels des membres aimeraient lire un carnet. Vote pour ceux qui t'intéressent : les plus demandés montent, et l'équipe sait quoi chercher. Tu connais le sujet ? Propose ton carnet."
      />
      {!d ? (
        echecInitial(requete) ? (
          <CarnetsFermes requete={requete} quoi="les sujets demandés" />
        ) : (
          <p role="status" className="m-0 text-loam-600">
            Chargement des sujets…
          </p>
        )
      ) : (
        <>
          <p className="m-0">
            <Link to="/member/notebooks/propose" className="inline-flex min-h-11 items-center font-semibold text-brand-700 underline">
              Proposer un carnet
            </Link>
          </p>
          {succes && (
            <p className="m-0 rounded-xl bg-success-50 px-4 py-3 text-sm font-semibold text-success-700" data-testid="carnet-request-sent">
              {succes}
            </p>
          )}
          {alerte && (
            <p key={cleAlerte} role="alert" className="m-0 rounded-xl bg-danger-50 px-4 py-3 text-sm font-semibold text-danger-700">
              {alerte}
            </p>
          )}
          <details
            ref={replie}
            className={carte}
            open={ouvert}
            onToggle={(e) => setOuvert((e.target as HTMLDetailsElement).open)}
            data-testid="carnet-request-new"
          >
            <summary ref={resume} className="min-h-11 cursor-pointer py-2 text-sm font-semibold text-brand-700">
              Demander un sujet
            </summary>
            <div className="mt-4">
              <FormulaireSujet
                key={cleFormulaire}
                hubs={d.hubs}
                testId="carnet-request-form"
                enCours={demander.isPending}
                libelles={{
                  sujet: "Le sujet",
                  exemple: "Ex. Tailler un jeune fruitier les trois premières années",
                  descriptif: "Descriptif",
                  aide: "Ce que tu aimerais y trouver : tes questions, ton contexte.",
                  bouton: "Demander ce sujet",
                }}
                envoyer={(corps) =>
                  demander.mutateAsync(corps).then((r) => {
                    // Replié comme après la redirection de la v1 (le DOM aussi, si
                    // le navigateur n'a pas signalé l'ouverture par `toggle`).
                    setOuvert(false);
                    if (replie.current) replie.current.open = false;
                    setCleFormulaire((n) => n + 1);
                    setSucces(r.message ?? null);
                    annoncer(r.message ?? "");
                    resume.current?.focus();
                  })
                }
              />
            </div>
          </details>

          {d.ouvertes.length === 0 ? (
            <p className="m-0 rounded-xl border border-dashed border-loam-200 px-4 py-8 text-center text-sm text-loam-600" data-testid="carnet-requests-empty">
              Aucun sujet demandé pour l'instant. Lance le premier avec « Demander un sujet ».
            </p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="carnet-requests-list">
              {d.ouvertes.map((demande) => (
                <Demande key={demande.id} demande={demande} annoncer={annoncer} alerter={setAlerte} apresRetrait={() => titre.current?.focus()} />
              ))}
            </ul>
          )}

          {d.realisees.length > 0 && (
            <section className="mt-6" aria-labelledby="sujets-realises" data-testid="carnet-requests-fulfilled">
              <h2 id="sujets-realises" className="m-0 text-2xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)]">
                Déjà réalisés
              </h2>
              <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0">
                {d.realisees.map((r) => (
                  <li key={r.id} className="flex flex-wrap items-baseline gap-x-2 text-sm text-loam-700">
                    <span className="font-medium text-loam-800">{r.titre}</span>
                    {r.carnet && (
                      <>
                        <span aria-hidden="true">→</span>
                        <Link to={`/member/notebooks/${r.carnet.id}`} className="inline-flex min-h-11 items-center font-medium text-brand-700 hover:underline">
                          <span className="sr-only">Lire le carnet </span>
                          {r.carnet.titre}
                        </Link>
                      </>
                    )}
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}
      <p role="status" className="sr-only" data-testid="carnet-requests-announce">
        {annonce}
      </p>
    </div>
  );
}

function Demande({
  demande,
  annoncer,
  alerter,
  apresRetrait,
}: {
  demande: DemandeOuverte;
  annoncer: (t: string) => void;
  alerter: (t: string | null) => void;
  apresRetrait: () => void;
}) {
  const geste = useGesteDemande();
  const [confirmer, setConfirmer] = useState(false);
  // Après une confirmation refermée (annulée ou refusée), « Retirer ma demande »
  // revient : il reprend le focus une fois remonté.
  const { lier, focaliser } = useFocusApresRendu<"retirer">();
  const titreId = `demande-${demande.id}-titre`;

  const faire = (quoi: "voter" | "retirer_vote" | "retirer") => {
    if (geste.isPending) return;
    alerter(null);
    geste.mutate(
      { quoi, id: demande.id },
      {
        onSuccess: (r) => {
          annoncer(r.message ?? (quoi === "voter" ? `Ton vote est compté pour « ${demande.titre} ».` : `Ton vote est retiré de « ${demande.titre} ».`));
          // La demande retirée quitte la liste : le focus revient au titre de la page.
          if (quoi === "retirer") apresRetrait();
        },
        onError: (e) => {
          setConfirmer(false);
          alerter(refusCarnet(e).message);
          if (quoi === "retirer") focaliser("retirer");
        },
      },
    );
  };

  return (
    <li className={`${carte} flex gap-4`} data-testid="carnet-request" aria-labelledby={titreId}>
      <button
        type="button"
        aria-pressed={demande.vote}
        aria-disabled={geste.isPending || undefined}
        onClick={() => faire(demande.vote ? "retirer_vote" : "voter")}
        className={`flex min-h-11 w-16 flex-none flex-col items-center justify-center gap-0.5 rounded-xl border py-2 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-brand-600 ${
          demande.vote ? "border-brand-600 bg-brand-50 text-brand-700" : "border-loam-200 text-loam-700 hover:border-brand-600 hover:text-brand-700"
        }`}
        data-testid="carnet-request-vote"
      >
        <Pouce />
        <span aria-hidden="true" data-testid="carnet-request-votes">
          {demande.votes}
        </span>
        {/* Un nom qui ne change pas : aria-pressed dit si mon vote est posé. */}
        <span className="sr-only">
          Je veux le lire aussi : « {demande.titre} », {demande.votes} {demande.votes <= 1 ? "vote" : "votes"}
        </span>
      </button>
      <div className="min-w-0 flex-1">
        <h2 id={titreId} className="m-0 break-words text-base font-semibold text-loam-800 [overflow-wrap:anywhere]" data-testid="carnet-request-title">
          {demande.titre}
        </h2>
        <p className="m-0 mt-0.5 text-xs text-loam-600">{demande.demandee}</p>
        {demande.description_html && <RichText html={demande.description_html} className="mt-2 text-sm text-loam-700" />}
        {demande.retirer &&
          (confirmer ? (
            <div className="mt-2">
              <ConfirmationEnLigne
                texte="Retirer ta demande ?"
                libelle="Retirer ma demande"
                danger
                envoi={geste.isPending}
                testId="carnet-request-withdraw-confirm"
                onConfirmer={() => faire("retirer")}
                onAnnuler={() => {
                  setConfirmer(false);
                  focaliser("retirer");
                }}
              />
            </div>
          ) : (
            <button ref={lier("retirer")} type="button" className={`${lienDiscret} mt-1 -ml-2`} onClick={() => setConfirmer(true)} data-testid="carnet-request-withdraw">
              Retirer ma demande<span className="sr-only"> « {demande.titre} »</span>
            </button>
          ))}
      </div>
    </li>
  );
}

function Pouce() {
  return (
    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M7 10v12M15 5.88 14 10h5.83a2 2 0 0 1 1.92 2.56l-2.33 8A2 2 0 0 1 17.5 22H4a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2h2.76a2 2 0 0 0 1.79-1.11L12 2a3.13 3.13 0 0 1 3 3.88Z" />
    </svg>
  );
}
