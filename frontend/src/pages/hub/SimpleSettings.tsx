import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { ApiError } from "../../api/client";
import {
  useSimpleSettings,
  useToggleGoogleCalendar,
  useToggleWelcomeScreen,
  useUpdateFinances,
  useUpdateLanguage,
  useUpdateTaxes,
  type SimpleSettings,
} from "../../api/hubSettings";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, useHubAdmin, useRefusal } from "./SettingsLayout";
import { readPositifAmount, toInput } from "../../lib/enteredAmount";

// Les bornes du taux horaire de référence (`Financio::Settings::BOUNDS`).
const HOURLY_RATE_MIN_CENTS = 100;
const HOURLY_RATE_MAX_CENTS = 100_000;

// Les réglages simples du hub (C7), d'après les écrans v1 `/hub_settings/…` :
// la langue par défaut, les deux réglages Finances, la fiscalité (taux de TVA
// et tarif kilométrique), l'écran d'accueil et la synchronisation Google
// Agenda. Chaque écran lit GET /my/hub/settings/simple et écrit par la route
// `/hub_settings/…` que la v1 appelle. Admins du hub.

// Le message du modèle (422 `invalid` avec `messages`, ou un `message` seul), sinon le repli.
export function errorReason(error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    const e = (error.details as { error?: { messages?: string[]; message?: string } }).error;
    if (e?.messages && e.messages.length > 0) return e.messages.join(" ");
    if (typeof e?.message === "string" && e.message.length > 0) return e.message;
  }
  return fallback;
}

// Ce qui s'est passé, dit à voix haute : un succès dans `role=status` (le focus
// reste où il est), un refus dans une alerte qui prend le focus. Le même
// message répété se rejoue : clé n pour l'alerte, espace insécable alternée
// pour le statut (un texte identique ne serait pas relu).
type Message = { text: string; refused: boolean; n: number } | null;
export function useAnnouncement(): [Message, (text: string, refused?: boolean) => void, RefObject<HTMLParagraphElement | null>] {
  const [message, setMessage] = useState<Message>(null);
  const alertRef = useRef<HTMLParagraphElement>(null);
  const round = message?.refused ? message.n : undefined;
  useEffect(() => {
    if (round !== undefined) alertRef.current?.focus();
  }, [round]);
  const announce = useCallback((text: string, refused = false) => setMessage((prev) => ({ text, refused, n: (prev?.n ?? 0) + 1 })), []);
  return [message, announce, alertRef];
}

export function Announcement({ message, alertRef }: { message: Message; alertRef: RefObject<HTMLParagraphElement | null> }) {
  return (
    <>
      <p role="status" className="m-0 break-words font-bold text-ton-succes empty:sr-only [overflow-wrap:anywhere]" data-testid="settings-announcement">
        {message && !message.refused ? `${message.text}${message.n % 2 ? "\u00a0" : ""}` : ""}
      </p>
      {message?.refused && (
        <p key={message.n} ref={alertRef} tabIndex={-1} role="alert" className="m-0 break-words font-bold text-alerte focus:outline-none [overflow-wrap:anywhere]" data-testid="settings-refusal">
          {message.text}
        </p>
      )}
    </>
  );
}

function Screen({ title, navKey, children }: { title: string; navKey: string; children: (d: SimpleSettings) => ReactNode }) {
  const admin = useHubAdmin();
  const query = useSimpleSettings(admin === true);
  return (
    <SettingsFrame title={title} screen={navKey} admin={admin} query={query}>
      {children}
    </SettingsFrame>
  );
}

function SaveButton({ pending, children = "Enregistrer", testId }: { pending: boolean; children?: ReactNode; testId?: string }) {
  return (
    <button type="submit" aria-disabled={pending} className={`${buttonClass} self-start bg-encre text-white aria-disabled:opacity-60`} data-testid={testId}>
      {pending ? "Enregistrement…" : children}
    </button>
  );
}

function Field({ id, label, help, error, children }: { id: string; label: string; help?: ReactNode; error?: ReactNode; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className={labelClass}>
        {label}
      </label>
      {children}
      {error}
      {help && (
        <p id={`${id}-help`} className="m-0 text-sm text-texte-discret">
          {help}
        </p>
      )}
    </div>
  );
}

