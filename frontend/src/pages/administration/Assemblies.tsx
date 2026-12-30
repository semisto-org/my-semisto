import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { refusalMessage, refusalOf } from "../../api/administration";
import {
  saveAssembly,
  removeDocument,
  deleteAssembly,
  useAssemblies,
  type Assembly,
  type AssemblyList,
} from "../../api/administrationGovernance";
import { sendFile } from "../../api/directUpload";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { Close, withIt as withBase, day, rowLink } from "./SharedRecords";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A18) : les Assemblées générales du hub (v1 `administratio/general_assemblies`).
// La prochaine AG mise en avant avec son compte à rebours, puis les autres de
// la plus récente à la plus ancienne, chacune avec ses documents (convocation,
// PV, comptes). Le tiroir (`?record=` un id, ou `nouvelle`) crée ou modifie une
// AG : les documents s'AJOUTENT à ceux déjà là, et se retirent un par un. Une
// AG qui a approuvé des comptes ne se supprime pas : le tiroir dit pourquoi.

const BASE = "/administration/assemblies";
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(BASE, params, changements);

// French: weekdays and months stay lowercase.
const long = (iso: string) => {
  const [y, m, d] = iso.split("-").map(Number);
  return new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(
    new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1)),
  );
};
const accountToCountdown = (days: number) => (days === 0 ? "c'est aujourd'hui" : days === 1 ? "c'est demain" : `dans ${days} jours`);
const titleOf = (a: Assembly) => a.title || `AG du ${day(a.held_on)}`;
const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

