import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { refusalMessage, refusalOf } from "../../api/administration";
import {
  addDueDate,
  dismiss,
  editRow,
  setState,
  scheduleQuery,
  removeRow,
  all,
  useSchedule,
  type ScheduleContent,
  type DueDate,
  type Schedule as ScheduleData,
  type DueDateState,
  type WritingAnswer,
} from "../../api/administrationSchedule";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { withIt, Close, link as linkClass, useRecordTitle } from "./SharedRecords";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A20) : l'Échéancier d'Administratif (v1 `administratio/deadlines`). Les
// obligations d'UNE structure pour UN exercice, mois par mois : la déclaration
// TVA de chaque trimestre, le listing clients, la clôture, l'AG, le budget, le
// dépôt des comptes, l'impôt, le registre UBO, le Moniteur, les rapports de
// subside, et les échéances propres à la structure. L'état vient du serveur
// (`AdministrativeCalendar`) : déduit des données, ou posé à la main.
//
// Les gestes de la v1 : « Fait » d'un clic sur la ligne, et dans le tiroir de
// l'échéance (`?deadline=`) fait à une date avec une note, sans objet cette
// année, ne concerne pas la structure, remettre à faire, modifier ou supprimer
// une échéance propre. Ajouter une échéance : `?new=1`. La structure et
// l'exercice sont dans l'adresse.

const BASE = "/administration/deadlines";
const sectionTitleClass = "m-0 text-lg font-black text-encre";
const labelClass = "flex flex-col gap-1 text-sm font-bold text-encre";
const fieldClass = `min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre aria-[invalid=true]:border-alerte ${focus}`;
const secondaryClass = `${buttonClass} border border-encre/10 bg-white text-encre hover:bg-survol-liste aria-disabled:opacity-60`;
const mainClass = `${buttonClass} bg-encre text-white aria-disabled:opacity-60`;

const TONES: Record<DueDateState, string> = {
  done: "bg-tuile-pousse text-ton-succes",
  late: "bg-tuile-rose text-ton-erreur",
  soon: "bg-tuile-ble text-ton-attention",
  todo: "bg-encre/7 text-encre-douce",
  not_applicable: "bg-fond-vide text-texte-discret",
};

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const longDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(toDate(iso));
const shortMonth = (iso: string) => new Intl.DateTimeFormat("fr-BE", { month: "short", timeZone: "UTC" }).format(toDate(iso)).replace(".", "");
const twoFigures = (n: number) => String(n).padStart(2, "0");
function today() {
  const d = new Date();
  return `${d.getFullYear()}-${twoFigures(d.getMonth() + 1)}-${twoFigures(d.getDate())}`;
}

// Le lien d'ouverture d'une échéance dans la liste (les identifiants portent
// des tirets et des chiffres : on compare l'attribut plutôt que d'échapper).
function dueDateLink(id: string | null): HTMLElement | null {
  if (!id) return null;
  return [...document.querySelectorAll<HTMLElement>("[data-opens-due-date]")].find((el) => el.dataset.opensDueDate === id) ?? null;
}
const pageTitle = () => document.querySelector<HTMLElement>("main h1");

// L'échéance voisine (la suivante, sinon la précédente) de celle qui quitte la liste.
function neighbourOf(e: ScheduleContent, id: string): string | null {
  const ids = all(e).map((x) => x.id);
  const i = ids.indexOf(id);
  if (i < 0) return null;
  return ids[i + 1] ?? ids[i - 1] ?? null;
}

// Un élément qui reçoit le focus APRÈS le rendu qui le prépare (aria-invalid
// et aria-describedby posés, bouton revenu) : un effet, jamais le même tic.
function useTargetAfterRender() {
  const [target, setTarget] = useState<{ el: () => HTMLElement | null; n: number } | null>(null);
  useEffect(() => {
    if (!target) return;
    const el = target.el();
    if (el?.isConnected) el.focus();
  }, [target]);
  return useCallback((el: () => HTMLElement | null) => setTarget((c) => ({ el, n: (c?.n ?? 0) + 1 })), []);
}

