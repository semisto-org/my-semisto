import { useState } from "react";
import { useParams } from "react-router";
import { useSessionBudget, type BudgetRow, type BudgetScenario, type SessionBudget } from "../../api/academyBudget";
import { ApiError } from "../../api/client";
import { SegmentedControl } from "../../ui/Fields";
import { SideDrawer } from "../../ui/Drawer";
import { BudgetLineForm } from "./BudgetLineForm";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader, AppLink, euros } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// The « Budget » tab of a session (mock-up approved on 2026-12-24): what we plan,
// what is spent, where the session lands. The switch counts today's registrations
// or the target. A planned cost opens in a drawer to be corrected; a real expense
// is entered in Administratif.

const eyebrow = "text-sur-titre font-black uppercase tracking-[0.1em] text-texte-discret";
const cell = "px-2 py-3 align-middle";

const CHIPS: Record<BudgetRow["state"], { label: string; tone: string }> = {
  upcoming: { label: "À venir", tone: "bg-tuile-lavande text-encre-douce" },
  partial: { label: "En partie", tone: "bg-tuile-ble text-ton-attention" },
  done: { label: "Réalisée", tone: "bg-tuile-pousse text-ton-succes" },
  unplanned: { label: "Pas prévue", tone: "bg-tuile-rose text-ton-erreur" },
};

function shortDay(iso: string) {
  const sameYear = iso.slice(0, 4) === String(new Date().getFullYear());
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", ...(sameYear ? {} : { year: "numeric" }), timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`));
}

const people = (n: number, one: string, many: string) => `${n} ${n < 2 ? one : many}`;

function breakEvenText(b: SessionBudget) {
  if (!b.unit_price_incl_vat_cents) return "Fixe un prix pour savoir dès quand les coûts sont couverts";
  if (b.break_even_count === null) return "À ce prix, les coûts ne sont jamais couverts";
  if (b.break_even_count === 0) return "Coûts déjà couverts";
  return `Coûts couverts dès ${people(b.break_even_count, "inscrit·e", "inscrit·es")}`;
}

export function Budget() {
  const { id } = useParams();
  const page = useSessionBudget(id);
  const missing = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="Budget" />
      {page.data ? (
        <>
          <SessionHeader entete={page.data.entete} actif="budget" />
          <Content budget={page.data} />
        </>
      ) : missing ? (
        <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
      ) : page.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le budget.</p>
          <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du budget…
        </p>
      )}
    </div>
  );
}

function Content({ budget }: { budget: SessionBudget }) {
  const [key, setKey] = useState(budget.default_scenario);
  const [drawer, setDrawer] = useState<{ line: string | null } | null>(null);
  const [said, setSaid] = useState("");
  const s = budget.scenarios.find((x) => x.key === key) ?? budget.scenarios[0]!;
  const edited = drawer?.line ? s.rows.find((r) => r.line?.id === drawer.line) : undefined;
  const open = (row: BudgetRow) => (budget.writable && row.line ? () => setDrawer({ line: row.line!.id }) : undefined);

  return (
    <div className="flex flex-col gap-5">
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3">
        <div className="flex flex-col gap-1">
          <h2 className="m-0 text-2xl font-black text-encre">Budget de l'activité</h2>
          <p className="m-0 text-[15px] text-texte-discret">Ce qu'on prévoit, ce qui est dépensé, et où on va atterrir.</p>
        </div>
        {budget.scenarios.length > 1 && (
          <div className="max-sm:w-full max-sm:[&>div]:w-full max-sm:[&_button]:flex-1 max-sm:[&_button]:justify-center">
            <SegmentedControl
              label="Nombre de participant·es compté"
              valeur={s.key}
              onChange={setKey}
              choix={budget.scenarios.map((x) => ({ valeur: x.key, libelle: x.key === "current" ? people(x.count, "inscrit·e", "inscrit·es") : people(x.count, "visé·e", "visé·es") }))}
            />
          </div>
        )}
      </div>
      <p role="status" className="sr-only" data-testid="budget-said">
        {said}
      </p>

      <Figures budget={budget} s={s} />

      <section aria-labelledby="budget-costs" className={`${cardClass} flex flex-col gap-3 px-[18px] pb-4 pt-5 sm:px-[22px] sm:pb-5`}>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h3 id="budget-costs" className="m-0 text-[19px] font-black text-encre">
            Dépenses
          </h3>
          <div className="flex flex-wrap gap-2.5">
            {budget.price_url && (
              <AppLink url={budget.price_url} className={`${buttonClass} border border-encre/20 bg-white text-encre max-sm:hidden`}>
                Voir le calcul du prix
              </AppLink>
            )}
            {budget.writable && (
              <button type="button" onClick={() => setDrawer({ line: null })} className={`${buttonClass} bg-encre text-white`} data-testid="budget-add">
                <span>Ajouter<span className="max-sm:sr-only"> une dépense prévue</span></span>
              </button>
            )}
          </div>
        </div>
        {s.rows.length === 0 ? (
          <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">
            Rien de prévu pour l'instant. {budget.writable && "Ajoute ce que cette activité va coûter : le résultat prévu se calcule tout seul."}
          </p>
        ) : (
          <>
            <Table s={s} open={open} />
            <List s={s} open={open} />
          </>
        )}
        {budget.price_url && (
          <AppLink url={budget.price_url} className={`${buttonClass} border border-encre/20 bg-white text-encre sm:hidden`}>
            Voir le calcul du prix
          </AppLink>
        )}
        <p className="m-0 text-secondaire leading-normal text-texte-discret">
          Montants hors TVA. Une dépense prévue reste ici : elle n'entre ni dans la comptabilité, ni dans la TVA, ni dans le bilan clôturé.
        </p>
      </section>

      {drawer && (!drawer.line || edited) && (
        <SideDrawer titleId="budget-line-title" onClose={() => setDrawer(null)}>
          <BudgetLineForm
            budget={budget}
            scenario={s}
            row={edited}
            onClose={() => setDrawer(null)}
            onDone={(text) => {
              setDrawer(null);
              setSaid(text);
            }}
          />
        </SideDrawer>
      )}
    </div>
  );
}

