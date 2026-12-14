import { useSearchParams } from "react-router";
import { useFinancesPoles, type FinancesPoles } from "../../api/finances";
import { focus, Lien } from "../academy/CadreAcademy";
import { CadreFinances, Periodes, useLentilleFinances } from "./CadreFinances";
import { CalculPopover } from "./CalculPopover";

// « Qui fait vivre quoi » (v1 `financio/poles`, ISC-1529 → ISC-1531) : la
// cascade des contributions des pôles jusqu'au résultat, une carte par pôle,
// les frais communs ligne par ligne, et les pots des bilans clôturés, qui se
// lisent même sans pièce importée.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const titre2 = "m-0 text-lg font-semibold text-encre";
const etiquette = "block text-xs font-semibold uppercase tracking-[0.08em] text-texte-discret";

export function Poles() {
  const lentille = useLentilleFinances();
  const [params] = useSearchParams();
  const requete = useFinancesPoles(params, lentille === true);
  return (
    <CadreFinances titre="Qui fait vivre quoi" lentille={lentille} requete={requete} memeVide>
      {(page) => <Contenu page={page} />}
    </CadreFinances>
  );
}

function Contenu({ page }: { page: FinancesPoles }) {
  const { waterfall, cards, common } = page;
  return (
    <>
      <Periodes periods={page.periods} />
      {!page.frame.empty && waterfall && cards && common && (
        <>
          <Cascade waterfall={waterfall} />
          <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
            {cards.map((c) => (
              <Carte key={c.id} carte={c} />
            ))}
          </div>
          <FraisCommuns common={common} />
        </>
      )}
      <Pots pots={page.pots} />
    </>
  );
}

const TON_BARRE = { pole: "bg-data-recettes", outside: "bg-data-recettes/60", common: "bg-data-depenses", result: "bg-encre" } as const;