// Un champ qui peut être refusé avant l'envoi : aria-invalid, et son aide
// précédée du message de refus quand c'est lui le fautif.
function fieldProps(r: ReturnType<typeof useRefusal>, id: string, idMessage: string) {
  return { "aria-invalid": r.faulty(id) || undefined, "aria-describedby": r.faulty(id) ? `${idMessage} ${id}-help` : `${id}-help` };
}

// ── Langue ─────────────────────────────────────────────────────────────────

export function LanguageSettings() {
  return <Screen title="Langue" navKey="language">{(d) => <LanguageForm d={d} />}</Screen>;
}

function LanguageForm({ d }: { d: SimpleSettings }) {
  const [value, setValue] = useState(d.language.current);
  const [message, announce, alertRef] = useAnnouncement();
  const update = useUpdateLanguage();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (update.isPending) return;
    update.mutate(value, {
      onSuccess: () => announce(`Langue par défaut enregistrée : ${d.language.choices.find((c) => c.key === value)?.label ?? value}.`),
      onError: (x) => announce(errorReason(x, "La langue n'a pas été enregistrée. Réessaie."), true),
    });
  };
  return (
    <form onSubmit={submit} className={`${cardClass} flex max-w-xl flex-col gap-4 p-5`}>
      <p className="m-0 text-encre-douce">
        La langue que voit une personne du hub qui n'a pas choisi la sienne, et celle des comptes créés par invitation. Chacun peut toujours choisir sa langue
        dans son compte.
      </p>
      <Field id="language" label="Langue par défaut du hub">
        <select id="language" value={value} onChange={(e) => setValue(e.target.value)} className={fieldClass} data-testid="language-choice">
          {d.language.choices.map((c) => (
            <option key={c.key} value={c.key}>
              {c.label}
            </option>
          ))}
        </select>
      </Field>
      <Announcement message={message} alertRef={alertRef} />
      <SaveButton pending={update.isPending} testId="language-save" />
    </form>
  );
}

// ── Finances ───────────────────────────────────────────────────────────────

export function FinancesSettings() {
  return <Screen title="Finances" navKey="finances">{(d) => <FinancesForm d={d} />}</Screen>;
}

function FinancesForm({ d }: { d: SimpleSettings }) {
  const [months, setMonths] = useState(String(d.finances.safety_months ?? "3").replace(".", ","));
  const [rate, setRate] = useState(d.finances.hourly_rate ?? "");
  const [message, announce, alertRef] = useAnnouncement();
  const refusal = useRefusal("finances-field-error");
  const update = useUpdateFinances();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (update.isPending) return;
    const m = Number(months.trim().replace(",", "."));
    if (!months.trim() || !Number.isFinite(m) || m < 0.5 || m > 24 || !Number.isInteger(m * 2))
      return refusal.set("Le seuil de sécurité va de 0,5 à 24 mois, par demi-mois.", "finances-months");
    // Vide : le taux redevient « non fixé ». Sinon un montant en euros, lu
    // comme le serveur le lit (`EnteredAmount`), de 1 € à 1 000 €.
    const cents = rate.trim() ? readPositifAmount(rate) : null;
    if (rate.trim() && (cents === null || cents < HOURLY_RATE_MIN_CENTS || cents > HOURLY_RATE_MAX_CENTS))
      return refusal.set("Le taux horaire de référence doit être un montant en euros, de 1 € à 1 000 €. Laisse le champ vide tant qu'il n'est pas fixé.", "finances-rate");
    refusal.set(null);
    update.mutate(
      { safety_months: String(m), reference_hourly_rate_euros: cents === null ? "" : toInput(cents) },
      {
        onSuccess: () => announce("Réglages des Finances enregistrés."),
        onError: (x) => announce(errorReason(x, "Les réglages n'ont pas été enregistrés. Réessaie."), true),
      },
    );
  };
  return (
    <form onSubmit={submit} className={`${cardClass} flex max-w-xl flex-col gap-4 p-5`} noValidate>
      <p className="m-0 text-encre-douce">Les deux réglages de la section Chiffres. Ils ne changent aucune pièce : seulement la façon dont les écrans les lisent.</p>
      <Field
        id="finances-months"
        label="Seuil de sécurité (mois de charges courantes)"
        help="En dessous, la trésorerie est « tendue » ; la projection qui passe sous ce seuil la rend « à surveiller ». Par défaut : 3 mois. De 0,5 à 24, par demi-mois."
        error={refusal.faulty("finances-months") && refusal.message}
      >
        <input
          id="finances-months"
          inputMode="decimal"
          value={months}
          onChange={(e) => setMonths(e.target.value)}
          {...fieldProps(refusal, "finances-months", "finances-field-error")}
          className={`${fieldClass} tabular-nums`}
          data-testid="finances-months"
        />
      </Field>
      <Field
        id="finances-rate"
        label="Taux horaire de référence du Design Lab (€ HT)"
        help="De 1 € à 1 000 €. Laissé vide, aucun écran ne compare les projets à un repère ni ne valorise les heures hors forfait. À fixer quand l'équipe l'a décidé."
        error={refusal.faulty("finances-rate") && refusal.message}
      >
        <input
          id="finances-rate"
          inputMode="decimal"
          value={rate}
          placeholder="Non fixé"
          onChange={(e) => setRate(e.target.value)}
          {...fieldProps(refusal, "finances-rate", "finances-field-error")}
          className={`${fieldClass} tabular-nums`}
          data-testid="finances-rate"
        />
      </Field>
      <Announcement message={message} alertRef={alertRef} />
      <SaveButton pending={update.isPending} testId="finances-save" />
    </form>
  );
}

