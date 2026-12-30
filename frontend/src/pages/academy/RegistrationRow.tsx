import { useContext, useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent, type RefObject } from "react";
import { useSearchParams } from "react-router";
import {
  useCancelLink,
  useChangeStatus,
  useCollect,
  useRemindDeposit,
  type RegistrationDetails,
  type PaymentMethodKey,
} from "../../api/academySession";
import { readPositifAmount } from "../../lib/enteredAmount";
import { initial } from "../../ui/Avatar";
import { Chip, type YourBadge } from "../../ui/Chip";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Icon, type IconName } from "../../ui/Icon";
import { ContextualMenu } from "../project/ContextualMenu";
import { AppLink, euros } from "./SessionHeader";
import { PaymentPlan } from "./PaymentPlan";
import { ContextActions, button as buttonClass, focus, shortDay, errorMessage, type Actions } from "./registrationGestures";
import { followUps } from "./scheduleDelay";

// One line of the registrations list: who, where the money stands, the status,
// and ONE gesture, the one that is missing (« Confirmer » or « Encaisser »).
// Everything else is in « ··· ».
//
// The icon says HOW the money came in, its colour WHERE it stands (green paid,
// yellow incomplete, rose late or to refund), and the words beside it say both:
// neither the icon nor the colour is ever alone.
//
// One markup for both layouts: a four column grid from `md`, and on a phone the
// wrappers dissolve (`contents`) so that each piece takes its own cell.

const ICONS: Record<PaymentMethodKey, IconName> = {
  bancontact: "payBancontact",
  card: "payCard",
  transfer: "payTransfer",
  sepa_debit: "payTransfer",
  cash: "payCash",
  gift_voucher: "payGift",
  online: "payCard",
  other: "payOther",
};
const CHOSEN: Partial<Record<PaymentMethodKey, string>> = {
  bancontact: "Bancontact choisi",
  card: "Carte choisie",
  transfer: "Virement choisi",
};

const STATUS: Record<RegistrationDetails["statut"], { label: string; tone: YourBadge; className?: string }> = {
  confirmed: { label: "Confirmé", tone: "success" },
  registered: { label: "À confirmer", tone: "neutral", className: "!bg-tuile-lavande" },
  waitlist: { label: "En attente d'une place", tone: "warning" },
  cancelled: { label: "Annulé", tone: "neutral" },
};

type Money = {
  icon: IconName;
  tone: "paid" | "due" | "late" | "none";
  // The bold part, and what follows it on the same line.
  main: string;
  rest?: string;
  detail?: string;
  alert?: string;
};

const TILE = {
  paid: "bg-tuile-pousse text-ton-succes",
  due: "bg-tuile-ble text-ton-attention",
  late: "bg-tuile-rose text-ton-erreur",
  none: "bg-encre/7 text-encre-douce",
};

const days = (n: number) => (n === 1 ? "1 jour" : `${n} jours`);

// Null: nothing to pay for now (waiting list).
export function readMoney(l: RegistrationDetails): Money | null {
  const p = l.paiement;
  const method = p.method;
  const icon: IconName = method ? ICONS[method.key] : "payOther";
  if (l.statut === "waitlist" && p.paye_cents === 0) return null;
  if (p.etat === "covered") return { icon: "payPack", tone: "paid", main: p.libelle ?? "Payé par un pack" };
  if (p.etat === "free") return { icon: "check", tone: "none", main: "Gratuit" };
  if (p.etat === "activity_cancelled") return { icon, tone: "none", main: p.libelle ?? "Activité annulée" };

  const received = method?.received_on ? `${method.label} · ${shortDay(method.received_on)}` : method?.label;
  if (p.etat === "refund_due") return { icon, tone: "late", main: euros(p.paye_cents), detail: received, alert: p.libelle ?? "À rembourser" };
  if (p.etat === "settled")
    return {
      icon,
      tone: p.trop_percu_cents > 0 ? "late" : "paid",
      main: euros(p.paye_cents),
      detail: received,
      alert: p.trop_percu_cents > 0 ? `Trop-perçu de ${euros(p.trop_percu_cents)} à rembourser` : undefined,
    };

  // Cancelled without a payment: nothing is expected any more.
  if (l.statut === "cancelled") return { icon, tone: "none", main: euros(0), detail: "Rien reçu" };

  const late = l.echeancier?.retard ?? null;
  const stale = p.place_liberee || p.echeance_en_retard;
  const installments = l.echeancier?.echeances ?? [];
  const detail =
    p.etat === "partial"
      ? installments.length > 1 && method
        ? `${method.label} · ${installments.filter((e) => e.payee).length} échéance${installments.filter((e) => e.payee).length > 1 ? "s" : ""} sur ${installments.length}`
        : received
      : method
        ? `${CHOSEN[method.key] ?? method.label}, pas encore reçu`
        : "Rien reçu";
  const alert = late
    ? `${euros(late.en_retard_cents)} en retard ${late.jours <= 1 ? "depuis hier" : `de ${late.jours} jours`}`
    : p.echeance_en_retard
      ? "Échéance en retard"
      : p.attente_jours
        ? `Attendu depuis ${days(p.attente_jours)}`
        : undefined;
  return { icon, tone: late || stale ? "late" : "due", main: euros(p.paye_cents), rest: ` sur ${euros(p.du_cents)}`, detail, alert };
}

