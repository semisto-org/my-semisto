import { useRef, useState, type FormEvent } from "react";
import { jourLong } from "../../api/academyExperience";
import { usePageRepartition, usePublierRepartition, type PageRepartition } from "../../api/academyExperienceReglages";
import { useMe } from "../../api/me";
import { bouton, CadreVolet, carte, focus, messagesErreur, Refus, useFocusApres } from "./ExperienceCommun";

// Semisto Experience, la répartition datée du bénéfice net des sessions,
// d'après l'écran v1 `/academio/experience/share-rules` : la répartition en
// vigueur, le formulaire d'une nouvelle (à partir d'une date, les parts du ou
// de la formateur·rice, du pot Academy et du pot d'un projet, et ce projet),
// publiée après confirmation, et l'historique. Une répartition ne se corrige
// pas : on en publie une nouvelle à une autre date.

const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const etiquette = "text-sm font-bold text-encre";

export function ExperienceRepartition() {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageRepartition(lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const focaliser = useFocusApres([page.data]);

  return (
    <CadreVolet
      titre="Répartition Semisto Experience"
      miette="Répartition"
      actif="shares"
      quoi="de la répartition"
      lentille={lentille}
      requete={page}
      annonce={annonce}
      titreRef={titre}
    >
      {page.data && (
        <Repartition
          p={page.data}
          publiee={(libelle) => {
            setAnnonce(`Répartition ${libelle} publiée.`);
            focaliser("repartition-historique");
          }}
        />
      )}
    </CadreVolet>
  );
}

type Valeurs = { depuis: string; formateur: string; pole: string; projet: string; pot: string };
type Cle = Exclude<keyof Valeurs, "pot">;

const CHAMPS: { cle: Cle; label: string; type: "date" | "number" }[] = [
  { cle: "depuis", label: "À partir du", type: "date" },
  { cle: "formateur", label: "Formateur·rice (%)", type: "number" },
  { cle: "pole", label: "Pot Academy (%)", type: "number" },
  { cle: "projet", label: "Pot du projet (%)", type: "number" },
];

function Repartition({ p, publiee }: { p: PageRepartition; publiee: (libelle: string) => void }) {
  const publier = usePublierRepartition();
  const m = p.modele;
  const [v, setV] = useState<Valeurs>({
    depuis: m.depuis,
    formateur: String(m.formateur),
    pole: String(m.pole),
    projet: String(m.projet),
    pot: m.pot_id ? String(m.pot_id) : "",
  });
  const [manque, setManque] = useState<Cle | null>(null);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const champs = useRef<Partial<Record<Cle, HTMLInputElement | null>>>({});
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);

  const demander = (e: FormEvent) => {
    e.preventDefault();
    setErreur(null);
    const vide = CHAMPS.find((c) => !v[c.cle].trim())?.cle ?? null;
    setManque(vide);
    if (vide) {
      champs.current[vide]?.focus();
      return;
    }
    setConfirmer(true);
    window.requestAnimationFrame(() => question.current?.focus());
  };

  const lancer = () => {
    if (publier.isPending) return;
    setErreur(null);
    publier.mutate(
      {
        effective_from: v.depuis,
        trainer_percent: Number(v.formateur),
        pole_percent: Number(v.pole),
        project_percent: Number(v.projet),
        pot_project_id: v.pot ? Number(v.pot) : null,
      },
      {
        onSuccess: (r) => {
          setConfirmer(false);
          const x = r.experience_share_rule;
          publiee(`${x.trainer_percent} / ${x.pole_percent} / ${x.project_percent}`);
        },
        onError: (e) => setErreur(`Pas publiée : ${messagesErreur(e, "la répartition n'a pas pu être publiée. Réessaie.").join(" ")}`),
      },
    );
  };

  const annuler = () => {
    setConfirmer(false);
    setErreur(null);
    window.requestAnimationFrame(() => declencheur.current?.focus());
  };

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <section aria-labelledby="repartition-nouvelle" className={`${carte} flex min-w-0 flex-col gap-5 p-4 sm:p-6`}>
        <p className={`m-0 text-sm ${p.en_vigueur ? "text-encre-douce" : "font-bold text-amber-800"}`}>
          {p.en_vigueur
            ? `En vigueur : ${p.en_vigueur.libelle} depuis le ${jourLong(p.en_vigueur.depuis)} (pot du projet : ${p.en_vigueur.pot}).`
            : "Aucune répartition publiée : le décompte des sessions ne peut pas encore se calculer."}
        </p>
        <h2 id="repartition-nouvelle" className="m-0 text-lg font-bold text-encre">
          Nouvelle répartition
        </h2>
        <form onSubmit={demander} noValidate aria-labelledby="repartition-nouvelle" className="flex flex-col gap-4">
          <div className="grid grid-cols-1 gap-4 min-[420px]:grid-cols-2 lg:grid-cols-4">
            {CHAMPS.map((c) => {
              const id = `repartition-${c.cle}`;
              return (
                <div key={c.cle} className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={id} className={etiquette}>
                    {c.label}
                  </label>
                  <input
                    ref={(el) => {
                      champs.current[c.cle] = el;
                    }}
                    id={id}
                    type={c.type}
                    inputMode={c.type === "number" ? "numeric" : undefined}
                    min={c.type === "number" ? 0 : undefined}
                    max={c.type === "number" ? 100 : undefined}
                    required
                    aria-required="true"
                    aria-invalid={manque === c.cle || undefined}
                    aria-describedby={manque === c.cle ? `${id}-erreur` : undefined}
                    value={v[c.cle]}
                    onChange={(e) => {
                      setV({ ...v, [c.cle]: e.target.value });
                      if (confirmer) setConfirmer(false);
                    }}
                    className={champ}
                  />
                  {manque === c.cle && (
                    <p id={`${id}-erreur`} className="m-0 text-sm font-bold text-ton-erreur">
                      {c.label} : à remplir.
                    </p>
                  )}
                </div>
              );
            })}
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor="repartition-pot" className={etiquette}>
              Projet qui reçoit sa part
            </label>
            <select
              id="repartition-pot"
              value={v.pot}
              onChange={(e) => {
                setV({ ...v, pot: e.target.value });
                if (confirmer) setConfirmer(false);
              }}
              className={champ}
            >
              <option value="">{p.sans_pot}</option>
              {p.projets.map((x) => (
                <option key={x.id} value={x.id}>
                  {x.nom}
                </option>
              ))}
            </select>
          </div>
          <p id="repartition-aide" className="m-0 text-sm text-texte-discret">
            La date de la session choisit la répartition. Une répartition publiée ne se corrige pas : publies-en une nouvelle à une autre date. La clôture
            du bilan fige les parts.
          </p>
          {!confirmer && (
            <div className="flex flex-wrap items-center gap-3">
              <button ref={declencheur} type="submit" aria-describedby="repartition-aide" className={`${bouton} bg-encre text-white`}>
                Publier la répartition
              </button>
            </div>
          )}
        </form>
        {confirmer && (
          <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
            <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
              Les sessions à partir du {jourLong(v.depuis)} suivront la répartition {v.formateur} / {v.pole} / {v.projet}. Publier ?
            </p>
            <button type="button" onClick={lancer} aria-disabled={publier.isPending || undefined} className={`${bouton} bg-encre text-white`}>
              {publier.isPending ? "Publication…" : "Publier"}
            </button>
            <button type="button" onClick={annuler} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
              Annuler
            </button>
            {erreur && <Refus>{erreur}</Refus>}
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
                <span className="font-bold text-encre">{r.libelle}</span> · dès le {jourLong(r.depuis)}
                {r.pot && ` · ${r.pot}`}
              </li>
            ))}
          </ul>
        )}
      </aside>
    </div>
  );
}
