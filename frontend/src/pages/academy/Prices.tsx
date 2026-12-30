import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useParams } from "react-router";
import { usePriceAction, usePrice, type OtherRate, type RateFields, type PricePage } from "../../api/academyPrice";
import { ApiError } from "../../api/client";
import { SessionHeader } from "./SessionHeader";
import { SessionThread } from "./Attendances";
import {
  help as helpClass,
  Block,
  button as buttonClass,
  Field,
  danger,
  subtle as subtleClass,
  TITLE_ERROR,
  AMOUNT_ERROR,
  QUOTA_ERROR,
  RATE_ERROR,
  Done,
  readNumber,
  main as mainClass,
  Refusal,
  secondary as secondaryClass,
  check,
  toField,
  type Act,
  type Echo,
  type Errors,
} from "./PriceShared";
import { CalculationBlock } from "./PriceCalculation";
import { PackBlock } from "./PricePacks";

// Le « Prix » d'une session Academy, d'après la section « Prix » de l'écran v1
// `/projects/:id/training/edit` : le prix de base (le premier tarif de la
// session, celui que facturent l'inscription publique, le dû et les codes
// promo), son acompte, la TVA et l'intitulé lu sur le formulaire d'inscription,
// puis les autres tarifs (enfant, bourse…), les packs d'inscription et le calcul
// du prix depuis les coûts. Chaque formulaire s'enregistre à son bouton.

// Ce que la v1 dit après chaque geste (`flash.academio_activities`, `flash.participant_categories`).
const UPDATED = "Activité mise à jour.";
const ADDED = "Catégorie ajoutée.";
const RATE_TO_DAY = "Tarif mis à jour.";

export function failureMessage(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : son prix ne se change pas d'ici.";
    const error = (e.details as { error?: { message?: string; messages?: string[] } }).error;
    if (e.code === "tariff_not_removable" && error?.message) return error.message;
    if (e.code === "price_estimate_incomplete") return "Le calcul ne donne pas encore de prix : il manque des coûts ou le nombre de participant·es visé·es.";
    if (e.code === "invalid") {
      const messages = error?.messages ?? [];
      return messages.length ? `Pas enregistré : ${messages.join(", ")}.` : "Pas enregistré : un champ n'est pas valide.";
    }
    if (e.status === 404) return "Ce que tu modifies est introuvable, ou tu n'y as pas accès. Recharge la page.";
  }
  return "Ça n'a pas marché. Réessaie dans un instant.";
}

export function Price() {
  const { id } = useParams();
  const page = usePrice(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="Prix" parent={{ libelle: "Réglages", to: `/academy/sessions/${id}/settings` }} />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du prix…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le prix.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="reglages/prix" />
          <Content page={page.data} />
        </>
      )}
    </div>
  );
}

function Content({ page }: { page: PricePage }) {
  const action = usePriceAction(page);
  const [error, setError] = useState<Echo>(null);
  const [done, setDone] = useState<Echo>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);

  // La relecture rendue, le focus perdu (un bouton disparu) revient à sa cible.
  const target = useRef<string | null>(null);
  const [tour, setTour] = useState(0);
  useEffect(() => {
    const c = target.current;
    if (!c) return;
    const active = document.activeElement;
    if (!active || active === document.body || !active.isConnected) document.getElementById(c)?.focus();
    target.current = null;
  }, [page, tour]);

  // Vidée puis reposée : la même phrase deux fois de suite s'annonce encore.
  const confirm = (key: string, message: string) => {
    setDone(null);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setDone({ cle: key, message }), 50);
  };

  const act: Act = (g, success, key, back, after) => {
    if (action.isPending) return;
    setError(null);
    action.mutate(g, {
      onSuccess: (answer) => {
        after?.();
        confirm(key, typeof success === "string" ? success : success(answer));
        target.current = back;
        setTour((t) => t + 1);
      },
      onError: (e) => {
        setDone(null);
        setError({ cle: key, message: failureMessage(e) });
        const active = document.activeElement;
        if (!active || active === document.body || !active.isConnected) document.getElementById(back)?.focus();
      },
    });
  };
  const busy = action.isPending;
  const echos = (key: string) => ({ refus: error?.cle === key ? error.message : null, ok: done?.cle === key ? done.message : "" });

  return (
    <section aria-label="Prix de la session" className="flex min-w-0 flex-col gap-6">
      <PriceBlock page={page} busy={busy} agir={act} {...echos("prix")} />
      <OtherBlock page={page} busy={busy} agir={act} echos={echos} />
      <PackBlock page={page} busy={busy} agir={act} echos={echos} />
      <CalculationBlock page={page} busy={busy} agir={act} echos={echos} />
    </section>
  );
}