// ── Fiscalité ──────────────────────────────────────────────────────────────

export function TaxSettings() {
  return <Screen title="Fiscalité" navKey="taxes">{(d) => <TaxForm d={d} />}</Screen>;
}

function TaxForm({ d }: { d: SimpleSettings }) {
  const [vat, setVat] = useState(d.taxes.vat_rates);
  const [mileage, setMileage] = useState(d.taxes.mileage_rate);
  const [message, announce, alertRef] = useAnnouncement();
  const refusal = useRefusal("taxes-field-error");
  const update = useUpdateTaxes();
  const t = d.taxes;
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (update.isPending) return;
    if (!vat.trim()) return refusal.set("Indique au moins un taux de TVA.", "taxes-vat");
    const decimalComma = vat.match(/\d+,\d+/);
    if (decimalComma)
      return refusal.set(`« ${decimalComma[0]} » : sépare les taux par une virgule suivie d'une espace, et écris les décimales avec un point (5.5).`, "taxes-vat");
    refusal.set(null);
    update.mutate(
      { vat_rates_text: vat, mileage_rate_euros: mileage },
      {
        onSuccess: () => announce("Fiscalité enregistrée."),
        onError: (x) => announce(errorReason(x, "La fiscalité n'a pas été enregistrée. Réessaie."), true),
      },
    );
  };
  return (
    <form onSubmit={submit} className={`${cardClass} flex max-w-xl flex-col gap-4 p-5`} noValidate>
      <p className="m-0 text-encre-douce">Les taux de TVA proposés dans les finances de ce hub, et le tarif des notes de frais kilométriques. Aucun taux de pays n'est fixé ailleurs.</p>
      <Field
        id="taxes-vat"
        label="Taux de TVA (%)"
        help="Séparés par des virgules ; décimales avec un point. Par exemple « 0, 6, 12, 21 »."
        error={refusal.faulty("taxes-vat") && refusal.message}
      >
        <input
          id="taxes-vat"
          value={vat}
          onChange={(e) => setVat(e.target.value)}
          {...fieldProps(refusal, "taxes-vat", "taxes-field-error")}
          className={`${fieldClass} tabular-nums`}
          data-testid="taxes-vat"
        />
      </Field>
      <Field
        id="taxes-mileage"
        label="Tarif kilométrique (€ par km)"
        help={
          <>
            Copié dans chaque note de frais à sa soumission : le changer ne modifie pas les notes existantes.
            {t.mileage_ceiling && (
              <span className={`mt-1 block ${t.above_ceiling ? "font-bold text-alerte" : ""}`} data-testid="taxes-ceiling">
                {t.above_ceiling
                  ? `Au-dessus du plafond légal de ${t.mileage_ceiling} € par km : l'excédent devient un revenu imposable pour la personne remboursée.`
                  : `Plafond légal en vigueur : ${t.mileage_ceiling} € par km (indemnité de la fonction publique fédérale, qui plafonne aussi les frais réels des volontaires).`}
              </span>
            )}
          </>
        }
      >
        <input
          id="taxes-mileage"
          inputMode="decimal"
          value={mileage}
          onChange={(e) => setMileage(e.target.value)}
          aria-describedby="taxes-mileage-help"
          className={`${fieldClass} tabular-nums`}
          data-testid="taxes-mileage"
        />
      </Field>
      <Announcement message={message} alertRef={alertRef} />
      <SaveButton pending={update.isPending} testId="taxes-save" />
      <p className="m-0 text-sm text-texte-discret">
        « Exonéré » et « Intracommunautaire » sont toujours proposés, en plus de ces taux. Les dépenses proposent aussi « TVA non déductible » (ticket de caisse
        sans facture : le TTC est le coût, rien n'est récupéré).
      </p>
    </form>
  );
}

