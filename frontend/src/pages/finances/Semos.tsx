import { useCallback, useId, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useFinancesSemos, useReviewSemosFlag, type FinancesSemos } from "../../api/finances";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { focus } from "../academy/CadreAcademy";
import { CadreFinances, useLentilleFinances } from "./CadreFinances";

// « Les Semos » (v1 `financio/semos`, ISC-1606, ISC-1610) : le tableau de bord
// du groupe de pilotage, pour tout le hub. Des totaux seulement. Ce que le
// contrôle nocturne a retenu se relit ici : valider (créditée la nuit
// suivante) ou écarter avec un mot que la personne reçoit par email.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const titre2 = "m-0 text-lg font-semibold text-encre";
const etiquette = "text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret";
const geste = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-semibold ${focus}`;

export function Semos() {
  const lentille = useLentilleFinances();
  const [params] = useSearchParams();
  const requete = useFinancesSemos(params.get("structure_id"), lentille === true);
  return (
    <CadreFinances titre="Les Semos" lentille={lentille} requete={requete} memeVide>
      {(page) => <Contenu page={page} />}
    </CadreFinances>
  );
}

function Contenu({ page }: { page: FinancesSemos }) {
  if (!page.open)
    return (
      <p className="m-0 rounded-2xl border border-dashed border-encre/10 px-4 py-8 text-center text-sm text-texte-discret" data-testid="finances-semos-not-open">
        {page.not_open}
      </p>
    );
  const { kpis, chain, flags, months, poles, history } = page;
  if (!kpis || !chain || !flags || !months || !poles) return null;
  return (
    <>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
        {kpis.map((k) => (
          <div key={k.key} className="flex min-w-0 flex-col gap-1.5 rounded-2xl border border-encre/10 bg-white p-5" data-testid={`finances-semos-${k.key}`}>
            <span className={etiquette}>{k.label}</span>
            <span className={`text-3xl font-semibold tracking-tight tabular-nums ${k.good ? "text-ton-succes" : "text-encre"}`}>{k.value}</span>
            {k.sub && <span className="text-sm leading-snug text-texte-discret">{k.sub}</span>}
          </div>
        ))}
      </div>

      <p className={`m-0 inline-flex items-center gap-2 text-sm ${chain.ok ? "text-texte-discret" : "font-semibold text-ton-erreur"}`} data-testid="finances-semos-chain">
        <span aria-hidden="true" className={`h-2 w-2 flex-none rounded-full ${chain.ok ? "bg-ton-succes" : "bg-alerte"}`} />
        {chain.text}
      </p>

      <Relecture flags={flags} />

      <section className={section} aria-labelledby="finances-semos-months-title" data-testid="finances-semos-months">
        <h2 id="finances-semos-months-title" className={titre2}>
          {months.title}
        </h2>
        <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{months.hint}</p>
        <div role="region" aria-label={`Tableau : ${months.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
          <table className="w-full min-w-[640px] border-collapse text-sm">
            <thead>
              <tr className="border-b border-encre/10 text-left text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">
                <th scope="col" className="sticky left-0 z-[1] bg-white py-2 pr-4">
                  {months.columns.month}
                </th>
                {(["created", "exchanged", "melted", "absorbed", "ratio"] as const).map((c) => (
                  <th key={c} scope="col" className="py-2 pr-4 text-right last:pr-0">
                    {months.columns[c]}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody className="divide-y divide-encre/7">
              {months.rows.map((m) => (
                <tr key={m.month} data-testid="finances-semos-month">
                  <th scope="row" className="sticky left-0 z-[1] bg-white py-3 pr-4 text-left align-top font-semibold text-encre">
                    {m.month}
                  </th>
                  <td className="py-3 pr-4 text-right align-top tabular-nums">
                    <span className="font-semibold text-encre">{m.created}</span>
                    {m.created_parts && <span className="block text-xs text-texte-discret">{m.created_parts}</span>}
                  </td>
                  <td className="py-3 pr-4 text-right align-top tabular-nums text-encre-douce">{m.exchanged}</td>
                  <td className="py-3 pr-4 text-right align-top tabular-nums text-encre-douce">{m.melted}</td>
                  <td className="py-3 pr-4 text-right align-top tabular-nums text-encre-douce">{m.absorbed}</td>
                  <td className="py-3 text-right align-top tabular-nums text-encre-douce">{m.ratio}</td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              <tr className="border-t border-encre/10 font-semibold text-encre" data-testid="finances-semos-total">
                <th scope="row" className="sticky left-0 z-[1] bg-white py-3 pr-4 text-left">
                  {months.total.label}
                </th>
                <td className="py-3 pr-4 text-right tabular-nums">{months.total.created}</td>
                <td className="py-3 pr-4 text-right tabular-nums">{months.total.exchanged}</td>
                <td className="py-3 pr-4 text-right tabular-nums">{months.total.melted}</td>
                <td className="py-3 pr-4 text-right tabular-nums">{months.total.absorbed}</td>
                <td className="py-3 text-right tabular-nums">{months.total.ratio}</td>
              </tr>
            </tfoot>
          </table>
        </div>
      </section>

      <section className={section} aria-labelledby="finances-semos-poles-title" data-testid="finances-semos-poles">
        <h2 id="finances-semos-poles-title" className={titre2}>
          {poles.title}
        </h2>
        {poles.items.length === 0 ? (
          <p className="mb-0 mt-2 text-sm text-texte-discret">{poles.empty}</p>
        ) : (
          <ul className="m-0 mt-3 list-none divide-y divide-encre/7 p-0">
            {poles.items.map((p) => (
              <li key={p.label} className="flex items-center justify-between gap-4 py-2.5 text-sm">
                <span className="inline-flex items-center gap-2 text-encre">
                  <span aria-hidden="true" className="h-2.5 w-2.5 rounded-sm" style={{ background: p.color }} />
                  {p.label}
                </span>
                <span className="font-semibold tabular-nums text-encre">{p.value}</span>
              </li>
            ))}
          </ul>
        )}
      </section>

      {history && (
        <section className={section} aria-labelledby="finances-semos-history-title" data-testid="finances-semos-history">
          <h2 id="finances-semos-history-title" className={titre2}>
            {history.title}
          </h2>
          <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{history.hint}</p>
          <dl className="m-0 mt-4 grid grid-cols-1 gap-4 min-[360px]:grid-cols-2 lg:grid-cols-4">
            {history.items.map((h) => (
              <div key={h.label} className="min-w-0">
                <dt className={etiquette}>{h.label}</dt>
                <dd className="m-0 mt-1 text-xl font-semibold tabular-nums text-encre">{h.value}</dd>
                {h.sub && <dd className="m-0 text-xs text-texte-discret">{h.sub}</dd>}
              </div>
            ))}
          </dl>
        </section>
      )}
    </>
  );
}

// ISC-1610 : relire ce que le contrôle nocturne a retenu.
function Relecture({ flags }: { flags: NonNullable<FinancesSemos["flags"]> }) {
  const L = flags.labels;
  const id = useId();
  const h2 = useRef<HTMLHeadingElement>(null);
  const champs = useRef(new Map<number, HTMLTextAreaElement>());
  // Le champ qui vient de s'ouvrir prend le focus quand il est rendu.
  const aOuvrir = useRef<number | null>(null);
  const [refusMot, setRefusMot] = useState(0);
  const ecarteurs = useRef(new Map<number, HTMLButtonElement>());
  const [ouvert, setOuvert] = useState<number | null>(null);
  const [mots, setMots] = useState<Record<number, string>>({});
  const [manque, setManque] = useState<number | null>(null);
  const [dit, annoncer] = useAnnouncer();
  const [refus, setRefus, refusCle] = useAlertText();
  const relire = useReviewSemosFlag();

  const echec = (e: unknown) => {
    const message = e instanceof ApiError ? (e.details as { error?: { message?: string } }).error?.message : undefined;
    setRefus(message ?? "La relecture n'a pas abouti. Réessaie dans un instant.");
  };
  // Le refus prend le focus au moment où il est rendu (une référence stable,
  // appelée pour chaque nouvelle alerte puisque la clé change). Les rappels de
  // la mutation arrivent groupés : un minuteur posé là passerait avant le rendu.
  const prendFocus = useCallback((el: HTMLParagraphElement | null) => el?.focus(), []);
  const reussi = (texte: string) => {
    setOuvert(null);
    setManque(null);
    annoncer(texte);
    h2.current?.focus();
  };
  const valider = (flagId: number) => {
    setRefus(null);
    relire.mutate({ id: flagId, decision: "clear" }, { onSuccess: () => reussi(flags.cleared), onError: echec });
  };
  const ecarter = (e: FormEvent, flagId: number) => {
    e.preventDefault();
    setRefus(null);
    const note = (mots[flagId] ?? "").trim();
    if (!note) {
      setManque(flagId);
      setRefusMot((n) => n + 1);
      champs.current.get(flagId)?.focus();
      return;
    }
    relire.mutate({ id: flagId, decision: "reject", note }, { onSuccess: () => reussi(flags.rejected), onError: echec });
  };

  const aRelire = flags.to_review.length > 0;
  return (
    <section
      id="semos-flags"
      className={`min-w-0 scroll-mt-24 rounded-2xl border p-5 sm:p-6 ${aRelire ? "border-ton-attention/20 bg-tuile-ble" : "border-encre/10 bg-white"}`}
      aria-labelledby={`${id}-titre`}
      data-testid="finances-semos-flags"
    >
      <h2 id={`${id}-titre`} ref={h2} tabIndex={-1} className={`${titre2} focus:outline-none`}>
        {L.title}
      </h2>
      <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{L.hint}</p>
      {refus && (
        <p key={refusCle} ref={prendFocus} role="alert" tabIndex={-1} className="mb-0 mt-3 rounded-lg bg-tuile-rose px-3 py-2 text-sm text-ton-erreur focus:outline-none">
          {refus}
        </p>
      )}
      {!aRelire ? (
        <p className="mb-0 mt-3 text-sm text-texte-discret" data-testid="finances-semos-flags-empty">
          {L.empty}
        </p>
      ) : (
        <ul className="m-0 mt-4 flex list-none flex-col gap-3 p-0">
          {flags.to_review.map((f) => {
            const erreur = manque === f.id;
            return (
              <li key={f.id} className="min-w-0 rounded-xl border border-encre/10 bg-white p-4" data-testid="finances-semos-flag">
                <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
                  <span className="font-semibold text-encre">{f.user}</span>
                  <span className="text-sm tabular-nums text-texte-discret">{f.line}</span>
                </div>
                <p className="mb-0 mt-1 text-sm text-encre-douce">{f.reason}</p>
                {f.own ? (
                  // Personne ne relit ses propres heures : pas de geste, la raison
                  // à la place (rien qui prenne le focus pour rien).
                  <p className="mb-0 mt-3 text-sm font-medium text-encre-douce" data-testid="finances-semos-flag-own">
                    {f.alone ? L.own_alone : L.own}
                  </p>
                ) : (
                  <div className="mt-3 flex flex-wrap gap-3">
                    <button
                      type="button"
                      aria-disabled={relire.isPending || undefined}
                      onClick={() => {
                        if (!relire.isPending) valider(f.id);
                      }}
                      className={`${geste} bg-vert-action text-white hover:bg-vert-action-fort aria-disabled:opacity-60`}
                      data-testid="finances-semos-flag-clear"
                    >
                      {L.clear}
                      <span className="sr-only">
                        {" "}
                        : {f.user}, {f.line}
                      </span>
                    </button>
                    <button
                      type="button"
                      ref={(b) => {
                        if (b) ecarteurs.current.set(f.id, b);
                        else ecarteurs.current.delete(f.id);
                      }}
                      aria-expanded={ouvert === f.id}
                      aria-controls={`${id}-ecarter-${f.id}`}
                      onClick={() => {
                        setManque(null);
                        setOuvert(ouvert === f.id ? null : f.id);
                        aOuvrir.current = ouvert === f.id ? null : f.id;
                      }}
                      className={`${geste} border border-encre/20 text-encre-douce hover:bg-survol-liste`}
                      data-testid="finances-semos-flag-reject"
                    >
                      {L.reject}
                      <span className="sr-only">
                        {" "}
                        : {f.user}, {f.line}
                      </span>
                    </button>
                  </div>
                )}
                {!f.own && ouvert === f.id && (
                  <form
                    id={`${id}-ecarter-${f.id}`}
                    noValidate
                    onSubmit={(e) => ecarter(e, f.id)}
                    onKeyDown={(e) => {
                      if (e.key === "Escape") {
                        setOuvert(null);
                        ecarteurs.current.get(f.id)?.focus();
                      }
                    }}
                    className="mt-3 flex flex-col gap-2"
                  >
                    <label htmlFor={`${id}-mot-${f.id}`} className="text-sm font-medium text-encre-douce">
                      {L.note_label}
                    </label>
                    <textarea
                      id={`${id}-mot-${f.id}`}
                      ref={(t) => {
                        if (t) champs.current.set(f.id, t);
                        else champs.current.delete(f.id);
                        if (t && aOuvrir.current === f.id) {
                          aOuvrir.current = null;
                          t.focus();
                        }
                      }}
                      rows={2}
                      value={mots[f.id] ?? ""}
                      onChange={(e) => setMots({ ...mots, [f.id]: e.target.value })}
                      aria-invalid={erreur || undefined}
                      aria-describedby={[erreur ? `${id}-mot-${f.id}-erreur` : null, `${id}-mot-${f.id}-aide`].filter(Boolean).join(" ")}
                      className={`block w-full rounded-lg border px-3 py-2 text-sm text-encre ${focus} ${erreur ? "border-alerte" : "border-filet-champ"}`}
                    />
                    <span id={`${id}-mot-${f.id}-aide`} className="text-xs text-texte-discret">
                      {L.note_placeholder}
                    </span>
                    {erreur && (
                      <span key={refusMot} id={`${id}-mot-${f.id}-erreur`} role="alert" className="text-sm text-alerte">
                        {flags.note_required}
                      </span>
                    )}
                    <div>
                      <button
                        type="submit"
                        aria-disabled={relire.isPending || undefined}
                        className={`${geste} bg-encre-douce text-white hover:bg-encre aria-disabled:opacity-60`}
                        data-testid="finances-semos-flag-reject-submit"
                      >
                        {L.reject_submit}
                      </button>
                    </div>
                  </form>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {flags.reviewed.length > 0 && (
        <>
          <h3 className={`mb-0 mt-5 ${etiquette}`}>{L.reviewed_title}</h3>
          <ul className="m-0 mt-2 list-none divide-y divide-encre/7 p-0">
            {flags.reviewed.map((f) => (
              <li key={f.id} className="flex flex-col gap-0.5 py-2 text-sm sm:flex-row sm:items-baseline sm:justify-between sm:gap-4" data-testid="finances-semos-flag-reviewed">
                <span className="min-w-0 text-encre">
                  {f.user} · <span className="tabular-nums text-texte-discret">{f.line}</span>
                </span>
                <span className={`flex-none text-xs ${f.cleared ? "text-ton-succes" : "text-texte-discret"}`}>{f.decision}</span>
              </li>
            ))}
          </ul>
        </>
      )}
      <p role="status" className="sr-only" data-testid="finances-semos-status">
        {dit}
      </p>
    </section>
  );
}
