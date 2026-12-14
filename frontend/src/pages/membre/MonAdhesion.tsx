import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { MOTIVATION_MAX, useFullMemberRequest, useMemberMembership, type Adhesion, type Assemblee } from "../../api/memberMembership";
import { useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { Avis, EnteteProfil, boutonPlein, champ, erreursDe, focus, messageDe, refusMembre } from "./ProfilCommun";

// « Mon adhésion », le troisième onglet de « Mon profil » (Espace Membre v2),
// d'après la v1 /my/membership (`my_semisto/membership/show`) : pour chaque
// adhésion à l'association, le statut (adhérent ou effectif), les dates, la
// cotisation et le lien pour la régler, puis « devenir membre effectif » ; et
// les Assemblées Générales des périodes où la personne était effective.

export function MonAdhesion() {
  const requete = useMemberMembership();
  const h1 = useRef<HTMLHeadingElement>(null);
  const m = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(m ? "mon-adhesion" : echec ? "mon-adhesion-echec" : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-xl flex-col gap-6 pb-10" data-testid="mon-adhesion">
      <div>
        <EnteteProfil h1={h1} courant="membership" carte />
      </div>
      {echec ? (
        (refusMembre(code, "Ton adhésion vit dans l'Espace Membre, réservé aux membres de l'association.") ?? (
          <Echec quoi="ton adhésion" requete={requete} testId="membership-echec" />
        ))
      ) : !m ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de ton adhésion…
        </p>
      ) : (
        <>
          <p className="m-0 text-sm text-texte-discret">Ton adhésion à Semisto et les Assemblées Générales de l'association.</p>
          {m.enrollments.map((e) => (
            <CarteAdhesion key={e.id} e={e} peutDemander={m.can_request} plusieurs={m.enrollments.length > 1} />
          ))}
          {m.assemblies.length > 0 && <Assemblees liste={m.assemblies} />}
        </>
      )}
    </div>
  );
}

const carte = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";

function Pastille({ children, ton }: { children: string; ton: "vert" | "prune" }) {
  return (
    <span
      className={`rounded-full px-2.5 py-0.5 text-xs font-semibold ${ton === "vert" ? "bg-[#2D6A4F]/10 text-[#2D6A4F]" : "bg-tuile-lavande text-prune"}`}
      data-testid="membership-type"
    >
      {children}
    </span>
  );
}

function CarteAdhesion({ e, peutDemander, plusieurs }: { e: Adhesion; peutDemander: boolean; plusieurs: boolean }) {
  const titre = useId();
  // L'avis vit dans la carte : il survit au bloc « Devenir membre effectif »,
  // qui disparaît quand l'adhésion relue est déjà effective.
  const [annonce, annoncer] = useAnnouncer();
  const titreCarte = useRef<HTMLHeadingElement>(null);
  const [rendreTitre, setRendreTitre] = useState(0);
  useEffect(() => {
    if (!rendreTitre || e.effectif_request) return;
    setRendreTitre(0);
    titreCarte.current?.focus();
  }, [rendreTitre, e.effectif_request]);
  return (
    <section className={carte} aria-labelledby={titre} data-testid="membership-card">
      <div className="flex min-w-0 items-start gap-3">
        <span aria-hidden="true" className="flex h-10 w-10 flex-none items-center justify-center rounded-xl bg-[#2D6A4F]/10 text-[#2D6A4F]">
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <path d="M12 21v-9" />
            <path d="M12 12c0-4 3-7 8-7 0 5-3 8-8 7z" />
            <path d="M12 14c0-3-2.5-5.5-7-5.5 0 4 2.5 6.5 7 5.5z" />
          </svg>
        </span>
        <div className="min-w-0">
          <h2 ref={titreCarte} tabIndex={-1} id={titre} className="m-0 font-display text-xl text-[#1B4332] focus:outline-none">
            Mon adhésion{plusieurs && e.hub ? ` · ${e.hub}` : ""}
          </h2>
          <div className="mt-1.5 flex flex-wrap items-center gap-2">
            <Pastille ton={e.type === "effectif" ? "vert" : "prune"}>{e.type_label}</Pastille>
            {e.hub && <span className="text-xs text-texte-discret">{e.hub}</span>}
          </div>
          {(e.joined_on || e.effectif_since) && (
            <dl className="m-0 mt-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-texte-discret">
              {e.joined_on && (
                <div className="flex gap-1" data-testid="member-since">
                  <dt>Membre depuis le</dt>
                  <dd className="m-0 font-medium text-encre">{e.joined_on}</dd>
                </div>
              )}
              {e.effectif_since && (
                <div className="flex gap-1" data-testid="effectif-since">
                  <dt>Effectif depuis le</dt>
                  <dd className="m-0 font-medium text-encre">{e.effectif_since}</dd>
                </div>
              )}
            </dl>
          )}
        </div>
      </div>

      <p className="m-0 mt-3 text-sm text-encre-douce [overflow-wrap:anywhere]" data-testid="membership-fee">
        {e.fee}
      </p>
      {e.pay && (
        <a href={e.pay.url} className={`${boutonPlein} mt-3 no-underline`} data-testid="pay-fee">
          <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <path d="M15 3h6v6" />
            <path d="M10 14 21 3" />
            <path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6" />
          </svg>
          {e.pay.label}
        </a>
      )}

      {e.effectif_request && (
        <DevenirEffectif
          e={e}
          demande={e.effectif_request}
          peutDemander={peutDemander}
          annoncer={annoncer}
          versTitre={() => setRendreTitre((n) => n + 1)}
        />
      )}
      <Avis texte={annonce} testId="effectif-annonce" />
    </section>
  );
}

