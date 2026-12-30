import { useRef, useState, type FormEvent } from "react";
import { longDay } from "../../api/academyExperience";
import { useBreakdownPage, usePublishBreakdown, type BreakdownPage } from "../../api/academyExperienceSettings";
import { useMe } from "../../api/me";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, PaneFrame, card as cardClass, focus, errorMessages, Refusal, useFocusAfter } from "./ExperienceShared";

// Semisto Experience, la répartition datée du bénéfice net des sessions,
// d'après l'écran v1 `/academio/experience/share-rules` : la répartition en
// vigueur, le formulaire d'une nouvelle (à partir d'une date, les parts du ou
// de la formateur·rice, du pot Academy et du pot d'un projet, et ce projet),
// publiée après confirmation, et l'historique. Une répartition ne se corrige
// pas : on en publie une nouvelle à une autre date.

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";

export function ExperienceRevenueSplit() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const page = useBreakdownPage(lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const focus = useFocusAfter([page.data]);

  return (
    <PaneFrame
      titre="Répartition Semisto Experience"
      breadcrumb="Répartition"
      actif="shares"
      quoi="de la répartition"
      lentille={lens}
      query={page}
      annonce={announcement}
      titleRef={title}
    >
      {page.data && (
        <Breakdown
          p={page.data}
          published={(label) => {
            setAnnouncement(`Répartition ${label} publiée.`);
            focus("repartition-historique");
          }}
        />
      )}
    </PaneFrame>
  );
}

type Values = { depuis: string; formateur: string; pole: string; projet: string; pot: string };
type Key = Exclude<keyof Values, "pot">;

const FIELDS: { cle: Key; label: string; type: "date" | "number" }[] = [
  { cle: "depuis", label: "À partir du", type: "date" },
  { cle: "formateur", label: "Formateur·rice (%)", type: "number" },
  { cle: "pole", label: "Pot Academy (%)", type: "number" },
  { cle: "projet", label: "Pot du projet (%)", type: "number" },
];