function PriceBlock({ page, busy, agir: act, refus: refusal, ok }: { page: PricePage; busy: boolean; agir: Act; refus: string | null; ok: string }) {
  const [price, setPrice] = useState(toField(page.base?.prix_cents ?? 0));
  const [deposit, setDeposit] = useState(toField(page.base?.acompte_cents ?? 0));
  // Une session neuve a une TVA de 0 : le champ le dit, et n'envoie jamais de vide.
  const [vat, setVat] = useState(String(page.tva ?? 0).replace(".", ","));
  const [label, setLabel] = useState(page.base?.libelle ?? "");
  const [spread, setSpread] = useState(page.etalement);
  // Le prix change ailleurs (« Appliquer ce prix » du calcul) : les champs
  // reprennent ce que le serveur sait, sinon « Enregistrer le prix » défairait
  // le prix appliqué. Seul un changement côté serveur les réécrit.
  const server = `${page.base?.prix_cents ?? 0}|${page.base?.acompte_cents ?? 0}|${page.tva ?? 0}|${page.base?.libelle ?? ""}|${page.etalement}`;
  const last = useRef(server);
  useEffect(() => {
    if (last.current === server) return;
    last.current = server;
    setPrice(toField(page.base?.prix_cents ?? 0));
    setDeposit(toField(page.base?.acompte_cents ?? 0));
    setVat(String(page.tva ?? 0).replace(".", ","));
    setLabel(page.base?.libelle ?? "");
    setSpread(page.etalement);
    setErrors({});
  }, [server, page]);
  const [errors, setErrors] = useState<Errors>({});
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    const [p, a, t] = [readNumber(price), readNumber(deposit), readNumber(vat)];
    const found = check([
      ["prix-prix", p === null ? AMOUNT_ERROR : null],
      ["prix-acompte", a === null ? AMOUNT_ERROR : null],
      ["prix-tva", t === null ? RATE_ERROR : null],
    ]);
    setErrors(found);
    if (p === null || a === null || t === null) return;
    act(
      { geste: "prix", champs: { price_euros: p, deposit_euros: a, vat_rate: t === "" ? "0" : t, price_label: label.trim(), installments_allowed: spread } },
      UPDATED,
      "prix",
      "prix-base",
    );
  };
  // Une erreur s'efface dès qu'on corrige le champ.
  const correct = (id: string, set: (v: string) => void) => (v: string) => {
    set(v);
    if (errors[id]) setErrors(({ [id]: _, ...remainder }) => remainder);
  };
  return (
    <Block id="prix-base" titre="Prix">
      {!page.base && <p className="m-0 text-encre-douce">Pas encore de prix</p>}
      <form onSubmit={send} noValidate className="grid gap-3 sm:grid-cols-3">
        <Field id="prix-prix" libelle="Prix (€)" inputMode="decimal" valeur={price} onChange={correct("prix-prix", setPrice)} erreur={errors["prix-prix"]} />
        <Field
          id="prix-acompte"
          libelle="Acompte (€)"
          inputMode="decimal"
          valeur={deposit}
          onChange={correct("prix-acompte", setDeposit)}
          erreur={errors["prix-acompte"]}
          aide="Vide = paiement intégral à l'inscription."
        />
        <Field id="prix-tva" libelle="Taux de TVA (%)" inputMode="decimal" valeur={vat} onChange={correct("prix-tva", setVat)} erreur={errors["prix-tva"]} />
        <Field
          id="prix-libelle"
          libelle="Intitulé sur le formulaire d'inscription"
          valeur={label}
          onChange={setLabel}
          placeholder={page.libelle_defaut}
          aide="Ce que lit la personne qui s'inscrit, à côté du prix."
          className="sm:col-span-2"
        />
        <div className="sm:col-span-3">
          <label htmlFor="prix-etalement" className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
            <input
              id="prix-etalement"
              type="checkbox"
              checked={spread}
              onChange={(e) => setSpread(e.target.checked)}
              aria-describedby="prix-etalement-aide"
              className="h-5 w-5 flex-none accent-prune"
            />
            Paiement en plusieurs fois autorisé
          </label>
          <p id="prix-etalement-aide" className={`${helpClass} pl-8`}>
            La personne choisit elle-même 2 à 6 mensualités de {"50\u00a0€"} au moins. Elle paie la première en ligne, les suivantes sont prélevées
            automatiquement.
          </p>
        </div>
        <div className="flex flex-col gap-2 sm:col-span-3">
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
            <button type="submit" aria-disabled={busy} className={mainClass}>
              Enregistrer le prix
            </button>
            <Done message={ok} />
          </div>
          <Refusal message={refusal} />
        </div>
      </form>
    </Block>
  );
}

