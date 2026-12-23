import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { jourLong } from "../../api/academyExperience";
import { useEnvoyerLien, useInviter, useNouveauLien, usePageFormateurs, type Formateur, type Invitation } from "../../api/academyExperienceReglages";
import { useMe } from "../../api/me";
import { bouton, CadreVolet, carte, focus, messagesErreur, Refus, useFocusApres } from "./ExperienceCommun";

// Semisto Experience, les formateur·rices invité·es, d'après l'écran v1
// `/academio/experience/trainers` : inviter un contact de l'annuaire Academy ou
// une personne nouvelle, puis, pour chacun·e, son adhésion, ses propositions
// en cours, son lien personnel à copier ou à envoyer par email, et un nouveau
// lien qui coupe l'ancien.

const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const etiquette = "text-sm font-bold text-encre";
const lienDiscret = `inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`;

export function ExperienceFormateurs() {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageFormateurs(lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const [annonce, setAnnonce] = useState("");
  const focaliser = useFocusApres([page.data]);
  const p = page.data;

  const ouvrir = () => setOuvert(true);
  const fermer = () => {
    setOuvert(false);
    window.requestAnimationFrame(() => (declencheur.current ?? titre.current)?.focus());
  };

  return (
    <CadreVolet
      titre="Formateur·rices Semisto Experience"
      miette="Formateur·rices"
      actif="trainers"
      quoi="des formateur·rices"
      lentille={lentille}
      requete={page}
      annonce={annonce}
      titreRef={titre}
      action={
        <button ref={declencheur} type="button" aria-expanded={ouvert} aria-controls="formateur-inviter" onClick={() => (ouvert ? fermer() : ouvrir())} className={`${bouton} bg-encre text-white`}>
          Inviter un·e formateur·rice
        </button>
      }
    >
      {p && (
        <>
          <LienPublic pagePublique={p.lien_public} />
          {ouvert && (
            <Inviter
              candidats={p.candidats}
              fermer={fermer}
              invite={(id, nom) => {
                setOuvert(false);
                setAnnonce(`${nom} est invité·e. Copie son lien ou envoie-le par email.`);
                focaliser(`formateur-${id}`);
              }}
            />
          )}
          {p.formateurs.length === 0 ? (
            <section aria-labelledby="formateurs-vide" className={`${carte} p-6`}>
              <h2 id="formateurs-vide" className="m-0 text-xl font-black text-encre">
                Aucun·e formateur·rice invité·e
              </h2>
              <p className="mb-3 mt-2 text-encre-douce">
                Invite un contact de l'annuaire Academy ou une personne nouvelle : son lien personnel lui permettra de proposer une activité.
              </p>
              {!ouvert && (
                <button type="button" onClick={ouvrir} className={`${bouton} bg-encre text-white`}>
                  Inviter un·e formateur·rice
                </button>
              )}
            </section>
          ) : (
            <ul aria-label="Formateur·rices invité·es" className={`${carte} m-0 list-none divide-y divide-encre/10 p-0`}>
              {p.formateurs.map((f) => (
                <Ligne key={f.id} f={f} annoncer={setAnnonce} focaliser={focaliser} />
              ))}
            </ul>
          )}
        </>
      )}
    </CadreVolet>
  );
}

// La page publique à diffuser (2026-12-22) : un seul lien pour toutes et tous,
// où l'on voit le calendrier et où l'on demande son lien personnel.
function LienPublic({ pagePublique }: { pagePublique: string }) {
  const [copie, setCopie] = useState<"" | "ok" | "echec">("");
  const copier = async () => {
    try {
      await navigator.clipboard.writeText(pagePublique);
      setCopie("ok");
    } catch {
      setCopie("echec");
    }
  };
  return (
    <section aria-labelledby="lien-public-titre" className={`${carte} flex flex-col gap-3 p-4 sm:p-5`}>
      <div className="flex flex-col gap-1">
        <h2 id="lien-public-titre" className="m-0 text-lg font-bold text-encre">
          Lien à diffuser
        </h2>
        <p className="m-0 text-sm text-texte-discret">
          Une page publique pour toute personne qui voudrait donner une initiation : elle y voit le calendrier, les thèmes de saison et ce qui est déjà pris, puis reçoit son lien personnel par email.
        </p>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor="lien-public" className="sr-only">
          Lien de la page publique
        </label>
        <input
          id="lien-public"
          type="text"
          readOnly
          value={pagePublique}
          onFocus={(e) => e.currentTarget.select()}
          className={`min-h-11 min-w-0 grow basis-60 rounded-xl border border-filet-champ bg-white px-3 font-mono text-xs ${focus}`}
        />
        <button type="button" onClick={() => void copier()} className={`${bouton} border border-encre/20 text-encre`}>
          {copie === "ok" ? "Lien copié" : "Copier le lien"}
        </button>
        <a href={pagePublique} target="_blank" rel="noreferrer" className={lienDiscret}>
          Voir la page
        </a>
      </div>
      {copie === "echec" && <p className="m-0 text-sm text-alerte">Copie impossible : sélectionne le lien et copie-le à la main.</p>}
    </section>
  );
}

function Inviter({ candidats, fermer, invite }: { candidats: { id: number; nom: string }[]; fermer: () => void; invite: (id: number, nom: string) => void }) {
  const inviter = useInviter();
  const titre = useRef<HTMLHeadingElement>(null);
  const prenomRef = useRef<HTMLInputElement>(null);
  const emailRef = useRef<HTMLInputElement>(null);
  const [contact, setContact] = useState(candidats[0] ? String(candidats[0].id) : "");
  const [nouveau, setNouveau] = useState({ first_name: "", last_name: "", email: "" });
  const [manque, setManque] = useState<"first_name" | "email" | null>(null);
  const [erreur, setErreur] = useState<{ cle: "annuaire" | "nouveau"; messages: string[] } | null>(null);
  useEffect(() => titre.current?.focus(), []);

  const envoyer = (cle: "annuaire" | "nouveau", v: Invitation) => {
    if (inviter.isPending) return;
    setErreur(null);
    inviter.mutate(v, {
      onSuccess: (r) => invite(r.experience_trainer.id, r.experience_trainer.name),
      onError: (e) => setErreur({ cle, messages: messagesErreur(e, "L'invitation n'est pas partie. Réessaie.") }),
    });
  };

  const depuisAnnuaire = (e: FormEvent) => {
    e.preventDefault();
    if (contact) envoyer("annuaire", { contact_id: Number(contact) });
  };

  const personneNouvelle = (e: FormEvent) => {
    e.preventDefault();
    const vide = !nouveau.first_name.trim() ? "first_name" : !nouveau.email.trim() ? "email" : null;
    setManque(vide);
    if (vide) {
      (vide === "first_name" ? prenomRef : emailRef).current?.focus();
      return;
    }
    envoyer("nouveau", { first_name: nouveau.first_name.trim(), last_name: nouveau.last_name.trim(), email: nouveau.email.trim() });
  };

  const echec = (cle: "annuaire" | "nouveau") =>
    erreur?.cle === cle && (
      <Refus>
        Pas invité·e : {erreur.messages.join(" ")}
      </Refus>
    );

  return (
    <section id="formateur-inviter" aria-labelledby="formateur-inviter-titre" className={`${carte} flex flex-col gap-5 p-4 sm:p-6`}>
      <h2 id="formateur-inviter-titre" ref={titre} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
        Inviter un·e formateur·rice
      </h2>
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        {candidats.length > 0 && (
          <form onSubmit={depuisAnnuaire} aria-labelledby="inviter-annuaire" className="flex min-w-0 flex-col gap-3">
            <h3 id="inviter-annuaire" className="m-0 text-lg font-bold text-encre">
              Depuis l'annuaire Academy
            </h3>
            <label htmlFor="inviter-contact" className={etiquette}>
              Contact
            </label>
            <select id="inviter-contact" value={contact} onChange={(e) => setContact(e.target.value)} className={champ}>
              {candidats.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.nom}
                </option>
              ))}
            </select>
            <div className="flex flex-wrap items-center gap-3">
              <button type="submit" aria-disabled={inviter.isPending || undefined} className={`${bouton} bg-encre text-white`}>
                Inviter
              </button>
              {echec("annuaire")}
            </div>
          </form>
        )}
        <form onSubmit={personneNouvelle} noValidate aria-labelledby="inviter-nouveau" className="flex min-w-0 flex-col gap-3">
          <h3 id="inviter-nouveau" className="m-0 text-lg font-bold text-encre">
            Une personne nouvelle
          </h3>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor="inviter-prenom" className={etiquette}>
                Prénom
              </label>
              <input
                ref={prenomRef}
                id="inviter-prenom"
                required
                aria-required="true"
                aria-invalid={manque === "first_name" || undefined}
                aria-describedby={manque === "first_name" ? "inviter-prenom-erreur" : undefined}
                autoComplete="off"
                value={nouveau.first_name}
                onChange={(e) => setNouveau({ ...nouveau, first_name: e.target.value })}
                className={champ}
              />
              {manque === "first_name" && (
                <p id="inviter-prenom-erreur" className="m-0 text-sm font-bold text-alerte">
                  Prénom : à remplir.
                </p>
              )}
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor="inviter-nom" className={etiquette}>
                Nom
              </label>
              <input id="inviter-nom" autoComplete="off" value={nouveau.last_name} onChange={(e) => setNouveau({ ...nouveau, last_name: e.target.value })} className={champ} />
            </div>
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor="inviter-email" className={etiquette}>
              Email
            </label>
            <input
              ref={emailRef}
              id="inviter-email"
              type="email"
              required
              aria-required="true"
              aria-invalid={manque === "email" || undefined}
              aria-describedby={manque === "email" ? "inviter-email-erreur" : undefined}
              autoComplete="off"
              value={nouveau.email}
              onChange={(e) => setNouveau({ ...nouveau, email: e.target.value })}
              className={champ}
            />
            {manque === "email" && (
              <p id="inviter-email-erreur" className="m-0 text-sm font-bold text-alerte">
                Email : à remplir.
              </p>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={inviter.isPending || undefined} className={`${bouton} bg-encre text-white`}>
              Inviter
            </button>
            {echec("nouveau")}
          </div>
        </form>
      </div>
      <button type="button" onClick={fermer} className={`${lienDiscret} self-start`}>
        Annuler
      </button>
    </section>
  );
}

