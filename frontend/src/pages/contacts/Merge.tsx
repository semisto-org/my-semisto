import { useEffect, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useComparison, useMerge, type Comparison, type MergeRecord, type MergeResult } from "../../api/contactsMerge";
import { useMe } from "../../api/me";
import { button as buttonClass, card as cardClass, focus, AppLink, plural, EmptyState } from "../academy/directory/Layout";
import { Search, useFilters } from "../academy/directory/Filters";
import { Confirmation, Header, SummaryRecord, errorMessage, Refusal } from "./MergeUi";

// v2 (C3) : FUSIONNER DEUX FICHES, d'après l'écran v1 `/contacto/merges/new`.
// D'abord la fiche à fusionner (recherche) ; puis la fiche à garder, les
// doublons repérés d'abord, les autres fiches du même type ensuite (recherche).
// Chaque fiche montre ses coordonnées, sa date et ce qu'elle porte. La fusion
// est définitive : elle se confirme dans la page.

export function Merge() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const { params, set } = useFilters();
  const contactId = params.get("contact_id");
  const q = params.get("q") ?? "";
  const [done, setDone] = useState<MergeResult | null>(null);
  const query = useComparison(contactId, q, lens === true && done === null);
  const title = useRef<HTMLHeadingElement>(null);
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const notFound = query.error instanceof ApiError && query.error.status === 404;
  const d = query.data;
  const navigate = useNavigate();
  // Changer d'étape (choisir la fiche en double, ou en changer) ne doit pas
  // laisser le focus sur BODY : une fois les nouvelles données arrivées, il va
  // au titre de l'étape, ce qui l'annonce.
  const previous = useRef(contactId);
  const ready = (d && !query.isPlaceholderData) || notFound;
  useEffect(() => {
    if (previous.current === contactId || !ready) return;
    previous.current = contactId;
    const target = notFound ? "fusion-introuvable" : d?.perdant ? "perdant-titre" : null;
    (target ? document.getElementById(target) : title.current)?.focus();
  }, [contactId, ready, notFound, d]);

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Header
        titre="Fusionner des contacts"
        titleRef={title}
        subtitle={
          contactId
            ? "Choisis la fiche à garder : celle-ci y sera fusionnée, puis supprimée."
            : "Choisis d'abord la fiche en double, celle qui disparaîtra."
        }
      />

      {refuse ? (
        <Refusal />
      ) : done ? (
        <Done
          r={done}
          onOther={() => {
            setDone(null);
            navigate("/contacts/merge");
            window.setTimeout(() => title.current?.focus(), 0);
          }}
        />
      ) : notFound ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 id="fusion-introuvable" tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
            Fiche introuvable
          </h2>
          <p className="mb-3 mt-2 text-encre-douce">Cette fiche n'existe pas, ou plus, dans ce hub.</p>
          <Link to="/contacts/merge" className={`${buttonClass} border border-encre/20 text-encre`}>
            Choisir une autre fiche
          </Link>
        </div>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des fiches…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les fiches.</p>
          <button type="button" onClick={() => void query.refetch().then(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          {d.groupes_doublons > 0 && !d.perdant && (
            <Link
              to="/contacts/duplicates"
              className={`flex min-h-11 items-center gap-3 rounded-2xl border border-prune/20 px-4 py-3 text-sm font-semibold text-encre no-underline hover:border-prune/40 ${focus}`}
              data-testid="fusion-vers-doublons"
            >
              {d.groupes_doublons === 1
                ? "1 groupe de doublons repéré : le fusionner en un geste, avec toutes les infos côte à côte"
                : `${d.groupes_doublons} groupes de doublons repérés : les fusionner groupe par groupe, avec toutes les infos côte à côte`}
            </Link>
          )}
          {d.perdant ? (
            <Compare d={d} onDone={setDone} set={set} chargement={query.isPlaceholderData} />
          ) : (
            <Choose d={d} set={set} params={params} chargement={query.isPlaceholderData} />
          )}
        </>
      ) : null}
    </div>
  );
}