function DevenirEffectif({
  e,
  demande,
  peutDemander,
  annoncer,
  versTitre,
}: {
  e: Adhesion;
  demande: { pending: string | null };
  peutDemander: boolean;
  annoncer: (texte: string) => void;
  versTitre: () => void;
}) {
  const envoyer = useFullMemberRequest();
  const [motivation, setMotivation] = useState("");
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  // Le refus de la motivation est porté par son champ, qui prend le focus.
  const [erreurMotivation, setErreurMotivation] = useState<{ texte: string; n: number } | null>(null);
  const bouton = useRef<HTMLButtonElement>(null);
  const champMotivation = useRef<HTMLTextAreaElement>(null);
  const enAttente = useRef<HTMLParagraphElement>(null);
  const [rendreAttente, setRendreAttente] = useState(0);
  const id = useId();

  // Un refus prend le focus de son bouton, pour qu'on l'entende et qu'on puisse réessayer.
  useEffect(() => {
    if (refus) bouton.current?.focus();
  }, [refus]);
  useEffect(() => {
    if (erreurMotivation) champMotivation.current?.focus();
  }, [erreurMotivation]);
  // Demande envoyée, ou qui existait déjà : le formulaire laisse place à la
  // demande en attente, qui reçoit le focus (sinon il tomberait sur la page).
  useEffect(() => {
    if (!demande.pending || !rendreAttente) return;
    setRendreAttente(0);
    enAttente.current?.focus();
  }, [demande.pending, rendreAttente]);

  const demander = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoyer.isPending) return;
    setRefus(null);
    envoyer.mutate(
      { enrollment_id: e.id, motivation },
      {
        onSuccess: (r) => {
          setErreurMotivation(null);
          setRendreAttente((n) => n + 1);
          annoncer(r.notice);
        },
        onError: (x) => {
          const texte = messageDe(x, "Ta demande n'a pas pu être envoyée. Réessaie dans un instant.");
          const champMotif = erreursDe(x).motivation;
          const code = x instanceof ApiError ? x.code : null;
          if (champMotif) {
            setErreurMotivation((v) => ({ texte: champMotif, n: (v?.n ?? 0) + 1 }));
            annoncer(`Ta demande n'est pas envoyée : ${champMotif.charAt(0).toLowerCase()}${champMotif.slice(1)}`);
          } else if (code === "request_pending") {
            // L'adhésion se relit (le crochet s'en charge) : l'avis le dit, hors du formulaire qui s'en va.
            setRendreAttente((n) => n + 1);
            annoncer(texte);
          } else if (code === "already_effectif") {
            // Relue, l'adhésion est effective : tout ce bloc s'en va, le focus
            // passe au titre de la carte et l'avis de la carte le dit.
            versTitre();
            annoncer(texte);
          } else {
            setErreurMotivation(null);
            setRefus((v) => ({ texte, n: (v?.n ?? 0) + 1 }));
          }
        },
      },
    );
  };

  return (
    <div className="mt-4 border-t border-encre/10 pt-4">
      <h3 className="m-0 text-sm font-semibold text-encre">Devenir membre effectif</h3>
      <p className="m-0 mt-1 text-sm text-texte-discret">
        Les membres effectifs votent à l'Assemblée Générale et participent à la gouvernance de l'association. Les personnes rémunérées par Semisto
        sont invitées à le devenir.
      </p>
      {demande.pending ? (
        <p ref={enAttente} tabIndex={-1} className="m-0 mt-3 flex items-start gap-1.5 text-sm font-medium text-[#2D6A4F] focus:outline-none" data-testid="effectif-pending">
          <svg aria-hidden="true" className="mt-0.5 flex-none" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <circle cx="12" cy="12" r="9" />
            <path d="M12 7v5l3 2" />
          </svg>
          <span>{demande.pending}</span>
        </p>
      ) : peutDemander ? (
        <form onSubmit={demander} className="mt-3 flex flex-col gap-3" data-testid="effectif-request-form">
          <div>
            <label htmlFor={`${id}-motivation`} className="mb-1.5 block text-sm font-medium text-encre-douce">
              Ta motivation (facultatif)
            </label>
            <textarea
              ref={champMotivation}
              id={`${id}-motivation`}
              rows={2}
              value={motivation}
              maxLength={MOTIVATION_MAX}
              onChange={(ev) => setMotivation(ev.target.value)}
              placeholder="Un mot pour l'AG : pourquoi as-tu envie de t'impliquer ?"
              aria-describedby={erreurMotivation ? `${id}-compte ${id}-erreur` : `${id}-compte`}
              aria-invalid={erreurMotivation ? true : undefined}
              className={`${champ} ${erreurMotivation ? "border-danger-700" : "border-encre/14"}`}
              data-testid="effectif-motivation"
            />
            <p id={`${id}-compte`} className="m-0 mt-1.5 text-xs text-texte-discret">
              {motivation.length} / {MOTIVATION_MAX} caractères
            </p>
            {erreurMotivation && (
              <p id={`${id}-erreur`} className="m-0 mt-1.5 text-sm font-semibold text-ton-erreur" data-testid="effectif-motivation-erreur">
                {erreurMotivation.texte}
              </p>
            )}
          </div>
          {refus && (
            <p key={refus.n} role="alert" className="m-0 text-sm font-semibold text-ton-erreur" data-testid="effectif-request-error">
              {refus.texte}
            </p>
          )}
          <div>
            <button ref={bouton} type="submit" aria-disabled={envoyer.isPending || undefined} className={boutonPlein} data-testid="effectif-request-submit">
              {envoyer.isPending ? "Envoi…" : "Devenir membre effectif"}
            </button>
          </div>
        </form>
      ) : (
        <p className="m-0 mt-3 text-sm text-texte-discret" data-testid="effectif-impersonation">
          En prise d'identité, la demande ne se dépose pas au nom de la personne.
        </p>
      )}
    </div>
  );
}