export function Assemblies() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useAssemblies(params, lens === true);
  const record = params.get("record");
  const [announcement, setAnnouncement] = useState("");
  // Après une suppression, le focus va à l'AG voisine (sinon au titre).
  const backAfter = useRef<number | null | undefined>(undefined);
  const close = () => navigate(withIt(params, { record: null }), { replace: true });

  return (
    <AdministrationFrame
      titre="Assemblées générales"
      screen="general_assemblies"
      lentille={lens}
      query={query}
      subtitle={() => "Convocations, PV et documents. C'est l'AG qui accepte les nouveaux membres effectifs."}
      actions={() => (
        <Link to={withIt(params, { record: "new" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
          Nouvelle AG
        </Link>
      )}
    >
      {(l) => {
        const all = [...(l.prochaine ? [l.prochaine] : []), ...l.lignes];
        const current = record === "new" ? null : all.find((a) => a.id === Number(record)) ?? null;
        return (
          <div className="flex min-w-0 flex-col gap-6" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {announcement}
            </p>
            {l.prochaine && <Next ag={l.prochaine} params={params} several={l.structures.length > 1} />}
            <section aria-labelledby="ag-historique" className="flex flex-col gap-3">
              <h2 id="ag-historique" className="m-0 text-lg font-black text-encre">
                AG passées et planifiées <span className="text-sm font-bold text-texte-discret">{l.lignes.length}</span>
              </h2>
              {l.lignes.length > 0 ? (
                <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="assemblees">
                  {l.lignes.map((a) => (
                    <li key={a.id} data-cle={a.id} className={`${cardClass} flex flex-col gap-2 p-4 sm:flex-row sm:items-start sm:justify-between`}>
                      <div className="flex min-w-0 flex-col gap-1">
                        <Link
                          to={withIt(params, { record: String(a.id) })}
                          data-opens-drawer=""
                          className={`inline-flex min-h-11 items-center self-start font-bold text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}
                        >
                          {day(a.held_on)}
                          <span className="sr-only">, modifier</span>
                        </Link>
                        <span className="text-sm text-encre-douce">
                          {a.title || "Sans titre"}
                          {l.structures.length > 1 && a.structure && ` · ${a.structure.nom}`}
                        </span>
                      </div>
                      <Documents documents={a.documents} />
                    </li>
                  ))}
                </ul>
              ) : l.prochaine ? (
                <p className="m-0 text-sm text-texte-discret">Aucune autre AG inscrite.</p>
              ) : (
                <div className={`${cardClass} p-6`} data-testid="liste-vide">
                  <h3 className="m-0 text-xl font-black text-encre">Aucune AG pour l'instant</h3>
                  <p className="mb-0 mt-2 text-encre-douce">C'est l'AG qui accepte les nouveaux membres effectifs : planifie la prochaine pour les accueillir.</p>
                  <Link to={withIt(params, { record: "new" })} className={`${buttonClass} mt-4 bg-encre text-white hover:bg-encre-douce`}>
                    Planifier la prochaine AG
                  </Link>
                </div>
              )}
            </section>
            {record !== null && (record === "new" || current) && (
              <AssemblyDrawer
                key={record}
                ag={current}
                liste={l}
                onClose={close}
                announce={setAnnouncement}
                onDeleted={(id) => {
                  const ids = all.map((a) => a.id);
                  const i = ids.indexOf(id);
                  backAfter.current = ids[i + 1] ?? ids[i - 1] ?? null;
                  close();
                }}
                retour={() => {
                  const target = backAfter.current;
                  if (target === undefined) return null;
                  backAfter.current = undefined;
                  return document.querySelector<HTMLElement>(`[data-cle="${target}"] [data-opens-drawer]`) ?? rowLink(null);
                }}
              />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

function Next({ ag, params, several }: { ag: Assembly & { jours: number }; params: URLSearchParams; several: boolean }) {
  return (
    <section aria-labelledby="ag-prochaine" data-cle={ag.id} className="flex flex-col gap-2 rounded-2xl border border-ton-succes/20 bg-tuile-pousse p-5" data-testid="prochaine">
      <h2 id="ag-prochaine" className="m-0 text-sm font-bold text-ton-succes">
        Prochaine AG {ag.jours >= 0 && <span className="font-normal">· {accountToCountdown(ag.jours)}</span>}
      </h2>
      <p className="m-0 flex flex-wrap items-baseline gap-x-3 text-2xl font-black text-encre">
        {long(ag.held_on)}
        {ag.title && <span className="text-sm font-normal text-encre-douce">{ag.title}</span>}
        {several && ag.structure && <span className="text-sm font-normal text-encre-douce">{ag.structure.nom}</span>}
      </p>
      {ag.notes && <p className="m-0 max-w-2xl whitespace-pre-line text-sm text-encre-douce">{ag.notes}</p>}
      <div className="flex flex-wrap items-center gap-3">
        <Documents documents={ag.documents} />
        <Link to={withIt(params, { record: String(ag.id) })} data-opens-drawer="" className={secondaryClass}>
          Modifier l'AG<span className="sr-only"> du {day(ag.held_on)}</span>
        </Link>
      </div>
    </section>
  );
}

function Documents({ documents }: { documents: Assembly["documents"] }) {
  if (documents.length === 0) return <span className="text-xs text-texte-discret">Aucun document</span>;
  return (
    <ul className="m-0 flex min-w-0 max-w-full list-none flex-wrap gap-2 p-0" aria-label="Documents">
      {documents.map((d) => (
        <li key={d.id} className="min-w-0 max-w-full">
          <a href={d.url} className={`inline-flex min-h-11 max-w-full items-center rounded-2xl bg-tuile-lavande px-3 py-1 text-xs font-bold text-encre hover:bg-survol-liste ${focus}`}>
            <span className="break-all">{d.nom}</span>
          </a>
        </li>
      ))}
    </ul>
  );
}

// ── Le tiroir : créer ou modifier une AG ─────────────────────────────────────

function AssemblyDrawer({
  ag,
  liste: list,
  onClose,
  announce,
  onDeleted,
  retour: back,
}: {
  ag: Assembly | null;
  liste: AssemblyList;
  onClose: () => void;
  announce: (text: string) => void;
  onDeleted: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const client = useQueryClient();
  const titleId = useId();
  const uid = useId();
  const [v, setV] = useState({
    held_on: ag?.held_on ?? today(),
    title: ag?.title ?? "",
    notes: ag?.notes ?? "",
    structure_id: String(ag?.structure?.id ?? list.structure_defaut ?? ""),
  });
  const [files, setFiles] = useState<File[]>([]);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<{ texte: string; champs: Record<string, string[]> } | null>(null);
  const [state, setState] = useState("");
  const [confirm, setConfirm] = useState<null | "supprimer" | number>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const fileField = useRef<HTMLInputElement>(null);
  const trigger = useRef<HTMLElement | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);
  const [focusAfter, setFocusAfter] = useState<"titre" | "declencheur" | null>(null);
  // « Supprimer l'AG » est remplacé par sa confirmation : annulée, le focus
  // revient au bouton remonté (relu après le rendu), pas au titre.
  const deleteButton = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!focusAfter) return;
    const surfaced = confirm === null && trigger.current?.dataset.gesture === "supprimer" ? deleteButton.current : null;
    (surfaced ?? (focusAfter === "declencheur" && trigger.current?.isConnected ? trigger.current : title.current))?.focus();
    setFocusAfter(null);
  }, [focusAfter, ag, confirm]);

  const reread = () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "assemblees"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);
  const refusal = (e: unknown, defaultValue: string) => {
    const r = refusalOf(e);
    setState("");
    setError({ texte: refusalMessage(r, defaultValue), champs: r.champs ?? {} });
    setNbRefusal((n) => n + 1);
  };

  const save = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const documents: string[] = [];
      for (const [i, f] of files.entries()) {
        setState(`Envoi du document ${i + 1} sur ${files.length}…`);
        documents.push(await sendFile(f, { hubId: null }));
      }
      setState("Enregistrement…");
      await saveAssembly(ag?.id ?? null, { ...v, documents });
      await reread();
      setState("");
      announce(ag ? `AG du ${day(v.held_on)} enregistrée.` : `AG du ${day(v.held_on)} créée.`);
      if (ag) {
        setFiles([]);
        if (fileField.current) fileField.current.value = "";
        setFocusAfter("titre");
      } else onClose();
    } catch (x) {
      refusal(x, "L'AG n'a pas pu être enregistrée. Réessaie.");
    } finally {
      setSending(false);
    }
  };

  const takeOut = async (documentId: number, name: string) => {
    if (!ag || sending) return;
    setSending(true);
    setError(null);
    try {
      await removeDocument(ag.id, documentId);
      await reread();
      setConfirm(null);
      announce(`Document ${name} retiré.`);
      setFocusAfter("titre");
    } catch (x) {
      refusal(x, "Le document n'a pas pu être retiré. Réessaie.");
    } finally {
      setSending(false);
    }
  };

  const remove = async () => {
    if (!ag || sending) return;
    setSending(true);
    setError(null);
    try {
      await deleteAssembly(ag.id);
      client.setQueriesData<AssemblyList>({ queryKey: ["administratif", "assemblees"] }, (x) =>
        x ? { ...x, prochaine: x.prochaine?.id === ag.id ? null : x.prochaine, lignes: x.lignes.filter((a) => a.id !== ag.id) } : x,
      );
      void reread();
      announce(`AG du ${day(ag.held_on)} supprimée.`);
      onDeleted(ag.id);
    } catch (x) {
      refusal(x, "L'AG n'a pas pu être supprimée. Réessaie.");
      setSending(false);
    }
  };

  const invalid = (c: string) => (error?.champs[c]?.length ? { "aria-invalid": true as const, "aria-describedby": `${titleId}-erreur` } : {});
  const openConfirmation = (c: "supprimer" | number, b: HTMLElement) => {
    trigger.current = b;
    setError(null);
    setConfirm(c);
  };
  const cancelConfirmation = () => {
    setConfirm(null);
    setFocusAfter("declencheur");
  };

  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      <article className="flex flex-col" data-testid="fiche-assemblee">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            {ag ? titleOf(ag) : "Nouvelle AG"}
          </h2>
          <p role="status" className="m-0 mt-2 text-sm text-encre-douce empty:hidden">
            {state}
          </p>
          {error && (
            <p id={`${titleId}-erreur`} ref={alert} role="alert" tabIndex={-1} className="m-0 mt-2 text-sm font-bold text-alerte focus:outline-none">
              {error.texte}
            </p>
          )}
        </header>
        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          <form onSubmit={(e) => void save(e)} noValidate aria-label={ag ? "Modifier l'AG" : "Créer l'AG"} className="flex flex-col gap-4">
            <div className="grid gap-3 sm:grid-cols-2">
              <label className={labelClass}>
                Date de l'AG
                <input type="date" required value={v.held_on} onChange={(e) => setV({ ...v, held_on: e.target.value })} className={`${fieldClass} border-filet-champ`} {...invalid("held_on")} />
              </label>
              <label className={labelClass}>
                Titre (optionnel)
                <input value={v.title} onChange={(e) => setV({ ...v, title: e.target.value })} placeholder="ex. AG ordinaire de printemps" className={`${fieldClass} border-filet-champ`} {...invalid("title")} />
              </label>
              {list.structures.length > 1 && (
                <label className={`${labelClass} sm:col-span-2`}>
                  Structure
                  <select value={v.structure_id} onChange={(e) => setV({ ...v, structure_id: e.target.value })} className={`${fieldClass} border-filet-champ`} {...invalid("structure")}>
                    {list.structures.map((s) => (
                      <option key={s.id} value={String(s.id)}>
                        {s.nom}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              <label className={`${labelClass} sm:col-span-2`}>
                Notes (optionnel)
                <textarea value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} rows={4} className={`${fieldClass} border-filet-champ py-2`} />
              </label>
              <label className={`${labelClass} sm:col-span-2`}>
                {ag ? "Ajouter des documents" : "Documents"}
                <input
                  ref={fileField}
                  type="file"
                  multiple
                  onChange={(e) => setFiles(Array.from(e.target.files ?? []))}
                  aria-describedby={`${uid}-docs`}
                  className={`min-h-11 w-full text-sm text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-tuile-lavande file:px-4 file:font-bold file:text-prune ${focus}`}
                />
                <span id={`${uid}-docs`} className="font-normal text-texte-discret">
                  Convocation, procès-verbal, comptes… Plusieurs fichiers possibles{ag ? " ; ils s'ajoutent à ceux déjà attachés." : "."}
                </span>
              </label>
            </div>
            <div className="flex flex-wrap gap-2">
              <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
                {sending ? "Enregistrement…" : ag ? "Enregistrer" : "Créer l'AG"}
              </button>
              <button type="button" onClick={onClose} className={secondaryClass}>
                Annuler
              </button>
            </div>
          </form>

          {ag && (
            <section aria-labelledby={`${uid}-attaches`}>
              <h3 id={`${uid}-attaches`} className="m-0 mb-2 text-sm font-black text-encre">
                Documents attachés
              </h3>
              {ag.documents.length === 0 ? (
                <p className="m-0 text-sm text-texte-discret">Aucun document.</p>
              ) : (
                <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0 text-sm" data-testid="documents-attaches">
                  {ag.documents.map((d) => (
                    <li key={d.id} className="flex flex-col gap-2 py-2">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <a href={d.url} className={`inline-flex min-h-11 min-w-11 items-center break-all font-bold text-prune underline ${focus}`}>
                          {d.nom}
                        </a>
                        <button type="button" aria-expanded={confirm === d.id} onClick={(e) => openConfirmation(d.id, e.currentTarget)} className={`${secondaryClass} text-ton-erreur`}>
                          Retirer<span className="sr-only"> {d.nom}</span>
                        </button>
                      </div>
                      {confirm === d.id && (
                        <Confirmation texte={`Retirer ${d.nom} de cette AG ?`} libelle="Retirer le document" envoi={sending} onCancel={cancelConfirmation} onConfirm={() => void takeOut(d.id, d.nom)} />
                      )}
                    </li>
                  ))}
                </ul>
              )}
            </section>
          )}

          {ag && (
            <section aria-labelledby={`${uid}-suppression`} className="border-t border-encre/7 pt-4">
              <h3 id={`${uid}-suppression`} className="sr-only">
                Supprimer l'AG
              </h3>
              {ag.suppression ? (
                <p className="m-0 text-sm text-encre-douce" data-testid="suppression-refusee">
                  {ag.suppression}
                </p>
              ) : confirm === "supprimer" ? (
                <Confirmation texte="Supprimer cette AG et ses documents ?" libelle="Supprimer l'AG" envoi={sending} onCancel={cancelConfirmation} onConfirm={() => void remove()} />
              ) : (
                <button
                  ref={deleteButton}
                  type="button"
                  data-gesture="supprimer"
                  onClick={(e) => openConfirmation("supprimer", e.currentTarget)}
                  className={`${secondaryClass} text-ton-erreur`}
                >
                  Supprimer l'AG
                </button>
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