function InfoLine({ l }: { l: RegistrationDetails }) {
  const records = [
    l.tarif,
    l.promo && `Code ${l.promo.code} : −${euros(l.promo.remise_cents)}`,
    l.covoiturage && `Covoiturage : ${l.covoiturage.libelle.toLowerCase()}${l.covoiturage.depart ? ` (${l.covoiturage.depart})` : ""}`,
    l.photo_refused && "Ne pas photographier",
    l.paiement.place_liberee && "Place libérée après 24 h sans acompte",
  ].filter(Boolean);
  if (!records.length && !l.reponse) return null;
  return (
    <div className="col-start-2 col-end-4 row-start-3 min-w-0 text-secondaire text-texte-discret">
      {records.length > 0 && <span className="block [overflow-wrap:anywhere]">{records.join(" · ")}</span>}
      {l.reponse && (
        // The whole answer reads once opened, with the question that was asked.
        <details className="group/rep" data-testid="reponse">
          <summary className={`flex min-h-11 cursor-pointer list-none items-center italic md:min-h-6 [&::-webkit-details-marker]:hidden ${focus}`}>
            <span className="line-clamp-1 group-open/rep:hidden">« {l.reponse} »</span>
            <span className="hidden font-bold not-italic text-prune underline group-open/rep:inline">Replier la réponse</span>
            <span className="sr-only group-open/rep:hidden"> (ouvrir pour lire la réponse entière)</span>
          </summary>
          {l.question && <p className="m-0 font-bold text-encre-douce">{l.question}</p>}
          <p className="m-0 italic">« {l.reponse} »</p>
        </details>
      )}
    </div>
  );
}

const iconButton = `inline-flex h-11 w-11 flex-none items-center justify-center rounded-icone text-prune hover:bg-survol-liste hover:text-encre md:h-[30px] md:w-[30px] ${focus}`;
const smallButton = `inline-flex h-11 flex-none items-center justify-center whitespace-nowrap rounded-full border border-encre/14 bg-white px-3.5 text-secondaire font-bold text-encre hover:bg-canevas aria-disabled:opacity-60 md:h-[34px] ${focus}`;
const menuItem =
  "flex min-h-11 w-full items-center rounded-lg px-2.5 text-left text-bouton text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const stroke = { "aria-hidden": true, viewBox: "0 0 24 24", width: 15, height: 15, fill: "none", stroke: "currentColor", strokeWidth: 2, strokeLinecap: "round", strokeLinejoin: "round" } as const;

type Panel = "collect" | "plan" | "cancel" | null;

