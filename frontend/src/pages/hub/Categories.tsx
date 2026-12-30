import { useEffect, useRef, useState, type FormEvent } from "react";
import { useCategoriesOrigin, useSaveCategories, useCategorySettings, type CategorySettings } from "../../api/hubSettingsScreens";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, subtleLink as subtleLinkClass, reason, useHubAdmin, useRefusal } from "./SettingsLayout";

// Les Catégories de messages des Réglages du hub, d'après l'écran v1
// `/hub_settings/message_categories` : la liste que porteront les PROCHAINS
// projets, enregistrée d'un bloc. Les projets existants et les modèles gardent
// les leurs. Une liste personnalisée peut revenir aux cinq d'origine. Admins du hub.

type Row = { cle: number; emoji: string; name: string };

export function Categories() {
  const admin = useHubAdmin();
  const query = useCategorySettings(admin === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <SettingsFrame titre="Catégories de messages" screen="categories_messages" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <List d={d} announce={setAnnouncement} />
          {d.personnalisees && <Origin d={d} announce={setAnnouncement} />}
        </>
      )}
    </SettingsFrame>
  );
}

function List({ d, announce }: { d: CategorySettings; announce: (t: string) => void }) {
  const save = useSaveCategories();
  const next = useRef(0);
  const from = (cs: CategorySettings["categories"]) => cs.map((c) => ({ cle: next.current++, emoji: c.emoji ?? "", name: c.name }));
  const [rows, setRows] = useState<Row[]>(() => from(d.categories));
  const toFocus = useRef<string | null>(null);
  const { set: setError, message } = useRefusal("categories-erreur");
  // La liste relue (après un enregistrement ou un retour à l'origine) remplace la saisie.
  const signature = JSON.stringify(d.categories);
  const read = useRef(signature);
  useEffect(() => {
    if (read.current === signature) return;
    read.current = signature;
    setRows(from(d.categories));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [signature]);
  useEffect(() => {
    if (!toFocus.current) return;
    document.getElementById(toFocus.current)?.focus();
    toFocus.current = null;
  });

  const edit = (key: number, k: "emoji" | "name", v: string) => setRows((ls) => ls.map((l) => (l.cle === key ? { ...l, [k]: v } : l)));
  const add = () => {
    const l = { cle: next.current++, emoji: "", name: "" };
    setRows((ls) => [...ls, l]);
    toFocus.current = `categorie-${l.cle}-nom`;
  };
  const remove = (i: number) => {
    const remainder = rows.filter((_, j) => j !== i);
    setRows(remainder);
    const neighbourRecord = remainder[Math.min(i, remainder.length - 1)];
    toFocus.current = neighbourRecord ? `categorie-${neighbourRecord.cle}-nom` : "categories-ajouter";
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    const categories = rows.filter((l) => l.name.trim()).map((l) => ({ emoji: l.emoji.trim() || null, name: l.name.trim() }));
    if (categories.length === 0) {
      setError(
        d.personnalisees
          ? "Garde au moins une catégorie. Pour retrouver les cinq d'origine, utilise « Revenir aux catégories d'origine »."
          : "Garde au moins une catégorie.",
      );
      return;
    }
    setError(null);
    announce("");
    save.mutate(categories, {
      onSuccess: () => announce("Catégories enregistrées. Elles vaudront pour les prochains projets."),
      onError: (x) => setError(`Pas enregistré : ${reason(x, "réessaie.")}`),
    });
  };

  return (
    <section aria-labelledby="categories-titre" className={`${cardClass} flex flex-col gap-4 p-4 sm:p-5`}>
      <div className="flex flex-col gap-1">
        <h2 id="categories-titre" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          Catégories des prochains projets
        </h2>
        <p className="m-0 text-sm text-texte-discret">
          Chaque projet peut ensuite ajouter les siennes depuis son tableau de messages. Les projets existants et les modèles gardent leurs catégories : ce qui
          est écrit ici ne vaut que pour la suite.
        </p>
        {!d.personnalisees && <p className="m-0 text-sm font-bold text-encre-douce">Ce hub utilise les catégories d'origine.</p>}
      </div>
      <form onSubmit={send} noValidate aria-labelledby="categories-titre" className="flex flex-col gap-3">
        <div aria-hidden="true" className="flex gap-2 text-sm font-bold text-encre">
          <span className="w-16 flex-none text-center">Emoji</span>
          <span>Nom</span>
        </div>
        <ol className="m-0 flex list-none flex-col gap-2 p-0">
          {rows.map((l, i) => (
            <li key={l.cle} className="flex items-center gap-2">
              <label htmlFor={`categorie-${l.cle}-emoji`} className="sr-only">
                {`Emoji de la catégorie ${i + 1}`}
              </label>
              <input
                id={`categorie-${l.cle}-emoji`}
                value={l.emoji}
                onChange={(e) => edit(l.cle, "emoji", e.target.value)}
                className={`${fieldClass.replace("w-full ", "")} w-16 flex-none text-center`}
              />
              <label htmlFor={`categorie-${l.cle}-nom`} className="sr-only">
                {`Nom de la catégorie ${i + 1}`}
              </label>
              <input
                id={`categorie-${l.cle}-nom`}
                value={l.name}
                onChange={(e) => edit(l.cle, "name", e.target.value)}
                placeholder="Ajouter une catégorie…"
                className={`${fieldClass.replace("w-full ", "")} w-0 min-w-0 flex-1`}
              />
              <button
                type="button"
                onClick={() => remove(i)}
                aria-label={`Retirer la catégorie ${l.name.trim() || i + 1}`}
                className={`${buttonClass} flex-none px-3 text-encre-douce hover:bg-survol-liste`}
              >
                Retirer
              </button>
            </li>
          ))}
        </ol>
        <div>
          <button id="categories-ajouter" type="button" onClick={add} className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste`}>
            + Une autre catégorie
          </button>
        </div>
        {message}
        <div>
          <button type="submit" aria-disabled={save.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {save.isPending ? "Enregistrement…" : "Enregistrer les catégories"}
          </button>
        </div>
      </form>
    </section>
  );
}

function Origin({ d, announce }: { d: CategorySettings; announce: (t: string) => void }) {
  const back = useCategoriesOrigin();
  const [confirm, setConfirm] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const { set: setError, message } = useRefusal("categories-origine-erreur");
  useEffect(() => {
    if (confirm) question.current?.focus();
  }, [confirm]);

  const launch = () => {
    if (back.isPending) return;
    setError(null);
    announce("");
    // Une promesse : ce bloc disparaît avec la liste relue (plus de personnalisation).
    back.mutateAsync().then(
      () => {
        announce("Retour aux catégories d'origine.");
        document.getElementById("categories-titre")?.focus();
      },
      (x) => {
        setConfirm(false);
        setError(`Rien n'a changé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  return (
    <section aria-labelledby="categories-origine" className={`${cardClass} flex flex-col gap-3 p-4 sm:p-5`}>
      <h2 id="categories-origine" className="m-0 text-lg font-bold text-encre">
        Catégories d'origine
      </h2>
      <ul aria-label="Les cinq catégories d'origine" className="m-0 flex list-none flex-wrap gap-2 p-0">
        {d.origine.map((c) => (
          <li key={c.name} className="rounded-full bg-fond-vide px-3 py-1 text-sm text-encre">
            {c.emoji ? `${c.emoji} ` : ""}
            {c.name}
          </li>
        ))}
      </ul>
      {!confirm ? (
        <div>
          <button ref={trigger} type="button" onClick={() => setConfirm(true)} className={`${buttonClass} border border-encre/10 text-encre hover:bg-survol-liste`}>
            Revenir aux catégories d'origine
          </button>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Revenir aux cinq catégories d'origine ? La liste personnalisée sera oubliée ; les projets existants gardent leurs catégories.
          </p>
          <button type="button" onClick={launch} aria-disabled={back.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {back.isPending ? "Retour…" : "Revenir à l'origine"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              requestAnimationFrame(() => trigger.current?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}
      {message}
    </section>
  );
}