function OtherBlock({ page, busy, agir: act, echos }: { page: PricePage; busy: boolean; agir: Act; echos: (key: string) => { refus: string | null; ok: string } }) {
  const [open, setOpen] = useState(false);
  const addition = echos("ajout");
  const deletion = echos("autres");
  return (
    <Block
      id="prix-autres"
      titre="Autres tarifs"
      enTete={
        page.base && (
          <button
            id="prix-ajouter"
            type="button"
            aria-expanded={open}
            aria-controls="prix-nouveau"
            onClick={() => setOpen((o) => !o)}
            className={secondaryClass}
          >
            Ajouter un tarif
          </button>
        )
      }
    >
      <p className={helpClass}>Rarement utile : un tarif enfant, une bourse… Le quota limite les places à ce tarif.</p>
      <Done message={addition.ok || deletion.ok} />
      <Refusal message={deletion.refus} />
      {page.base && open && (
        <div id="prix-nouveau">
          <RateForm
            busy={busy}
            buttonLabel="Ajouter le tarif"
            refus={addition.refus}
            onSend={(fields) => act({ geste: "ajouter", champs: fields }, ADDED, "ajout", "prix-ajouter", () => setOpen(false))}
            onCancel={() => {
              setOpen(false);
              document.getElementById("prix-ajouter")?.focus();
            }}
          />
        </div>
      )}
      {page.autres_tarifs.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {page.autres_tarifs.map((t) => (
            <RateRow key={t.id} tarif={t} busy={busy} agir={act} echos={echos(`tarif-${t.id}`)} />
          ))}
        </ul>
      )}
    </Block>
  );
}

