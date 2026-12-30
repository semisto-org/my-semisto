import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useSavePoll, usePollForm, type Form, type Kind } from "../../api/polls";
import { Icon } from "../../ui/Icon";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { MultipleSearchField } from "../academy/newSession/SearchField";
import { Ariane, arianeLink as arianeLinkClass, toApp } from "./Polls";

// Outils d'équipe › Sondages › Nouveau sondage / Modifier, d'après les
// formulaires v1 `/team-tools/polls/new` et `/edit` : on choisit d'abord la
// sorte (dates façon Doodle ou réponses libres), puis le titre, la
// présentation, les dates (une ligne par date, heures facultatives ; « Ajouter
// une date » reprend le lendemain de la dernière et ses heures) ou les
// questions, la date limite et les membres invités. La sorte ne change plus
// ensuite. Rien ne part avant « Créer le sondage » / « Enregistrer ».

const fieldClass = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[16px] text-encre ${focus}`;
const labelClass = "font-bold text-encre";
const helpClass = "m-0 text-sm text-encre-douce";

export function NewPoll() {
  const [params] = useSearchParams();
  const kind = params.get("kind");
  const query = usePollForm({ sorte: kind });
  return <Page titre="Nouveau sondage" query={query} />;
}

export function EditPoll() {
  const { id } = useParams();
  const query = usePollForm({ id });
  return <Page titre={query.data ? `Modifier « ${query.data.titre} »` : "Modifier le sondage"} query={query} />;
}

function Page({ titre: title, query }: { titre: string; query: ReturnType<typeof usePollForm> }) {
  const d = query.data;
  const h1 = useRef<HTMLHeadingElement>(null);
  const error = query.error instanceof ApiError ? query.error : null;
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane outils={d?.liens.outils ?? "/app/tools"}>
        <li>
          <Link to="/tools/polls" className={arianeLinkClass}>
            Sondages
          </Link>
        </li>
        <li aria-hidden="true">›</li>
        <li className="min-w-0 [overflow-wrap:anywhere]">
          <span aria-current="page">{title}</span>
        </li>
      </Ariane>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
        {title}
      </h1>

      {error?.status === 404 ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <p className="m-0 text-encre-douce">Ce sondage est introuvable. Il a peut-être été supprimé, ou il appartient à un autre hub.</p>
        </div>
      ) : error?.status === 403 ? (
        <div role="alert" className={`${cardClass} p-6`} data-testid="formulaire-refuse">
          <p className="m-0 text-encre-douce">Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier.</p>
        </div>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : query.isError || !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void query.refetch().then(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d.sorte === null ? (
        <KindChoice d={d} />
      ) : (
        <PollForm key={`${d.id ?? "nouveau"}-${d.sorte}`} d={d} sorte={d.sorte} h1={h1} />
      )}
    </div>
  );
}

// v1 : sans sorte choisie, la page propose les deux.
function KindChoice({ d }: { d: Form }) {
  return (
    <section aria-labelledby="choix-sorte" className="flex flex-col gap-4">
      <h2 id="choix-sorte" className="m-0 text-lg font-bold text-encre">
        Que veux-tu demander ?
      </h2>
      <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2" data-testid="choix-sorte">
        {d.sortes.map((s) => (
          <li key={s.cle} className={`${cardClass} relative flex flex-col gap-2 p-5 hover:bg-survol-liste`}>
            <span aria-hidden="true" className="flex size-11 items-center justify-center rounded-xl bg-tuile-lavande text-prune">
              <Icon name={s.cle === "dates" ? "agenda" : "messaging"} size={22} />
            </span>
            <Link
              to={`?kind=${s.cle}`}
              className="text-lg font-bold text-encre no-underline after:absolute after:inset-0 after:rounded-[22px] after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
              data-testid={`sorte-${s.cle}`}
            >
              {s.libelle}
            </Link>
            <p className={helpClass}>{s.aide}</p>
          </li>
        ))}
      </ul>
    </section>
  );
}

const EMPTY_TITLE = "Donne un titre au sondage.";

type LineRow = { cle: number; id: number | null; date: string; debut: string; fin: string; libelle: string };

const nextDay = (iso: string) => {
  const day = new Date(`${iso}T12:00:00Z`);
  day.setUTCDate(day.getUTCDate() + 1);
  return day.toISOString().slice(0, 10);
};

function PollForm({ d, sorte: kind, h1 }: { d: Form; sorte: Kind; h1: RefObject<HTMLHeadingElement | null> }) {
  const navigate = useNavigate();
  const save = useSavePoll(d.id);
  const dates = kind === "dates";
  const t = d.textes!;
  const counter = useRef(0);
  const fresh = (l?: Partial<LineRow>): LineRow => ({ cle: ++counter.current, id: null, date: "", debut: "", fin: "", libelle: "", ...l });
  const [title, setTitle] = useState(d.titre);
  const [description, setDescription] = useState(d.description);
  const [rows, setRows] = useState<LineRow[]>(() =>
    d.lignes.map((l) => fresh({ id: l.id, date: l.date ?? "", debut: l.debut, fin: l.fin, libelle: l.libelle })),
  );
  const [limitedDate, setLimitedDate] = useState(d.date_limite ?? "");
  const [guests, setGuests] = useState<number[]>(d.invites);
  const [errors, setErrors] = useState<string[]>([]);
  const alert = useRef<HTMLDivElement>(null);
  const first = useRef(new Map<number, HTMLInputElement>());
  const addRef = useRef<HTMLButtonElement>(null);
  const [emptyTitle, setEmptyTitle] = useState(false);

  // Le lien qui menait ici (la sorte choisie, « Modifier ») a disparu : le
  // titre de la page reprend le focus (jamais BODY), sans ouvrir de clavier
  // sur téléphone.
  useEffect(() => {
    h1.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Chaque refus (même texte qu'avant) redonne le focus au résumé.
  useEffect(() => {
    if (errors.length > 0) alert.current?.focus();
  }, [errors]);

  const update = (key: number, field: keyof LineRow, value: string) => setRows((ls) => ls.map((l) => (l.cle === key ? { ...l, [field]: value } : l)));
  const add = () => {
    const last = rows[rows.length - 1];
    // v1 : une date nouvelle reprend le lendemain de la dernière, et ses heures.
    const r = dates && last?.date ? fresh({ date: nextDay(last.date), debut: last.debut, fin: last.fin }) : fresh();
    setRows((ls) => [...ls, r]);
    requestAnimationFrame(() => first.current.get(r.cle)?.focus());
  };
  const remove = (i: number) => {
    const next = rows[i + 1] ?? rows[i - 1];
    setRows((ls) => ls.filter((_, k) => k !== i));
    requestAnimationFrame(() => (next ? first.current.get(next.cle) : addRef.current)?.focus());
  };

  const show = (messages: string[]) => setErrors([...messages]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    if (!title.trim()) {
      setEmptyTitle(true);
      return show([EMPTY_TITLE]);
    }
    setEmptyTitle(false);
    setErrors([]);
    save.mutate(
      {
        ...(d.id ? {} : { kind: kind }),
        title: title.trim(),
        description,
        closes_on: limitedDate,
        items: rows.map((l) =>
          dates
            ? { ...(l.id ? { id: l.id } : {}), date: l.date, start_time: l.debut, end_time: l.fin }
            : { ...(l.id ? { id: l.id } : {}), label: l.libelle },
        ),
        member_ids: guests,
      },
      {
        onSuccess: (r) => void navigate(`/tools/polls/${r.sondage.id}`, { state: { message: r.message } }),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          if (err instanceof ApiError && err.status === 403) return show(["Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier."]);
          show(messages?.length ? messages : ["Ça n'a pas abouti. Réessaie."]);
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={send} className={`${cardClass} flex max-w-3xl flex-col gap-6 p-5 sm:p-6`} data-testid="formulaire-sondage">
      <p className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">{d.sorte_libelle}</p>
      {d.avertissement && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="avertissement">
          {d.avertissement}
        </p>
      )}
      {errors.length > 0 && (
        <div ref={alert} tabIndex={-1} role="alert" className="rounded-2xl bg-tuile-rose p-4 text-ton-erreur focus:outline-2 focus:outline-alerte" data-testid="erreurs">
          <p className="m-0 font-bold">Le sondage n'est pas enregistré :</p>
          <ul className="m-0 mt-1 pl-5">
            {errors.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-col gap-1">
        <label htmlFor="sondage-titre" className={labelClass}>
          Titre
        </label>
        <input
          id="sondage-titre"
          value={title}
          onChange={(e) => {
            setTitle(e.target.value);
            if (emptyTitle && e.target.value.trim()) setEmptyTitle(false);
          }}
          maxLength={200}
          required
          aria-required="true"
          aria-invalid={emptyTitle || undefined}
          aria-describedby={emptyTitle ? "sondage-titre-erreur" : undefined}
          placeholder={t.titre_exemple}
          className={fieldClass}
          data-testid="champ-titre"
        />
        {emptyTitle && (
          <p id="sondage-titre-erreur" className="m-0 text-sm font-semibold text-alerte" data-testid="titre-erreur">
            {EMPTY_TITLE}
          </p>
        )}
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor="sondage-description" className={labelClass}>
          Présentation
        </label>
        <textarea
          id="sondage-description"
          value={description}
          onChange={(e) => setDescription(e.target.value)}
          rows={3}
          aria-describedby="sondage-description-aide"
          className={`${fieldClass} py-2`}
        />
        <p id="sondage-description-aide" className={helpClass}>
          Facultatif : ce que les gens doivent savoir avant de répondre.
        </p>
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 p-0" aria-describedby="sondage-lignes-aide">
        <legend className={`${labelClass} p-0`}>{t.lignes}</legend>
        <p id="sondage-lignes-aide" className={helpClass}>
          {t.lignes_aide}
        </p>
        <ol className="m-0 flex list-none flex-col gap-3 p-0" data-testid="lignes">
          {rows.map((l, i) => (
            <li key={l.cle} className="rounded-xl bg-fond-vide p-3" data-testid="ligne">
              <fieldset className="m-0 grid min-w-0 grid-cols-2 items-end gap-2 border-0 p-0 sm:grid-cols-[minmax(0,1fr)_8rem_8rem_auto]">
                <legend className="sr-only">{dates ? `Date ${i + 1}` : `Question ${i + 1}`}</legend>
                {dates ? (
                  <>
                    <label className="col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-1">
                      <span className="text-sm text-encre-douce">Date</span>
                      <input
                        ref={(el) => {
                          if (el) first.current.set(l.cle, el);
                          else first.current.delete(l.cle);
                        }}
                        type="date"
                        value={l.date}
                        onChange={(e) => update(l.cle, "date", e.target.value)}
                        className={fieldClass}
                        data-testid="ligne-date"
                      />
                    </label>
                    <label className="flex min-w-0 flex-col gap-1">
                      <span className="text-sm text-encre-douce">De</span>
                      <input type="time" value={l.debut} onChange={(e) => update(l.cle, "debut", e.target.value)} className={fieldClass} data-testid="ligne-debut" />
                    </label>
                    <label className="flex min-w-0 flex-col gap-1">
                      <span className="text-sm text-encre-douce">À</span>
                      <input type="time" value={l.fin} onChange={(e) => update(l.cle, "fin", e.target.value)} className={fieldClass} data-testid="ligne-fin" />
                    </label>
                  </>
                ) : (
                  <label className="col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-3">
                    <span className="text-sm text-encre-douce">Question</span>
                    <input
                      ref={(el) => {
                        if (el) first.current.set(l.cle, el);
                        else first.current.delete(l.cle);
                      }}
                      value={l.libelle}
                      onChange={(e) => update(l.cle, "libelle", e.target.value)}
                      maxLength={500}
                      placeholder="Ex. : Quel thème aimerais-tu approfondir ?"
                      className={fieldClass}
                      data-testid="ligne-libelle"
                    />
                  </label>
                )}
                <button
                  type="button"
                  onClick={() => remove(i)}
                  className={`col-span-2 inline-flex min-h-11 items-center justify-center rounded-full px-3 text-sm font-bold text-encre-douce hover:bg-survol-liste sm:col-span-1 ${focus}`}
                  aria-label={dates ? `Retirer la date ${i + 1}` : `Retirer la question ${i + 1}`}
                  data-testid="ligne-retirer"
                >
                  Retirer
                </button>
              </fieldset>
            </li>
          ))}
        </ol>
        <button
          ref={addRef}
          type="button"
          onClick={add}
          className={`inline-flex min-h-11 items-center self-start rounded-full border border-dashed border-encre/30 px-4 font-bold text-encre hover:bg-survol-liste ${focus}`}
          data-testid="ligne-ajouter"
        >
          + {t.ajouter}
        </button>
      </fieldset>

      <div className="flex flex-col gap-1 sm:max-w-56">
        <label htmlFor="sondage-date-limite" className={labelClass}>
          Date limite
        </label>
        <input
          id="sondage-date-limite"
          type="date"
          value={limitedDate}
          onChange={(e) => setLimitedDate(e.target.value)}
          aria-describedby="sondage-date-limite-aide"
          className={fieldClass}
        />
        <p id="sondage-date-limite-aide" className={helpClass}>
          Facultatif : le sondage se clôture le lendemain.
        </p>
      </div>

      <MultipleSearchField
        libelle="Membres invités"
        options={d.candidats}
        valeurs={guests}
        onChange={setGuests}
        aide="Facultatif : ils verront un rappel sur leur accueil My Semisto tant qu'ils n'ont pas répondu. Le lien reste ouvert à tout le monde."
        testid="invites"
        placeholder="Chercher un membre…"
      />

      <div className="flex flex-wrap items-center gap-3">
        <button
          type="submit"
          aria-disabled={save.isPending}
          className={`${buttonClass} bg-encre text-white aria-disabled:cursor-progress aria-disabled:opacity-70`}
          data-testid="enregistrer"
        >
          {save.isPending ? "Enregistrement…" : d.id ? "Enregistrer" : "Créer le sondage"}
        </button>
        <Link to={toApp(d.liens.retour)} className={`${buttonClass} border border-encre/20 text-encre`}>
          Annuler
        </Link>
      </div>
    </form>
  );
}