// L'alerte d'un refus : rendue avec tabIndex -1, focalisée par un effet à
// chaque refus (un compteur), même quand le message ne change pas.
function useAlert() {
  const ref = useRef<HTMLParagraphElement>(null);
  const [n, setN] = useState(0);
  useEffect(() => {
    if (n) ref.current?.focus();
  }, [n]);
  return [ref, () => setN((x) => x + 1)] as const;
}

export function Schedule() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useSchedule(params, lens === true);
  const path = scheduleQuery(params);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [alert, report] = useAlert();
  const [inProgress, setInProgress] = useState<string | null>(null);
  const target = useTargetAfterRender();
  // Où rendre le focus quand le tiroir se ferme sur une échéance qui a quitté
  // la liste (écartée, supprimée) ou qui vient d'y entrer (ajoutée).
  const drawerBack = useRef<string | null>(null);
  const open = params.get("deadline");
  const fresh = params.get("new") === "1";
  const go = (changements: Record<string, string | null>) => navigate(withIt(BASE, params, changements), { replace: true });

  const apply = (r: WritingAnswer) => {
    client.setQueryData<ScheduleData>(["administratif", "echeancier", path], (d) => (d ? { ...d, ...r.echeancier } : d));
    void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
    setError(null);
    setAnnouncement(r.message);
  };

  const refuse = (err: unknown, defaultValue: string) => {
    setAnnouncement("");
    setError(refusalMessage(refusalOf(err), defaultValue));
    report();
  };

  return (
    <AdministrationFrame
      titre="Échéancier"
      screen="deadlines"
      lentille={lens}
      query={query}
      structureRequired
      subtitle={(e) => e.sous_titre}
      actions={(e) =>
        e.structure ? (
          <Link to={withIt(BASE, params, { new: "1", deadline: null })} className={`${buttonClass} bg-encre text-white`} data-testid="ajouter">
            Ajouter une échéance
          </Link>
        ) : null
      }
    >
      {(e) => {
        const structure = e.structure;
        const year = e.exercice.annee;
        // Le « Fait » d'un clic : fait aujourd'hui, comme le bouton de la ligne v1.
        const quickDone = async (x: DueDate) => {
          if (!structure || inProgress) return;
          setInProgress(x.id);
          setAnnouncement("Enregistrement…");
          try {
            apply(await setState(structure.id, year, x, { status: "done" }));
            // Le bouton disparaît avec l'état : le focus va au titre de la ligne.
            target(() => dueDateLink(x.id) ?? pageTitle());
          } catch (err) {
            refuse(err, "L'échéance n'a pas pu être marquée faite. Réessaie.");
          } finally {
            setInProgress(null);
          }
        };
        const reactivate = async (key: string, row: number) => {
          if (inProgress) return;
          setInProgress(key);
          setAnnouncement("Enregistrement…");
          try {
            apply(await removeRow(row, year));
            target(() => dueDateLink(key) ?? pageTitle());
          } catch (err) {
            refuse(err, "L'obligation n'a pas pu être réactivée. Réessaie.");
          } finally {
            setInProgress(null);
          }
        };
        const item = open ? (all(e).find((x) => x.id === open) ?? null) : null;
        return (
          <div className="flex min-w-0 flex-col gap-8" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {query.isPlaceholderData ? "Mise à jour de la page…" : announcement}
            </p>
            {error && (
              <p ref={alert} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
                {error}
              </p>
            )}
            {e.aucune_structure ? (
              <p className={`${cardClass} m-0 p-6 text-encre`} data-testid="aucune-structure">
                {e.aucune_structure}
              </p>
            ) : (
              <>
                <Counters e={e} />
                {e.franchise && (
                  <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="franchise">
                    {e.franchise}
                  </p>
                )}
                <div className="flex flex-col gap-6" data-testid="echeances">
                  {e.mois.map((m) => (
                    <section key={m.cle} aria-labelledby={`mois-${m.cle}`}>
                      <h2 id={`mois-${m.cle}`} className="mb-2 mt-0 text-sm font-bold text-texte-discret">
                        {m.libelle}
                      </h2>
                      <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 p-0`}>
                        {m.echeances.map((x) => (
                          <Row
                            key={x.id}
                            x={x}
                            to={withIt(BASE, params, { deadline: x.id, new: null })}
                            inProgress={inProgress === x.id}
                            onDone={() => void quickDone(x)}
                          />
                        ))}
                      </ul>
                    </section>
                  ))}
                </div>
                {e.ecartees.length > 0 && structure && (
                  <section aria-labelledby="ecartees-titre" data-testid="ecartees">
                    <h2 id="ecartees-titre" className={sectionTitleClass}>
                      Ne concerne pas {structure.nom}
                    </h2>
                    <p className="mb-2 mt-1 text-sm text-texte-discret">Ces obligations ont été écartées pour la structure, tous exercices confondus.</p>
                    <ul className="m-0 list-none divide-y divide-encre/7 rounded-carte bg-white p-0 shadow-carte-douce">
                      {e.ecartees.map((x) => (
                        <li key={x.cle} className="flex flex-wrap items-center justify-between gap-2 px-4 py-2 text-sm text-encre-douce">
                          <span>{x.libelle}</span>
                          {x.ligne_id !== null && (
                            <button
                              type="button"
                              aria-disabled={inProgress === x.cle || undefined}
                              onClick={() => void reactivate(x.cle, x.ligne_id!)}
                              aria-label={`Réactiver : ${x.libelle}`}
                              className={secondaryClass}
                            >
                              Réactiver
                            </button>
                          )}
                        </li>
                      ))}
                    </ul>
                  </section>
                )}
              </>
            )}
            {open && structure && (
              <SideDrawer
                titleId="echeance-titre"
                onClose={() => go({ deadline: null })}
                retour={() => {
                  const id = drawerBack.current;
                  drawerBack.current = null;
                  return id ? (dueDateLink(id) ?? pageTitle()) : null;
                }}
              >
                <DueDateRecord
                  key={open}
                  x={item}
                  structure={structure}
                  annee={year}
                  onClose={() => go({ deadline: null })}
                  onSaved={apply}
                  onGone={(r) => {
                    drawerBack.current = neighbourOf(e, open);
                    go({ deadline: null });
                    apply(r);
                  }}
                />
              </SideDrawer>
            )}
            {fresh && structure && (
              <SideDrawer
                titleId="nouvelle-titre"
                onClose={() => go({ new: null })}
                retour={() => {
                  const id = drawerBack.current;
                  drawerBack.current = null;
                  return id ? dueDateLink(id) : null;
                }}
              >
                <NewForm
                  structure={structure}
                  annee={year}
                  onClose={() => go({ new: null })}
                  onAdded={(r) => {
                    const before = new Set(all(e).map((x) => x.id));
                    drawerBack.current = all(r.echeancier).find((x) => !before.has(x.id))?.id ?? null;
                    go({ new: null });
                    apply(r);
                  }}
                />
              </SideDrawer>
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Les compteurs ────────────────────────────────────────────────────────────

function Counters({ e }: { e: ScheduleContent }) {
  const [params] = useSearchParams();
  const c = e.compteurs;
  const p = e.prochaine;
  return (
    <div className="grid gap-4 sm:grid-cols-3" data-testid="compteurs">
      <div className={`${cardClass} flex flex-col gap-1 p-4`}>
        <p className="m-0 text-sm font-bold text-texte-discret">Faites</p>
        <p className="m-0 text-2xl font-black tabular-nums text-encre" data-testid="compteur-faites">
          {c.faites}
        </p>
        <div
          role="progressbar"
          aria-label="Part de l'exercice faite"
          aria-valuemin={0}
          aria-valuemax={100}
          aria-valuenow={c.progression}
          className="mt-2 h-1.5 overflow-hidden rounded-full bg-tuile-lavande"
        >
          <div className="h-full rounded-full bg-data-recettes" style={{ width: `${c.progression}%` }} />
        </div>
        <p className="m-0 text-xs text-texte-discret">{c.progression} % de l'exercice</p>
      </div>
      <div className={`${cardClass} flex flex-col gap-1 p-4`}>
        <p className="m-0 text-sm font-bold text-texte-discret">À faire</p>
        <p className="m-0 text-2xl font-black tabular-nums text-encre" data-testid="compteur-a-faire">
          {c.a_faire}
        </p>
        {c.en_retard > 0 && (
          <p className="m-0 text-xs font-bold text-ton-erreur" data-testid="compteur-retard">
            dont {c.en_retard} en retard
          </p>
        )}
      </div>
      <div className={`${cardClass} flex flex-col gap-1 p-4`}>
        <p className="m-0 text-sm font-bold text-texte-discret">Prochaine échéance</p>
        {p ? (
          <>
            <Link
              to={withIt(BASE, params, { deadline: p.id, new: null })}
              className={`inline-flex min-h-11 items-center text-base ${linkClass}`}
              data-testid="prochaine"
            >
              {p.titre}
            </Link>
            {p.echeance && <p className="m-0 text-xs text-texte-discret">Échéance le {longDay(p.echeance)}</p>}
          </>
        ) : (
          <p className="m-0 text-base font-bold text-ton-succes" data-testid="prochaine">
            Tout est fait
          </p>
        )}
      </div>
    </div>
  );
}

// ── Une échéance de la liste ────────────────────────────────────────────────

function DueDateCell({ iso }: { iso: string | null }) {
  return (
    <span aria-hidden="true" className="flex h-12 w-12 flex-none flex-col items-center justify-center rounded-xl border border-encre/10">
      {iso ? (
        <>
          <span className="text-lg font-black leading-none tabular-nums text-encre">{toDate(iso).getUTCDate()}</span>
          <span className="text-xs font-bold text-texte-discret">{shortMonth(iso)}</span>
        </>
      ) : (
        <span className="text-center text-xs leading-tight text-texte-discret">Sans date</span>
      )}
    </span>
  );
}

function State({ x }: { x: DueDate }) {
  return (
    <span className={`inline-flex flex-none items-center gap-1 rounded-full px-2 text-xs font-bold leading-5 ${TONES[x.etat]}`} data-testid="etat">
      {x.etat === "done" && <span aria-hidden="true">✓</span>}
      {x.etat_libelle}
    </span>
  );
}

function Row({ x, to, inProgress, onDone }: { x: DueDate; to: string; inProgress: boolean; onDone: () => void }) {
  const bar = x.etat === "not_applicable";
  return (
    <li
      className={`flex flex-wrap items-start gap-3 px-4 py-3 sm:flex-nowrap sm:items-center ${bar ? "opacity-70" : ""}`}
      data-testid="echeance"
      data-condition={x.etat}
      data-cle={x.cle}
    >
      <DueDateCell iso={x.echeance} />
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-x-2">
          <Link
            to={to}
            data-opens-due-date={x.id}
            className={`inline-flex min-h-11 items-center text-left font-bold text-encre underline-offset-2 hover:underline ${bar ? "line-through decoration-encre/40" : "no-underline"} ${focus}`}
          >
            {x.titre}
            {x.echeance && <span className="sr-only">, échéance le {longDay(x.echeance)}</span>}
          </Link>
          <State x={x} />
        </div>
        {(x.detail || x.aide) && (
          <p className="m-0 text-xs text-texte-discret">
            {x.detail && <span className="font-bold text-encre-douce">{x.detail}</span>}
            {x.detail && x.aide ? " · " : null}
            {x.aide}
          </p>
        )}
        {x.provenance && (
          <p className="m-0 mt-0.5 text-xs text-texte-discret" data-testid="provenance">
            {x.provenance}
          </p>
        )}
        {x.note && <p className="m-0 mt-0.5 text-xs italic text-texte-discret">{x.note}</p>}
      </div>
      <div className="flex w-full flex-none items-center gap-2 pl-[3.75rem] sm:w-auto sm:pl-0">
        {x.lien && (
          <AppLink url={x.lien} aria-label={`Ouvrir : ${x.titre}`} className={`inline-flex min-h-11 items-center px-1 text-sm ${linkClass}`}>
            Ouvrir
          </AppLink>
        )}
        {x.gestes.fait && (
          <button
            type="button"
            onClick={onDone}
            aria-disabled={inProgress || undefined}
            aria-label={`${inProgress ? "Enregistrement" : "Fait"} : ${x.titre}`}
            className={secondaryClass}
            data-testid="fait-rapide"
          >
            <span aria-hidden="true">✓</span>&nbsp;{inProgress ? "Enregistrement…" : "Fait"}
          </button>
        )}
      </div>
    </li>
  );
}

// ── Le tiroir d'une échéance ─────────────────────────────────────────────────

type Action = "fait" | "modifier" | "supprimer";
type Structure = { id: number; nom: string };

function DueDateRecord({
  x,
  structure,
  annee: year,
  onClose,
  onSaved,
  onGone,
}: {
  x: DueDate | null;
  structure: Structure;
  annee: number;
  onClose: () => void;
  onSaved: (r: WritingAnswer) => void;
  onGone: (r: WritingAnswer) => void;
}) {
  const heading = useRecordTitle();
  const [gesture, setAction] = useState<Action | null>(null);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [alert, report] = useAlert();
  const target = useTargetAfterRender();
  const buttons = useRef<Partial<Record<Action, HTMLButtonElement | null>>>({});

  if (!x) {
    return (
      <div className="flex flex-col gap-3 p-6">
        <div className="flex justify-end">
          <Close onClose={onClose} />
        </div>
        <h2 id="echeance-titre" ref={heading} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          Échéance introuvable
        </h2>
        <p className="m-0 text-encre-douce">Cette échéance n'est pas dans l'échéancier de cet exercice.</p>
      </div>
    );
  }

  // Le geste refermé (annulé ou fait), le focus revient à son bouton s'il est
  // encore là, sinon au titre de la fiche.
  const close = (g: Action | null) => {
    setAction(null);
    target(() => (g && buttons.current[g]?.isConnected ? buttons.current[g]! : heading.current));
  };
  const failure = (err: unknown, defaultValue: string) => {
    setError(refusalMessage(refusalOf(err), defaultValue));
    report();
  };
  const act = async (action: () => Promise<WritingAnswer>, defaultValue: string, after: (r: WritingAnswer) => void) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      after(await action());
    } catch (err) {
      failure(err, defaultValue);
    } finally {
      setSending(false);
    }
  };
  const state = (status: "done" | "not_applicable" | "todo", extra: { done_on?: string; notes?: string } = {}) =>
    act(
      () => setState(structure.id, year, x, { status, ...extra }),
      "L'échéance n'a pas pu être enregistrée. Réessaie.",
      (r) => {
        onSaved(r);
        close(null);
      },
    );
  const open = (g: Action) => {
    setError(null);
    setAction(g);
  };
  const toggle = (g: Action, label: string, danger = false) => (
    <button
      ref={(el) => {
        buttons.current[g] = el;
      }}
      type="button"
      aria-expanded={gesture === g}
      onClick={() => (gesture === g ? close(g) : open(g))}
      className={danger ? `${buttonClass} border-2 border-alerte bg-white text-alerte hover:bg-tuile-rose` : secondaryClass}
    >
      {label}
    </button>
  );

  return (
    <div className="flex flex-col gap-5 p-6" data-testid="fiche-echeance">
      <div className="flex items-start justify-between gap-3">
        <div className="flex min-w-0 flex-col gap-1">
          <p className="m-0 text-sm text-texte-discret">{x.echeance ? `Échéance le ${longDay(x.echeance)}` : "Sans date"}</p>
          <h2 id="echeance-titre" ref={heading} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
            {x.titre}
          </h2>
          <div>
            <State x={x} />
          </div>
        </div>
        <Close onClose={onClose} />
      </div>

      <dl className="m-0 flex flex-col gap-2 text-sm">
        {x.detail && (
          <div>
            <dt className="font-bold text-encre">{x.propre ? "Note" : "D'après les données"}</dt>
            <dd className="m-0 text-encre-douce">{x.detail}</dd>
          </div>
        )}
        {x.aide && (
          <div>
            <dt className="font-bold text-encre">Ce qu'il faut faire</dt>
            <dd className="m-0 text-encre-douce">{x.aide}</dd>
          </div>
        )}
        {x.provenance && (
          <div>
            <dt className="font-bold text-encre">État</dt>
            <dd className="m-0 text-encre-douce">{x.provenance}</dd>
          </div>
        )}
        {x.note && (
          <div>
            <dt className="font-bold text-encre">Note</dt>
            <dd className="m-0 italic text-encre-douce">{x.note}</dd>
          </div>
        )}
      </dl>
      {x.lien && (
        <p className="m-0">
          <AppLink url={x.lien} className={`inline-flex min-h-11 items-center text-sm ${linkClass}`}>
            Ouvrir l'écran de cette échéance
          </AppLink>
        </p>
      )}

      <div className="flex flex-wrap gap-2" data-testid="gestes">
        {x.gestes.fait && toggle("fait", "Marquer fait")}
        {x.gestes.sans_objet && (
          <button type="button" aria-disabled={sending || undefined} onClick={() => void state("not_applicable")} className={secondaryClass}>
            Sans objet cette année
          </button>
        )}
        {x.gestes.ecarter && (
          <button
            type="button"
            aria-disabled={sending || undefined}
            onClick={() => void act(() => dismiss(structure.id, year, x.cle), "L'obligation n'a pas pu être écartée. Réessaie.", onGone)}
            className={secondaryClass}
          >
            Ne concerne pas {structure.nom}
          </button>
        )}
        {x.gestes.rouvrir && (
          <button
            type="button"
            aria-disabled={sending || undefined}
            onClick={() =>
              void (x.propre
                ? state("todo")
                : act(
                    () => removeRow(x.ligne_id!, year),
                    "L'échéance n'a pas pu être remise à faire. Réessaie.",
                    (r) => {
                      onSaved(r);
                      close(null);
                    },
                  ))
            }
            className={secondaryClass}
          >
            Remettre à faire
          </button>
        )}
        {x.gestes.modifier && toggle("modifier", "Modifier")}
        {x.gestes.supprimer && toggle("supprimer", "Supprimer", true)}
      </div>

      {error && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {error}
        </p>
      )}

      {gesture === "fait" && (
        <DoneForm
          x={x}
          envoi={sending}
          onCancel={() => close("fait")}
          onSend={(v) => void state("done", x.propre ? { done_on: v.done_on } : { done_on: v.done_on, notes: v.notes })}
        />
      )}
      {gesture === "modifier" && x.ligne_id !== null && (
        <DueDateForm
          titre="Modifier l'échéance"
          libelle="Enregistrer"
          initial={{ title: x.titre, due_on: x.echeance ?? "", notes: x.detail ?? "" }}
          onCancel={() => close("modifier")}
          onSend={(v) => editRow(x.ligne_id!, v)}
          onSaved={(r) => {
            onSaved(r);
            close("modifier");
          }}
        />
      )}
      {gesture === "supprimer" && x.ligne_id !== null && (
        <FormConfirmation
          titre="Supprimer l'échéance"
          texte={`« ${x.titre} » quittera l'échéancier de cet exercice.`}
          libelle="Supprimer cette échéance"
          envoi={sending}
          onCancel={() => close("supprimer")}
          onConfirm={() => void act(() => removeRow(x.ligne_id!, year), "L'échéance n'a pas pu être supprimée. Réessaie.", onGone)}
        />
      )}
    </div>
  );
}

// Un formulaire du tiroir : son titre, et le focus sur son premier champ (ou
// sur son bouton quand il n'a pas de champ) à l'ouverture.
function Form({ titre: heading, onSubmit, children }: { titre: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const id = useId();
  const ref = useRef<HTMLFormElement>(null);
  useEffect(() => {
    ref.current?.querySelector<HTMLElement>("input, textarea, button[type=submit]")?.focus();
  }, []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-labelledby={id} noValidate className="flex flex-col gap-3 rounded-2xl border border-encre/10 p-4">
      <h3 id={id} className="m-0 text-base font-black text-encre">
        {heading}
      </h3>
      {children}
    </form>
  );
}

function Buttons({ envoi: sending, libelle: label, onCancel, danger = false }: { envoi: boolean; libelle: string; onCancel: () => void; danger?: boolean }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={sending || undefined} className={danger ? `${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60` : mainClass}>
        {sending ? "Enregistrement…" : label}
      </button>
      <button type="button" onClick={onCancel} className={secondaryClass}>
        Annuler
      </button>
    </div>
  );
}

function DoneForm({
  x,
  envoi: sending,
  onCancel,
  onSend,
}: {
  x: DueDate;
  envoi: boolean;
  onCancel: () => void;
  onSend: (v: { done_on: string; notes: string }) => void;
}) {
  const [v, setV] = useState({ done_on: today(), notes: x.propre ? "" : (x.note ?? "") });
  return (
    <Form
      titre="Marquer fait"
      onSubmit={(e) => {
        e.preventDefault();
        if (!sending) onSend(v);
      }}
    >
      <label className={labelClass}>
        Fait le
        <input type="date" value={v.done_on} onChange={(e) => setV({ ...v, done_on: e.target.value })} className={fieldClass} />
      </label>
      {!x.propre && (
        <label className={labelClass}>
          Note
          <input value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} className={fieldClass} />
        </label>
      )}
      <Buttons envoi={sending} libelle="Enregistrer" onCancel={onCancel} />
    </Form>
  );
}

function FormConfirmation({
  titre: heading,
  texte: text,
  libelle: label,
  envoi: sending,
  onCancel,
  onConfirm,
}: {
  titre: string;
  texte: string;
  libelle: string;
  envoi: boolean;
  onCancel: () => void;
  onConfirm: () => void;
}) {
  return (
    <Form
      titre={heading}
      onSubmit={(e) => {
        e.preventDefault();
        if (!sending) onConfirm();
      }}
    >
      <p className="m-0 text-sm text-encre-douce">{text}</p>
      <Buttons envoi={sending} libelle={label} onCancel={onCancel} danger />
    </Form>
  );
}

// ── Une échéance propre : l'ajout et la modification ────────────────────────

type DueDateValues = { title: string; due_on: string; notes: string };
type Errors = Partial<Record<"title" | "due_on", string>>;

function DueDateForm({
  titre: heading,
  libelle: label,
  initial,
  onCancel,
  onSend,
  onSaved,
}: {
  titre: string;
  libelle: string;
  initial: DueDateValues;
  onCancel: () => void;
  onSend: (v: DueDateValues) => Promise<WritingAnswer>;
  onSaved: (r: WritingAnswer) => void;
}) {
  const id = useId();
  const [v, setV] = useState(initial);
  const [errors, setErrors] = useState<Errors>({});
  const [general, setGeneral] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const [alert, report] = useAlert();
  const target = useTargetAfterRender();
  const title = useRef<HTMLInputElement>(null);
  const date = useRef<HTMLInputElement>(null);
  // Le résumé des erreurs, dit même quand le focus ne bouge pas (Entrée dans
  // le champ déjà fautif) ; une espace insécable alterne pour qu'il se redise.
  const [summary, setSummary] = useState({ texte: "", n: 0 });

  const refuse = (e2: Errors) => {
    setErrors(e2);
    setSummary((r) => ({ texte: [e2.title, e2.due_on].filter(Boolean).join(" "), n: r.n + 1 }));
    const ref: RefObject<HTMLInputElement | null> = e2.title ? title : date;
    target(() => ref.current);
  };

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    const e2: Errors = {};
    if (!v.title.trim()) e2.title = "Indique l'intitulé de l'échéance.";
    if (!v.due_on) e2.due_on = "Indique la date de l'échéance.";
    if (e2.title || e2.due_on) return refuse(e2);
    setErrors({});
    setSummary((r) => ({ texte: "", n: r.n }));
    setGeneral(null);
    setSending(true);
    try {
      onSaved(await onSend({ ...v, title: v.title.trim() }));
    } catch (err) {
      const r = refusalOf(err);
      const fields = r.champs ?? {};
      if (fields.title?.length || fields.due_on?.length) {
        refuse({ title: fields.title?.[0] && `Intitulé : ${fields.title[0]}.`, due_on: fields.due_on?.[0] && `Échéance : ${fields.due_on[0]}.` });
      } else {
        setGeneral(refusalMessage(r, "L'échéance n'a pas pu être enregistrée. Réessaie."));
        report();
      }
      setSending(false);
    }
  };

  const help = (key: keyof Errors) =>
    errors[key] ? (
      <span id={`${id}-${key}`} className="font-normal text-alerte">
        {errors[key]}
      </span>
    ) : null;

  return (
    <Form titre={heading} onSubmit={send}>
      <p aria-live="assertive" className="sr-only" data-testid="annonce-refus">
        {summary.texte ? `${summary.texte}${summary.n % 2 ? " " : ""}` : ""}
      </p>
      <label className={labelClass}>
        Intitulé
        <input
          ref={title}
          value={v.title}
          onChange={(e) => setV({ ...v, title: e.target.value })}
          placeholder="Ex. : déposer les statuts modifiés au greffe"
          aria-invalid={!!errors.title || undefined}
          aria-describedby={errors.title ? `${id}-title` : undefined}
          className={fieldClass}
        />
      </label>
      {help("title")}
      <label className={labelClass}>
        Échéance
        <input
          ref={date}
          type="date"
          value={v.due_on}
          onChange={(e) => setV({ ...v, due_on: e.target.value })}
          aria-invalid={!!errors.due_on || undefined}
          aria-describedby={errors.due_on ? `${id}-due_on` : undefined}
          className={fieldClass}
        />
      </label>
      {help("due_on")}
      <label className={labelClass}>
        Note
        <input value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} className={fieldClass} />
      </label>
      {general && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {general}
        </p>
      )}
      <Buttons envoi={sending} libelle={label} onCancel={onCancel} />
    </Form>
  );
}

function NewForm({
  structure,
  annee: year,
  onClose,
  onAdded,
}: {
  structure: Structure;
  annee: number;
  onClose: () => void;
  onAdded: (r: WritingAnswer) => void;
}) {
  const heading = useRecordTitle();
  return (
    <div className="flex flex-col gap-4 p-6" data-testid="fiche-nouvelle">
      <div className="flex items-start justify-between gap-3">
        <div className="flex min-w-0 flex-col gap-1">
          <p className="m-0 text-sm text-texte-discret">
            {structure.nom} · exercice {year}
          </p>
          <h2 id="nouvelle-titre" ref={heading} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
            Ajouter une échéance
          </h2>
        </div>
        <Close onClose={onClose} />
      </div>
      <p className="m-0 text-sm text-encre-douce">
        Une échéance propre à la structure (statuts modifiés, rapport d'agrément…), avec sa date. Elle commence à faire.
      </p>
      <DueDateForm
        titre="L'échéance"
        libelle="Ajouter"
        initial={{ title: "", due_on: "", notes: "" }}
        onCancel={onClose}
        onSend={(v) => addDueDate(structure.id, year, v)}
        onSaved={onAdded}
      />
    </div>
  );
}
