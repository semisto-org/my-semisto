import { useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import { useEncoderFrais, useFraisExperience, useRetirerFrais, type FraisExperience } from "../../api/memberExperience";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/herbier.css";

// Les frais du formateur pour une session, d'après l'écran My Semisto
// (my_semisto/experience/expenses) : ses frais encodés (un frais se retire tant
// que la comptabilité ne l'a pas traité), les frais prévus de sa proposition,
// et le formulaire pour en encoder un avec son justificatif.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const champ = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const bouton = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;

// La borne de la v1 (`ExperienceController#create_expense`) : une image ou un PDF de 15 Mo au plus.
const JUSTIFICATIF_MAX = 15 * 1024 * 1024;
const justificatifValide = (f: File) => f.size <= JUSTIFICATIF_MAX && (f.type.startsWith("image/") || f.type === "application/pdf");

const PHRASES = {
  planned_cost: "Dis à quel frais prévu il correspond, ou choisis « Un frais non prévu ».",
  amount: "Indique le montant payé.",
  document: "Joins le justificatif (photo ou PDF).",
  document_invalid: "Le justificatif doit être une image ou un PDF de 15 Mo au plus.",
};

function refusDe(err: unknown, repli: string) {
  const e = err instanceof ApiError ? (err.details.error as { message?: unknown; fields?: unknown } | undefined) : undefined;
  return {
    texte: typeof e?.message === "string" ? e.message : repli,
    champs: Array.isArray(e?.fields) ? (e.fields as string[]) : [],
  };
}

export function ExperienceFrais() {
  const { id } = useParams();
  const requete = useFraisExperience(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const f = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  const [annonce, annoncer] = useAnnouncer();
  useFocusALArrivee(f ? `frais-${id}` : refus?.status === 403 ? "reserve" : requete.isError ? "erreur" : null, titre);

  if (refus?.status === 404 && refus.code !== "no_member" && !f) return <Introuvable />;

  const sessionTo = f ? f.back.href.replace(/^\/app/, "") : `/member/experience/${id ?? ""}`;
  const retour = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Semisto Experience", to: "/member/experience" },
        { libelle: f?.back.label ?? "Session", to: sessionTo },
        { libelle: "Frais" },
      ]}
    />
  );

  if (!f)
    return (
      <div className="hb-page mx-auto flex max-w-5xl flex-col gap-4 pb-10">
        {retour}
        <h1 ref={titre} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          Frais
        </h1>
        {refus?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${carte}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refus?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${carte}`} data-testid="experience-reserve">
            Semisto Experience est réservé aux membres de l'association.
          </p>
        ) : echecInitial(requete) ? (
          <Echec quoi="tes frais" requete={requete} testId="experience-frais-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des frais…
          </p>
        )}
      </div>
    );

  return (
    <div className="hb-page mx-auto flex max-w-5xl flex-col gap-5 pb-10" data-testid="experience-frais">
      {retour}
      <header>
        <h1 ref={titre} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          {f.title}
        </h1>
        <p className="m-0 mt-1 text-sm text-texte-discret [overflow-wrap:anywhere]">{f.subtitle}</p>
      </header>
      <div className="grid items-start gap-5 lg:grid-cols-[1fr_22rem]">
        <MesFrais f={f} annoncer={annoncer} />
        <Encoder f={f} annoncer={annoncer} />
      </div>
      <p role="status" className="sr-only" data-testid="experience-frais-annonce">
        {annonce}
      </p>
    </div>
  );
}

function MesFrais({ f, annoncer }: { f: FraisExperience; annoncer: (t: string) => void }) {
  const { id } = useParams();
  const uid = useId();
  const titre = useRef<HTMLHeadingElement>(null);
  const boutons = useRef(new Map<number, HTMLButtonElement>());
  const [ouvert, setOuvert] = useState<number | null>(null);
  const [erreur, setErreur, erreurN] = useAlertText();
  const retirer = useRetirerFrais(id);

  const confirmer = async (expenseId: number) => {
    if (retirer.isPending) return;
    setErreur(null);
    try {
      const r = await retirer.mutateAsync(expenseId);
      setOuvert(null);
      annoncer(r.notice);
      titre.current?.focus();
    } catch (err) {
      setOuvert(null);
      setErreur(refusDe(err, "Le frais n'est pas retiré : réessaie dans un instant.").texte);
      boutons.current.get(expenseId)?.focus();
    }
  };

  return (
    <section className={`${carte} p-6`} aria-labelledby={`${uid}-titre`} data-testid="experience-mes-frais">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 ref={titre} id={`${uid}-titre`} tabIndex={-1} className={`m-0 text-xl focus:outline-none ${serif}`}>
          {f.mine_title}
        </h2>
        <p className="m-0 text-sm text-texte-discret" data-testid="experience-frais-total">
          {f.total}
        </p>
      </div>
      {erreur && (
        <p key={erreurN} role="alert" className="m-0 mt-3 text-sm font-semibold text-alerte">
          {erreur}
        </p>
      )}
      {f.items.length > 0 ? (
        <ul className="m-0 mt-4 list-none divide-y divide-encre/7 p-0 text-sm">
          {f.items.map((e) => (
            <li key={e.id} className="flex flex-col gap-2 py-3" data-testid="experience-frais-ligne">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div className="min-w-0">
                  <p className="m-0 font-medium text-encre [overflow-wrap:anywhere]">
                    {e.name}
                    {e.unplanned && (
                      <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-[#B01A19]" data-testid="experience-frais-non-prevu">
                        {e.unplanned}
                      </span>
                    )}
                  </p>
                  <p className="m-0 mt-0.5 text-xs text-texte-discret [overflow-wrap:anywhere]">{e.meta}</p>
                </div>
                <div className="flex items-center gap-3">
                  <span className="font-semibold text-encre">{e.amount}</span>
                  {e.can_destroy && (
                    <button
                      ref={(b) => {
                        if (b) boutons.current.set(e.id, b);
                        else boutons.current.delete(e.id);
                      }}
                      type="button"
                      aria-expanded={ouvert === e.id}
                      aria-label={`${f.destroy_label} « ${e.name} »`}
                      onClick={() => setOuvert(ouvert === e.id ? null : e.id)}
                      className={`inline-flex min-h-11 items-center rounded-lg px-2 text-xs font-semibold text-encre-douce hover:text-[#B01A19] ${focus}`}
                    >
                      {f.destroy_label}
                    </button>
                  )}
                </div>
              </div>
              {ouvert === e.id && (
                <ConfirmationEnLigne
                  texte={f.destroy_confirm}
                  libelle={f.destroy_label}
                  danger
                  envoi={retirer.isPending}
                  nommeeParLaQuestion
                  onConfirmer={() => void confirmer(e.id)}
                  onAnnuler={() => {
                    setOuvert(null);
                    boutons.current.get(e.id)?.focus();
                  }}
                  testId="experience-frais-confirmation"
                />
              )}
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 mt-4 text-sm text-texte-discret">{f.none}</p>
      )}
      {f.planned.length > 0 && (
        <>
          <h3 className="m-0 mt-6 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">{f.planned_title}</h3>
          <ul className="m-0 mt-2 list-none space-y-1 p-0 text-sm text-encre-douce">
            {f.planned.map((p) => (
              <li key={p}>{p}</li>
            ))}
          </ul>
        </>
      )}
      <p className="m-0 mt-4 text-xs text-texte-discret">{f.cap_hint}</p>
    </section>
  );
}

