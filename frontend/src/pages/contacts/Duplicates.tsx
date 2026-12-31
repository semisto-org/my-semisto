import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useDuplicates, useMerge, type DuplicateGroup } from "../../api/contactsMerge";
import { useMe } from "../../api/me";
import { button as buttonClass, card as cardClass, focus, AppLink, plural, EmptyState } from "../academy/directory/Layout";
import { Confirmation, Header, SummaryRecord, errorMessage, Refusal } from "./MergeUi";

// v2 (C3) : les DOUBLONS de la lentille Contacts, d'après l'écran v1
// `/contacto/duplicates` : les groupes de fiches qui se ressemblent
// (`ContactDuplicates`), la fiche à garder proposée (celle qui porte le plus),
// et la fusion d'un groupe en un geste. Une fiche rapprochée par erreur (un
// couple qui partage un téléphone) se décoche. La fusion est définitive : elle
// se confirme dans la page, et elle est tout ou rien.

const NBSP = " ";

export function Duplicates() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const query = useDuplicates(lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const status = useRef<HTMLParagraphElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const d = query.data;

  const announce = (text: string) => {
    setAnnouncement((a) => (a === text ? `${text}${NBSP}` : text));
    // Le groupe fusionné disparaît : le focus va au message, jamais perdu.
    window.setTimeout(() => status.current?.focus(), 0);
  };

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Header
        title="Doublons"
        titleRef={title}
        subtitle={d && !refuse ? (d.total === 0 ? "Aucun doublon repéré" : plural(d.total, "groupe de fiches qui se ressemblent", "groupes de fiches qui se ressemblent")) : undefined}
        actions={
          <AppLink url="/app/contacts/merge" className={`${buttonClass} border border-encre/20 text-encre`}>
            Fusionner deux fiches
          </AppLink>
        }
      />

      <p
        ref={status}
        tabIndex={-1}
        role="status"
        className={`m-0 rounded-2xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes [overflow-wrap:anywhere] focus:outline-none ${announcement ? "" : "sr-only"}`}
        data-testid="doublons-annonce"
      >
        {announcement}
      </p>

      {refuse ? (
        <Refusal />
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Recherche des doublons…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les doublons.</p>
          <button type="button" onClick={() => void query.refetch().then(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <p className="m-0 max-w-3xl text-sm leading-relaxed text-encre-douce">
            Chaque groupe rassemble des fiches qui partagent une adresse, un nom (casse, accents et ordre ignorés), un téléphone, un numéro de TVA ou une
            raison sociale. Choisis la fiche à garder et coche celles à fusionner : leurs inscriptions, recettes, dépenses, ventes, factures, subsides,
            designs, rôles Academy, étiquettes, liens et commentaires passent sur la fiche gardée, ses champs vides sont complétés, puis elles sont supprimées. C'est définitif.
          </p>
          {d.groups.length === 0 ? (
            <EmptyState title="Aucun doublon" text="Aucune fiche ne ressemble à une autre dans ce hub." />
          ) : (
            <ul className="m-0 flex list-none flex-col gap-4 p-0" data-testid="doublons-groupes">
              {d.groups.map((g) => (
                <li key={g.key}>
                  <Group g={g} onMerged={announce} />
                </li>
              ))}
            </ul>
          )}
        </>
      ) : null}
    </div>
  );
}

function Group({ g, onMerged }: { g: DuplicateGroup; onMerged: (message: string) => void }) {
  const [keep, setKeep] = useState(g.proposed_id);
  const [absorb, setAbsorb] = useState<Set<number>>(() => new Set(g.records.filter((f) => f.id !== g.proposed_id).map((f) => f.id)));
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<{ text: string; n: number } | null>(null);
  const merge = useMerge();
  const trigger = useRef<HTMLButtonElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const titleId = `${g.key}-titre`;
  const kept = g.records.find((f) => f.id === keep)!;
  const checked = g.records.filter((f) => f.id !== keep && absorb.has(f.id));

  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  const chooseKept = (id: number) => {
    setKeep(id);
    setConfirm(false);
    setAbsorb((before) => {
      const s = new Set(before);
      s.delete(id);
      return s;
    });
  };
  const toggle = (id: number) => {
    setConfirm(false);
    setAbsorb((before) => {
      const s = new Set(before);
      if (s.has(id)) s.delete(id);
      else s.add(id);
      return s;
    });
  };
  const refuse = (text: string) => setError((before) => ({ text: text, n: (before?.n ?? 0) + 1 }));

  const launch = () => {
    if (checked.length === 0) return refuse("Coche au moins une fiche à fusionner.");
    setError(null);
    setConfirm(true);
  };

  const validate = () => {
    merge.mutate(
      { keep_id: keep, absorbed_ids: checked.map((f) => f.id) },
      {
        onSuccess: (r) => onMerged(r.message),
        onError: (e) => {
          setConfirm(false);
          const ae = e instanceof ApiError ? e : null;
          refuse(errorMessage(ae?.code ?? null, (ae?.details as { error?: { message?: string } } | undefined)?.error?.message));
        },
      },
    );
  };

  return (
    <section aria-labelledby={titleId} className={`${cardClass} p-4 sm:p-5`} data-testid="groupe-doublons" data-cluster={g.key}>
      <h2 id={titleId} className="m-0 text-lg font-black text-encre [overflow-wrap:anywhere]">
        {g.records.map((f) => f.name).join(", ")}
      </h2>
      <ul className="m-0 mt-2 flex list-none flex-wrap gap-2 p-0" aria-label="Pourquoi elles se ressemblent">
        {g.reasons.map((r) => (
          <li key={r.key} className="rounded-full bg-encre/5 px-2.5 py-0.5 text-xs font-semibold text-encre-douce">
            {r.label}
          </li>
        ))}
      </ul>

      <fieldset className="m-0 mt-3 border-0 p-0">
        <legend className="sr-only">Fiche à garder et fiches à fusionner</legend>
        <ul className="m-0 list-none divide-y divide-encre/7 p-0">
          {g.records.map((f) => {
            const keptHere = f.id === keep;
            return (
              <li key={f.id} className="flex flex-col gap-2 py-3 sm:flex-row sm:items-center sm:gap-4" data-testid="fiche-doublon" data-record-id={f.id}>
                <SummaryRecord record_sheet={f} />
                <div className="flex flex-wrap items-center gap-2 sm:flex-none">
                  <label className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border px-3 text-sm font-semibold ${keptHere ? "border-prune bg-tuile-lavande text-encre" : "border-encre/14 text-encre-douce"}`}>
                    <input type="radio" name={`garder-${g.key}`} checked={keptHere} onChange={() => chooseKept(f.id)} aria-label={`Garder ${f.name}${f.id === g.proposed_id ? " (proposée)" : ""}`} className={`h-5 w-5 accent-prune ${focus}`} />
                    Garder
                    {f.id === g.proposed_id && <span className="text-xs font-normal text-texte-discret">{" (proposée)"}</span>}
                  </label>
                  {keptHere ? (
                    <span className="inline-flex min-h-11 items-center px-3 text-sm text-texte-discret">absorbe les fiches cochées</span>
                  ) : (
                    <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border border-encre/14 px-3 text-sm font-semibold text-encre-douce">
                      <input type="checkbox" checked={absorb.has(f.id)} onChange={() => toggle(f.id)} aria-label={`Fusionner ${f.name}`} className={`h-5 w-5 accent-alerte ${focus}`} />
                      Fusionner
                    </label>
                  )}
                </div>
              </li>
            );
          })}
        </ul>
      </fieldset>

      {error && (
        <p key={error.n} ref={alert} tabIndex={-1} role="alert" className="m-0 mt-2 text-sm font-semibold text-alerte focus:outline-none" data-testid="groupe-erreur">
          {error.text}
        </p>
      )}

      <div className="mt-3 flex flex-col items-stretch gap-3 sm:items-end">
        {confirm ? (
          <Confirmation
            title={`Fusionner ${plural(checked.length, "fiche", "fiches")} dans « ${kept.name} » ?`}
            inProgress={merge.isPending}
            onConfirm={validate}
            onCancel={() => {
              setConfirm(false);
              window.setTimeout(() => trigger.current?.focus(), 0);
            }}
            testId={`confirmer-${g.key}`}
          >
            <p className="m-0">
              {checked.map((f) => `« ${f.name} »`).join(", ")} {checked.length > 1 ? "passeront" : "passera"} sur la fiche gardée, puis{" "}
              {checked.length > 1 ? "seront supprimées" : "sera supprimée"}. C'est définitif.
            </p>
          </Confirmation>
        ) : (
          <button ref={trigger} type="button" onClick={launch} className={`${buttonClass} bg-encre text-white`} data-testid="groupe-fusionner">
            Fusionner le groupe
          </button>
        )}
      </div>
    </section>
  );
}
