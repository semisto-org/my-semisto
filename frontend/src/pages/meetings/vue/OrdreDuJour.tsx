import { IconeEcran } from "./Slides";
import { useId, useState, type DragEvent } from "react";
import type { AgendaPoint, MeetingPage } from "../../../api/meetings";
import { Modale } from "../../../ui/Modale";
import { Button } from "../../../ui/Button";
import { focus } from "../../academy/CadreAcademy";
import type { Feedback } from "../Common";
import { AjoutRapide } from "../MeetingAgenda";
import { MeetingLastTime } from "../MeetingLastTime";
import { MeetingTriage, tasksToSort } from "../MeetingTriage";
import { MeetingProposals } from "../MeetingProposals";
import { useMaintenant } from "./Chrono";
import { budget, deplacer, duree, finPrevue, heure, prenom, termine } from "./calculs";

// La colonne de gauche : l'ordre du jour de la réunion EN COURS. Les points
// traités et les pauses confirmées tombent dans une zone repliée en haut
// (« Terminés · 2 points, 1 pause ») : la liste remonte petit à petit jusqu'à
// être vide. Les organisateurs réordonnent ce qui reste à venir au glisser.
// Au pied : ajouter un point, les propositions en attente, la dernière fois.

const HACHURE = "repeating-linear-gradient(45deg,#d9d6e4 0 3px,#efeae0 3px 6px)";
const TON_SEGMENT = { fait: "#3d7d42", courant: "#e8b93a", avenir: "#d9d6e4", pause: HACHURE } as const;