function Assemblees({ liste }: { liste: Assemblee[] }) {
  const titre = useId();
  return (
    <section className={carte} aria-labelledby={titre} data-testid="assemblies-card">
      <div className="flex min-w-0 items-start gap-3">
        <span aria-hidden="true" className="flex h-10 w-10 flex-none items-center justify-center rounded-xl bg-tuile-lavande text-prune">
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <rect x="3" y="5" width="18" height="16" rx="2" />
            <path d="M16 3v4M8 3v4M3 11h18" />
          </svg>
        </span>
        <div className="min-w-0">
          <h2 id={titre} className="m-0 font-display text-xl text-[#1B4332]">
            Assemblées Générales
          </h2>
          <p className="m-0 mt-0.5 text-sm text-texte-discret">Les AG de tes périodes de membre effectif : ouvre-les pour voir le PV et les documents.</p>
        </div>
      </div>
      <ul className="m-0 mt-4 list-none divide-y divide-loam-900/10 p-0">
        {liste.map((a) => (
          <li key={a.id} data-testid="assembly-item">
            <Link to={`/member/assemblies/${a.id}`} className={`-mx-2 flex min-h-11 items-center gap-3 rounded-xl px-2 py-3 no-underline hover:bg-[#2D6A4F]/[0.04] ${focus}`} data-testid="assembly-link">
              <span className="min-w-0 flex-1">
                <span className="block text-sm font-medium text-[#1B4332] [overflow-wrap:anywhere]">
                  {a.date}
                  {a.title && " · "}
                  {a.title && <span className="font-normal text-texte-discret">{a.title}</span>}
                </span>
                {a.documents && (
                  <span className="mt-0.5 block text-xs text-texte-discret">
                    <span className="sr-only">, </span>
                    {a.documents}
                  </span>
                )}
              </span>
              <svg aria-hidden="true" className="flex-none text-loam-400" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                <path d="m9 6 6 6-6 6" />
              </svg>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}