export function RegistrationRow({ l }: { l: RegistrationDetails }) {
  const actions = useContext(ContextActions);
  const [params] = useSearchParams();
  const targeted = params.get("collect") === String(l.id);
  const [panel, setPanel] = useState<Panel>(targeted && actions ? "collect" : null);
  const [menu, setMenu] = useState(false);
  const row = useRef<HTMLLIElement>(null);
  const more = useRef<HTMLButtonElement>(null);
  const collectButton = useRef<HTMLButtonElement>(null);
  const prefix = useId();
  const changeStatus = useChangeStatus(actions?.listeId ?? 0);
  const remind = useRemindDeposit(actions?.listeId ?? 0);
  const money = readMoney(l);
  const status = STATUS[l.statut];

  const owes = (l.paiement.etat === "unpaid" || l.paiement.etat === "partial") && (l.statut === "registered" || l.statut === "confirmed");
  const canCollect = !!actions && owes;
  const canConfirm = !!actions && l.statut === "registered" && (l.paiement.etat === "settled" || l.paiement.etat === "covered" || l.paiement.etat === "free");

  // Reached through `?collect=`: the line shows up with « Encaisser » open.
  useEffect(() => {
    if (!targeted || !actions) return;
    const folded = row.current?.closest("details");
    if (folded) folded.open = true;
    row.current?.scrollIntoView?.({ block: "center" });
    row.current?.querySelector<HTMLElement>("[data-amount]")?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const setStatus = (status: RegistrationDetails["statut"], from: Element | null = document.activeElement) => {
    if (!actions || changeStatus.isPending) return;
    const before = actions.page;
    // `mutateAsync`: the page is read again first, and the line may have left the
    // open filter by then; callbacks given to `mutate` would be lost with it.
    changeStatus.mutateAsync({ id: l.id, status: status }).then(
      () => {
        setPanel(null);
        actions.announce(`${l.nom} : ${STATUS[status].label}.`);
        actions.aim({ inscription: l.id }, before, from);
      },
      () => {}, // Said by `RowError`.
    );
  };
  // From the menu, the pressed item goes away: the focus waits on « ··· ».
  const fromMenu = (action: (from: Element | null) => void) => () => {
    setMenu(false);
    more.current?.focus();
    action(more.current);
  };
  const back = () => {
    setPanel(null);
    (collectButton.current ?? more.current)?.focus();
  };

  return (
    <li
      ref={row}
      data-testid="inscrit"
      data-line-item={l.id}
      className="relative border-t border-encre/7 py-3.5 first:border-t-0 md:py-[13px] md:first:border-t md:hover:bg-fond-vide"
    >
      <div className={`grid items-start md:grid-cols-[35fr_28fr_15fr_22fr] md:items-center md:gap-x-0 ${money ? "grid-cols-[40px_minmax(0,1fr)_auto] gap-x-3" : "grid-cols-[0px_minmax(0,1fr)_auto] gap-x-0"}`}>
        <div className="contents min-w-0 md:flex md:items-center md:gap-3 md:px-3">
          <span aria-hidden="true" className="hidden h-[38px] w-[38px] flex-none items-center justify-center rounded-full bg-terre text-secondaire font-black text-encre-douce md:inline-flex">
            {initial(l.nom)}
          </span>
          <div className="contents min-w-0 md:block">
            <AppLink
              url={l.fiche}
              data-name
              className={`col-start-2 row-start-1 min-w-0 text-base font-bold leading-[1.4] text-encre no-underline [overflow-wrap:anywhere] hover:text-encre hover:underline md:text-corps ${focus}`}
            >
              {l.nom}
            </AppLink>
            <InfoLine l={l} />
          </div>
        </div>

        <div className="contents min-w-0 md:flex md:items-center md:gap-3 md:px-3" data-testid="paiement">
          {money ? (
            <>
              <span aria-hidden="true" className={`col-start-1 row-span-3 row-start-1 inline-flex h-10 w-10 flex-none items-center justify-center rounded-champ md:h-[38px] md:w-[38px] ${TILE[money.tone]}`}>
                <Icon name={money.icon} size={20} />
              </span>
              <span className="col-start-2 col-end-4 row-start-2 flex min-w-0 flex-col text-secondaire text-texte-discret">
                <span className="text-courant tabular-nums" data-testid="montants">
                  <span className="text-corps font-black text-encre">{money.main}</span>
                  {money.rest}
                </span>
                {money.detail && <span data-testid="moyen">{money.detail}</span>}
                {money.alert && (
                  <span className={`font-bold ${money.tone === "late" ? "text-ton-erreur" : "text-ton-attention"}`} data-testid="alerte-paiement">
                    {money.alert}
                  </span>
                )}
              </span>
            </>
          ) : (
            <span className="col-start-2 col-end-4 row-start-2 text-secondaire text-texte-discret">Rien à payer pour l'instant</span>
          )}
        </div>

        <div className="contents md:block md:px-3">
          <span className={`col-start-2 row-start-4 mt-2 self-center md:mt-0 md:inline ${canConfirm ? "hidden" : ""} ${canCollect ? "ml-[94px]" : ""} md:ml-0`} data-testid="statut">
            <Chip tone={status.tone} className={`whitespace-nowrap ${status.className ?? ""}`}>
              {status.label}
            </Chip>
          </span>
        </div>

        <div className="contents md:flex md:items-center md:justify-end md:gap-0.5 md:px-3">
          {canConfirm && (
            <button
              type="button"
              aria-label={`Confirmer l'inscription de ${l.nom}`}
              aria-disabled={changeStatus.isPending || undefined}
              onClick={() => setStatus("confirmed")}
              className={`${smallButton} col-start-2 row-start-4 mt-2 justify-self-start md:mr-2 md:mt-0`}
            >
              Confirmer
            </button>
          )}
          {canCollect && (
            <button
              ref={collectButton}
              type="button"
              aria-label={`Encaisser pour ${l.nom}`}
              aria-expanded={panel === "collect"}
              aria-controls={`${prefix}-collect`}
              onClick={() => setPanel(panel === "collect" ? null : "collect")}
              className={`${smallButton} col-start-2 row-start-4 mt-2 justify-self-start md:mr-2 md:mt-0`}
            >
              Encaisser
            </button>
          )}
          <div className="col-start-3 row-start-1 -mr-2.5 -mt-1.5 flex h-0 items-start md:m-0 md:h-auto md:items-center md:gap-0.5">
            {l.email && (
              <a href={`mailto:${l.email}`} className={`${iconButton} max-md:!hidden`} aria-label={`Écrire à ${l.email}`} title={l.email}>
                <svg {...stroke}>
                  <path d="M4 6h16v12H4zM4 7l8 6 8-6" />
                </svg>
              </a>
            )}
            {l.telephone && (
              <a href={`tel:${l.telephone.replace(/[^+0-9]/g, "")}`} className={iconButton} aria-label={`Appeler le ${l.telephone}`} title={l.telephone}>
                <svg {...stroke}>
                  <path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a1 1 0 0 1-1 1A16 16 0 0 1 4 5a1 1 0 0 1 1-1" />
                </svg>
              </a>
            )}
            <span className="relative">
              <button
                ref={more}
                type="button"
                aria-haspopup="menu"
                aria-expanded={menu}
                aria-controls={`${prefix}-menu`}
                aria-label={`Plus de gestes pour ${l.nom}`}
                title="Plus de gestes"
                onClick={() => setMenu((x) => !x)}
                className={iconButton}
              >
                <Icon name="points" />
              </button>
              <ContextualMenu
                id={`${prefix}-menu`}
                ouvert={menu}
                libelle={`Gestes pour ${l.nom}`}
                triggerRef={more}
                onClose={(giveBack) => {
                  setMenu(false);
                  if (giveBack) more.current?.focus();
                }}
              >
                <AppLink url={l.fiche} role="menuitem" tabIndex={-1} className={menuItem}>
                  Voir la fiche
                </AppLink>
                {l.email && (
                  <a href={`mailto:${l.email}`} role="menuitem" tabIndex={-1} className={`${menuItem} md:hidden`} onClick={() => setMenu(false)}>
                    Écrire un e-mail
                  </a>
                )}
                {actions && (
                  <>
                    <Item onClick={() => (setMenu(false), setPanel("collect"))}>Encaisser un paiement</Item>
                    <Item onClick={() => (setMenu(false), setPanel("plan"))}>Échéancier</Item>
                    {l.paiement.attente_jours !== null && (
                      <Item
                        onClick={fromMenu(() => {
                          if (!remind.isPending) remind.mutate({ inscriptionId: l.id }, { onSuccess: (r) => actions.announce(`Relance envoyée à ${r.sent_to}.`) });
                        })}
                      >
                        Relancer l'acompte
                      </Item>
                    )}
                    {l.statut === "registered" && !canConfirm && <Item onClick={fromMenu((from) => setStatus("confirmed", from))}>Confirmer l'inscription</Item>}
                    {l.statut === "confirmed" && <Item onClick={fromMenu((from) => setStatus("registered", from))}>Repasser à confirmer</Item>}
                    {l.statut === "waitlist" && <Item onClick={fromMenu((from) => setStatus("registered", from))}>Donner une place</Item>}
                    {l.statut === "cancelled" && <Item onClick={fromMenu((from) => setStatus("registered", from))}>Rétablir l'inscription</Item>}
                    {(l.statut === "registered" || l.statut === "confirmed") && (
                      <Item onClick={fromMenu((from) => setStatus("waitlist", from))}>Mettre en liste d'attente</Item>
                    )}
                    {l.statut !== "cancelled" && (
                      <Item danger onClick={() => (setMenu(false), setPanel("cancel"))}>
                        Annuler l'inscription
                      </Item>
                    )}
                  </>
                )}
              </ContextualMenu>
            </span>
          </div>
          {actions && panel === "collect" && <CollectPopover id={`${prefix}-collect`} l={l} gestes={actions} triggers={[collectButton, more]} close={back} dismiss={() => setPanel(null)} openPlan={() => setPanel("plan")} />}
        </div>
      </div>

      {changeStatus.isError && <RowError key={changeStatus.submittedAt} error={changeStatus.error} outil={!!actions?.page.outil} />}
      {remind.isError && <RowError key={remind.submittedAt} error={remind.error} outil={!!actions?.page.outil} />}
      {panel === "cancel" && (
        <div className="mt-3 flex md:justify-end md:px-3">
          <ConfirmationOnline
            texte={`Annuler l'inscription de ${l.nom} ?${l.paiement.paye_cents > 0 ? ` ${euros(l.paiement.paye_cents)} seront à rembourser.` : ""}`}
            libelle="Oui, annuler"
            backLabel="Garder"
            namedByQuestion
            danger
            envoi={changeStatus.isPending}
            onConfirm={() => setStatus("cancelled")}
            onCancel={() => {
              setPanel(null);
              more.current?.focus();
            }}
          />
        </div>
      )}
      {actions && panel === "plan" && <PlanPanel l={l} gestes={actions} close={back} />}
    </li>
  );
}

function Item({ danger = false, onClick, children }: { danger?: boolean; onClick: () => void; children: string }) {
  return (
    <button type="button" role="menuitem" tabIndex={-1} onClick={onClick} className={`${menuItem} ${danger ? "!text-alerte" : ""}`}>
      {children}
    </button>
  );
}

function RowError({ error, outil: tool }: { error: unknown; outil: boolean }) {
  return (
    <p role="alert" className="m-0 mt-2 text-secondaire font-bold text-alerte md:px-3 md:text-right">
      {errorMessage(error, tool)}
    </p>
  );
}

// The payment plan of the line, right under it: reading it, posing it, ticking
// an installment (`PaymentPlan`), and where the automatic reminders stand.
function PlanPanel({ l, gestes: actions, close }: { l: RegistrationDetails; gestes: Actions; close: () => void }) {
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => box.current?.querySelector<HTMLElement>("[data-schedule-title]")?.focus(), []);
  return (
    <div ref={box} data-testid="plan-panel" className="mt-3 flex flex-col gap-3 rounded-2xl border border-encre/10 bg-fond-vide p-4 md:mx-3">
      <PaymentPlan
        registration={l}
        listId={actions.listeId}
        reminderDays={actions.formulaire.plan_reminder_days}
        ccEmail={actions.formulaire.plan_cc_email}
        announce={actions.announce}
        focusAfterReread={(what, from) => actions.aim({ inscription: l.id, quoi: what }, actions.page, from)}
        outil={!!actions.page.outil}
      />
      {l.echeancier?.retard && (
        <p className="m-0 text-secondaire text-texte-discret first-letter:uppercase" data-testid="retard-echeancier">
          {followUps(l.echeancier.retard)}
        </p>
      )}
      <button type="button" onClick={close} className={`${smallButton} self-start`}>
        Fermer l'échéancier
      </button>
    </div>
  );
}

// « Encaisser »: money already received, how much and how. The kind (deposit,
// balance, full) follows from the amounts. Asking for an online payment goes
// through the person's page.
function CollectPopover({
  id,
  l,
  gestes: actions,
  triggers,
  close,
  dismiss,
  openPlan,
}: {
  id: string;
  l: RegistrationDetails;
  gestes: Actions;
  triggers: RefObject<HTMLElement | null>[];
  close: () => void;
  dismiss: () => void;
  openPlan: () => void;
}) {
  const collect = useCollect(actions.listeId);
  const box = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const errorId = useId();
  const groupId = useId();
  const { paye_cents: paid, du_cents: due, lien_ouvert: openLink } = l.paiement;
  const rest = Math.max(due - paid, 0);
  const [amount, setAmount] = useState(rest ? String(rest / 100).replace(".", ",") : "");
  const [method, setMethod] = useState<PaymentMethodKey>("transfer");
  const [invalid, setInvalid] = useState(false);

  useEffect(() => field.current?.focus({ preventScroll: true }), []);
  useEffect(() => {
    // Hidden behind the fold on the last lines: bring the whole box in.
    box.current?.scrollIntoView?.({ block: "nearest" });
  }, []);
  useEffect(() => {
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!box.current?.contains(target) && !triggers.some((t) => t.current?.contains(target))) dismiss();
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  });

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (collect.isPending) return;
    // Read like everywhere: « 1.234 » never becomes 1,23 €, « 1.234,50 » reads.
    const cents = readPositifAmount(amount);
    setInvalid(cents === null);
    if (cents === null) return field.current?.focus();
    const before = actions.page;
    const from = document.activeElement;
    collect.mutateAsync({ participantId: l.participant_id, montantCents: cents, genre: paid > 0 ? "balance" : cents < due ? "deposit" : "full", methode: method }).then(
      () => {
        // An online link still open would be paid twice: the box stays, and offers to cancel it.
        actions.announce(`${euros(cents)} encaissés pour ${l.nom}.${openLink ? " Un lien de paiement est encore ouvert." : ""}`);
        actions.aim({ inscription: l.id, quoi: openLink ? "encaisser" : undefined }, before, from);
        if (!openLink) dismiss();
      },
      () => {}, // Said in the box.
    );
  };

  return (
    <div
      ref={box}
      id={id}
      role="dialog"
      aria-label={`Encaisser un paiement de ${l.nom}`}
      data-testid="encaisser"
      onKeyDown={(e: KeyboardEvent) => {
        if (e.key === "Escape" && !e.defaultPrevented) {
          e.preventDefault();
          close();
        }
      }}
      className="absolute inset-x-0 top-[calc(100%-8px)] z-20 flex scroll-mb-28 flex-col gap-3 rounded-menu bg-white p-4 text-left shadow-menu md:left-auto md:right-3 md:top-[58px] md:w-[300px]"
    >
      <form onSubmit={submit} className="flex flex-col gap-3" aria-label={`Encoder un paiement pour ${l.nom}`}>
        <label className="flex flex-col gap-[5px] text-libelle font-black text-encre">
          Montant reçu (€)
          <input
            ref={field}
            data-amount
            inputMode="decimal"
            autoComplete="off"
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            aria-invalid={invalid || undefined}
            aria-describedby={invalid ? errorId : undefined}
            className={`h-11 w-full rounded-champ border border-filet-champ bg-white px-3 text-base font-normal text-encre aria-[invalid=true]:border-alerte md:h-10 md:text-courant ${focus}`}
          />
        </label>
        {invalid && (
          <p id={errorId} role="alert" className="m-0 text-secondaire font-bold text-alerte">
            Indique un montant plus grand que zéro.
          </p>
        )}
        <div role="radiogroup" aria-labelledby={groupId} className="flex flex-col gap-[5px]">
          <span id={groupId} className="text-libelle font-black text-encre">
            Reçu par
          </span>
          <div className="grid grid-cols-2 gap-1.5">
            {actions.formulaire.payment_methods.map((m) => (
              <label
                key={m.key}
                className="flex h-11 cursor-pointer items-center gap-2 rounded-champ border border-piste-switch bg-white px-2.5 text-secondaire font-bold text-encre has-[:checked]:border-prune has-[:checked]:bg-tuile-lavande has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-1 has-[:focus-visible]:outline-prune md:h-[38px]"
              >
                <input type="radio" name={`${id}-method`} value={m.key} checked={method === m.key} onChange={() => setMethod(m.key)} className="sr-only" />
                <Icon name={ICONS[m.key]} size={16} />
                {m.label}
              </label>
            ))}
          </div>
        </div>
        {collect.isError && (
          <p key={collect.submittedAt} role="alert" className="m-0 text-secondaire font-bold text-alerte">
            {errorMessage(collect.error, !!actions.page.outil)}
          </p>
        )}
        <button type="submit" data-save aria-disabled={collect.isPending || undefined} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}>
          {collect.isPending ? "Enregistrement…" : "Enregistrer le paiement"}
        </button>
      </form>
      {openLink && <OpenLink l={l} lien={openLink} gestes={actions} />}
      {l.echeancier && (
        <button type="button" onClick={openPlan} className={`min-h-11 self-center text-secondaire text-prune underline hover:text-encre md:min-h-6 ${focus}`}>
          Voir son échéancier
        </button>
      )}
    </div>
  );
}