function Breakdown({ p, published }: { p: BreakdownPage; published: (label: string) => void }) {
  const publish = usePublishBreakdown();
  const m = p.modele;
  const [v, setV] = useState<Values>({
    depuis: m.depuis,
    formateur: String(m.formateur),
    pole: String(m.pole),
    projet: String(m.projet),
    pot: m.pot_id ? String(m.pot_id) : "",
  });
  const [missing, setMissing] = useState<Key | null>(null);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const fields = useRef<Partial<Record<Key, HTMLInputElement | null>>>({});
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);

  const request = (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    const empty = FIELDS.find((c) => !v[c.cle].trim())?.cle ?? null;
    setMissing(empty);
    if (empty) {
      fields.current[empty]?.focus();
      return;
    }
    setConfirm(true);
    window.requestAnimationFrame(() => question.current?.focus());
  };

  const launch = () => {
    if (publish.isPending) return;
    setError(null);
    publish.mutate(
      {
        effective_from: v.depuis,
        trainer_percent: Number(v.formateur),
        pole_percent: Number(v.pole),
        project_percent: Number(v.projet),
        pot_project_id: v.pot ? Number(v.pot) : null,
      },
      {
        onSuccess: (r) => {
          setConfirm(false);
          const x = r.experience_share_rule;
          published(`${x.trainer_percent} / ${x.pole_percent} / ${x.project_percent}`);
        },
        onError: (e) => setError(`Pas publiée : ${errorMessages(e, "la répartition n'a pas pu être publiée. Réessaie.").join(" ")}`),
      },
    );
  };

  const cancel = () => {
    setConfirm(false);
    setError(null);
    window.requestAnimationFrame(() => trigger.current?.focus());
  };

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <section aria-labelledby="repartition-nouvelle" className={`${cardClass} flex min-w-0 flex-col gap-5 p-4 sm:p-6`}>
        <p className={`m-0 text-sm ${p.en_vigueur ? "text-encre-douce" : "font-bold text-ton-attention"}`}>
          {p.en_vigueur
            ? `En vigueur : ${p.en_vigueur.libelle} depuis le ${longDay(p.en_vigueur.depuis)} (pot du projet : ${p.en_vigueur.pot}).`
            : "Aucune répartition publiée : le décompte des sessions ne peut pas encore se calculer."}
        </p>
        <h2 id="repartition-nouvelle" className="m-0 text-lg font-bold text-encre">
          Nouvelle répartition
        </h2>
        <form onSubmit={request} noValidate aria-labelledby="repartition-nouvelle" className="flex flex-col gap-4">
          <div className="grid grid-cols-1 gap-4 min-[420px]:grid-cols-2 lg:grid-cols-4">
            {FIELDS.map((c) => {
              const id = `repartition-${c.cle}`;
              return (
                <div key={c.cle} className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={id} className={labelClass}>
                    {c.label}
                  </label>
                  <input
                    ref={(el) => {
                      fields.current[c.cle] = el;
                    }}
                    id={id}
                    type={c.type}
                    inputMode={c.type === "number" ? "numeric" : undefined}
                    min={c.type === "number" ? 0 : undefined}
                    max={c.type === "number" ? 100 : undefined}
                    required
                    aria-required="true"
                    aria-invalid={missing === c.cle || undefined}
                    aria-describedby={missing === c.cle ? `${id}-erreur` : undefined}
                    value={v[c.cle]}
                    onChange={(e) => {
                      setV({ ...v, [c.cle]: e.target.value });
                      if (confirm) setConfirm(false);
                    }}
                    className={fieldClass}
                  />
                  {missing === c.cle && (
                    <p id={`${id}-erreur`} className="m-0 text-sm font-bold text-alerte">
                      {c.label} : à remplir.
                    </p>
                  )}
                </div>
              );
            })}
          </div>
          <SearchableList
            etiquette="Projet qui reçoit sa part"
            visibleLabel={labelClass}
            inputId="repartition-pot"
            options={[{ valeur: "", libelle: p.sans_pot }, ...p.projets.map((x) => ({ valeur: String(x.id), libelle: x.nom }))]}
            valeur={v.pot}
            onChoose={(pot) => {
              setV({ ...v, pot });
              if (confirm) setConfirm(false);
            }}
          />
          <p id="repartition-aide" className="m-0 text-sm text-texte-discret">
            La date de la session choisit la répartition. Une répartition publiée ne se corrige pas : publies-en une nouvelle à une autre date. La clôture
            du bilan fige les parts.
          </p>
          {!confirm && (
            <div className="flex flex-wrap items-center gap-3">
              <button ref={trigger} type="submit" aria-describedby="repartition-aide" className={`${buttonClass} bg-encre text-white`}>
                Publier la répartition
              </button>
            </div>
          )}
        </form>
        {confirm && (
          <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
            <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
              Les sessions à partir du {longDay(v.depuis)} suivront la répartition {v.formateur} / {v.pole} / {v.projet}. Publier ?
            </p>
            <button type="button" onClick={launch} aria-disabled={publish.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
              {publish.isPending ? "Publication…" : "Publier"}
            </button>
            <button type="button" onClick={cancel} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
              Annuler
            </button>
            {error && <Refusal>{error}</Refusal>}
          </div>
        )}
      </section>
      <aside aria-labelledby="repartition-historique" className="min-w-0">
        <h2 id="repartition-historique" tabIndex={-1} className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret focus:outline-none">
          Répartitions
        </h2>
        {p.historique.length === 0 ? (
          <p className="mb-0 mt-2 text-sm text-texte-discret">Aucune répartition pour l'instant.</p>
        ) : (
          <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0 text-sm text-encre-douce">
            {p.historique.map((r) => (
              <li key={r.id} className="break-words">
                <span className="font-bold text-encre">{r.libelle}</span> · dès le {longDay(r.depuis)}
                {r.pot && ` · ${r.pot}`}
              </li>
            ))}
          </ul>
        )}
      </aside>
    </div>
  );
}