export function OrdreDuJour({
  m,
  agenda,
  nums,
  vu,
  onVoir,
  onDeplacer,
  feedback,
}: {
  m: MeetingPage;
  agenda: AgendaPoint[];
  nums: Map<number, number>;
  vu: number | null;
  onVoir: (p: AgendaPoint) => void;
  onDeplacer: (ids: number[]) => void;
  feedback: Feedback;
}) {
  const now = useMaintenant(30_000);
  const [replie, setReplie] = useState(true);
  const [glisse, setGlisse] = useState<number | null>(null);
  const [survol, setSurvol] = useState<number | null>(null);
  const [pose, setPose] = useState<{ id: number; n: number } | null>(null);
  const [modale, setModale] = useState<"ajout" | "propositions" | "tri" | "passe" | null>(null);
  const idTermines = useId();
  const organise = m.can_organize;

  const faits = agenda.filter(termine);
  const restants = agenda.filter((p) => !termine(p));
  const segments = budget(agenda);
  const prevision = finPrevue(m, now);
  const aTrier = tasksToSort(m);
  const propositions = m.proposals?.items.filter((i) => !i.refused).length ?? 0;

  // La zone « Terminés » sautille quand un point y tombe.
  const [saut, setSaut] = useState(0);
  const [avant, setAvant] = useState(faits.length);
  if (avant !== faits.length) {
    if (faits.length > avant) setSaut((n) => n + 1);
    setAvant(faits.length);
  }

  const deposer = (cible: AgendaPoint) => {
    const source = glisse;
    setGlisse(null);
    setSurvol(null);
    if (source == null || source === cible.id) return;
    const ids = agenda.map((p) => p.id);
    const nouveau = deplacer(ids, ids.indexOf(source), ids.indexOf(cible.id));
    onDeplacer(nouveau);
    setPose((x) => ({ id: source, n: (x?.n ?? 0) + 1 }));
    const p = agenda.find((x) => x.id === source);
    feedback.announce(`« ${p?.title || "Pause"} » déplacé.`);
  };

  // Au clavier : Alt + flèche monte ou descend la ligne parmi celles à venir.
  const auClavier = (p: AgendaPoint, sens: -1 | 1) => {
    const avenir = agenda.filter((x) => x.state === "pending" || x.state === "pause");
    const i = avenir.findIndex((x) => x.id === p.id);
    const voisin = avenir[i + sens];
    if (i < 0 || !voisin) return;
    const ids = agenda.map((x) => x.id);
    onDeplacer(deplacer(ids, ids.indexOf(p.id), ids.indexOf(voisin.id)));
    feedback.announce(`« ${p.title || "Pause"} » ${sens < 0 ? "monte" : "descend"} d'un cran.`);
  };

  return (
    <nav aria-label="Ordre du jour" className="px-3.5 pt-5 pb-28 lg:pr-3.5 lg:pl-[18px]" data-testid="focus-agenda">
      <div className="flex items-baseline justify-between px-2">
        <h2 className="m-0 text-xs font-black uppercase tracking-[0.1em] text-texte-discret">Ordre du jour</h2>
      </div>
      {segments.length > 0 && (
        <div className="mx-2 mt-3 mb-1 flex h-1.5 gap-[3px]" aria-hidden="true" data-testid="focus-budget">
          {segments.map((s) => (
            <span key={s.id} className="rounded-[3px]" style={{ flex: `${s.poids} 1 0`, background: TON_SEGMENT[s.ton] }} />
          ))}
        </div>
      )}
      {prevision && (
        <p className="m-0 mx-2 mb-3.5 text-xs text-texte-discret" data-testid="focus-planned-end">
          Fin prévue {heure(prevision.fin)}
          {prevision.decalage != null && prevision.decalage > 0 && (
            <b className={prevision.decalage > 5 ? "text-ton-erreur" : "text-ton-attention"}> (+{duree(prevision.decalage)})</b>
          )}
        </p>
      )}

      {faits.length > 0 && (
        <div className="mb-2">
          <button
            type="button"
            onClick={() => setReplie((r) => !r)}
            aria-expanded={!replie}
            aria-controls={idTermines}
            key={saut}
            className={`flex w-full items-center gap-3 rounded-xl bg-[#f0ece3] px-2.5 py-2 text-left text-[13px] font-bold text-encre-douce hover:bg-[#efeae0] ${saut ? "motion-safe:animate-[rebond-termines_.6s_ease-out]" : ""} ${focus}`}
            data-testid="focus-done-toggle"
          >
            <span className="grid h-[22px] w-[22px] flex-none place-items-center rounded-full bg-vert-action text-xs font-black text-white" aria-hidden="true">
              ✓
            </span>
            <span className="min-w-0 flex-1 truncate">Terminés</span>
            <svg className={`flex-none text-texte-discret transition-transform ${replie ? "" : "rotate-180"}`} width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="m6 9 6 6 6-6" />
            </svg>
          </button>
          <ol id={idTermines} hidden={replie} className="m-0 mt-1 flex list-none flex-col gap-px border-b border-encre/9 p-0 pb-1.5" data-testid="focus-done-list">
            {faits.map((p) => (
              <li key={p.id}>
                <button
                  type="button"
                  onClick={() => onVoir(p)}
                  aria-current={vu === p.id ? "true" : undefined}
                  className={`flex w-full items-center gap-3 rounded-[10px] px-2.5 py-1.5 text-left hover:bg-[#efeae0] aria-[current=true]:bg-tuile-lavande ${focus}`}
                >
                  <span className="w-[22px] flex-none text-center text-[13px] font-black text-vert-action" aria-hidden="true">
                    ✓
                  </span>
                  <span className="min-w-0 flex-1 truncate text-[13px] text-texte-discret">{p.title || "Pause"}</span>
                </button>
              </li>
            ))}
          </ol>
        </div>
      )}

      {restants.length === 0 && agenda.length > 0 && (
        <p className="m-0 rounded-xl bg-fond-vide px-3 py-4 text-sm text-texte-discret" data-testid="focus-agenda-empty">
          Tout l'ordre du jour est traité.
        </p>
      )}
      {agenda.length === 0 && (
        <p className="m-0 rounded-xl bg-fond-vide px-3 py-4 text-sm text-texte-discret">Pas encore de point à l'ordre du jour.</p>
      )}

      <ol className="m-0 flex list-none flex-col gap-0.5 p-0" data-testid="focus-agenda-list">
        {restants.map((p) => {
          const courant = p.state === "current";
          const deplacable = organise && !courant;
          const voit = vu === p.id;
          const avant = glisse != null && survol === p.id && glisse !== p.id ? (agenda.findIndex((x) => x.id === glisse) > agenda.findIndex((x) => x.id === p.id) ? "haut" : "bas") : null;
          const meta = [p.duration_minutes ? duree(p.duration_minutes) : null, p.owner ? prenom(p.owner) : null]
            .filter(Boolean)
            .join(" · ");
          return (
            <li
              key={p.id}
              className={`group relative rounded-xl ${glisse === p.id ? "opacity-40" : ""} ${avant === "haut" ? "shadow-[0_-3px_0_0_var(--color-prune)]" : avant === "bas" ? "shadow-[0_3px_0_0_var(--color-prune)]" : ""} ${pose?.id === p.id ? "motion-safe:animate-[pose-ligne_.9s_ease-out]" : ""}`}
              draggable={deplacable}
              onDragStart={(e: DragEvent) => {
                if (!deplacable) return;
                e.dataTransfer.effectAllowed = "move";
                e.dataTransfer.setData("text/plain", String(p.id));
                setGlisse(p.id);
              }}
              onDragOver={(e: DragEvent) => {
                if (!deplacable || glisse == null) return;
                e.preventDefault();
                if (survol !== p.id) setSurvol(p.id);
              }}
              onDrop={(e: DragEvent) => {
                if (!deplacable) return;
                e.preventDefault();
                deposer(p);
              }}
              onDragEnd={() => {
                setGlisse(null);
                setSurvol(null);
              }}
              data-testid="focus-agenda-row"
              data-state={p.state}
            >
              {deplacable && (
                <span aria-hidden="true" title="Glisser pour déplacer" className="absolute top-3 -left-3 grid h-[18px] w-3 cursor-grab place-items-center text-filet-champ opacity-0 group-focus-within:opacity-100 group-hover:opacity-100">
                  <svg width="10" height="16" viewBox="0 0 10 16" fill="currentColor">
                    <circle cx="2.5" cy="3" r="1.4" />
                    <circle cx="7.5" cy="3" r="1.4" />
                    <circle cx="2.5" cy="8" r="1.4" />
                    <circle cx="7.5" cy="8" r="1.4" />
                    <circle cx="2.5" cy="13" r="1.4" />
                    <circle cx="7.5" cy="13" r="1.4" />
                  </svg>
                </span>
              )}
              <button
                type="button"
                onClick={() => onVoir(p)}
                onKeyDown={(e) => {
                  if (!deplacable || !e.altKey) return;
                  if (e.key === "ArrowUp" || e.key === "ArrowDown") {
                    e.preventDefault();
                    auClavier(p, e.key === "ArrowUp" ? -1 : 1);
                  }
                }}
                aria-current={courant ? "step" : voit ? "true" : undefined}
                aria-describedby={deplacable ? `${idTermines}-aide` : undefined}
                className={`flex w-full items-start gap-3 rounded-xl px-2.5 py-[9px] text-left ${courant ? "bg-tuile-ble" : voit ? "bg-tuile-lavande" : "hover:bg-[#efeae0]"} ${focus}`}
              >
                {p.kind === "pause" ? (
                  <span className="mt-px grid h-[22px] w-[22px] flex-none place-items-center text-filet-champ" aria-hidden="true">
                    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
                      <path d="M4 9h12v5a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5zM16 10h2a2 2 0 0 1 0 4h-2M8 3v3M12 3v3" />
                    </svg>
                  </span>
                ) : (
                  <span
                    className={`mt-px grid h-[22px] w-[22px] flex-none place-items-center rounded-full text-xs font-black ${courant ? "bg-point-miel text-encre" : "border-[1.5px] border-encre/25 text-texte-discret"}`}
                    aria-hidden="true"
                  >
                    {nums.get(p.id)}
                  </span>
                )}
                <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                  <span className={`line-clamp-2 text-sm leading-[1.3] ${p.kind === "pause" ? "text-texte-discret" : courant ? "font-black text-encre" : "font-bold text-encre"}`}>
                    {p.kind === "point" && <span className="sr-only">Point {nums.get(p.id)} : </span>}
                    {p.title || "Pause"}
                  </span>
                  {(meta || courant) && (
                    <span className="flex items-center gap-1.5 text-xs text-texte-discret">
                      {meta}
                      {courant && <>{meta ? " · " : ""}en cours</>}
                      {p.slides && (
                        <span title="Slides jointes" className="inline-flex text-prune">
                          <IconeEcran taille={14} />
                          <span className="sr-only">, slides jointes</span>
                        </span>
                      )}
                    </span>
                  )}
                </span>
              </button>
            </li>
          );
        })}
      </ol>
      {organise && (
        <p id={`${idTermines}-aide`} className="sr-only">
          Alt et flèche haut ou bas pour déplacer ce point.
        </p>
      )}

      <div className="mt-4 flex flex-col gap-1.5 px-2">
        {organise && (
          <button
            type="button"
            onClick={() => setModale("ajout")}
            className={`h-10 rounded-xl border-[1.5px] border-dashed border-encre/22 bg-transparent px-3 text-left text-sm font-bold text-encre-douce hover:border-prune hover:text-prune ${focus}`}
            data-testid="focus-add-point"
          >
            + Ajouter un point ou une pause
          </button>
        )}
        {m.proposals && (propositions > 0 || m.proposals.can_propose) && (
          <button
            type="button"
            onClick={() => setModale("propositions")}
            className={`flex h-10 items-center justify-between rounded-xl bg-tuile-lavande px-3 text-sm font-bold text-encre hover:bg-[#dcd8ee] ${focus}`}
            data-testid="focus-proposals"
          >
            {propositions > 0 ? "Propositions en attente" : "Proposer un point"}
            {propositions > 0 && <span className="rounded-full bg-white px-2 py-0.5 text-xs">{propositions}</span>}
          </button>
        )}
        {aTrier > 0 && (
          <button
            type="button"
            onClick={() => setModale("tri")}
            aria-haspopup="dialog"
            className={`flex h-10 items-center justify-between rounded-xl bg-tuile-ble px-3 text-sm font-bold text-encre hover:bg-[#f3e2ad] ${focus}`}
            data-testid="focus-triage"
          >
            Tâches à trier
            <span className="rounded-full bg-white px-2 py-0.5 text-xs">{aTrier}</span>
          </button>
        )}
        {m.last_time && (
          <button
            type="button"
            onClick={() => setModale("passe")}
            aria-haspopup="dialog"
            className={`px-1 py-1.5 text-left text-[13px] text-prune underline underline-offset-[3px] hover:text-encre ${focus}`}
            data-testid="focus-last-time"
          >
            La dernière fois : {m.last_time.previous.label}
          </button>
        )}
      </div>

      {modale === "ajout" && (
        <Modale titreId="focus-ajout-titre" onFermer={() => setModale(null)} barre={<CloseBar title={m.title} onClose={() => setModale(null)} />}>
          <h2 id="focus-ajout-titre" className="m-0 mb-4 text-xl font-black">
            Ajouter un point ou une pause
          </h2>
          <div className="pb-6">
            <AjoutRapide m={m} feedback={feedback} onClose={() => setModale(null)} />
          </div>
        </Modale>
      )}
      {modale === "propositions" && (
        <Modale titreId="meeting-proposals" onFermer={() => setModale(null)} barre={<CloseBar title={m.title} onClose={() => setModale(null)} />}>
          <div className="pb-6">
            <MeetingProposals m={m} feedback={feedback} />
          </div>
        </Modale>
      )}
      {modale === "tri" && (
        <Modale titreId="meeting-triage" onFermer={() => setModale(null)} barre={<CloseBar title={m.title} onClose={() => setModale(null)} />}>
          <div className="pb-6">
            <MeetingTriage m={m} feedback={feedback} whole />
          </div>
        </Modale>
      )}
      {modale === "passe" && (
        <Modale titreId="focus-passe-titre" onFermer={() => setModale(null)} barre={<CloseBar title={m.title} onClose={() => setModale(null)} />}>
          <h2 id="focus-passe-titre" className="sr-only">
            La dernière fois
          </h2>
          <div className="pb-6">
            <MeetingLastTime m={m} unfolded />
          </div>
        </Modale>
      )}
    </nav>
  );
}

// The bar of this column's windows: which meeting is behind, and a way out
// that a phone can reach (there, the window covers the whole screen).
function CloseBar({ title, onClose }: { title: string; onClose: () => void }) {
  return (
    <div className="flex items-center justify-between gap-3 px-4 py-2.5 sm:px-7 sm:py-3">
      <p className="m-0 min-w-0 truncate text-secondaire font-bold text-texte-discret">{title}</p>
      <Button onClick={onClose}>Fermer</Button>
    </div>
  );
}