function Cascade({ waterfall }: { waterfall: NonNullable<FinancesPoles["waterfall"]> }) {
  // La zone de dessin : la hauteur de l'échelle et la place du montant au-dessus
  // (un bouton de 44 px, posé 4 px au-dessus de la barre la plus haute).
  const zone = waterfall.height + 52;
  return (
    <section className={section} aria-labelledby="finances-waterfall-title" data-testid="finances-waterfall">
      <h2 id="finances-waterfall-title" className={titre2}>
        {waterfall.title}
      </h2>
      <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{waterfall.hint}</p>
      {waterfall.coverage.map((c) => (
        <p key={c} className="mb-0 mt-3 rounded-lg bg-tuile-ble px-3 py-2 text-sm leading-snug text-ton-attention">
          {c}
        </p>
      ))}
      <div role="region" aria-label={`Graphique : ${waterfall.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
        <ol className="m-0 flex min-w-[560px] list-none gap-3 p-0">
          {waterfall.bars.map((bar) => {
            const ton = bar.kind === "result" ? TON_BARRE.result : bar.negative ? "bg-data-depenses" : TON_BARRE[bar.kind];
            const texte = bar.kind === "result" ? "text-encre" : bar.negative ? "text-ton-erreur" : "text-encre";
            return (
              <li key={`${bar.kind}-${bar.label}`} className="flex min-w-0 flex-1 flex-col" data-testid={bar.kind === "result" ? "finances-step-result" : "finances-step"}>
                {/* Le nom de la marche se lit avant son montant ; il s'affiche dessous. */}
                <span className={`order-last mt-2 text-center text-sm font-semibold leading-tight ${bar.kind === "result" ? "text-encre" : "text-encre"}`}>{bar.label}</span>
                <div className="relative border-b border-encre/10" style={{ height: zone }}>
                  <div aria-hidden="true" className="pointer-events-none absolute -left-3 right-0 border-t border-encre/20" style={{ bottom: waterfall.zero }} />
                  <div aria-hidden="true" className={`absolute inset-x-2 rounded-md ${ton}`} style={{ bottom: bar.bottom, height: bar.height }} />
                  <div className={`absolute inset-x-0 text-center text-sm font-bold tabular-nums ${texte}`} style={{ bottom: bar.value_bottom }}>
                    <CalculPopover calcul={bar.calcul} value={bar.value} />
                  </div>
                </div>
              </li>
            );
          })}
        </ol>
      </div>
    </section>
  );
}

function Carte({ carte }: { carte: NonNullable<FinancesPoles["cards"]>[number] }) {
  const id = `finances-pole-${carte.id}`;
  const tons = { revenues: "text-encre", direct: "text-encre", contribution: "text-encre" } as const;
  return (
    <section
      className="flex min-w-0 flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-5"
      aria-labelledby={id}
      data-testid="finances-pole-card"
      data-unlinked={carte.unlinked}
    >
      <h2 id={id} className="m-0 text-xl font-semibold tracking-tight text-encre">
        {carte.label}
      </h2>
      <dl className="m-0 grid grid-cols-[repeat(auto-fit,minmax(7.5rem,1fr))] gap-3">
        {carte.figures.map((f) => (
          <div key={f.key} className="flex min-w-0 flex-col">
            <dt className={etiquette}>{f.label}</dt>
            <dd className={`m-0 text-xl font-semibold tabular-nums ${tons[f.key]}`}>
              {f.value === "–" && !f.calcul ? (
                <>
                  <span aria-hidden="true">–</span>
                  <span className="sr-only">aucun</span>
                </>
              ) : (
                <CalculPopover calcul={f.calcul} value={f.value} align="left" />
              )}
            </dd>
          </div>
        ))}
      </dl>
      {carte.unlinked_text && (
        <p className="m-0 text-sm leading-relaxed text-ton-attention" data-testid="finances-pole-unlinked">
          {carte.unlinked_text}
        </p>
      )}
      {carte.hours && (
        <>
          <div>
            <div className="flex flex-wrap items-baseline gap-x-2 text-sm text-encre-douce">
              <span className="font-semibold">{carte.hours.text}</span>
              <span className="flex-1" />
              <span className="text-texte-discret">{carte.hours.split}</span>
            </div>
            <div aria-hidden="true" className="mt-1.5 flex h-2.5 overflow-hidden rounded-full bg-tuile-lavande">
              <div className="bg-data-recettes" style={{ width: `${carte.hours.billable_bar}%` }} />
              <div className="bg-data-depenses" style={{ width: `${carte.hours.semos_bar}%` }} />
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-3 rounded-lg bg-fond-vide px-3 py-1 text-sm">
            <span className="text-encre-douce">{carte.hours.per_hour_label}</span>
            <span className="flex-1" />
            <span className="font-bold tabular-nums text-encre">
              {carte.hours.per_hour === "–" && !carte.hours.per_hour_calcul ? (
                <>
                  <span aria-hidden="true">–</span>
                  <span className="sr-only">aucun</span>
                </>
              ) : (
                <CalculPopover calcul={carte.hours.per_hour_calcul} value={carte.hours.per_hour} />
              )}
            </span>
          </div>
        </>
      )}
    </section>
  );
}

function FraisCommuns({ common }: { common: NonNullable<FinancesPoles["common"]> }) {
  return (
    <section className={section} aria-labelledby="finances-common-title" data-testid="finances-common">
      <div className="flex flex-wrap items-baseline gap-3">
        <h2 id="finances-common-title" className={titre2}>
          {common.title}
        </h2>
        <div className="flex-1" />
        <span className="text-lg font-semibold tabular-nums text-encre">{common.total}</span>
      </div>
      <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{common.hint}</p>
      <ul className="m-0 mt-4 grid list-none grid-cols-1 gap-3 p-0 sm:grid-cols-2 lg:grid-cols-4">
        {common.items.map((item) => (
          <li key={item.label} className="min-w-0">
            <Lien
              url={item.url}
              className={`flex h-full flex-col gap-1 rounded-xl border border-encre/7 p-4 no-underline transition hover:border-prune/40 ${focus}`}
            >
              <span className="text-sm text-encre-douce">{item.label}</span>
              <span className="text-lg font-semibold tabular-nums text-encre">{item.value}</span>
              <span className="text-xs text-texte-discret">{item.share}</span>
            </Lien>
          </li>
        ))}
      </ul>
    </section>
  );
}

function Pots({ pots }: { pots: FinancesPoles["pots"] }) {
  return (
    <section className={section} aria-labelledby="finances-pots-title" data-testid="finances-pots">
      <h2 id="finances-pots-title" className={titre2}>
        {pots.title}
      </h2>
      <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{pots.hint}</p>
      {pots.any ? (
        <ul className="m-0 mt-4 grid list-none grid-cols-1 gap-3 p-0 sm:grid-cols-2 lg:grid-cols-4">
          {pots.items.map((pot) => (
            <li
              key={`${pot.kind}-${pot.label}`}
              className={`flex min-w-0 flex-col gap-1 rounded-xl border p-4 ${pot.kind === "common" ? "border-prune/20 bg-tuile-lavande/40" : "border-encre/7"}`}
              data-testid={`finances-pot-${pot.kind}`}
            >
              <span className={`text-sm ${pot.kind === "common" ? "font-semibold text-encre" : "text-encre-douce"}`}>{pot.label}</span>
              <span className={`text-lg font-semibold tabular-nums ${pot.negative ? "text-ton-erreur" : "text-encre"}`}>{pot.value}</span>
              <span className="text-xs text-texte-discret">{pot.closings}</span>
            </li>
          ))}
        </ul>
      ) : (
        <p className="mb-0 mt-4 text-sm text-texte-discret" data-testid="finances-pots-empty">
          {pots.empty}
        </p>
      )}
    </section>
  );
}
