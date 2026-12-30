import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { refusalMessage, refusalOf, type OptionGroup, type Option } from "../../api/administration";
import { confirmUbo, saveMandate, deleteMandate, useGovernance, type Governance as GovernanceData, type Mandate, type MandateInput } from "../../api/administrationGovernance";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { SearchedChoice } from "./SearchSelect";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { Close, withIt as withBase, day, useRecordTitle } from "./SharedRecords";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A18) : la Gouvernance d'une structure (v1 `administratio/governance`).
// Le conseil d'administration (mandats en fonction avec ce qui demande un
// geste, puis l'historique), l'approbation des comptes, le registre UBO et le
// registre des membres. Les registres légaux se lisent tels qu'ils sont tenus :
// un mandat qui prend fin reçoit sa date de fin effective et passe dans
// l'historique ; la suppression ne sert qu'à corriger une erreur de saisie.
// Le tiroir (`?record=` un id, ou `nouveau`) inscrit ou corrige un mandat
// (admins du hub).

const BASE = "/administration/governance";
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(BASE, params, changements);

const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
const withoutAccents = (s: string) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
// Les listes du formulaire viennent entières avec l'écran : on cherche dedans.
const searcher = (options: Option[]) => (q: string) => {
  const t = withoutAccents(q.trim());
  return Promise.resolve<OptionGroup[]>([{ libelle: null, options: t ? options.filter((o) => withoutAccents(o.libelle).includes(t)) : options }]);
};
const finishedMandates = (n: number) => (n === 1 ? "1 mandat terminé" : `${n} mandats terminés`);
const effective = (n: number) => (n === 0 ? "Aucun membre effectif" : n === 1 ? "1 membre effectif" : `${n} membres effectifs`);
const withoutHome = (n: number) => (n === 1 ? "1 membre effectif sans domicile au registre" : `${n} membres effectifs sans domicile au registre`);

// La gouvernance d'une structure (le cas sans structure est rendu à part).
type Outfit = GovernanceData & {
  structure: NonNullable<GovernanceData["structure"]>;
  ubo: NonNullable<GovernanceData["ubo"]>;
  registre: NonNullable<GovernanceData["registre"]>;
};

const ALERT_TONES: Record<string, string> = { expiring: "bg-tuile-ble text-ton-attention" };
const yourAlert = (key: string) => ALERT_TONES[key] ?? "bg-tuile-rose text-ton-erreur";

// Rend le focus au lien d'un mandat, où qu'il soit passé (en fonction ou dans
// l'historique, qu'on déplie alors).
function mandateLink(id: number | null): HTMLElement | null {
  const link = id === null ? null : document.querySelector<HTMLElement>(`[data-cle="${id}"] [data-opens-drawer]`);
  const details = link?.closest("details");
  if (details && !details.open) details.open = true;
  return link ?? document.querySelector<HTMLElement>("main h1");
}