function Done({ r, onOther }: { r: MergeResult; onOther: () => void }) {
  const message = useRef<HTMLParagraphElement>(null);
  useEffect(() => message.current?.focus(), []);
  return (
    <div className={`${cardClass} flex flex-col gap-3 p-6`}>
      <p ref={message} tabIndex={-1} role="status" className="m-0 font-semibold text-ton-succes [overflow-wrap:anywhere] focus:outline-none" data-testid="fusion-faite">
        {r.message}
      </p>
      <SummaryRecord fiche={r.gardee} />
      <div className="flex flex-wrap gap-2">
        <AppLink url={r.gardee.url} className={`${buttonClass} bg-encre text-white`}>
          Ouvrir la fiche gardée
        </AppLink>
        <button type="button" onClick={onOther} className={`${buttonClass} border border-encre/20 text-encre`} data-testid="fusion-autre">
          Fusionner d'autres fiches
        </button>
      </div>
    </div>
  );
}

// Premier temps : la fiche en double. Un lien par fiche, la recherche affine.
function Choose({ d, set, params, chargement: loading }: { d: Comparison; set: (c: string, v: string) => void; params: URLSearchParams; chargement: boolean }) {
  const to = (id: number) => {
    const p = new URLSearchParams(params);
    p.delete("q");
    p.set("contact_id", String(id));
    return `?${p.toString()}`;
  };
  return (
    <>
      <div className="flex flex-col gap-2">
        <Search onSearch={(v) => set("q", v)} testId="fusion-recherche" />
        <p role="status" aria-busy={loading} className="m-0 text-sm text-texte-discret" data-testid="fusion-compte">
          {d.total > d.candidats.length
            ? `Les ${d.candidats.length} premières fiches sur ${d.total} : affine la recherche.`
            : plural(d.total, "fiche", "fiches", "Aucune fiche")}
        </p>
      </div>
      {d.candidats.length === 0 ? (
        <EmptyState titre="Aucun contact" texte={d.q ? `Aucune fiche ne correspond à « ${d.q} ».` : "Aucune fiche à fusionner dans ce hub."} />
      ) : (
        <ul className="m-0 grid list-none gap-3 p-0 [grid-template-columns:repeat(auto-fill,minmax(min(100%,320px),1fr))]" aria-label="Fiche en double">
          {d.candidats.map((f) => (
            <li key={f.id}>
              <Link
                to={to(f.id)}
                className={`${cardClass} flex min-h-11 items-center gap-3 px-4 py-3 text-encre no-underline hover:shadow-md ${focus}`}
                data-testid="fusion-candidat"
              >
                <SummaryRecord fiche={f} lien={false} />
                <span className="sr-only">: la fusionner dans une autre fiche</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

// Second temps : la fiche à garder, puis la confirmation.
function Compare({ d, onDone, set, chargement: loading }: { d: Comparison; onDone: (r: MergeResult) => void; set: (c: string, v: string) => void; chargement: boolean }) {
  const loser = d.perdant!;
  const [winner, setWinner] = useState<number | null>(d.suggestions[0]?.id ?? null);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const merge = useMerge();
  const trigger = useRef<HTMLButtonElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const [known, setKnown] = useState<Record<number, MergeRecord>>({});
  useEffect(() => {
    setKnown((before) => {
      const s = { ...before };
      [...d.suggestions, ...d.candidats].forEach((f) => (s[f.id] = f));
      return s;
    });
  }, [d]);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);
  const chosen = winner ? known[winner] : undefined;
  const refuse = (text: string) => setError((before) => ({ texte: text, n: (before?.n ?? 0) + 1 }));
  const t = loser.transfert;

  const validate = () => {
    if (!winner) return;
    merge.mutate(
      { garder_id: winner, absorber_ids: [loser.id] },
      {
        onSuccess: onDone,
        onError: (e) => {
          setConfirm(false);
          const ae = e instanceof ApiError ? e : null;
          refuse(errorMessage(ae?.code ?? null, (ae?.details as { error?: { message?: string } } | undefined)?.error?.message));
        },
      },
    );
  };

  const option = (f: MergeRecord) => (
    <li key={f.id}>
      <label className={`flex min-h-11 cursor-pointer items-start gap-3 rounded-2xl border px-4 py-3 ${winner === f.id ? "border-prune bg-tuile-lavande" : "border-encre/14 bg-white"}`}>
        <input
          type="radio"
          name="gagnant"
          checked={winner === f.id}
          onChange={() => {
            setWinner(f.id);
            setConfirm(false);
            setError(null);
          }}
          className={`mt-3 h-5 w-5 flex-none accent-prune ${focus}`}
          data-testid="fusion-gagnant"
        />
        <SummaryRecord fiche={f} lien={false} />
      </label>
    </li>
  );

  return (
    <>
      <section aria-labelledby="perdant-titre" className="rounded-[22px] border-2 border-alerte/30 bg-tuile-rose p-4 sm:p-5" data-testid="fusion-perdant">
        <h2 id="perdant-titre" tabIndex={-1} className="m-0 text-xs font-bold uppercase tracking-wider text-alerte focus:outline-none">
          Fiche fusionnée puis supprimée : <span className="normal-case [overflow-wrap:anywhere]">{loser.nom}</span>
        </h2>
        <div className="mt-2 flex">
          <SummaryRecord fiche={loser} />
        </div>
        <ul className="m-0 mt-2 list-none p-0 text-sm text-encre">
          <li>{plural(t.inscriptions, "inscription passe", "inscriptions passent", "Aucune inscription à reprendre")}{t.inscriptions ? " sur la fiche gardée" : ""}</li>
          <li>{plural(t.etiquettes, "étiquette passe", "étiquettes passent", "Aucune étiquette à reprendre")}{t.etiquettes ? " sur la fiche gardée" : ""}</li>
          <li>{plural(t.liens, "lien passe", "liens passent", "Aucun lien à reprendre")}{t.liens ? " sur la fiche gardée" : ""}</li>
        </ul>
        <p className="mb-0 mt-2 text-sm text-encre-douce">
          Ses recettes, dépenses, ventes, factures, subsides, designs, rôles Academy et commentaires suivent aussi. Une adresse, un téléphone ou un membre différents passent aux notes de la fiche gardée.
        </p>
        <Link to="/contacts/merge" className={`mt-2 inline-flex min-h-11 items-center text-sm font-semibold text-prune underline underline-offset-2 ${focus}`}>
          Choisir une autre fiche à fusionner
        </Link>
      </section>

      <fieldset className="m-0 flex min-w-0 flex-col gap-4 border-0 p-0">
        <legend className="mb-2 text-lg font-black text-encre">Fiche à garder</legend>
        {d.suggestions.length > 0 && (
          <div>
            <h3 className="m-0 mb-2 text-xs font-bold uppercase tracking-wider text-texte-discret">Doublons probables</h3>
            <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="fusion-suggestions">
              {d.suggestions.map(option)}
            </ul>
          </div>
        )}
        <div className="flex flex-col gap-2">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wider text-texte-discret">{d.suggestions.length > 0 ? "Ou une autre fiche" : "Les fiches du même type"}</h3>
          <Search onSearch={(v) => set("q", v)} testId="fusion-recherche" />
          <p role="status" aria-busy={loading} className="m-0 text-sm text-texte-discret">
            {d.total > d.candidats.length ? `Les ${d.candidats.length} premières fiches sur ${d.total} : affine la recherche.` : plural(d.total, "fiche", "fiches", "Aucune autre fiche")}
          </p>
          {d.candidats.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="fusion-candidats">
              {d.candidats.map(option)}
            </ul>
          )}
        </div>
      </fieldset>

      {error && (
        <p key={error.n} ref={alert} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte focus:outline-none" data-testid="fusion-erreur">
          {error.texte}
        </p>
      )}

      <div className="flex flex-col items-stretch gap-3 sm:items-end">
        {confirm && chosen ? (
          <Confirmation
            titre={`Fusionner « ${loser.nom} » dans « ${chosen.nom} » ?`}
            inProgress={merge.isPending}
            onConfirm={validate}
            onCancel={() => {
              setConfirm(false);
              window.setTimeout(() => trigger.current?.focus(), 0);
            }}
            testId="confirmer-fusion"
          >
            <p className="m-0">« {loser.nom} » passera sur « {chosen.nom} », puis sera supprimée. C'est définitif.</p>
          </Confirmation>
        ) : (
          <button
            ref={trigger}
            type="button"
            onClick={() => {
              if (!chosen) return refuse("Choisis la fiche à garder.");
              setError(null);
              setConfirm(true);
            }}
            className={`${buttonClass} bg-encre text-white`}
            data-testid="fusion-lancer"
          >
            Fusionner
          </button>
        )}
      </div>
    </>
  );
}