// ── Un interrupteur (écran d'accueil, Google Agenda) ───────────────────────

function Toggle({
  on,
  states,
  descriptions,
  buttons,
  pending,
  onToggle,
  testId,
  children,
}: {
  on: boolean;
  states: [string, string];
  descriptions: [string, string];
  buttons: [string, string];
  pending: boolean;
  onToggle: () => void;
  testId: string;
  children?: ReactNode;
}) {
  const stateId = useId();
  return (
    <section className={`${cardClass} flex max-w-xl flex-col gap-4 p-5`} aria-labelledby={stateId}>
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0 flex-1">
          <p id={stateId} className="m-0">
            <span
              className={`inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-sm font-bold ${on ? "bg-tuile-pousse text-ton-succes" : "bg-encre/5 text-encre-douce"}`}
              data-testid={`${testId}-state`}
            >
              <span aria-hidden="true" className={`h-2 w-2 rounded-full ${on ? "bg-ton-succes" : "bg-texte-discret"}`} />
              {on ? states[0] : states[1]}
            </span>
          </p>
          <p className="mb-0 mt-2 text-encre-douce">{on ? descriptions[0] : descriptions[1]}</p>
        </div>
        <button
          type="button"
          aria-disabled={pending}
          onClick={() => {
            if (!pending) onToggle();
          }}
          className={`${buttonClass} flex-none aria-disabled:opacity-60 ${on ? "border border-encre/20 text-encre" : "bg-encre text-white"}`}
          data-testid={`${testId}-toggle`}
        >
          {on ? buttons[0] : buttons[1]}
        </button>
      </div>
      {children}
    </section>
  );
}

// ── Écran d'accueil ────────────────────────────────────────────────────────

export function WelcomeScreenSettings() {
  return <Screen title="Écran d'accueil" navKey="welcome_screen">{(d) => <WelcomeScreenPanel d={d} />}</Screen>;
}

function WelcomeScreenPanel({ d }: { d: SimpleSettings }) {
  const [message, announce, alertRef] = useAnnouncement();
  const toggle = useToggleWelcomeScreen();
  const w = d.welcome_screen;
  const n = w.waiting.length;
  return (
    <>
      <p className="m-0 max-w-2xl text-encre-douce">L'écran public qui fait entrer l'équipe : chacun clique sur son nom, pose son mot de passe et arrive chez lui.</p>
      <Announcement message={message} alertRef={alertRef} />
      <Toggle
        on={w.enabled}
        states={["Allumé", "Éteint"]}
        descriptions={["L'écran répond, sans mot de passe, à qui connaît l'adresse.", "L'adresse ne répond pas. Rien n'annonce que cet écran existe."]}
        buttons={["Éteindre l'écran", "Allumer l'écran"]}
        pending={toggle.isPending}
        onToggle={() =>
          toggle.mutate(!w.enabled, {
            onSuccess: () => announce(w.enabled ? "L'écran d'accueil est éteint." : "L'écran d'accueil est allumé."),
            onError: (x) => announce(errorReason(x, "Rien n'a changé. Réessaie."), true),
          })
        }
        testId="welcome-screen"
      >
        {w.enabled && w.address && (
          <div className="border-t border-encre/10 pt-4">
            <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Adresse à projeter</p>
            <p className="m-0 mt-1 break-all font-mono text-prune" data-testid="welcome-screen-address">
              {w.address}
            </p>
          </div>
        )}
      </Toggle>
      <section className={`${cardClass} flex max-w-xl flex-col gap-2 p-5`} aria-labelledby="welcome-screen-waiting">
        <h2 id="welcome-screen-waiting" className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">
          Qui attend encore
        </h2>
        <p className="m-0 font-bold text-encre" data-testid="welcome-screen-count">
          {n === 0 ? "Personne n'attend : tous les membres du hub ont déjà rejoint." : n === 1 ? "1 personne n'est pas encore entrée." : `${n} personnes ne sont pas encore entrées.`}
        </p>
        {n > 0 && (
          <ul className="m-0 flex list-none flex-col gap-1 p-0 text-encre-douce">
            {w.waiting.map((p) => (
              <li key={p.id} className="break-words">
                {p.name}
              </li>
            ))}
          </ul>
        )}
        <p className="m-0 text-sm text-texte-discret">La liste se vide toute seule : dès qu'une personne a posé son mot de passe, elle n'y figure plus.</p>
      </section>
      <p className="m-0 max-w-xl text-sm text-texte-discret">Allumé, cet écran est accessible sans mot de passe. Éteins-le quand l'équipe est entrée.</p>
    </>
  );
}