function RateForm({
  tarif: rate,
  busy,
  buttonLabel,
  refus: refusal,
  ok = "",
  onSend,
  onCancel,
  afterButton,
}: {
  tarif?: OtherRate;
  busy: boolean;
  buttonLabel: string;
  refus: string | null;
  ok?: string;
  onSend: (fields: RateFields) => void;
  onCancel?: () => void;
  afterButton?: ReactNode;
}) {
  const ids = useId();
  const [label, setLabel] = useState(rate?.libelle ?? "");
  const [price, setPrice] = useState(toField(rate?.prix_cents ?? 0));
  const [deposit, setDeposit] = useState(toField(rate?.acompte_cents ?? 0));
  const [quota, setQuota] = useState(rate?.quota != null ? String(rate.quota) : "");
  const [errors, setErrors] = useState<Errors>({});
  const id = (name: string) => `${ids}-${name}`;
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    const [p, a] = [readNumber(price), readNumber(deposit)];
    const q = quota.trim();
    const found = check([
      [id("intitule"), label.trim() ? null : TITLE_ERROR],
      [id("prix"), p === null ? AMOUNT_ERROR : null],
      [id("acompte"), a === null ? AMOUNT_ERROR : null],
      [id("quota"), q === "" || /^\d+$/.test(q) ? null : QUOTA_ERROR],
    ]);
    setErrors(found);
    if (Object.keys(found).length || p === null || a === null) return;
    onSend({ label: label.trim(), price_euros: p, deposit_euros: a, quota: q });
  };
  const correct = (key: string, set: (v: string) => void) => (v: string) => {
    set(v);
    if (errors[key]) setErrors(({ [key]: _, ...remainder }) => remainder);
  };
  return (
    <form
      onSubmit={send}
      noValidate
      aria-label={rate ? `Tarif ${rate.libelle}` : "Nouveau tarif"}
      className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_repeat(3,minmax(0,1fr))]"
    >
      <Field
        id={id("intitule")}
        libelle="Intitulé"
        valeur={label}
        onChange={correct(id("intitule"), setLabel)}
        erreur={errors[id("intitule")]}
        placeholder={rate ? undefined : "ex. Enfant"}
      />
      <Field id={id("prix")} libelle="Prix (€)" inputMode="decimal" valeur={price} onChange={correct(id("prix"), setPrice)} erreur={errors[id("prix")]} />
      <Field id={id("acompte")} libelle="Acompte (€)" inputMode="decimal" valeur={deposit} onChange={correct(id("acompte"), setDeposit)} erreur={errors[id("acompte")]} />
      <Field id={id("quota")} libelle="Places max." inputMode="numeric" valeur={quota} onChange={correct(id("quota"), setQuota)} erreur={errors[id("quota")]} placeholder="Illimité" />
      <div className="flex flex-col gap-2 sm:col-span-4">
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
          <button type="submit" aria-disabled={busy} className={rate ? secondaryClass : mainClass}>
            {buttonLabel}
          </button>
          {onCancel && (
            <button type="button" onClick={onCancel} className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}>
              Annuler
            </button>
          )}
          {afterButton}
          <Done message={ok} />
        </div>
        <Refusal message={refusal} />
      </div>
    </form>
  );
}

function RateRow({ tarif: rate, busy, agir: act, echos }: { tarif: OtherRate; busy: boolean; agir: Act; echos: { refus: string | null; ok: string } }) {
  const [confirmed, setConfirmed] = useState(false);
  const question = useId();
  const trigger = `prix-supprimer-${rate.id}`;
  useEffect(() => {
    if (!confirmed) return;
    const r = requestAnimationFrame(() => document.getElementById(question)?.focus());
    return () => cancelAnimationFrame(r);
  }, [confirmed, question]);

  const remove = rate.suppression ? (
    <p className="m-0 text-sm text-texte-discret" data-testid="suppression-bloquee">
      {rate.suppression}
    </p>
  ) : (
    !confirmed && (
      <button id={trigger} type="button" onClick={() => setConfirmed(true)} aria-disabled={busy} className={subtleClass}>
        Supprimer
      </button>
    )
  );

  return (
    <li className="flex flex-col gap-3 rounded-xl border border-encre/10 p-3" aria-label={rate.libelle}>
      <RateForm
        tarif={rate}
        busy={busy}
        buttonLabel="Enregistrer"
        refus={echos.refus}
        ok={echos.ok}
        onSend={(fields) => act({ geste: "tarif", id: rate.id, champs: fields }, RATE_TO_DAY, `tarif-${rate.id}`, "prix-autres")}
        afterButton={remove}
      />
      {confirmed && (
        <div className="flex flex-wrap items-center gap-3 rounded-lg bg-tuile-rose p-3">
          <p id={question} tabIndex={-1} className="m-0 min-w-0 text-sm font-semibold text-alerte outline-none">
            Supprimer le tarif « {rate.libelle} » ? Il ira dans la corbeille du projet.
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={busy}
              onClick={() =>
                act(
                  { geste: "supprimer", id: rate.id },
                  (r) => (r as { message?: string }).message ?? `Tarif « ${rate.libelle} » supprimé.`,
                  "autres",
                  "prix-autres",
                  () => setConfirmed(false),
                )
              }
              className={danger}
            >
              Supprimer
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmed(false);
                requestAnimationFrame(() => document.getElementById(trigger)?.focus());
              }}
              className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}
    </li>
  );
}

