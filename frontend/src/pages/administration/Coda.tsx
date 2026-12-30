import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { useQueryClient } from "@tanstack/react-query";
import { euros, refusalMessage, refusalOf } from "../../api/administration";
import {
  codaPreview,
  CODA_MAX,
  undoCoda,
  importCoda,
  excerptText,
  useCoda,
  useImportCoda,
  type Preview,
  type Check,
  type Excerpt,
  type ImportRecord,
  type CodaView,
} from "../../api/administrationSettings";
import { card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { withIt, link as linkClass } from "./SharedRecords";
import {
  Announcement,
  dangerButton as dangerButtonClass,
  mainButton as mainButtonClass,
  secondaryButton as secondaryButtonClass,
  field as fieldClass,
  label as labelClass,
  instant,
  period,
  Section,
  useAnnouncement,
  useError,
} from "./SharedSettings";
import { useFocusBack } from "./Structures";
import { Empty } from "../../ui/Empty";

// Administratif › Import CODA (v1 `administratio/coda_imports`) : déposer
// l'extrait que la banque exporte, voir ce qu'il ferait (rien n'est écrit),
// l'importer, relire un import et son contrôle de solde, le défaire. Le
// fichier est lu ici et son texte part vers My Semisto seulement : aucun
// autre appel.

const BASE = "/administration/coda";

export function Coda() {
  const lens = useAdministrationLens();
  const [params] = useSearchParams();
  const query = useCoda(params, lens === true);
  const raw = params.get("import");
  const id = raw && /^\d+$/.test(raw) ? Number(raw) : null;
  const { texte: text, announce } = useAnnouncement();
  const back = useFocusBack("coda-historique", query.data);

  return (
    <AdministrationFrame<CodaView>
      titre="Import CODA"
      screen="transactions"
      lentille={lens}
      query={query}
      notFilter
      subtitle={() => "Les extraits de la banque, versés dans le grand livre sans doublon."}
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-8">
          <Announcement texte={text} />
          {id !== null ? (
            <CodaImportRecord id={id} params={params} announce={announce} />
          ) : (
            <>
              <Upload vue={v} announce={announce} />
              <History vue={v} params={params} />
            </>
          )}
          {id === null && <BackFromRecord retour={back} />}
        </div>
      )}
    </AdministrationFrame>
  );
}

// Revenu d'une fiche : le focus va à son lien dans l'historique.
function BackFromRecord({ retour: back }: { retour: (id: string) => void }) {
  const [params] = useSearchParams();
  const previous = useRef<string | null>(null);
  const come = params.get("from");
  useEffect(() => {
    if (come && come !== previous.current) back(`import-${come}`);
    previous.current = come;
  }, [come, back]);
  return null;
}

