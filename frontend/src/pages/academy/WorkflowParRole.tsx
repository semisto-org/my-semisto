import type { ActionWorkflow, EtapeType, WorkflowDuType } from "../../api/academyTypes";
import { carte, focus } from "./Entete";

// 2026-12-16 (Weekly Academy, point 7) : LE WORKFLOW VU PAR RÔLE. La même
// donnée que l'éditeur « Par phase », relue du point de vue d'une personne :
// ce que la participante reçoit, ce que l'animateur fait, ce que la
// coordination porte. Un rôle à la fois, une phrase par moment : Michael a
// trouvé le tableau rôles × phases trop long à parcourir. Lecture seule ; on
// modifie dans « Par phase ».

export const PARTICIPANTS = "participants";

export type LigneRole = { cle: string; moment: string; texte: string; genre: "task" | "email" | "event"; tri: number };
export type PhaseRole = { cle: string; libelle: string; lignes: LigneRole[] };
export type ParcoursRole = {
  cle: string;
  libelle: string;
  qui: string;
  // Personne n'est choisi par défaut et le rôle retombe sur la coordination.
  retombe: boolean;
  resume: string;
  phases: PhaseRole[];
};

const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

// Le rang d'un moment dans sa phase : les jours comptés depuis le repère, puis
// l'heure. Une étape « à la création » ou « à la publication » passe d'abord.
const rangEtape = (e: EtapeType) => {
  const [h, m] = e.heure.split(":").map(Number);
  return e.decalage * 1440 + (h ?? 0) * 60 + (m ?? 0);
};
// Un email déjà en place n'a que son moment en clair (« J-7 · chaque séance »,
// « À l'inscription ») : on lit les jours quand il y en a.
const rangTexte = (moment: string) => {
  const j = /J([+-]\d+)/.exec(moment);
  return j ? Number(j[1]) * 1440 + 540 : -1e6;
};

const duree = (minutes: number | null) => {
  if (!minutes) return "";
  if (minutes % 60 === 0) return `, ${minutes / 60} h`;
  return minutes > 60 ? `, ${Math.floor(minutes / 60)} h ${minutes % 60}` : `, ${minutes} min`;
};

// Le rôle qui reçoit une tâche : sans rôle, le moteur la donne à la coordination.
const roleTache = (a: ActionWorkflow) => a.role || "coordination";

function lignesPour(role: string, e: EtapeType): LigneRole[] {
  const tri = rangEtape(e);
  const lignes: LigneRole[] = [];
  for (const a of e.actions) {
    const base = { moment: e.moment, tri, genre: a.genre };
    if (a.genre === "task" && roleTache(a) === role) {
      lignes.push({ ...base, cle: `a-${a.id}`, texte: a.titre });
    } else if (a.genre === "email") {
      const relue = a.envoi === "review";
      // L'email « à relire » attend « Envoyer » : une tâche le rappelle à la coordination.
      if (relue && role === "coordination") lignes.push({ ...base, genre: "task", cle: `r-${a.id}`, texte: `Relire et envoyer « ${a.titre} »` });
      else if (a.destinataires.includes(role)) lignes.push({ ...base, cle: `a-${a.id}`, texte: `Reçoit « ${a.titre} »` });
    } else if (a.genre === "event" && (role === "coordination" || role === "trainers")) {
      lignes.push({ ...base, cle: `a-${a.id}`, texte: `Rendez-vous : ${a.titre}${duree(a.duree_minutes)}` });
    }
  }
  return lignes;
}

function resume(phases: PhaseRole[]) {
  const toutes = phases.flatMap((p) => p.lignes);
  const n = (g: LigneRole["genre"]) => toutes.filter((l) => l.genre === g).length;
  const [taches, emails, rdv] = [n("task"), n("email"), n("event")];
  if (toutes.length === 0) return "Rien pour ce rôle dans ce workflow.";
  if (taches === 0 && rdv === 0) return `Reçoit ${pluriel(emails, "email", "emails")}. N'a rien à faire.`;
  const parts = [
    taches && pluriel(taches, "tâche", "tâches"),
    emails && pluriel(emails, "email", "emails"),
    rdv && pluriel(rdv, "rendez-vous", "rendez-vous"),
  ].filter(Boolean) as string[];
  const fin = parts.length > 1 ? `${parts.slice(0, -1).join(", ")} et ${parts.at(-1)}` : parts[0]!;
  return `${fin.charAt(0).toUpperCase()}${fin.slice(1)}.`;
}