export function Governance() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useGovernance(params, lens === true);
  const record = params.get("record");
  const [announcement, setAnnouncement] = useState("");
  // Après un enregistrement ou une suppression, où rendre le focus.
  const backAfter = useRef<number | null | undefined>(undefined);
  const close = () => navigate(withIt(params, { record: null }), { replace: true });

  return (
    <AdministrationFrame
      titre="Gouvernance"
      screen="governance"
      lentille={lens}
      query={query}
      structureRequired
      subtitle={(g) =>
        g.structure ? `Ce que ${g.structure.nom} doit tenir à côté de ses comptes : son conseil d'administration, son registre UBO et son registre des membres.` : "Le conseil d'administration, le registre UBO et le registre des membres d'une structure."
      }
      actions={(g) =>
        g.admin &&
        g.structure && (
          <Link to={withIt(params, { record: "new" })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau mandat
          </Link>
        )
      }
    >
      {(g) => {
        if (!g.structure || !g.ubo || !g.registre)
          return (
            <div className={`${cardClass} p-6`} data-testid="sans-structure">
              <h2 className="m-0 text-xl font-black text-encre">Aucune structure pour l'instant</h2>
              <p className="mb-0 mt-2 text-encre-douce">La gouvernance se tient par structure : son conseil, son registre UBO et son registre des membres.</p>
            </div>
          );
        const data = { ...g, structure: g.structure, ubo: g.ubo, registre: g.registre };
        const all = [...g.conseil.en_fonction, ...g.conseil.termines];
        const current = record === "new" ? null : (all.find((m) => m.id === Number(record)) ?? null);
        return (
          <div className="flex min-w-0 flex-col gap-8" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {announcement}
            </p>
            <Advice g={data} params={params} />
            <Accounts g={data} />
            <Ubo g={data} announce={setAnnouncement} />
            <Registre g={data} />
            {g.admin && g.options && record !== null && (record === "new" || current) && (
              <MandateDrawer
                key={record}
                mandate={current}
                g={data}
                onClose={close}
                announce={setAnnouncement}
                onFinished={(id) => {
                  backAfter.current = id;
                  close();
                }}
                onDeleted={(id) => {
                  // Le focus va au mandat voisin (suivant, sinon précédent).
                  const ids = all.map((m) => m.id);
                  const i = ids.indexOf(id);
                  backAfter.current = ids[i + 1] ?? ids[i - 1] ?? null;
                  close();
                }}
                retour={() => {
                  const target = backAfter.current;
                  if (target === undefined) return null;
                  backAfter.current = undefined;
                  return mandateLink(target);
                }}
              />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Le conseil d'administration ──────────────────────────────────────────────

function Advice({ g, params }: { g: GovernanceData; params: URLSearchParams }) {
  const { en_fonction: in_function, termines: finished } = g.conseil;
  return (
    <section aria-labelledby="gouv-conseil" className="flex flex-col gap-3" data-testid="conseil">
      <div>
        <h2 id="gouv-conseil" className="m-0 text-lg font-black text-encre">
          Conseil d'administration
        </h2>
        <p className="m-0 mt-1 max-w-3xl text-sm text-texte-discret">
          Chaque nomination et chaque fin de mandat se déposent au greffe pour publication aux annexes du Moniteur belge, dans le mois.
        </p>
      </div>
      {in_function.length === 0 ? (
        <p className={`${cardClass} m-0 p-4 text-sm text-encre-douce`} data-testid="conseil-vide">
          Aucun mandat en cours n'est encore inscrit.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Mandats en fonction" data-testid="mandats-en-fonction">
          {in_function.map((m) => (
            <li key={m.id} data-cle={m.id} className={`${cardClass} flex flex-col gap-2 p-4 sm:flex-row sm:items-start sm:justify-between`}>
              <div className="flex min-w-0 flex-col gap-1">
                <p className="m-0 flex flex-wrap items-baseline gap-x-2">
                  <span className="break-words font-bold text-encre">{m.full_name}</span>
                  <span className="text-sm text-encre-douce">{m.role.libelle}</span>
                </p>
                <dl className="m-0 grid grid-cols-[auto_1fr] gap-x-3 gap-y-0.5 text-sm text-encre-douce">
                  <dt className="text-texte-discret">Depuis le</dt>
                  <dd className="m-0 tabular-nums">
                    {day(m.starts_on)}
                    {m.nomme_par && <span className="block text-xs text-texte-discret">{m.nomme_par}</span>}
                  </dd>
                  <dt className="text-texte-discret">Jusqu'au</dt>
                  <dd className="m-0 tabular-nums">{m.ends_on ? day(m.ends_on) : "Durée indéterminée"}</dd>
                  <dt className="text-texte-discret">Publié au Moniteur</dt>
                  <dd className="m-0 tabular-nums">{m.published_on ? day(m.published_on) : "Pas encore"}</dd>
                </dl>
              </div>
              <div className="flex flex-wrap items-center gap-2 sm:justify-end">
                {m.alertes.length > 0 && (
                  <ul className="m-0 flex list-none flex-wrap gap-1 p-0" aria-label="À faire">
                    {m.alertes.map((a) => (
                      <li key={a.cle} data-alerte={a.cle} className={`rounded-full px-2 py-0.5 text-xs font-bold ${yourAlert(a.cle)}`}>
                        {a.libelle}
                      </li>
                    ))}
                  </ul>
                )}
                {g.admin && (
                  <Link to={withIt(params, { record: String(m.id) })} data-opens-drawer="" className={secondaryClass}>
                    Modifier<span className="sr-only"> le mandat de {m.full_name}</span>
                  </Link>
                )}
              </div>
            </li>
          ))}
        </ul>
      )}
      {finished.length > 0 && (
        <details className="text-sm" data-testid="mandats-termines">
          <summary className={`inline-flex min-h-11 cursor-pointer items-center rounded-lg font-bold text-encre-douce ${focus}`}>{finishedMandates(finished.length)}</summary>
          <ul className="m-0 mt-1 flex list-none flex-col gap-1 p-0 text-encre-douce">
            {finished.map((m) => (
              <li key={m.id} data-cle={m.id} className="flex flex-wrap items-center gap-x-2">
                <span className="break-words">
                  {m.full_name} · {m.role.libelle} · {day(m.starts_on)} au {day(m.ended_on ?? m.ends_on ?? m.starts_on)}
                </span>
                {g.admin && (
                  <Link
                    to={withIt(params, { record: String(m.id) })}
                    data-opens-drawer=""
                    className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}
                  >
                    Modifier<span className="sr-only"> le mandat de {m.full_name}</span>
                  </Link>
                )}
              </li>
            ))}
          </ul>
        </details>
      )}
    </section>
  );
}

// ── L'approbation des comptes (écran v1 de l'exercice) ───────────────────────

function Accounts({ g }: { g: Outfit }) {
  return (
    <section aria-labelledby="gouv-comptes" className="flex flex-col gap-3" data-testid="comptes">
      <h2 id="gouv-comptes" className="m-0 text-lg font-black text-encre">
        Approbation des comptes
      </h2>
      {g.comptes.length === 0 ? (
        <p className={`${cardClass} m-0 p-4 text-sm text-encre-douce`}>Aucun exercice terminé pour l'instant.</p>
      ) : (
        <ul className={`${cardClass} m-0 flex list-none flex-col divide-y divide-encre/7 p-0`}>
          {g.comptes.map((y) => (
            <li key={y.id}>
              <AppLink
                url={y.url}
                data-step={y.etape}
                className={`flex min-h-11 flex-wrap items-center justify-between gap-2 px-4 py-3 text-sm no-underline hover:bg-survol-liste ${focus}`}
              >
                <span className="font-bold text-encre">{y.titre}</span>
                {" "}
                <span className={y.en_retard ? "font-bold text-ton-erreur" : y.etape === "filed" ? "text-ton-succes" : "text-encre-douce"}>
                  {y.en_retard && <span className="sr-only">En retard : </span>}
                  {y.texte}
                </span>
              </AppLink>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// ── Le registre UBO ──────────────────────────────────────────────────────────

function Ubo({ g, announce }: { g: Outfit; announce: (t: string) => void }) {
  const client = useQueryClient();
  const uid = useId();
  const [date, setDate] = useState(today());
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  const dateField = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (nbRefusal) dateField.current?.focus();
  }, [nbRefusal]);

  const registering = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const fees = await confirmUbo(g.structure.id, date);
      client.setQueriesData<GovernanceData>({ queryKey: ["administratif", "gouvernance"] }, (x) => (x && x.structure?.id === fees.structure?.id ? fees : x));
      void client.invalidateQueries({ queryKey: ["administratif"] });
      announce("Confirmation du registre UBO inscrite.");
    } catch (x) {
      setError(refusalMessage(refusalOf(x), "La confirmation n'a pas pu être inscrite. Réessaie."));
      setNbRefusal((n) => n + 1);
    } finally {
      setSending(false);
    }
  };

  const ok = g.ubo.statut === "ok";
  return (
    <section aria-labelledby="gouv-ubo" className="flex flex-col gap-3" data-testid="ubo" data-standing={g.ubo.statut}>
      <h2 id="gouv-ubo" className="m-0 text-lg font-black text-encre">
        Registre UBO
      </h2>
      <div className={`${cardClass} flex flex-col gap-4 p-4 lg:flex-row lg:items-start lg:justify-between`}>
        <div className="max-w-2xl">
          <p className={`m-0 text-sm font-bold ${ok ? "text-ton-succes" : "text-ton-erreur"}`} data-testid="ubo-texte">
            {g.ubo.texte}
          </p>
          <p className="m-0 mt-1 text-sm text-texte-discret">
            Les bénéficiaires effectifs d'une ASBL sont ses administrateurs et ses représentants. Le registre se confirme chaque année sur MyMinfin et se met à jour dans
            le mois de tout changement au conseil.
          </p>
        </div>
        {g.admin && (
          <form onSubmit={(e) => void registering(e)} noValidate aria-label="Inscrire la confirmation UBO" className="flex flex-col gap-2">
            <div className="flex flex-wrap items-end gap-2">
              <label className={labelClass}>
                Confirmé le
                <input
                  ref={dateField}
                  type="date"
                  required
                  value={date}
                  onChange={(e) => setDate(e.target.value)}
                  aria-invalid={error ? true : undefined}
                  aria-describedby={`${uid}-erreur`}
                  className={`${fieldClass} border-filet-champ`}
                />
              </label>
              <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} whitespace-nowrap bg-encre text-white aria-disabled:opacity-60`}>
                {sending ? "Inscription…" : "Inscrire la confirmation"}
              </button>
            </div>
            <p id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte empty:hidden">
              {error ?? ""}
            </p>
          </form>
        )}
      </div>
    </section>
  );
}

// ── Le registre des membres ──────────────────────────────────────────────────

function Registre({ g }: { g: Outfit }) {
  const missing = g.registre.sans_domicile;
  return (
    <section aria-labelledby="gouv-registre" className="flex flex-col gap-3" data-testid="registre">
      <h2 id="gouv-registre" className="m-0 text-lg font-black text-encre">
        Registre des membres
      </h2>
      <div className={`${cardClass} flex flex-col gap-3 p-4`}>
        <div className="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
          <div className="max-w-2xl">
            <p className="m-0 text-sm font-bold text-encre">{effective(g.registre.effectifs)}</p>
            <p className="m-0 mt-1 text-sm text-texte-discret">
              Les membres effectifs avec leur domicile, leur date d'admission et, s'ils sont sortis, la décision et sa date. Le registre se tient au siège et se montre à
              tout membre qui le demande.
            </p>
          </div>
          <a href={g.registre.pdf} className={`${buttonClass} self-start whitespace-nowrap bg-encre text-white hover:bg-encre-douce`} data-testid="registre-pdf">
            Registre des membres (PDF)
          </a>
        </div>
        {missing.length > 0 && (
          <div className="border-t border-encre/7 pt-3" data-testid="sans-domicile">
            <p className="m-0 text-sm font-bold text-ton-erreur" id="gouv-sans-domicile">
              {withoutHome(missing.length)}
            </p>
            <ul className="m-0 flex list-none flex-wrap gap-x-3 p-0 text-sm" aria-labelledby="gouv-sans-domicile">
              {missing.map((r) => (
                <li key={r.id}>
                  <AppLink url={r.url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                    {r.nom}
                  </AppLink>
                </li>
              ))}
            </ul>
          </div>
        )}
      </div>
    </section>
  );
}

// ── Le tiroir : inscrire ou corriger un mandat ───────────────────────────────

function MandateDrawer({
  mandate,
  g,
  onClose,
  announce,
  onFinished,
  onDeleted,
  retour: back,
}: {
  mandate: Mandate | null;
  g: Outfit;
  onClose: () => void;
  announce: (text: string) => void;
  onFinished: (id: number | null) => void;
  onDeleted: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const client = useQueryClient();
  const titleId = useId();
  const uid = useId();
  const options = g.options!;
  const [v, setV] = useState<MandateInput>({
    structure_id: String(g.structure.id),
    member_id: mandate?.member_id ? String(mandate.member_id) : "",
    full_name: mandate?.full_name ?? "",
    role: mandate?.role.cle ?? options.roles[0]?.cle ?? "",
    starts_on: mandate?.starts_on ?? today(),
    ends_on: mandate?.ends_on ?? "",
    appointed_by_assembly_id: mandate?.appointed_by_assembly_id ? String(mandate.appointed_by_assembly_id) : "",
    published_on: mandate?.published_on ?? "",
    ended_on: mandate?.ended_on ?? "",
    notes: mandate?.notes ?? "",
  });
  const labelOf = (list: Option[], key: string) => list.find((o) => o.cle === key)?.libelle ?? null;
  // Les AG proposées sont celles de la structure regardée ; un mandat d'une
  // autre structure se nomme depuis son écran.
  const assemblies = v.structure_id === String(g.structure.id) ? options.assemblees : [];
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<{ texte: string; champs: Record<string, string[]> } | null>(null);
  const [confirm, setConfirm] = useState(false);
  const alert = useRef<HTMLParagraphElement>(null);
  const title = useRecordTitle();
  const trigger = useRef<HTMLButtonElement>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);
  const [renderFocus, setRenderFocus] = useState(0);
  useEffect(() => {
    if (renderFocus) trigger.current?.focus();
  }, [renderFocus]);

  const reread = () => Promise.all([client.invalidateQueries({ queryKey: ["administratif", "gouvernance"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);
  const refusal = (e: unknown, defaultValue: string) => {
    const r = refusalOf(e);
    setError({ texte: refusalMessage(r, defaultValue), champs: r.champs ?? {} });
    setNbRefusal((n) => n + 1);
  };
  const name = () => v.full_name.trim() || labelOf(options.membres, v.member_id) || mandate?.full_name || "";

  const save = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const r = await saveMandate(mandate?.id ?? null, v);
      await reread();
      announce(mandate ? `Mandat de ${name()} mis à jour.` : `Mandat de ${name()} inscrit.`);
      onFinished(r.id);
    } catch (x) {
      refusal(x, "Le mandat n'a pas pu être enregistré. Réessaie.");
    } finally {
      setSending(false);
    }
  };

  const remove = async () => {
    if (!mandate || sending) return;
    setSending(true);
    setError(null);
    try {
      await deleteMandate(mandate.id);
      client.setQueriesData<GovernanceData>({ queryKey: ["administratif", "gouvernance"] }, (x) =>
        x
          ? {
              ...x,
              conseil: { en_fonction: x.conseil.en_fonction.filter((m) => m.id !== mandate.id), termines: x.conseil.termines.filter((m) => m.id !== mandate.id) },
            }
          : x,
      );
      void reread();
      announce(`Mandat de ${mandate.full_name} supprimé.`);
      onDeleted(mandate.id);
    } catch (x) {
      refusal(x, "Le mandat n'a pas pu être supprimé. Réessaie.");
      setSending(false);
    }
  };

  const invalid = (...keys: string[]) =>
    keys.some((c) => error?.champs[c]?.length) ? { "aria-invalid": true as const, "aria-describedby": `${titleId}-erreur` } : {};
  const help = (id: string, ...keys: string[]) => {
    const err = keys.some((c) => error?.champs[c]?.length);
    return { "aria-invalid": err || undefined, "aria-describedby": err ? `${titleId}-erreur ${uid}-${id}` : `${uid}-${id}` };
  };

  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      <article className="flex flex-col" data-testid="fiche-mandat">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            {mandate ? `Modifier le mandat de ${mandate.full_name}` : "Inscrire un mandat"}
          </h2>
          {error && (
            <p id={`${titleId}-erreur`} ref={alert} role="alert" tabIndex={-1} className="m-0 mt-2 text-sm font-bold text-alerte focus:outline-none">
              {error.texte}
            </p>
          )}
        </header>
        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          <form onSubmit={(e) => void save(e)} noValidate aria-label={mandate ? "Modifier le mandat" : "Inscrire le mandat"} className="flex flex-col gap-4">
            <div className="grid gap-3 sm:grid-cols-2">
              <div className={`${labelClass} min-w-0`}>
                <span id={`${uid}-membre`}>Membre</span>
                <SearchedChoice
                  etiquette="Membre"
                  valeur={v.member_id}
                  libelle={labelOf(options.membres, v.member_id)}
                  search={searcher(options.membres)}
                  vide="Pas un membre inscrit ici"
                  onChoose={(key) => setV({ ...v, member_id: key })}
                  invalid={Boolean(error?.champs.member?.length)}
                  describedBy={error?.champs.member?.length ? `${titleId}-erreur` : undefined}
                  testId="mandat-membre"
                />
              </div>
              <label className={labelClass}>
                Nom complet
                <input
                  value={v.full_name}
                  onChange={(e) => setV({ ...v, full_name: e.target.value })}
                  placeholder="Repris du membre s'il est vide"
                  autoComplete="off"
                  className={`${fieldClass} border-filet-champ`}
                  {...invalid("full_name")}
                />
              </label>
              <label className={labelClass}>
                Fonction
                <select value={v.role} onChange={(e) => setV({ ...v, role: e.target.value })} className={`${fieldClass} border-filet-champ`} {...invalid("role")}>
                  {options.roles.map((o) => (
                    <option key={o.cle} value={o.cle}>
                      {o.libelle}
                    </option>
                  ))}
                </select>
              </label>
              {options.structures.length > 1 && (
                <label className={labelClass}>
                  Structure
                  <select
                    value={v.structure_id}
                    onChange={(e) => setV({ ...v, structure_id: e.target.value, appointed_by_assembly_id: "" })}
                    className={`${fieldClass} border-filet-champ`}
                    {...invalid("structure")}
                  >
                    {options.structures.map((o) => (
                      <option key={o.cle} value={o.cle}>
                        {o.libelle}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              <label className={labelClass}>
                Début du mandat
                <input type="date" required value={v.starts_on} onChange={(e) => setV({ ...v, starts_on: e.target.value })} className={`${fieldClass} border-filet-champ`} {...invalid("starts_on")} />
              </label>
              <div className="flex flex-col gap-1">
                <label className={labelClass}>
                  Fin prévue
                  <input type="date" value={v.ends_on} onChange={(e) => setV({ ...v, ends_on: e.target.value })} className={`${fieldClass} border-filet-champ`} {...help("fin", "ends_on")} />
                </label>
                <span id={`${uid}-fin`} className="text-sm text-texte-discret">
                  Selon les statuts ou la décision de l'AG. Vide pour une durée indéterminée.
                </span>
              </div>
              <div className={`${labelClass} min-w-0`}>
                <span>Nommé·e par l'AG</span>
                <SearchedChoice
                  etiquette="Nommé·e par l'AG"
                  valeur={v.appointed_by_assembly_id}
                  libelle={labelOf(assemblies, v.appointed_by_assembly_id)}
                  search={searcher(assemblies)}
                  vide="Pas de décision d'AG (cooptation…)"
                  onChoose={(key) => setV({ ...v, appointed_by_assembly_id: key })}
                  invalid={Boolean(error?.champs.appointed_by_assembly?.length)}
                  describedBy={error?.champs.appointed_by_assembly?.length ? `${titleId}-erreur` : undefined}
                  testId="mandat-assemblee"
                />
              </div>
              <div className="flex flex-col gap-1">
                <label className={labelClass}>
                  Publié au Moniteur belge le
                  <input
                    type="date"
                    value={v.published_on}
                    onChange={(e) => setV({ ...v, published_on: e.target.value })}
                    className={`${fieldClass} border-filet-champ`}
                    {...help("publie", "published_on")}
                  />
                </label>
                <span id={`${uid}-publie`} className="text-sm text-texte-discret">
                  Date de publication aux annexes. Vide tant que ce n'est pas fait.
                </span>
              </div>
              <div className="flex flex-col gap-1">
                <label className={labelClass}>
                  Fin effective
                  <input type="date" value={v.ended_on} onChange={(e) => setV({ ...v, ended_on: e.target.value })} className={`${fieldClass} border-filet-champ`} {...help("finie", "ended_on")} />
                </label>
                <span id={`${uid}-finie`} className="text-sm text-texte-discret">
                  Démission, révocation ou fin anticipée. Le mandat passe alors dans l'historique.
                </span>
              </div>
              <label className={`${labelClass} sm:col-span-2`}>
                Notes
                <textarea value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} rows={2} className={`${fieldClass} border-filet-champ py-2`} />
              </label>
            </div>
            <div className="flex flex-wrap gap-2">
              <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
                {sending ? "Enregistrement…" : "Enregistrer le mandat"}
              </button>
              <button type="button" onClick={onClose} className={secondaryClass}>
                Annuler
              </button>
            </div>
          </form>

          {mandate && (
            <section aria-labelledby={`${uid}-suppression`} className="flex flex-col gap-2 border-t border-encre/7 pt-4">
              <h3 id={`${uid}-suppression`} className="m-0 text-sm font-black text-encre">
                Supprimer ce mandat
              </h3>
              <p className="m-0 text-sm text-encre-douce" id={`${uid}-suppression-aide`}>
                Seulement pour une erreur de saisie. Un mandat qui prend fin garde sa trace : indique plutôt sa fin effective.
              </p>
              {confirm ? (
                <Confirmation
                  texte={`Supprimer le mandat de ${mandate.full_name} ? Il disparaîtra de l'historique du conseil.`}
                  libelle="Supprimer le mandat"
                  envoi={sending}
                  onCancel={() => {
                    setConfirm(false);
                    setRenderFocus((n) => n + 1);
                  }}
                  onConfirm={() => void remove()}
                />
              ) : (
                <div>
                  <button
                    ref={trigger}
                    type="button"
                    aria-describedby={`${uid}-suppression-aide`}
                    onClick={() => {
                      setError(null);
                      setConfirm(true);
                    }}
                    className={`${secondaryClass} text-ton-erreur`}
                  >
                    Supprimer ce mandat
                  </button>
                </div>
              )}
            </section>
          )}
        </div>
      </article>
    </SideDrawer>
  );
}

function Confirmation({ texte: text, libelle: label, envoi: sending, onCancel, onConfirm }: { texte: string; libelle: string; envoi: boolean; onCancel: () => void; onConfirm: () => void }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={label} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">{text}</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={sending || undefined} onClick={() => !sending && onConfirm()} className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
          {sending ? "Envoi…" : label}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </div>
  );
}