function Upload({ vue: view, announce }: { vue: CodaView; announce: (t: string) => void }) {
  const client = useQueryClient();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const [account, setAccount] = useState(view.comptes[0]?.id ?? 0);
  const [file, setFile] = useState<File | null>(null);
  const [sending, setSending] = useState(false);
  const [seen, setSeen] = useState<{ apercu: Preview; extrait: Excerpt } | null>(null);
  const e = useError();
  const fileField = useRef<HTMLInputElement>(null);
  const previewTitle = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (seen) previewTitle.current?.focus();
  }, [seen]);

  if (view.comptes.length === 0)
    return (
      <Section titre="Importer un extrait" id="coda-depot">
        <p className={`${cardClass} m-0 p-4 text-sm text-encre-douce`} data-testid="sans-compte">
          Aucun compte bancaire dans Administratif. Crée d'abord le compte de la banque.
        </p>
      </Section>
    );

  const see = async (ev: FormEvent) => {
    ev.preventDefault();
    if (sending) return;
    if (!file) return e.set("Choisis un fichier CODA.", { file: ["Choisis un fichier CODA."] });
    if (file.size > CODA_MAX)
      return e.set("Ce fichier est trop lourd pour un extrait CODA (2 Mo au plus).", {
        file: ["Ce fichier est trop lourd pour un extrait CODA (2 Mo au plus)."],
      });
    setSending(true);
    e.set(null);
    try {
      const excerpt = { cash_account_id: account, content: await excerptText(file), filename: file.name };
      const preview = await codaPreview(excerpt);
      setSeen({ apercu: preview, extrait: excerpt });
    } catch (err) {
      e.set(refusalMessage(refusalOf(err), "L'aperçu n'a pas abouti. Réessaie."), { file: [refusalMessage(refusalOf(err), "L'aperçu n'a pas abouti. Réessaie.")] });
    } finally {
      setSending(false);
    }
  };

  const importing = () => {
    if (!seen || sending) return;
    setSending(true);
    e.set(null);
    importCoda(seen.extrait).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          announce(r.message);
          navigate(withIt(BASE, params, { import: String(r.import_id), from: null }));
        }),
      (err) => {
        setSending(false);
        e.set(refusalMessage(refusalOf(err), "L'import n'a pas abouti. Réessaie."));
      },
    );
  };

  // Le formulaire revient vide : le fichier est à choisir à nouveau.
  const cancel = () => {
    setSeen(null);
    setFile(null);
    e.set(null);
    requestAnimationFrame(() => fileField.current?.focus());
  };

  return (
    <Section
      titre="Importer un extrait"
      id="coda-depot"
      aide="Le fichier .cod que la banque exporte. Un export qui en chevauche un autre ne crée aucun doublon ; un aperçu suit, rien n'est écrit avant de confirmer."
    >
      {!seen ? (
        <form onSubmit={see} noValidate className={`${cardClass} flex flex-col gap-3 p-4`} aria-labelledby="coda-depot">
          <div className="grid gap-3 sm:grid-cols-2">
            <label className={labelClass}>
              Compte bancaire
              <select value={account} onChange={(ev) => setAccount(Number(ev.target.value))} className={`${fieldClass} border-filet-champ`}>
                {view.comptes.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.iban ? `${c.nom} (${c.iban})` : c.nom}
                  </option>
                ))}
              </select>
            </label>
            <label className={labelClass}>
              Fichier CODA
              <input
                {...e.attributes("file")}
                ref={(el) => {
                  fileField.current = el;
                  e.attributes("file").ref(el);
                }}
                type="file"
                accept=".cod,.coda,.txt,text/plain"
                onChange={(ev) => setFile(ev.target.files?.[0] ?? null)}
                className={`${fieldClass} border-filet-champ file:mr-3 file:rounded-lg file:border-0 file:bg-tuile-lavande file:px-3 file:py-2 file:text-sm file:font-bold file:text-encre-douce`}
                data-testid="fichier"
              />
              {e.under("file")}
            </label>
          </div>
          <div>
            <button type="submit" aria-disabled={sending || undefined} className={mainButtonClass}>
              {sending ? "Lecture…" : "Voir l'aperçu"}
            </button>
          </div>
        </form>
      ) : (
        <div className={`${cardClass} flex flex-col gap-4 p-4`} data-testid="apercu">
          <div>
            <h3 ref={previewTitle} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
              Aperçu de l'import
            </h3>
            <p className="mb-0 mt-1 text-sm text-texte-discret">Rien n'est encore écrit. Vérifie, puis importe.</p>
          </div>
          <p className="m-0 text-sm text-encre">
            <strong>{seen.apercu.compte.nom}</strong>
            {[seen.apercu.iban, period(seen.apercu.periode.du, seen.apercu.periode.au)].filter(Boolean).map((x) => ` · ${x}`)}
          </p>
          <p className="m-0 text-sm text-texte-discret">
            Ancien solde {balanceOrDash(seen.apercu.soldes.ancien_cents)} · nouveau solde {balanceOrDash(seen.apercu.soldes.nouveau_cents)}
          </p>
          {seen.apercu.iban_pose && <p className="m-0 text-sm text-encre-douce">Le compte n'a pas encore d'IBAN : il recevra {seen.apercu.iban}, celui du fichier.</p>}
          <dl className="m-0 grid grid-cols-2 gap-3 sm:grid-cols-4" data-testid="comptes-apercu">
            {(
              [
                ["create", "à créer"],
                ["adopt", "déjà saisis, reconnus"],
                ["skip", "déjà importés"],
                ["ignored", "versements Stripe écartés"],
              ] as const
            ).map(([key, label]) => (
              <div key={key} className="rounded-xl border border-encre/10 p-3">
                <dt className="text-xs text-texte-discret">{label}</dt>
                <dd className="m-0 text-2xl font-black tabular-nums text-encre">{seen.apercu.comptes[key]}</dd>
              </div>
            ))}
          </dl>
          <Transactions
            legende="Mouvements de l'extrait"
            lignes={seen.apercu.mouvements.map((m, i) => ({
              cle: i,
              date: m.date,
              contrepartie: m.contrepartie,
              memo: m.memo,
              montant: m.montant_cents,
              etat: m.libelle,
              url: null,
            }))}
          />
          {e.block}
          <div className="flex flex-wrap gap-2">
            <button type="button" aria-disabled={sending || undefined} onClick={importing} className={mainButtonClass}>
              {sending
                ? "Import…"
                : seen.apercu.comptes.create === 0
                  ? "Rien à créer : enregistrer l'import"
                  : seen.apercu.comptes.create === 1
                    ? "Importer 1 mouvement"
                    : `Importer ${seen.apercu.comptes.create} mouvements`}
            </button>
            <button type="button" onClick={cancel} className={secondaryButtonClass}>
              Annuler
            </button>
          </div>
        </div>
      )}
    </Section>
  );
}