// ── Google Agenda ──────────────────────────────────────────────────────────

export function GoogleCalendarSettings() {
  return <Screen title="Google Agenda" navKey="google">{(d) => <GoogleCalendarPanel d={d} />}</Screen>;
}

function GoogleCalendarPanel({ d }: { d: SimpleSettings }) {
  const [message, announce, alertRef] = useAnnouncement();
  const toggle = useToggleGoogleCalendar();
  const g = d.google_calendar;
  return (
    <>
      <p className="m-0 max-w-2xl text-encre-douce">
        Les événements de ce hub arrivent dans l'agenda Google de leurs participants. La synchronisation va dans un seul sens : My Semisto écrit dans Google,
        jamais l'inverse.
      </p>
      <Announcement message={message} alertRef={alertRef} />
      <Toggle
        on={g.enabled}
        states={["Allumée", "Éteinte"]}
        descriptions={[
          "Les événements de ce hub sont poussés dans l'agenda Google et les invités sont prévenus par Google.",
          "Rien n'est envoyé à Google. Chacun peut toujours ajouter un événement à son agenda avec le fichier .ics.",
        ]}
        buttons={["Éteindre", "Allumer"]}
        pending={toggle.isPending}
        onToggle={() =>
          toggle.mutate(!g.enabled, {
            onSuccess: () => announce(g.enabled ? "La synchronisation Google Agenda est éteinte pour ce hub." : "La synchronisation Google Agenda est allumée pour ce hub."),
            onError: (x) => announce(errorReason(x, "Rien n'a changé. Réessaie."), true),
          })
        }
        testId="google-calendar"
      >
        <div className="border-t border-encre/10 pt-4">
          <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Compte Google utilisé</p>
          <p className="m-0 mt-1 break-all font-mono text-prune" data-testid="google-calendar-account">
            {g.account}
          </p>
        </div>
        <div className="border-t border-encre/10 pt-4">
          <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Configuration</p>
          {g.configured ? (
            <p className="m-0 mt-1 text-ton-succes" data-testid="google-calendar-config">
              Les identifiants Google sont en place.
            </p>
          ) : (
            <>
              <p className="m-0 mt-1 font-bold text-alerte" data-testid="google-calendar-config">
                Les identifiants Google ne sont pas en place : rien ne partira, même allumée.
              </p>
              {g.missing.length > 0 && (
                <ul className="m-0 mt-1 list-disc pl-5 text-sm text-encre-douce">
                  {g.missing.map((m) => (
                    <li key={m} className="break-all">
                      {m}
                    </li>
                  ))}
                </ul>
              )}
            </>
          )}
        </div>
      </Toggle>
      <p className="m-0 max-w-xl text-sm text-texte-discret">
        Une fois allumée, chaque création, modification ou annulation d'un événement part réellement dans les agendas, et les personnes hors @semisto.org
        reçoivent une invitation Google par e-mail.
      </p>
    </>
  );
}
