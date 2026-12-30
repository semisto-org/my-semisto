import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useCharterGesture, useSemosCharter, type CharterArticle, type SemosCharter as Charter } from "../../api/mySemosCharter";
import { amount } from "../../lib/semos";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// La charte des Semos v2, d'après l'écran My Semisto : la page « Relire la
// charte » (app/views/my_semisto/semos/charter.html.erb) et les deux formulaires
// de « Mes Semos » qui l'acceptent (`_accept_form`) : activer son portefeuille,
// c'est accepter la charte ; une nouvelle version demande un nouvel accord. La
// case « J'ai lu la charte » est obligatoire ; la version lue part avec le
// geste. Après le geste, retour à « Mes Semos » avec le message de la v1.

const NON_BREAKING = " ";
const buttonClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const linkClass = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const sectionTitleClass = "m-0 text-xl font-black text-encre";

export function SemosCharter() {
  const query = useSemosCharter();
  const title = useRef<HTMLHeadingElement>(null);
  const c = query.data;
  const code = query.error instanceof ApiError ? query.error.code : null;
  const failure = initialFailure(query);
  // Le focus va au titre une fois la charte (ou son échec) arrivée ; pendant
  // « Réessayer », l'échec reste monté (`ui/Echec`) et le focus avec lui.
  useFocusToArrival(c ? "charte" : failure ? "echec" : null, title);
  const enable = c?.gesture === "activate";

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Mes Semos", to: "/semos" },
          { libelle: enable ? "Activer mon portefeuille" : (c?.title ?? "La charte des Semos") },
        ]}
      />
      <header className="flex flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          {enable ? "Activer mon portefeuille" : (c?.title ?? "La charte des Semos")}
        </h1>
        {c && <p className="m-0 text-encre-douce">{enable ? "Les Semos reconnaissent le temps donné à Semisto" : `Version ${c.version}`}</p>}
      </header>

      {c ? (
        <Content c={c} />
      ) : !failure ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la charte…
        </p>
      ) : code === "asbl_members_only" ? (
        <p className={`${cardClass} m-0 text-encre-douce`}>Cet espace est réservé aux membres de l'association.</p>
      ) : code === "not_open" ? (
        <p className={`${cardClass} m-0 text-encre-douce`} data-testid="semos-charter-not-open">
          Les Semos ne sont pas encore ouverts. Tu pourras activer ton portefeuille ici dès leur lancement.
        </p>
      ) : (
        <Failure quoi="la charte" query={query} testId="semos-charter-echec" />
      )}
    </div>
  );
}

function Content({ c }: { c: Charter }) {
  return (
    <>
      {c.gesture === "accept" && (
        <section aria-labelledby="t-nouvelle" className={`${cardClass} flex flex-col gap-2 border-point-miel`} data-testid="semos-new-charter">
          <h2 id="t-nouvelle" className={sectionTitleClass}>
            Une nouvelle version de la charte (version {c.version})
          </h2>
          <p className="m-0 text-encre-douce">La charte a changé. Prends le temps de la relire, puis donne ton accord pour continuer à utiliser tes Semos.</p>
        </section>
      )}
      {c.gesture === "activate" && (
        <p className="m-0 leading-relaxed text-encre-douce">
          {`Pour ouvrir ton portefeuille, lis la charte ci-dessous. L'activer, c'est l'accepter${NON_BREAKING}: elle dit ce que sont les Semos, comment on en gagne, comment on les dépense et ce qu'ils ne sont jamais.`}
        </p>
      )}

      <section aria-labelledby="t-charte" className={`${cardClass} flex flex-col gap-4`}>
        <h2 id="t-charte" className={sectionTitleClass}>
          {c.gesture === "activate" ? c.title : "Les articles"}
        </h2>
        <Articles articles={c.articles} />
        {c.accepted && (
          <p className="m-0 text-sm text-texte-discret" data-testid="semos-acceptance">
            {c.accepted.text}
          </p>
        )}
        {c.gesture && <Agreement c={c} gesture={c.gesture} />}
      </section>

      <p className="m-0 text-sm">
        <Link to="/semos/guide" className={linkClass}>
          Lire le guide des Semos
        </Link>
      </p>
    </>
  );
}