const PASTILLE: Record<Formateur["adhesion"]["cle"], string> = {
  member: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  requested: "bg-tuile-ble text-ton-attention ring-ton-attention/20",
  none: "bg-fond-vide text-encre-douce ring-encre/10",
};

function Ligne({ f, annoncer, focaliser }: { f: Formateur; annoncer: (s: string) => void; focaliser: (id: string) => void }) {
  const envoyer = useEnvoyerLien();
  const nouveau = useNouveauLien();
  const [copie, setCopie] = useState<"" | "ok" | "echec">("");
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<{ cle: "envoi" | "lien"; message: string } | null>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);

  const copier = async () => {
    try {
      await navigator.clipboard.writeText(f.lien);
      setCopie("ok");
    } catch {
      setCopie("echec");
    }
  };

  const envoyerLien = () => {
    if (envoyer.isPending) return;
    setErreur(null);
    envoyer.mutate(f.id, {
      onSuccess: () => annoncer(`Lien envoyé à ${f.email}.`),
      onError: (e) =>
        setErreur({
          cle: "envoi",
          message:
            e instanceof ApiError && e.code === "trainer_without_email"
              ? "Pas envoyé : pas d'email. Copie le lien et transmets-le."
              : "Pas envoyé : le lien n'est pas parti. Réessaie.",
        }),
    });
  };

  const regenerer = () => {
    if (nouveau.isPending) return;
    setErreur(null);
    nouveau.mutate(f.id, {
      onSuccess: () => {
        setConfirmer(false);
        setCopie("");
        annoncer(`Nouveau lien pour ${f.nom} : l'ancien ne fonctionne plus.`);
        focaliser(`formateur-lien-${f.id}`);
      },
      onError: () => setErreur({ cle: "lien", message: "Pas de nouveau lien : l'ancien fonctionne toujours. Réessaie." }),
    });
  };

  return (
    <li className="flex flex-col gap-3 px-4 py-4 sm:px-5">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <h2 id={`formateur-${f.id}`} tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          {f.nom}
        </h2>
        <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${PASTILLE[f.adhesion.cle]}`}>{f.adhesion.libelle}</span>
        {f.propositions_libelle && <span className="text-sm text-texte-discret">{f.propositions_libelle}</span>}
      </div>
      <p className="m-0 break-words text-sm text-texte-discret">
        {f.email ?? "Pas d'email : copie le lien et transmets-le."}
        {f.invitation_envoyee_le && ` · lien envoyé le ${jourLong(f.invitation_envoyee_le)}`}
      </p>
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor={`formateur-lien-${f.id}`} className="sr-only">
          Lien personnel de {f.nom}
        </label>
        <input
          id={`formateur-lien-${f.id}`}
          type="text"
          readOnly
          value={f.lien}
          onFocus={(e) => e.currentTarget.select()}
          className={`min-h-11 min-w-0 grow basis-60 rounded-xl border border-filet-champ bg-white px-3 font-mono text-xs ${focus}`}
        />
        <button type="button" onClick={() => void copier()} aria-label={copie === "ok" ? undefined : `Copier le lien de ${f.nom}`} className={`${bouton} border border-encre/20 text-encre`}>
          {copie === "ok" ? "Lien copié" : "Copier le lien"}
        </button>
        {f.email && (
          <button
            type="button"
            onClick={envoyerLien}
            aria-disabled={envoyer.isPending || undefined}
            aria-label={`Envoyer par email à ${f.nom}`}
            className={`${bouton} border border-encre/20 text-encre`}
          >
            {envoyer.isPending ? "Envoi…" : "Envoyer par email"}
          </button>
        )}
        {!confirmer && (
          <button
            ref={declencheur}
            id={`formateur-nouveau-lien-${f.id}`}
            type="button"
            onClick={() => {
              setConfirmer(true);
              setErreur(null);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            aria-label={`Nouveau lien pour ${f.nom}`}
            className={`${bouton} text-texte-discret hover:bg-survol-liste`}
          >
            Nouveau lien
          </button>
        )}
        <p role="status" className={copie === "echec" ? "m-0 basis-full text-sm font-semibold text-encre" : "sr-only"}>
          {copie === "ok" ? `Lien de ${f.nom} copié.` : copie === "echec" ? "Le lien n'a pas pu être copié : sélectionne-le dans le champ." : ""}
        </p>
        {erreur?.cle === "envoi" && <Refus>{erreur.message}</Refus>}
      </div>
      {confirmer && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            L'ancien lien de {f.nom} cessera de fonctionner. Continuer ?
          </p>
          <button type="button" onClick={regenerer} aria-disabled={nouveau.isPending || undefined} className={`${bouton} bg-encre text-white`}>
            {nouveau.isPending ? "Nouveau lien…" : "Donner un nouveau lien"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              setErreur(null);
              window.requestAnimationFrame(() => declencheur.current?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
          {erreur?.cle === "lien" && <Refus>{erreur.message}</Refus>}
        </div>
      )}
    </li>
  );
}
