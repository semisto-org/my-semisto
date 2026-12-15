import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useCharterGesture, useSemosCharter, type CharterArticle, type SemosCharter as Charter } from "../../api/mySemosCharter";
import { montant } from "../../lib/semos";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// La charte des Semos v2, d'après l'écran My Semisto : la page « Relire la
// charte » (app/views/my_semisto/semos/charter.html.erb) et les deux formulaires
// de « Mes Semos » qui l'acceptent (`_accept_form`) : activer son portefeuille,
// c'est accepter la charte ; une nouvelle version demande un nouvel accord. La
// case « J'ai lu la charte » est obligatoire ; la version lue part avec le
// geste. Après le geste, retour à « Mes Semos » avec le message de la v1.

const INSECABLE = " ";
const bouton =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const lien = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const titreSection = "m-0 text-xl font-black text-encre";

export function SemosCharter() {
  const requete = useSemosCharter();
  const titre = useRef<HTMLHeadingElement>(null);
  const c = requete.data;
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  const echec = echecInitial(requete);
  // Le focus va au titre une fois la charte (ou son échec) arrivée ; pendant
  // « Réessayer », l'échec reste monté (`ui/Echec`) et le focus avec lui.
  useFocusALArrivee(c ? "charte" : echec ? "echec" : null, titre);
  const activer = c?.gesture === "activate";

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Mes Semos", to: "/semos" },
          { libelle: activer ? "Activer mon portefeuille" : (c?.title ?? "La charte des Semos") },
        ]}
      />
      <header className="flex flex-col gap-1">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          {activer ? "Activer mon portefeuille" : (c?.title ?? "La charte des Semos")}
        </h1>
        {c && <p className="m-0 text-encre-douce">{activer ? "Les Semos reconnaissent le temps donné à Semisto" : `Version ${c.version}`}</p>}
      </header>

      {c ? (
        <Contenu c={c} />
      ) : !echec ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la charte…
        </p>
      ) : code === "asbl_members_only" ? (
        <p className={`${carte} m-0 text-encre-douce`}>Cet espace est réservé aux membres de l'association.</p>
      ) : code === "not_open" ? (
        <p className={`${carte} m-0 text-encre-douce`} data-testid="semos-charter-not-open">
          Les Semos ne sont pas encore ouverts. Tu pourras activer ton portefeuille ici dès leur lancement.
        </p>
      ) : (
        <Echec quoi="la charte" requete={requete} testId="semos-charter-echec" />
      )}
    </div>
  );
}

function Contenu({ c }: { c: Charter }) {
  return (
    <>
      {c.gesture === "accept" && (
        <section aria-labelledby="t-nouvelle" className={`${carte} flex flex-col gap-2 border-point-miel`} data-testid="semos-new-charter">
          <h2 id="t-nouvelle" className={titreSection}>
            Une nouvelle version de la charte (version {c.version})
          </h2>
          <p className="m-0 text-encre-douce">La charte a changé. Prends le temps de la relire, puis donne ton accord pour continuer à utiliser tes Semos.</p>
        </section>
      )}
      {c.gesture === "activate" && (
        <p className="m-0 leading-relaxed text-encre-douce">
          {`Pour ouvrir ton portefeuille, lis la charte ci-dessous. L'activer, c'est l'accepter${INSECABLE}: elle dit ce que sont les Semos, comment on en gagne, comment on les dépense et ce qu'ils ne sont jamais.`}
        </p>
      )}

      <section aria-labelledby="t-charte" className={`${carte} flex flex-col gap-4`}>
        <h2 id="t-charte" className={titreSection}>
          {c.gesture === "activate" ? c.title : "Les articles"}
        </h2>
        <Articles articles={c.articles} />
        {c.accepted && (
          <p className="m-0 text-sm text-texte-discret" data-testid="semos-acceptance">
            {c.accepted.text}
          </p>
        )}
        {c.gesture && <Accord c={c} gesture={c.gesture} />}
      </section>

      <p className="m-0 text-sm">
        <Link to="/semos/guide" className={lien}>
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

function Accord({ c, gesture }: { c: Charter; gesture: "activate" | "accept" }) {
  const geste = useCharterGesture();
  const navigate = useNavigate();
  const [lu, setLu] = useState(false);
  const [erreur, setErreur] = useState<{ texte: string; champ: boolean; n: number } | null>(null);
  const caseRef = useRef<HTMLInputElement>(null);
  const alerteRef = useRef<HTMLParagraphElement>(null);
  const n = erreur?.n ?? 0;
  useEffect(() => {
    if (!erreur) return;
    (erreur.champ ? caseRef : alerteRef).current?.focus();
  }, [n]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuser = (texte: string, champ = false) => setErreur((e) => ({ texte, champ, n: (e?.n ?? 0) + 1 }));

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (geste.isPending) return;
    if (!lu) return refuser("Coche la case « J'ai lu la charte » avant de continuer.", true);
    setErreur(null);
    geste.mutate(
      { gesture, version: c.version },
      {
        onSuccess: (r) => void navigate("/semos", { state: { message: r.message } }),
        onError: (x) => {
          if (x instanceof ApiError && x.code === "screen_only") return refuser("Ce geste se fait depuis l'écran de My Semisto.");
          const message = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
          refuser(message ?? "Ton accord n'a pas pu être enregistré. Réessaie dans un instant.");
        },
      },
    );
  };

  const libelle = gesture === "activate" ? "Activer mon portefeuille" : "J'accepte la nouvelle version";
  return (
    <form noValidate onSubmit={envoyer} className="flex flex-col gap-4 border-t border-encre/10 pt-4" data-testid="semos-accept-form">
      {gesture === "activate" && c.initial_credit_cents !== null && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-encre">À l'activation, tu reçois {montant(c.initial_credit_cents)} Semos pour commencer.</p>
      )}
      <div>
        <label className="flex min-h-11 items-start gap-3 text-sm text-encre">
          <input
            ref={caseRef}
            type="checkbox"
            checked={lu}
            onChange={(e) => {
              setLu(e.target.checked);
              if (erreur?.champ) setErreur(null);
            }}
            aria-invalid={erreur?.champ || undefined}
            aria-describedby={erreur?.champ ? "semos-accept-error" : undefined}
            className="mt-0.5 h-5 w-5 flex-none accent-prune"
            data-testid="semos-accept-checkbox"
          />
          <span>J'ai lu la charte des Semos (version {c.version}) et je l'accepte.</span>
        </label>
        {erreur?.champ && (
          <p key={erreur.n} id="semos-accept-error" role="alert" className="m-0 mt-1 text-sm font-semibold text-alerte">
            {erreur.texte}
          </p>
        )}
      </div>
      {erreur && !erreur.champ && (
        <p key={erreur.n} ref={alerteRef} tabIndex={-1} role="alert" className="m-0 font-semibold text-alerte focus:outline-none">
          {erreur.texte}
        </p>
      )}
      <p role="status" className="sr-only">
        {geste.isPending ? "Enregistrement en cours…" : ""}
      </p>
      <p className="m-0">
        <button type="submit" aria-disabled={geste.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {geste.isPending ? "Enregistrement…" : libelle}
        </button>
      </p>
    </form>
  );
}