// La charte, article par article : le texte même que garde l'accord.
export function Articles({ articles }: { articles: CharterArticle[] }) {
  return (
    <ol className="m-0 flex list-none flex-col gap-4 p-0" data-testid="semos-charter">
      {articles.map((a) => (
        <li key={a.number} className="flex gap-3">
          <span aria-hidden="true" className="mt-0.5 flex h-6 w-6 flex-none items-center justify-center rounded-full bg-tuile-lavande text-xs font-bold text-prune">
            {a.number}
          </span>
          <div className="min-w-0">
            <h3 className="m-0 text-[15px] font-bold text-encre">
              <span className="sr-only">Article {a.number}. </span>
              {a.title}
            </h3>
            <p className="m-0 mt-0.5 text-sm leading-relaxed text-encre-douce">{a.body}</p>
          </div>
        </li>
      ))}
    </ol>
  );
}

function Agreement({ c, gesture }: { c: Charter; gesture: "activate" | "accept" }) {
  const action = useCharterGesture();
  const navigate = useNavigate();
  const [read, setRead] = useState(false);
  const [error, setError] = useState<{ texte: string; champ: boolean; n: number } | null>(null);
  const checkboxRef = useRef<HTMLInputElement>(null);
  const alertRef = useRef<HTMLParagraphElement>(null);
  const n = error?.n ?? 0;
  useEffect(() => {
    if (!error) return;
    (error.champ ? checkboxRef : alertRef).current?.focus();
  }, [n]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuse = (text: string, field = false) => setError((e) => ({ texte: text, champ: field, n: (e?.n ?? 0) + 1 }));

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (action.isPending) return;
    if (!read) return refuse("Coche la case « J'ai lu la charte » avant de continuer.", true);
    setError(null);
    action.mutate(
      { gesture, version: c.version },
      {
        onSuccess: (r) => void navigate("/semos", { state: { message: r.message } }),
        onError: (x) => {
          if (x instanceof ApiError && x.code === "screen_only") return refuse("Ce geste se fait depuis l'écran de My Semisto.");
          const message = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
          refuse(message ?? "Ton accord n'a pas pu être enregistré. Réessaie dans un instant.");
        },
      },
    );
  };

  const label = gesture === "activate" ? "Activer mon portefeuille" : "J'accepte la nouvelle version";
  return (
    <form noValidate onSubmit={send} className="flex flex-col gap-4 border-t border-encre/10 pt-4" data-testid="semos-accept-form">
      {gesture === "activate" && c.initial_credit_cents !== null && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-encre">À l'activation, tu reçois {amount(c.initial_credit_cents)} Semos pour commencer.</p>
      )}
      <div>
        <label className="flex min-h-11 items-start gap-3 text-sm text-encre">
          <input
            ref={checkboxRef}
            type="checkbox"
            checked={read}
            onChange={(e) => {
              setRead(e.target.checked);
              if (error?.champ) setError(null);
            }}
            aria-invalid={error?.champ || undefined}
            aria-describedby={error?.champ ? "semos-accept-error" : undefined}
            className="mt-0.5 h-5 w-5 flex-none accent-prune"
            data-testid="semos-accept-checkbox"
          />
          <span>J'ai lu la charte des Semos (version {c.version}) et je l'accepte.</span>
        </label>
        {error?.champ && (
          <p key={error.n} id="semos-accept-error" role="alert" className="m-0 mt-1 text-sm font-semibold text-alerte">
            {error.texte}
          </p>
        )}
      </div>
      {error && !error.champ && (
        <p key={error.n} ref={alertRef} tabIndex={-1} role="alert" className="m-0 font-semibold text-alerte focus:outline-none">
          {error.texte}
        </p>
      )}
      <p role="status" className="sr-only">
        {action.isPending ? "Enregistrement en cours…" : ""}
      </p>
      <p className="m-0">
        <button type="submit" aria-disabled={action.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {action.isPending ? "Enregistrement…" : label}
        </button>
      </p>
    </form>
  );
}
