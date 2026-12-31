import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { longDay } from "../../api/academyExperience";
import { useSendLink, useInvite, useNewLink, useTrainerPage, type Trainer, type Invitation } from "../../api/academyExperienceSettings";
import { useMe } from "../../api/me";
import { button as buttonClass, PaneFrame, card as cardClass, focus, errorMessages, Refusal, useFocusAfter } from "./ExperienceShared";

// Semisto Experience, les formateur·rices invité·es, d'après l'écran v1
// `/academio/experience/trainers` : inviter un contact de l'annuaire Academy ou
// une personne nouvelle, puis, pour chacun·e, son adhésion, ses propositions
// en cours, son lien personnel à copier ou à envoyer par email, et un nouveau
// lien qui coupe l'ancien.

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const subtleLinkClass = `inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`;

export function ExperienceTrainers() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const page = useTrainerPage(lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const [isOpen, setOpen] = useState(false);
  const [announcement, setAnnouncement] = useState("");
  const focusOn = useFocusAfter([page.data]);
  const p = page.data;

  const open = () => setOpen(true);
  const close = () => {
    setOpen(false);
    window.requestAnimationFrame(() => (trigger.current ?? title.current)?.focus());
  };

  return (
    <PaneFrame
      title="Formateur·rices Semisto Experience"
      breadcrumb="Formateur·rices"
      active="trainers"
      what="des formateur·rices"
      lens={lens}
      query={page}
      announcement={announcement}
      titleRef={title}
      action={
        <button ref={trigger} type="button" aria-expanded={isOpen} aria-controls="formateur-inviter" onClick={() => (isOpen ? close() : open())} className={`${buttonClass} bg-encre text-white`}>
          Inviter un·e formateur·rice
        </button>
      }
    >
      {p && (
        <>
          <PublicLink publicPage={p.public_link} />
          {isOpen && (
            <Invite
              candidates={p.candidates}
              close={close}
              invitee={(id, name) => {
                setOpen(false);
                setAnnouncement(`${name} est invité·e. Copie son lien ou envoie-le par email.`);
                focusOn(`formateur-${id}`);
              }}
            />
          )}
          {p.trainers.length === 0 ? (
            <section aria-labelledby="formateurs-vide" className={`${cardClass} p-6`}>
              <h2 id="formateurs-vide" className="m-0 text-xl font-black text-encre">
                Aucun·e formateur·rice invité·e
              </h2>
              <p className="mb-3 mt-2 text-encre-douce">
                Invite un contact de l'annuaire Academy ou une personne nouvelle : son lien personnel lui permettra de proposer une activité.
              </p>
              {!isOpen && (
                <button type="button" onClick={open} className={`${buttonClass} bg-encre text-white`}>
                  Inviter un·e formateur·rice
                </button>
              )}
            </section>
          ) : (
            <ul aria-label="Formateur·rices invité·es" className={`${cardClass} m-0 list-none divide-y divide-encre/10 p-0`}>
              {p.trainers.map((f) => (
                <Row key={f.id} f={f} announce={setAnnouncement} focus={focusOn} />
              ))}
            </ul>
          )}
        </>
      )}
    </PaneFrame>
  );
}

// La page publique à diffuser (2026-12-22) : un seul lien pour toutes et tous,
// où l'on voit le calendrier et où l'on demande son lien personnel.
function PublicLink({ publicPage }: { publicPage: string }) {
  const [copied, setCopy] = useState<"" | "ok" | "echec">("");
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(publicPage);
      setCopy("ok");
    } catch {
      setCopy("echec");
    }
  };
  return (
    <section aria-labelledby="lien-public-titre" className={`${cardClass} flex flex-col gap-3 p-4 sm:p-5`}>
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
          value={publicPage}
          onFocus={(e) => e.currentTarget.select()}
          className={`min-h-11 min-w-0 grow basis-60 rounded-xl border border-filet-champ bg-white px-3 font-mono text-xs ${focus}`}
        />
        <button type="button" onClick={() => void copy()} className={`${buttonClass} border border-encre/20 text-encre`}>
          {copied === "ok" ? "Lien copié" : "Copier le lien"}
        </button>
        <a href={publicPage} target="_blank" rel="noreferrer" className={subtleLinkClass}>
          Voir la page
        </a>
      </div>
      {copied === "echec" && <p className="m-0 text-sm text-alerte">Copie impossible : sélectionne le lien et copie-le à la main.</p>}
    </section>
  );
}