function Figures({ budget, s }: { budget: SessionBudget; s: BudgetScenario }) {
  const spent = budget.real_expenses_count === 0 ? "Aucune dépense dans l'Administratif" : `${people(budget.real_expenses_count, "dépense", "dépenses")} dans l'Administratif`;
  const tiles: { label: string; cents: number; hint: string; tone: string; hintTone: string; place: string }[] = [
    { label: "Recettes, hors TVA", cents: s.revenue_cents, hint: s.revenue_detail, tone: "sm:bg-tuile-lavande", hintTone: "text-encre-douce", place: "" },
    { label: "Déjà dépensé", cents: s.real_cents, hint: spent, tone: "sm:bg-tuile-ble", hintTone: "text-encre-douce", place: "" },
    { label: "Encore à venir", cents: s.remaining_cents, hint: "Prévu, pas encore dépensé", tone: "", hintTone: "text-encre-douce", place: "" },
  ];
  // On a phone the result comes first and the three others fold into one card.
  return (
    <dl className="m-0 flex flex-col gap-2.5 sm:grid sm:grid-cols-2 sm:gap-4 lg:grid-cols-4" data-testid="budget-figures">
      <div className="flex flex-col gap-[7px] rounded-carte bg-encre px-[18px] py-4 text-white sm:order-last" data-testid="budget-result">
        <dt className="text-secondaire font-bold">Résultat prévu</dt>
        <dd className="m-0 text-3xl font-black leading-none tabular-nums">{euros(s.result_cents)}</dd>
        <dd className="m-0 text-secondaire text-tuile-lavande">{breakEvenText(budget)}</dd>
      </div>
      <div className="flex flex-col divide-y divide-encre/7 rounded-carte bg-white px-[18px] py-1 shadow-carte-douce sm:contents sm:divide-y-0">
        {tiles.map((t) => (
          <div key={t.label} className={`flex items-center justify-between gap-3 py-3 text-encre sm:flex-col sm:items-stretch sm:justify-start sm:gap-[7px] sm:rounded-carte sm:px-[18px] sm:py-4 ${t.tone || "sm:bg-white"}`}>
            <dt className="text-[15px] sm:text-secondaire sm:font-bold">{t.label}</dt>
            <dd className="m-0 text-[15px] font-black tabular-nums sm:text-3xl sm:leading-none">{euros(t.cents)}</dd>
            <dd className={`m-0 hidden text-secondaire sm:block ${t.hintTone}`}>{t.hint}</dd>
          </div>
        ))}
      </div>
    </dl>
  );
}

type Rows = { s: BudgetScenario; open: (row: BudgetRow) => (() => void) | undefined };