const balanceOrDash = (cents: number | null) => (cents === null ? <Empty /> : euros(cents));

function CheckBadge({ c }: { c: Check | null }) {
  if (!c || c.etat === "inconnu") return <Empty label="pas de contrôle" className="text-texte-discret" />;
  return c.etat === "ok" ? (
    <span className="rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-bold text-ton-succes">Tombe juste</span>
  ) : (
    <span className="rounded-full bg-tuile-rose px-2 py-0.5 text-xs font-bold text-ton-erreur">Écart {euros(c.ecart_cents ?? 0)}</span>
  );
}

function History({ vue: view, params }: { vue: CodaView; params: URLSearchParams }) {
  return (
    <Section titre="Imports précédents" id="coda-historique" compte={view.imports.length}>
      {view.imports.length === 0 ? (
        <p className={`${cardClass} m-0 p-4 text-sm text-encre-douce`} data-testid="historique-vide">
          Aucun extrait importé pour l'instant.
        </p>
      ) : (
        <div className={`${cardClass} overflow-x-auto ${focus}`} tabIndex={0} role="region" aria-label="Imports précédents">
          <table className="w-full min-w-[40rem] text-sm" data-testid="historique">
            <caption className="sr-only">Imports précédents</caption>
            <thead>
              <tr className="border-b border-encre/7 text-left text-xs font-bold text-texte-discret">
                <th scope="col" className="px-4 py-2">
                  Importé le
                </th>
                <th scope="col" className="px-4 py-2">
                  Compte
                </th>
                <th scope="col" className="px-4 py-2">
                  Période
                </th>
                <th scope="col" className="px-4 py-2">
                  Résultat
                </th>
                <th scope="col" className="px-4 py-2">
                  Contrôle
                </th>
                <th scope="col" className="px-4 py-2">
                  Par
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-encre/7">
              {view.imports.map((i) => (
                <tr key={i.id}>
                  <th scope="row" className="whitespace-nowrap px-4 py-1 text-left font-normal">
                    <Link
                      id={`import-${i.id}`}
                      to={withIt(BASE, params, { import: String(i.id), from: null })}
                      className={`${linkClass} inline-flex min-h-11 items-center`}
                    >
                      {instant(i.quand)}
                      <span className="sr-only">{`, ${i.compte}`}</span>
                    </Link>
                    {i.defait && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">Défait</span>}
                  </th>
                  <td className="px-4 py-1 text-encre">{i.compte}</td>
                  <td className="whitespace-nowrap px-4 py-1 text-encre-douce">{period(i.periode.du, i.periode.au)}</td>
                  <td className="px-4 py-1 text-encre-douce">{i.resultat}</td>
                  <td className="whitespace-nowrap px-4 py-1">{!i.defait && <CheckBadge c={i.controle} />}</td>
                  <td className="px-4 py-1 text-encre-douce">{i.par ?? <Empty />}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </Section>
  );
}

type MvtRow = { cle: number; date: string; contrepartie: string | null; memo: string | null; montant: number; etat: string; url: string | null };

function Transactions({ legende: caption, lignes: rows }: { legende: string; lignes: MvtRow[] }) {
  return (
    <div className={`overflow-x-auto rounded-xl border border-encre/10 ${focus}`} tabIndex={0} role="region" aria-label={caption}>
      <table className="w-full min-w-[34rem] text-sm" data-testid="mouvements">
        <caption className="sr-only">{caption}</caption>
        <thead>
          <tr className="border-b border-encre/7 text-left text-xs font-bold text-texte-discret">
            <th scope="col" className="px-3 py-2">
              Date
            </th>
            <th scope="col" className="px-3 py-2">
              Tiers
            </th>
            <th scope="col" className="px-3 py-2 text-right">
              Montant
            </th>
            <th scope="col" className="px-3 py-2">
              Ce que l'import en fait
            </th>
          </tr>
        </thead>
        <tbody className="divide-y divide-encre/7">
          {rows.map((m) => (
            <tr key={m.cle}>
              <td className="whitespace-nowrap px-3 py-2">{period(m.date, null)}</td>
              <td className="px-3 py-2">
                {m.url ? (
                  <AppLink url={m.url} className={`${linkClass} inline-flex min-h-11 items-center`}>
                    {m.contrepartie ?? "Sans tiers"}
                  </AppLink>
                ) : (
                  <span className="font-bold text-encre">{m.contrepartie ?? "Sans tiers"}</span>
                )}
                {m.memo && <span className="block text-xs text-texte-discret">{m.memo}</span>}
              </td>
              <td className={`whitespace-nowrap px-3 py-2 text-right tabular-nums ${m.montant < 0 ? "text-ton-erreur" : "text-encre"}`}>
                {euros(m.montant)}
              </td>
              <td className="px-3 py-2 text-encre-douce">{m.etat}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function CodaImportRecord({ id, params, announce }: { id: number; params: URLSearchParams; announce: (t: string) => void }) {
  const query = useImportCoda(id);
  const title = useRef<HTMLHeadingElement>(null);
  const charge = !!query.data;
  useEffect(() => {
    if (charge) title.current?.focus();
  }, [charge, id]);
  const back = withIt(BASE, params, { import: null, from: String(id) });

  if (query.isError)
    return (
      <div role="alert" className={`${cardClass} flex flex-col gap-3 p-4`}>
        <p className="m-0 text-encre">Cet import n'existe pas, ou n'est pas de ce hub.</p>
        <Link to={back} className={`${linkClass} inline-flex min-h-11 items-center`}>
          Tous les imports
        </Link>
      </div>
    );
  if (!query.data)
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement de l'import…
      </p>
    );
  const f = query.data;
  return (
    <div className="flex min-w-0 flex-col gap-6" data-testid="fiche-import">
      <div>
        <Link to={back} className={`${linkClass} inline-flex min-h-11 items-center text-sm`}>
          Tous les imports
        </Link>
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <section className={`${cardClass} flex flex-col gap-1 p-4`} aria-labelledby="fiche-import-titre">
          <h2 id="fiche-import-titre" ref={title} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            {[f.compte, f.fichier].filter(Boolean).join(" · ")}
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            {period(f.periode.du, f.periode.au)}
            {f.defait && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">Défait</span>}
          </p>
          <p className="m-0 text-sm text-texte-discret">
            Ancien solde {balanceOrDash(f.soldes.ancien_cents)} · nouveau solde {balanceOrDash(f.soldes.nouveau_cents)}
          </p>
          <p className="m-0 mt-2 text-sm text-encre">{f.resultat}</p>
          <p className="m-0 text-xs text-texte-discret">
            {[instant(f.quand), f.par].filter(Boolean).join(" · ")}
            {f.fichier_url && (
              <>
                {" · "}
                <a href={f.fichier_url} className={`${linkClass} inline-flex min-h-11 items-center`}>
                  Télécharger le fichier
                </a>
              </>
            )}
          </p>
        </section>
        {!f.defait && <BalanceCheck f={f} />}
      </div>
      {!f.defait && <Undo f={f} announce={announce} titre={title} />}
      <section className="flex flex-col gap-3" aria-labelledby="fiche-import-mouvements">
        <h2 id="fiche-import-mouvements" className="m-0 text-lg font-black text-encre">
          Mouvements <span className="ml-1 text-sm font-bold text-texte-discret">{f.mouvements.length}</span>
        </h2>
        {f.mouvements.length > 0 ? (
          <Transactions
            legende="Mouvements de cet import"
            lignes={f.mouvements.map((m) => ({
              cle: m.id,
              date: m.date,
              contrepartie: m.contrepartie,
              memo: m.memo,
              montant: m.montant_cents,
              etat: [m.cree ? "Créé" : "Reconnu", m.ecarte && "écarté", m.rapproche && "rapproché"].filter(Boolean).join(", "),
              url: m.url,
            }))}
          />
        ) : (
          <p className="m-0 text-sm text-encre-douce">{f.defait ? "Ses mouvements ont quitté le grand livre." : "Aucun mouvement."}</p>
        )}
      </section>
    </div>
  );
}

function BalanceCheck({ f }: { f: ImportRecord }) {
  const c = f.controle;
  const ok = c?.etat === "ok";
  return (
    <section
      className={`flex flex-col gap-1 rounded-[22px] border p-4 ${c?.etat === "ecart" ? "border-alerte/40 bg-tuile-rose" : "border-ton-succes/20 bg-tuile-pousse"}`}
      aria-labelledby="fiche-import-controle"
      data-testid="controle"
    >
      <h2 id="fiche-import-controle" className="m-0 text-base font-black text-encre">
        Contrôle du solde
      </h2>
      {!c || c.etat === "inconnu" ? (
        <p className="m-0 text-sm text-encre-douce">L'extrait ne donne pas de nouveau solde : rien à comparer.</p>
      ) : ok ? (
        <p className="m-0 text-sm text-ton-succes">
          Le grand livre tombe juste : {balanceOrDash(f.soldes.nouveau_cents)} au {period(f.soldes.nouveau_le, null)}, comme la banque.
        </p>
      ) : (
        <>
          <p className="m-0 text-sm text-ton-erreur">
            Écart de {euros(c.ecart_cents ?? 0)} au {period(f.soldes.nouveau_le, null)} : la banque dit {balanceOrDash(f.soldes.nouveau_cents)}, le grand livre{" "}
            {balanceOrDash(c.grand_livre_cents)}.
          </p>
          <p className="m-0 text-xs text-encre-douce">
            Un mouvement manque ou est en trop dans le grand livre avant cette date : un extrait précédent non importé, ou une saisie en double.
          </p>
        </>
      )}
    </section>
  );
}

function Undo({ f, announce, titre: title }: { f: ImportRecord; announce: (t: string) => void; titre: RefObject<HTMLHeadingElement | null> }) {
  const client = useQueryClient();
  const [isOpen, setOpen] = useState(false);
  const [sending, setSending] = useState(false);
  const e = useError();
  const open = useRef<HTMLButtonElement>(null);
  const confirm = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (isOpen) confirm.current?.focus();
  }, [isOpen]);

  if (f.bloquants > 0)
    return (
      <p className="m-0 text-sm text-encre-douce" data-testid="defaire-bloque">
        {f.bloquants === 1
          ? "1 mouvement créé par cet import est déjà rapproché : défais d'abord ce rapprochement."
          : `${f.bloquants} mouvements créés par cet import sont déjà rapprochés : défais d'abord ces rapprochements.`}
      </p>
    );
  if (!isOpen)
    return (
      <div>
        <button
          ref={open}
          type="button"
          onClick={() => setOpen(true)}
          className={`inline-flex min-h-11 items-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte ${focus}`}
        >
          Défaire cet import
        </button>
      </div>
    );
  return (
    <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
      <p className="m-0 text-sm text-encre">
        Défaire cet import ? {f.cree === 1 ? "Le mouvement qu'il a créé est retiré" : `Les ${f.cree} mouvements qu'il a créés sont retirés`} du grand livre
        (avec le motif au journal), les mouvements reconnus restent.
      </p>
      {e.block}
      <div className="flex flex-wrap gap-2">
        <button
          ref={confirm}
          type="button"
          aria-disabled={sending || undefined}
          onClick={() => {
            if (sending) return;
            setSending(true);
            undoCoda(f.id).then(
              (r) =>
                client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
                  announce(r.message);
                  title.current?.focus();
                }),
              (err) => {
                setSending(false);
                e.set(refusalMessage(refusalOf(err), "L'import n'a pas pu être défait. Réessaie."));
              },
            );
          }}
          className={dangerButtonClass}
        >
          {sending ? "Annulation…" : "Défaire définitivement"}
        </button>
        <button
          type="button"
          onClick={() => {
            setOpen(false);
            requestAnimationFrame(() => open.current?.focus());
          }}
          className={secondaryButtonClass}
        >
          Annuler
        </button>
      </div>
    </div>
  );
}