function Invite({ candidates: candidates, close: close, invitee: guest }: { candidates: { id: number; name: string }[]; close: () => void; invitee: (id: number, name: string) => void }) {
  const invitee = useInvite();
  const title = useRef<HTMLHeadingElement>(null);
  const firstNameRef = useRef<HTMLInputElement>(null);
  const emailRef = useRef<HTMLInputElement>(null);
  const [contact, setContact] = useState(candidates[0] ? String(candidates[0].id) : "");
  const [fresh, setNew] = useState({ first_name: "", last_name: "", email: "" });
  const [missing, setMissing] = useState<"first_name" | "email" | null>(null);
  const [error, setError] = useState<{ key: "annuaire" | "nouveau"; messages: string[] } | null>(null);
  useEffect(() => title.current?.focus(), []);

  const send = (key: "annuaire" | "nouveau", v: Invitation) => {
    if (invitee.isPending) return;
    setError(null);
    invitee.mutate(v, {
      onSuccess: (r) => guest(r.experience_trainer.id, r.experience_trainer.name),
      onError: (e) => setError({ key: key, messages: errorMessages(e, "L'invitation n'est pas partie. Réessaie.") }),
    });
  };

  const fromDirectory = (e: FormEvent) => {
    e.preventDefault();
    if (contact) send("annuaire", { contact_id: Number(contact) });
  };

  const newPerson = (e: FormEvent) => {
    e.preventDefault();
    const empty = !fresh.first_name.trim() ? "first_name" : !fresh.email.trim() ? "email" : null;
    setMissing(empty);
    if (empty) {
      (empty === "first_name" ? firstNameRef : emailRef).current?.focus();
      return;
    }
    send("nouveau", { first_name: fresh.first_name.trim(), last_name: fresh.last_name.trim(), email: fresh.email.trim() });
  };

  const failure = (key: "annuaire" | "nouveau") =>
    error?.key === key && (
      <Refusal>
        Pas invité·e : {error.messages.join(" ")}
      </Refusal>
    );

  return (
    <section id="formateur-inviter" aria-labelledby="formateur-inviter-titre" className={`${cardClass} flex flex-col gap-5 p-4 sm:p-6`}>
      <h2 id="formateur-inviter-titre" ref={title} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
        Inviter un·e formateur·rice
      </h2>
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        {candidates.length > 0 && (
          <form onSubmit={fromDirectory} aria-labelledby="inviter-annuaire" className="flex min-w-0 flex-col gap-3">
            <h3 id="inviter-annuaire" className="m-0 text-lg font-bold text-encre">
              Depuis l'annuaire Academy
            </h3>
            <label htmlFor="inviter-contact" className={labelClass}>
              Contact
            </label>
            <select id="inviter-contact" value={contact} onChange={(e) => setContact(e.target.value)} className={fieldClass}>
              {candidates.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
            <div className="flex flex-wrap items-center gap-3">
              <button type="submit" aria-disabled={invitee.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
                Inviter
              </button>
              {failure("annuaire")}
            </div>
          </form>
        )}
        <form onSubmit={newPerson} noValidate aria-labelledby="inviter-nouveau" className="flex min-w-0 flex-col gap-3">
          <h3 id="inviter-nouveau" className="m-0 text-lg font-bold text-encre">
            Une personne nouvelle
          </h3>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor="inviter-prenom" className={labelClass}>
                Prénom
              </label>
              <input
                ref={firstNameRef}
                id="inviter-prenom"
                required
                aria-required="true"
                aria-invalid={missing === "first_name" || undefined}
                aria-describedby={missing === "first_name" ? "inviter-prenom-erreur" : undefined}
                autoComplete="off"
                value={fresh.first_name}
                onChange={(e) => setNew({ ...fresh, first_name: e.target.value })}
                className={fieldClass}
              />
              {missing === "first_name" && (
                <p id="inviter-prenom-erreur" className="m-0 text-sm font-bold text-alerte">
                  Prénom : à remplir.
                </p>
              )}
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor="inviter-nom" className={labelClass}>
                Nom
              </label>
              <input id="inviter-nom" autoComplete="off" value={fresh.last_name} onChange={(e) => setNew({ ...fresh, last_name: e.target.value })} className={fieldClass} />
            </div>
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor="inviter-email" className={labelClass}>
              Email
            </label>
            <input
              ref={emailRef}
              id="inviter-email"
              type="email"
              required
              aria-required="true"
              aria-invalid={missing === "email" || undefined}
              aria-describedby={missing === "email" ? "inviter-email-erreur" : undefined}
              autoComplete="off"
              value={fresh.email}
              onChange={(e) => setNew({ ...fresh, email: e.target.value })}
              className={fieldClass}
            />
            {missing === "email" && (
              <p id="inviter-email-erreur" className="m-0 text-sm font-bold text-alerte">
                Email : à remplir.
              </p>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={invitee.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
              Inviter
            </button>
            {failure("nouveau")}
          </div>
        </form>
      </div>
      <button type="button" onClick={close} className={`${subtleLinkClass} self-start`}>
        Annuler
      </button>
    </section>
  );
}

const BADGE: Record<Trainer["membership"]["key"], string> = {
  member: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  requested: "bg-tuile-ble text-ton-attention ring-ton-attention/20",
  none: "bg-fond-vide text-encre-douce ring-encre/10",
};

function Row({ f, announce, focus: focusOn }: { f: Trainer; announce: (s: string) => void; focus: (id: string) => void }) {
  const send = useSendLink();
  const fresh = useNewLink();
  const [copied, setCopy] = useState<"" | "ok" | "echec">("");
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<{ key: "envoi" | "lien"; message: string } | null>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(f.link);
      setCopy("ok");
    } catch {
      setCopy("echec");
    }
  };

  const sendLink = () => {
    if (send.isPending) return;
    setError(null);
    send.mutate(f.id, {
      onSuccess: () => announce(`Lien envoyé à ${f.email}.`),
      onError: (e) =>
        setError({
          key: "envoi",
          message:
            e instanceof ApiError && e.code === "trainer_without_email"
              ? "Pas envoyé : pas d'email. Copie le lien et transmets-le."
              : "Pas envoyé : le lien n'est pas parti. Réessaie.",
        }),
    });
  };

  const regenerate = () => {
    if (fresh.isPending) return;
    setError(null);
    fresh.mutate(f.id, {
      onSuccess: () => {
        setConfirm(false);
        setCopy("");
        announce(`Nouveau lien pour ${f.name} : l'ancien ne fonctionne plus.`);
        focusOn(`formateur-lien-${f.id}`);
      },
      onError: () => setError({ key: "lien", message: "Pas de nouveau lien : l'ancien fonctionne toujours. Réessaie." }),
    });
  };

  return (
    <li className="flex flex-col gap-3 px-4 py-4 sm:px-5">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <h2 id={`formateur-${f.id}`} tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          {f.name}
        </h2>
        <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${BADGE[f.membership.key]}`}>{f.membership.label}</span>
        {f.proposals_label && <span className="text-sm text-texte-discret">{f.proposals_label}</span>}
      </div>
      <p className="m-0 break-words text-sm text-texte-discret">
        {f.email ?? "Pas d'email : copie le lien et transmets-le."}
        {f.invitation_sent_on && ` · lien envoyé le ${longDay(f.invitation_sent_on)}`}
      </p>
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor={`formateur-lien-${f.id}`} className="sr-only">
          Lien personnel de {f.name}
        </label>
        <input
          id={`formateur-lien-${f.id}`}
          type="text"
          readOnly
          value={f.link}
          onFocus={(e) => e.currentTarget.select()}
          className={`min-h-11 min-w-0 grow basis-60 rounded-xl border border-filet-champ bg-white px-3 font-mono text-xs ${focus}`}
        />
        <button type="button" onClick={() => void copy()} aria-label={copied === "ok" ? undefined : `Copier le lien de ${f.name}`} className={`${buttonClass} border border-encre/20 text-encre`}>
          {copied === "ok" ? "Lien copié" : "Copier le lien"}
        </button>
        {f.email && (
          <button
            type="button"
            onClick={sendLink}
            aria-disabled={send.isPending || undefined}
            aria-label={`Envoyer par email à ${f.name}`}
            className={`${buttonClass} border border-encre/20 text-encre`}
          >
            {send.isPending ? "Envoi…" : "Envoyer par email"}
          </button>
        )}
        {!confirm && (
          <button
            ref={trigger}
            id={`formateur-nouveau-lien-${f.id}`}
            type="button"
            onClick={() => {
              setConfirm(true);
              setError(null);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            aria-label={`Nouveau lien pour ${f.name}`}
            className={`${buttonClass} text-texte-discret hover:bg-survol-liste`}
          >
            Nouveau lien
          </button>
        )}
        <p role="status" className={copied === "echec" ? "m-0 basis-full text-sm font-semibold text-encre" : "sr-only"}>
          {copied === "ok" ? `Lien de ${f.name} copié.` : copied === "echec" ? "Le lien n'a pas pu être copié : sélectionne-le dans le champ." : ""}
        </p>
        {error?.key === "envoi" && <Refusal>{error.message}</Refusal>}
      </div>
      {confirm && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            L'ancien lien de {f.name} cessera de fonctionner. Continuer ?
          </p>
          <button type="button" onClick={regenerate} aria-disabled={fresh.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
            {fresh.isPending ? "Nouveau lien…" : "Donner un nouveau lien"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              setError(null);
              window.requestAnimationFrame(() => trigger.current?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
          {error?.key === "lien" && <Refusal>{error.message}</Refusal>}
        </div>
      )}
    </li>
  );
}
