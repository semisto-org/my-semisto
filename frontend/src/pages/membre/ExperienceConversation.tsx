import { useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEcrireAuRelais, useFilExperience, type FilExperience } from "../../api/memberExperience";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/herbier.css";

// Le fil relais avec UN inscrit, d'après l'écran My Semisto
// (my_semisto/experience/conversation) : les messages dans les deux sens (le
// texte gardé, les pièces jointes transmises par e-mail seulement), puis le
// formulaire pour lui écrire. Aucune adresse n'apparaît.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const champ = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const bouton = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce disabled:cursor-not-allowed disabled:opacity-50 ${focus}`;

export function ExperienceConversation() {
  const { id, relayId } = useParams();
  const requete = useFilExperience(id, relayId);
  const titre = useRef<HTMLHeadingElement>(null);
  const f = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  useFocusALArrivee(f ? `fil-${relayId}` : refus?.status === 403 ? "reserve" : requete.isError ? "erreur" : null, titre);

  if (refus?.status === 404 && refus.code !== "no_member" && !f) return <Introuvable />;

  const sessionTo = f ? f.back.href.replace(/^\/app/, "") : `/member/experience/${id ?? ""}`;
  const retour = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Semisto Experience", to: "/member/experience" },
        { libelle: f?.back.label ?? "Session", to: sessionTo },
        { libelle: f?.title ?? "Messages" },
      ]}
    />
  );

  if (!f)
    return (
      <div className="hb-page mx-auto flex max-w-3xl flex-col gap-4 pb-10">
        {retour}
        <h1 ref={titre} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          Messages
        </h1>
        {refus?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${carte}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refus?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${carte}`} data-testid="experience-reserve">
            Semisto Experience est réservé aux membres de l'association.
          </p>
        ) : echecInitial(requete) ? (
          <Echec quoi="ce fil de messages" requete={requete} testId="experience-fil-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des messages…
          </p>
        )}
      </div>
    );

  return (
    <div className="hb-page mx-auto flex max-w-3xl flex-col gap-5 pb-10" data-testid="experience-fil">
      {retour}
      <header>
        <h1 ref={titre} tabIndex={-1} className={`m-0 text-3xl [overflow-wrap:anywhere] focus:outline-none ${serif}`}>
          {f.title}
        </h1>
        <p className="m-0 mt-1 text-sm text-texte-discret">{f.subtitle}</p>
      </header>
      <section className={`${carte} p-6`} aria-label="Messages échangés" data-testid="experience-messages">
        {f.messages.length > 0 ? (
          <ol className="m-0 flex list-none flex-col gap-4 p-0">
            {f.messages.map((m) => {
              const recu = m.direction === "to_trainer";
              return (
                <li
                  key={m.id}
                  className={`rounded-2xl border border-encre/7 p-4 ${recu ? "mr-8 bg-fond-vide/60" : "ml-8 bg-white"}`}
                  data-testid="experience-message"
                  data-direction={m.direction}
                >
                  <p className="m-0 flex flex-wrap items-baseline justify-between gap-2 text-xs text-texte-discret">
                    <span className={`font-semibold ${recu ? "text-[#B01A19]" : "text-[#2D6A4F]"}`}>{m.author}</span>
                    <span>{m.date}</span>
                  </p>
                  {m.subject && <p className="m-0 mt-1 text-sm font-medium text-encre [overflow-wrap:anywhere]">{m.subject}</p>}
                  <p className="m-0 mt-1 whitespace-pre-line text-sm text-encre-douce [overflow-wrap:anywhere]">{m.body}</p>
                  {m.attachments && <p className="m-0 mt-2 text-xs text-texte-discret">{m.attachments}</p>}
                </li>
              );
            })}
          </ol>
        ) : (
          <p className="m-0 text-sm text-texte-discret">{f.empty}</p>
        )}
      </section>
      <Ecrire f={f} />
    </div>
  );
}

function refusDe(err: unknown) {
  const e = err instanceof ApiError ? (err.details.error as { message?: unknown; fields?: unknown } | undefined) : undefined;
  return {
    texte: typeof e?.message === "string" ? e.message : "Le message n'est pas parti : réessaie dans un instant.",
    champs: Array.isArray(e?.fields) ? (e.fields as string[]) : [],
  };
}

function Ecrire({ f }: { f: FilExperience }) {
  const { id, relayId } = useParams();
  const uid = useId();
  const objet = useRef<HTMLInputElement>(null);
  const message = useRef<HTMLTextAreaElement>(null);
  const envoyerBouton = useRef<HTMLButtonElement>(null);
  const [sujet, setSujet] = useState("");
  const [corps, setCorps] = useState("");
  const [invalides, setInvalides] = useState<string[]>([]);
  const [erreur, setErreur, erreurN] = useAlertText();
  const [annonce, annoncer] = useAnnouncer();
  const ecrire = useEcrireAuRelais(id, relayId);
  const form = f.form;

  const refuser = (texte: string, champs: string[]) => {
    setInvalides(champs);
    setErreur(texte);
    (champs.includes("subject") ? objet : champs.includes("body") ? message : envoyerBouton).current?.focus();
  };

  const envoyer = async (ev: FormEvent) => {
    ev.preventDefault();
    if (ecrire.isPending) return;
    if (!corps.trim()) return refuser("Écris un message.", ["body"]);
    setInvalides([]);
    setErreur(null);
    try {
      const r = await ecrire.mutateAsync({ subject: sujet.trim(), body: corps.trim() });
      setSujet("");
      setCorps("");
      annoncer(r.notice);
      message.current?.focus();
    } catch (err) {
      const { texte, champs } = refusDe(err);
      refuser(texte, champs);
    }
  };

  const decrit = (champ: string) => (invalides.includes(champ) && erreur ? `${uid}-erreur` : undefined);

  return (
    <section className={`${carte} p-6`} aria-labelledby={`${uid}-titre`} data-testid="experience-ecrire">
      <h2 id={`${uid}-titre`} className={`m-0 text-xl ${serif}`}>
        {form.title}
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">{form.hint}</p>
      {form.no_email ? (
        <p className="m-0 mt-4 text-sm font-semibold text-encre-douce" data-testid="experience-sans-email">
          {form.no_email}
        </p>
      ) : (
        <form className="mt-4 flex flex-col gap-3" onSubmit={envoyer} noValidate>
          <div>
            <label htmlFor={`${uid}-objet`} className="text-sm font-medium text-encre-douce">
              {form.subject_label}
            </label>
            <input
              ref={objet}
              id={`${uid}-objet`}
              value={sujet}
              onChange={(v) => setSujet(v.target.value)}
              maxLength={160}
              aria-invalid={invalides.includes("subject") || undefined}
              aria-describedby={decrit("subject")}
              className={champ}
            />
          </div>
          <div>
            <label htmlFor={`${uid}-message`} className="text-sm font-medium text-encre-douce">
              {form.body_label}
            </label>
            <textarea
              ref={message}
              id={`${uid}-message`}
              value={corps}
              onChange={(v) => setCorps(v.target.value)}
              rows={6}
              required
              aria-invalid={invalides.includes("body") || undefined}
              aria-describedby={decrit("body")}
              className={champ}
            />
          </div>
          {erreur && (
            <p key={erreurN} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
              {erreur}
            </p>
          )}
          <div>
            <button ref={envoyerBouton} type="submit" aria-disabled={ecrire.isPending || undefined} className={bouton}>
              {form.send_label}
            </button>
          </div>
        </form>
      )}
      <p role="status" className="sr-only" data-testid="experience-fil-annonce">
        {annonce}
      </p>
    </section>
  );
}