function Encoder({ f, annoncer }: { f: FraisExperience; annoncer: (t: string) => void }) {
  const { id } = useParams();
  const uid = useId();
  const form = f.form;
  const vide = { planned_cost: "", name: "", supplier: "", invoice_date: form.date_default, amount: "" };
  const [v, setV] = useState(vide);
  const [fichier, setFichier] = useState<File | null>(null);
  const [envoiFichier, setEnvoiFichier] = useState(false);
  const [invalides, setInvalides] = useState<string[]>([]);
  const [erreur, setErreur, erreurN] = useAlertText();
  const champs = {
    planned_cost: useRef<HTMLSelectElement>(null),
    amount: useRef<HTMLInputElement>(null),
    invoice_date: useRef<HTMLInputElement>(null),
    document: useRef<HTMLInputElement>(null),
  };
  const envoyerBouton = useRef<HTMLButtonElement>(null);
  const encoder = useEncoderFrais(id);
  const occupe = envoiFichier || encoder.isPending;

  const refuser = (texte: string, noms: string[]) => {
    setInvalides(noms);
    setErreur(texte);
    const premier = (["planned_cost", "invoice_date", "amount", "document"] as const).find((n) => noms.includes(n));
    (premier ? champs[premier] : envoyerBouton).current?.focus();
  };

  const envoyer = async (ev: FormEvent) => {
    ev.preventDefault();
    if (occupe) return;
    const refus: [string, string][] = [];
    if (!v.planned_cost) refus.push(["planned_cost", PHRASES.planned_cost]);
    if (!v.amount.trim()) refus.push(["amount", PHRASES.amount]);
    if (!fichier) refus.push(["document", PHRASES.document]);
    else if (!justificatifValide(fichier)) refus.push(["document", PHRASES.document_invalid]);
    if (refus.length)
      return refuser(
        refus.map(([, t]) => t).join(" "),
        refus.map(([n]) => n),
      );

    setInvalides([]);
    setErreur(null);
    try {
      setEnvoiFichier(true);
      const document = await envoyerFichier(fichier!, { hubId: null, usage: "expense_receipt" });
      setEnvoiFichier(false);
      const r = await encoder.mutateAsync({ ...v, amount: v.amount.trim(), document });
      setV(vide);
      setFichier(null);
      if (champs.document.current) champs.document.current.value = "";
      annoncer(r.notice);
      envoyerBouton.current?.focus();
    } catch (err) {
      setEnvoiFichier(false);
      const { texte, champs: noms } = refusDe(err, "Le frais n'est pas encodé : réessaie dans un instant.");
      refuser(texte, noms);
    }
  };

  const decrit = (nom: string) => (invalides.includes(nom) && erreur ? `${uid}-erreur` : undefined);
  const maj = (nom: keyof typeof vide) => (e: { target: { value: string } }) => setV((avant) => ({ ...avant, [nom]: e.target.value }));
  const etiquette = "text-sm font-medium text-encre-douce";

  return (
    <section className={`${carte} p-6`} aria-labelledby={`${uid}-titre`} data-testid="experience-encoder-frais">
      <h2 id={`${uid}-titre`} className={`m-0 text-xl ${serif}`}>
        {form.title}
      </h2>
      <form className="mt-4 flex flex-col gap-3" onSubmit={envoyer} noValidate>
        <div>
          <label htmlFor={`${uid}-prevu`} className={etiquette}>
            {form.planned_label} <span aria-hidden="true">*</span>
          </label>
          <select
            ref={champs.planned_cost}
            id={`${uid}-prevu`}
            value={v.planned_cost}
            onChange={maj("planned_cost")}
            required
            aria-invalid={invalides.includes("planned_cost") || undefined}
            aria-describedby={decrit("planned_cost")}
            className={champ}
          >
            <option value="">{form.choose}</option>
            {form.options.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        </div>
        <div>
          <label htmlFor={`${uid}-libelle`} className={etiquette}>
            {form.name_label}
          </label>
          <input
            id={`${uid}-libelle`}
            value={v.name}
            onChange={maj("name")}
            maxLength={120}
            placeholder={form.name_placeholder}
            aria-invalid={invalides.includes("name") || undefined}
            className={champ}
          />
        </div>
        <div>
          <label htmlFor={`${uid}-fournisseur`} className={etiquette}>
            {form.supplier_label}
          </label>
          <input id={`${uid}-fournisseur`} value={v.supplier} onChange={maj("supplier")} maxLength={120} className={champ} />
        </div>
        <div className="grid grid-cols-1 gap-3">
          <div>
            <label htmlFor={`${uid}-date`} className={etiquette}>
              {form.date_label}
            </label>
            <input
              ref={champs.invoice_date}
              id={`${uid}-date`}
              type="date"
              value={v.invoice_date}
              onChange={maj("invoice_date")}
              aria-invalid={invalides.includes("invoice_date") || undefined}
              aria-describedby={decrit("invoice_date")}
              className={champ}
            />
          </div>
          <div>
            <label htmlFor={`${uid}-montant`} className={etiquette}>
              {form.amount_label} <span aria-hidden="true">*</span>
            </label>
            <input
              ref={champs.amount}
              id={`${uid}-montant`}
              value={v.amount}
              onChange={maj("amount")}
              inputMode="decimal"
              placeholder="0,00"
              required
              aria-invalid={invalides.includes("amount") || undefined}
              aria-describedby={decrit("amount")}
              className={champ}
            />
          </div>
        </div>
        <div>
          <label htmlFor={`${uid}-justificatif`} className={etiquette}>
            {form.document_label} <span aria-hidden="true">*</span>
          </label>
          <input
            ref={champs.document}
            id={`${uid}-justificatif`}
            type="file"
            accept="image/*,application/pdf"
            required
            onChange={(e) => setFichier(e.target.files?.[0] ?? null)}
            aria-invalid={invalides.includes("document") || undefined}
            aria-describedby={decrit("document")}
            className={`mt-1.5 block min-h-11 w-full rounded-lg text-sm text-encre-douce file:mr-3 file:min-h-11 file:cursor-pointer file:rounded-lg file:border-0 file:bg-tuile-lavande file:px-4 file:font-semibold file:text-encre-douce ${focus}`}
          />
        </div>
        <p className="m-0 text-xs text-texte-discret">{form.unplanned_hint}</p>
        {erreur && (
          <p key={erreurN} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <button ref={envoyerBouton} type="submit" aria-disabled={occupe || undefined} className={bouton}>
            {form.submit_label}
          </button>
          <span role="status" className="text-sm text-texte-discret" data-testid="experience-frais-envoi">
            {envoiFichier ? "Envoi du justificatif…" : ""}
          </span>
        </div>
      </form>
    </section>
  );
}