function StateChip({ row }: { row: BudgetRow }) {
  const c = CHIPS[row.state];
  return (
    <span className={`inline-flex flex-none items-center whitespace-nowrap rounded-full px-2.5 py-1 text-pastille font-bold ${c.tone}`}>
      {c.label}
      {row.state === "upcoming" && row.due_on && ` · ${shortDay(row.due_on)}`}
    </span>
  );
}

// The button covers its whole row: the target is the row, the name is what is read.
function Name({ row, onOpen }: { row: BudgetRow; onOpen: (() => void) | undefined }) {
  if (!onOpen) return <span className="text-[15px] font-bold text-encre [overflow-wrap:anywhere]">{row.label}</span>;
  return (
    <button type="button" onClick={onOpen} aria-label={`Modifier ${row.label}`} className={`rounded-md text-left text-[15px] font-bold text-encre [overflow-wrap:anywhere] after:absolute after:inset-0 after:content-[''] group-hover:underline ${focus}`}>
      {row.label}
    </button>
  );
}

function Table({ s, open }: Rows) {
  const head = `${eyebrow} ${cell}`;
  return (
    <table className="w-full table-fixed border-collapse max-sm:hidden" data-testid="budget-table">
      <caption className="sr-only">Dépenses prévues et réelles, hors TVA</caption>
      <thead>
        <tr className="border-b border-encre/7">
          <th scope="col" className={`${head} w-[34%] text-left`}>
            Dépense
          </th>
          <th scope="col" className={`${head} w-[13%] text-right`}>
            Prévu
          </th>
          <th scope="col" className={`${head} w-[13%] text-right`}>
            Réel
          </th>
          <th scope="col" className={`${head} w-[14%] text-right`}>
            À venir
          </th>
          <th scope="col" className={`${head} w-[26%] pl-5 text-left`}>
            État
          </th>
        </tr>
      </thead>
      <tbody className="text-[15px] tabular-nums text-encre">
        {s.rows.map((r) => {
          const onOpen = open(r);
          return (
            <tr key={r.key} className={`group relative border-b border-encre/7 ${onOpen ? "hover:bg-survol-liste" : ""}`} data-testid="budget-row">
              <th scope="row" className={`${cell} text-left font-normal`}>
                <Name row={r} onOpen={onOpen} />
                {r.detail && <span className="mt-0.5 block text-secondaire text-texte-discret">{r.detail}</span>}
              </th>
              <td className={`${cell} text-right`}>{r.planned_cents > 0 && euros(r.planned_cents)}</td>
              <td className={`${cell} text-right font-bold`}>{r.real_cents !== 0 && euros(r.real_cents)}</td>
              <td className={`${cell} text-right text-encre-douce`}>{euros(r.remaining_cents)}</td>
              <td className={`${cell} pl-5`}>
                <StateChip row={r} />
              </td>
            </tr>
          );
        })}
      </tbody>
      <tfoot>
        <tr className="bg-fond-vide text-[15px] font-black tabular-nums text-encre">
          <th scope="row" className={`${cell} rounded-l-champ text-left font-black`}>
            Total
          </th>
          <td className={`${cell} text-right`}>{euros(s.planned_cents)}</td>
          <td className={`${cell} text-right`}>{euros(s.real_cents)}</td>
          <td className={`${cell} text-right`}>{euros(s.remaining_cents)}</td>
          <td className={`${cell} rounded-r-champ pl-5`}>Au final : {euros(s.final_cents)}</td>
        </tr>
      </tfoot>
    </table>
  );
}

function List({ s, open }: Rows) {
  return (
    <div className="sm:hidden" data-testid="budget-list">
      <ul className="m-0 list-none p-0">
        {s.rows.map((r) => (
          <li key={r.key} className="group relative flex flex-col gap-1.5 border-t border-encre/7 py-3.5">
            <div className="flex items-center justify-between gap-2.5">
              <Name row={r} onOpen={open(r)} />
              <StateChip row={r} />
            </div>
            {r.detail && <p className="m-0 text-secondaire text-texte-discret">{r.detail}</p>}
            <p className="m-0 text-secondaire tabular-nums text-encre-douce">
              Prévu <strong>{euros(r.planned_cents)}</strong> · Réel <strong>{euros(r.real_cents)}</strong>
            </p>
          </li>
        ))}
      </ul>
      <p className="m-0 flex justify-between rounded-champ bg-fond-vide px-3 py-[13px] text-[15px] font-black tabular-nums text-encre">
        <span>Au final</span>
        <span>{euros(s.final_cents)}</span>
      </p>
    </div>
  );
}