// Un lien de paiement encore ouvert, à côté de l'encaissement à la main : si
// l'argent arrive autrement, la personne pourrait aussi régler le lien. Il ne
// s'annule jamais tout seul (un virement peut être en route) : le geste est
// explicite, confirmé sur place.
function OpenLink({ l, lien: link, gestes: actions }: { l: RegistrationDetails; lien: { id: number; montant_cents: number }; gestes: Actions }) {
  const cancel = useCancelLink(actions.listeId);
  const [confirm, setConfirm] = useState(false);
  const button_ = useRef<HTMLButtonElement>(null);
  const [nFeedback, setNFeedback] = useState(0);
  // Le focus revient au bouton quand la confirmation se replie sans annuler.
  useEffect(() => {
    if (nFeedback > 0) button_.current?.focus();
  }, [nFeedback]);

  return (
    <div className="flex flex-col gap-1 rounded-xl border border-ton-attention/20 bg-tuile-ble p-3" data-testid="lien-ouvert">
      <p className="m-0 text-sm font-bold text-encre">Un lien de paiement est encore ouvert</p>
      <p className="m-0 text-xs text-encre-douce">
        {euros(link.montant_cents)} payables en ligne. Si l'argent est arrivé autrement, annule le lien : sinon {l.nom} peut payer deux fois.
      </p>
      {confirm ? (
        <ConfirmationOnline
          texte={`Annuler le lien de paiement de ${euros(link.montant_cents)} pour ${l.nom} ? Il ne pourra plus être payé.`}
          libelle="Annuler le lien"
          envoi={cancel.isPending}
          danger
          backLabel="Garder le lien"
          namedByQuestion
          onConfirm={() => {
            if (cancel.isPending) return;
            const before = actions.page;
            const from = document.activeElement;
            cancel.mutate(link.id, {
              onSuccess: () => {
                setConfirm(false);
                actions.announce(`Lien de paiement annulé pour ${l.nom}.`);
                actions.aim({ inscription: l.id, quoi: "encaisser" }, before, from);
              },
            });
          }}
          onCancel={() => {
            setConfirm(false);
            setNFeedback((n) => n + 1);
          }}
        />
      ) : (
        <button
          ref={button_}
          type="button"
          onClick={() => {
            cancel.reset();
            setConfirm(true);
          }}
          className={`${buttonClass} self-start border-2 border-alerte bg-white text-sm text-alerte`}
        >
          Annuler le lien
        </button>
      )}
      {cancel.isError && (
        // Une clé par envoi : un second refus identique se remonte et s'annonce.
        <p key={cancel.submittedAt} role="alert" className="m-0 text-sm font-semibold text-alerte">
          {errorMessage(cancel.error, !!actions.page.outil)}
        </p>
      )}
    </div>
  );
}