export function parcoursParRole(w: WorkflowDuType): ParcoursRole[] {
  const nom = (id: number | null) => w.personnes.find((p) => p.id === id)?.nom ?? null;
  const roles = [
    { cle: PARTICIPANTS, libelle: "Participant·e", qui: "Chaque personne inscrite", retombe: false },
    ...w.roles.map((r) => ({
      cle: r.cle,
      libelle: r.libelle,
      qui: nom(r.choisi) ?? r.vide,
      retombe: r.cle !== "coordination" && r.choisi === null,
    })),
  ];
  return roles.map((r) => {
    const phases = w.phases
      .map((p) => {
        const lignes = p.etapes.flatMap((e) => lignesPour(r.cle, e));
        if (r.cle === PARTICIPANTS) {
          for (const d of p.deja_en_place) {
            if (d.actif && !d.remplace)
              lignes.push({ cle: `d-${d.cle}`, moment: d.moment, texte: `Reçoit « ${d.libelle} »`, genre: "email", tri: rangTexte(d.moment) });
          }
        }
        lignes.sort((a, b) => a.tri - b.tri);
        return { cle: p.cle, libelle: p.libelle, lignes };
      })
      .filter((p) => p.lignes.length > 0);
    return { ...r, retombe: r.retombe && phases.some((p) => p.lignes.some((l) => l.genre === "task")), resume: resume(phases), phases };
  });
}

export function ChoixVue({ vue, changer }: { vue: "phases" | "roles"; changer: (v: "phases" | "roles") => void }) {
  const option = (v: "phases" | "roles", libelle: string) => (
    <button
      type="button"
      aria-pressed={vue === v}
      onClick={() => changer(v)}
      className={`min-h-11 flex-1 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:flex-none md:text-bouton ${focus} ${
        vue === v ? "bg-encre text-white" : "bg-transparent text-encre-douce hover:text-encre"
      }`}
    >
      {libelle}
    </button>
  );
  return (
    <div role="group" aria-label="Affichage du workflow" className={`${carte} flex w-full gap-1 p-1 sm:w-auto`}>
      {option("phases", "Par phase")}
      {option("roles", "Par rôle")}
    </div>
  );
}

export function ParRole({ workflow, role, choisir }: { workflow: WorkflowDuType; role: string | null; choisir: (r: string) => void }) {
  const parcours = parcoursParRole(workflow);
  const choisi = parcours.find((p) => p.cle === role) ?? parcours[0]!;
  return (
    <div className="flex max-w-3xl min-w-0 flex-col gap-5">
      <div
        role="group"
        aria-label="Voir le workflow de"
        className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1 [scrollbar-width:none] sm:mx-0 sm:flex-wrap sm:px-0"
      >
        {parcours.map((p) => (
          <button
            key={p.cle}
            type="button"
            aria-pressed={p.cle === choisi.cle}
            onClick={() => choisir(p.cle)}
            className={`min-h-11 flex-none rounded-full border px-4 text-[15px] font-bold md:text-bouton ${focus} ${
              p.cle === choisi.cle ? "border-encre bg-encre text-white" : "border-encre/12 bg-white text-encre hover:bg-canevas"
            }`}
          >
            {p.libelle}
          </button>
        ))}
      </div>

      <section aria-labelledby="parcours-titre" className={`${carte} flex flex-col gap-3 px-4 py-5 sm:px-6`}>
        <div className="flex flex-col gap-1">
          <h2 id="parcours-titre" className="m-0 text-lg font-black text-encre">
            {choisi.libelle} <span className="text-sm font-normal text-texte-discret">· {choisi.qui}</span>
          </h2>
          <p className="m-0 text-encre-douce">{choisi.resume}</p>
          {choisi.retombe && (
            <p className="m-0 mt-1 rounded-xl bg-tuile-ble px-3 py-2 text-sm text-ton-attention">
              Personne n'est choisi pour ce rôle : ses tâches vont à la coordination. Chaque session peut nommer quelqu'un dans son onglet Workflow.
            </p>
          )}
        </div>
        {choisi.phases.map((p) => (
          <div key={p.cle} className="flex flex-col">
            <h3 className="m-0 mt-2 mb-0.5 text-[11px] font-black uppercase tracking-[0.12em] text-texte-discret">{p.libelle}</h3>
            <ul className="m-0 list-none p-0">
              {p.lignes.map((l, i) => (
                <li
                  key={l.cle}
                  className="flex flex-col gap-0.5 border-t border-encre/7 py-2.5 sm:grid sm:grid-cols-[13rem_minmax(0,1fr)] sm:items-baseline sm:gap-3"
                >
                  {/* Le même moment que la ligne d'avant ne se répète pas : la liste se lit comme un agenda. */}
                  <span className="text-sm font-bold text-encre-douce tabular-nums">
                    {i > 0 && p.lignes[i - 1]!.moment === l.moment ? <span className="sr-only">{l.moment}</span> : l.moment}
                  </span>
                  <span className="text-[15px] leading-snug text-encre [overflow-wrap:anywhere]">{l.texte}</span>
                </li>
              ))}
            </ul>
          </div>
        ))}
      </section>
      <p className="m-0 px-1 text-sm text-texte-discret">Les jours se comptent depuis les séances de chaque session. Pour modifier, passe en « Par phase ».</p>
    </div>
  );
}
