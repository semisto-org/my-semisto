import { useEffect, useRef, useState } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCatchUp, useEmails, type PageEmails } from "../../api/academyEmails";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader, AppLink } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// L'onglet « E-mails » d'une session, d'après l'écran v1 `participant_lists/emails`.
// La question qui amène ici est toujours « je n'ai rien reçu », et elle se répond
// dans cet ordre : les e-mails écrits aux participant·es (et le rattrapage de qui
// s'est inscrit après), le journal de ce qui est parti, la matrice « qui a reçu
// quoi », puis ce qui va partir, séance par séance, avec l'état des réglages du type.

const sectionTitleClass = "m-0 text-lg font-extrabold text-encre outline-none";
const cellClass = "px-4 py-2.5";
const headerClass = "border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret";
const emptyClass = "m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret";
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre`;

export const statusBadge: Record<string, string> = {
  sending: "bg-fond-vide text-encre-douce ring-encre/10",
  sent: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  failed: "bg-tuile-rose text-ton-erreur ring-alerte/30",
};

export function Emails() {
  const { id } = useParams();
  const page = useEmails(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="E-mails" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des e-mails…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les e-mails.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="emails" />
          <Content page={page.data} />
        </>
      )}
    </div>
  );
}

function Content({ page }: { page: PageEmails }) {
  const [announcement, setAnnouncement] = useState("");
  return (
    <div className="flex flex-col gap-8">
      <div className="flex flex-col gap-1">
        <h2 className="m-0 text-2xl font-extrabold text-encre">E-mails</h2>
        <p className="m-0 text-texte-discret">Ce qui est parti aux inscrit·es, et ce qui va partir. Tout est envoyé automatiquement, sauf le lien de paiement et les renvois.</p>
      </div>
      <p role="status" className="sr-only" data-testid="emails-annonce">
        {announcement}
      </p>
      <Written page={page} announce={setAnnouncement} />
      {page.journal.rows.length === 0 ? (
        <section aria-labelledby="emails-auto-titre" className={`${cardClass} flex flex-col gap-2 p-6`} data-testid="emails-vide">
          <h3 id="emails-auto-titre" className={sectionTitleClass}>
            Aucun e-mail envoyé pour cette formation
          </h3>
          <p className="m-0 text-encre-douce">
            La confirmation part à l'inscription, le rappel et la relance de solde sept jours avant chaque séance, la demande de retour le lendemain. Rien n'est encore parti.
          </p>
        </section>
      ) : (
        <>
          <Journal page={page} />
          <Matrix page={page} />
        </>
      )}
      <Upcoming page={page} />
    </div>
  );
}

// ── Les e-mails écrits aux participant·es, et le rattrapage ────────────────
function Written({ page, announce }: { page: PageEmails; announce: (t: string) => void }) {
  const catchUp = useCatchUp(page.id);
  const [inProgress, setInProgress] = useState<{ id: number; dismiss: boolean } | null>(null);
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const [aim, setAim] = useState<{ cible: "titre" | "alerte"; n: number } | null>(null);
  useEffect(() => {
    if (aim) (aim.cible === "titre" ? title.current : alert.current)?.focus();
  }, [aim]);
  const focusOn = (target: "titre" | "alerte") => setAim((v) => ({ cible: target, n: (v?.n ?? 0) + 1 }));

  const action = (registrationId: number, name: string, dismiss: boolean) => {
    if (catchUp.isPending) return;
    announce("");
    setInProgress({ id: registrationId, dismiss });
    catchUp.mutate(
      { registrationId, dismiss },
      {
        onSuccess: (r) => {
          setError(null);
          announce(
            dismiss
              ? "C'est noté : on ne le lui proposera plus."
              : r.sent_count === 0
                ? `Rien à renvoyer à ${name}.`
                : r.sent_count === 1
                  ? `E-mail renvoyé à ${name}.`
                  : `${r.sent_count} e-mails renvoyés à ${name}.`,
          );
          focusOn("titre");
        },
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : null;
          setError((x) => ({
            texte:
              code === "send_failed"
                ? "Le rattrapage n'est pas parti. Réessaie dans un instant."
                : code === "read_only_project"
                  ? "Tu ne fais que lire cette session : le rattrapage ne part pas d'ici."
                  : "Le geste n'a pas abouti. Réessaie dans un instant.",
            n: (x?.n ?? 0) + 1,
          }));
          focusOn("alerte");
        },
        onSettled: () => setInProgress(null),
      },
    );
  };

  return (
    <section aria-labelledby="emails-ecrits-titre" className="flex flex-col gap-3" data-testid="emails-ecrits">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h3 id="emails-ecrits-titre" ref={title} tabIndex={-1} className={sectionTitleClass}>
          E-mails écrits aux participant·es <span className="font-semibold text-texte-discret">({page.messages.length})</span>
        </h3>
        {page.write_url && (
          <AppLink url={page.write_url} className={`${buttonClass} bg-encre text-white`}>
            Écrire aux participant·es
          </AppLink>
        )}
      </div>

      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {error.texte}
        </p>
      )}

      {page.catch_ups.length > 0 && (
        <div className="rounded-2xl border border-ton-attention/20 bg-tuile-ble/70 p-4" data-testid="rattrapages">
          <h4 className="m-0 text-[15px] font-bold text-ton-attention">À rattraper</h4>
          <p className="m-0 mt-0.5 text-sm text-ton-attention">
            Ces personnes se sont inscrites après un envoi : elles n'ont pas reçu ces e-mails. Chacun leur est renvoyé à elles seules.
          </p>
          <ul className="m-0 mt-3 flex list-none flex-col divide-y divide-ton-attention/10 p-0">
            {page.catch_ups.map((c) => (
              <li key={c.registration_id} className="flex flex-wrap items-center justify-between gap-2 py-2" data-testid="rattrapage">
                <p className="m-0 min-w-0 text-[15px] [overflow-wrap:anywhere]">
                  <span className="font-bold text-encre">{c.name}</span> <span className="text-encre-douce">{c.missed}</span>
                </p>
                {page.can_write && (
                  <div className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      aria-disabled={catchUp.isPending || undefined}
                      aria-label={`${c.send_label} : ${c.name}`}
                      onClick={() => action(c.registration_id, c.name, false)}
                      className={secondaryClass}
                    >
                      {inProgress?.id === c.registration_id && !inProgress.dismiss ? "Envoi…" : c.send_label}
                    </button>
                    <button
                      type="button"
                      aria-disabled={catchUp.isPending || undefined}
                      aria-label={`Ignorer le rattrapage de ${c.name}`}
                      onClick={() => action(c.registration_id, c.name, true)}
                      className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}
                    >
                      Ignorer
                    </button>
                  </div>
                )}
              </li>
            ))}
          </ul>
        </div>
      )}

      {page.messages.length > 0 ? (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 rounded-2xl border border-encre/10 bg-white p-0" data-testid="messages">
          {page.messages.map((m) => (
            <li key={m.id}>
              <AppLink url={m.url} className={`flex min-h-11 flex-wrap items-center justify-between gap-3 px-4 py-3 text-encre no-underline hover:bg-survol-liste ${focus}`}>
                <span className="min-w-0">
                  <span className="block font-bold [overflow-wrap:anywhere]">{m.subject}</span>
                  <span className="block text-sm text-texte-discret">{m.meta}</span>
                </span>
                <span className={`shrink-0 rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset ${statusBadge[m.status]}`}>{m.status_label}</span>
              </AppLink>
            </li>
          ))}
        </ul>
      ) : (
        <p className={emptyClass}>
          Aucun e-mail écrit pour cette session. Les infos pratiques, un changement de lieu, le matériel à emporter : écris-les d'ici, ils partent de formations@.
        </p>
      )}
    </section>
  );
}

// ── Le journal, filtrable par e-mail et par personne ───────────────────────
// Les filtres vivent dans l'adresse : l'URL filtrée se colle dans un message, comme en v1.
function Journal({ page }: { page: PageEmails }) {
  const [params, setParams] = useSearchParams();
  // « Tout voir » disparaît sous le doigt : le focus revient au premier filtre.
  const firstFilter = useRef<HTMLSelectElement>(null);
  const [aimFilter, setAimFilter] = useState(0);
  useEffect(() => {
    if (aimFilter) firstFilter.current?.focus();
  }, [aimFilter]);
  const kinds = new Set(page.journal.kinds.map((k) => k.value));
  const ids = new Set(page.journal.participants.map((p) => String(p.id)));
  // Une valeur inconnue ne filtre rien plutôt que de vider l'écran sans dire pourquoi.
  const kind = kinds.has(params.get("kind") ?? "") ? (params.get("kind") as string) : "";
  const person = ids.has(params.get("participant") ?? "") ? (params.get("participant") as string) : "";
  const filter = Boolean(kind || person);
  const rows = page.journal.rows.filter((r) => (!kind || r.kind === kind) && (!person || String(r.registration_id) === person));
  const set = (key: string, value: string) =>
    setParams(
      (p) => {
        const n = new URLSearchParams(p);
        if (value) n.set(key, value);
        else n.delete(key);
        return n;
      },
      { replace: true },
    );

  return (
    <section aria-labelledby="emails-journal-titre" className="flex flex-col gap-3" data-testid="emails-journal">
      <h3 id="emails-journal-titre" className={sectionTitleClass}>
        Journal des envois <span className="font-semibold text-texte-discret">({page.journal.rows.length})</span>
      </h3>
      <div className="flex flex-wrap items-end gap-3">
        <label className="flex min-w-0 flex-col gap-1">
          <span className="text-sm font-bold text-encre-douce">E-mail</span>
          <select ref={firstFilter} value={kind} onChange={(e) => set("kind", e.target.value)} className={`min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] ${focus}`}>
            <option value="">Tous les e-mails</option>
            {page.journal.kinds.map((k) => (
              <option key={k.value} value={k.value}>
                {k.label}
              </option>
            ))}
          </select>
        </label>
        <div className="flex min-w-0 flex-col gap-1">
          <SearchableList
            etiquette="Participant·e"
            options={[{ valeur: "", libelle: "Tout le monde" }, ...page.journal.participants.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
            valeur={person}
            onChoose={(v) => set("participant", v)}
            testId="filtre-participant"
          />
        </div>
        {filter && (
          <button
            type="button"
            onClick={() => {
              setParams(
                (p) => {
                  const n = new URLSearchParams(p);
                  n.delete("kind");
                  n.delete("participant");
                  return n;
                },
                { replace: true },
              );
              setAimFilter((x) => x + 1);
            }}
            className={secondaryClass}
          >
            Tout voir
          </button>
        )}
      </div>
      {/* Toujours monté : après « Tout voir », le décompte revenu se dit aussi. */}
      <p role="status" className="m-0 text-sm text-texte-discret" data-testid="journal-affiches">
        {rows.length === 0 ? (filter ? "Aucun envoi ne correspond à ce filtre." : "") : rows.length === 1 ? "1 envoi affiché" : `${rows.length} envois affichés`}
      </p>
      {rows.length > 0 && (
        <div role="region" aria-labelledby="emails-journal-titre" tabIndex={0} className={`overflow-x-auto rounded-2xl border border-encre/10 bg-white ${focus}`}>
          <table className="min-w-full border-collapse text-[15px]">
            <caption className="sr-only">Journal des envois, du plus récent au plus ancien</caption>
            <thead>
              <tr className={headerClass}>
                <th scope="col" className={`${cellClass} whitespace-nowrap`}>
                  Date
                </th>
                <th scope="col" className={cellClass}>
                  Participant·e
                </th>
                <th scope="col" className={cellClass}>
                  E-mail
                </th>
                <th scope="col" className={cellClass}>
                  Séance
                </th>
                <th scope="col" className={cellClass}>
                  Origine
                </th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id} className="border-b border-encre/7 last:border-0" data-testid="envoi">
                  <td className={`${cellClass} whitespace-nowrap tabular-nums text-texte-discret`}>{r.sent_at_label ?? "Sans date"}</td>
                  <th scope="row" className={`${cellClass} text-left font-normal`}>
                    <AppLink url={r.url} className={`inline-flex min-h-11 items-center whitespace-nowrap font-bold text-encre underline-offset-2 hover:underline ${focus}`}>
                      {r.name}
                    </AppLink>
                  </th>
                  <td className={`${cellClass} text-encre`}>{r.kind_label}</td>
                  <td className={`${cellClass} text-texte-discret`}>{r.seance ?? "Aucune"}</td>
                  <td className={`${cellClass} whitespace-nowrap`}>
                    {r.manual ? (
                      <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-semibold text-ton-attention ring-1 ring-inset ring-ton-attention/20">À la main</span>
                    ) : (
                      <span className="text-sm text-texte-discret">Automatique</span>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

// ── Qui a reçu quoi : sur le journal complet, jamais filtré ────────────────
function Matrix({ page }: { page: PageEmails }) {
  if (page.matrix.rows.length === 0) return null;
  return (
    <section aria-labelledby="emails-matrice-titre" className="flex flex-col gap-3" data-testid="emails-matrice">
      <div className="flex flex-col gap-1">
        <h3 id="emails-matrice-titre" className={sectionTitleClass}>
          Qui a reçu quoi <span className="font-semibold text-texte-discret">({page.matrix.rows.length})</span>
        </h3>
        <p className="m-0 text-sm text-texte-discret">Une coche par e-mail reçu, avec sa date. Les envois à la main comptent comme les autres. Le filtre du journal ne s'applique pas ici.</p>
      </div>
      <div role="region" aria-labelledby="emails-matrice-titre" tabIndex={0} className={`overflow-x-auto rounded-2xl border border-encre/10 bg-white ${focus}`}>
        <table className="min-w-full border-collapse text-[15px]">
          <caption className="sr-only">Qui a reçu quoi : une ligne par personne, une colonne par e-mail</caption>
          <thead>
            <tr className={headerClass}>
              <th scope="col" className={`${cellClass} sticky left-0 z-10 bg-fond-vide`}>
                Participant·e
              </th>
              {page.matrix.kinds.map((k) => (
                <th key={k.value} scope="col" className="relative whitespace-nowrap px-3 py-2.5 text-center">
                  <span title={k.label} aria-hidden="true">
                    {k.short}
                  </span>
                  <span className="sr-only">{k.label}</span>
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {page.matrix.rows.map((r) => (
              <tr key={r.registration_id} className="border-b border-encre/7 last:border-0" data-testid="matrice-ligne">
                <th scope="row" className={`${cellClass} sticky left-0 z-10 bg-white text-left font-normal`}>
                  <AppLink url={r.url} className={`inline-flex min-h-11 items-center whitespace-nowrap font-bold text-encre underline-offset-2 hover:underline ${focus}`}>
                    {r.name}
                  </AppLink>
                </th>
                {r.cells.map((c, i) => (
                  <td key={page.matrix.kinds[i]?.value ?? i} className="px-3 py-1.5 text-center" data-kind={page.matrix.kinds[i]?.value}>
                    {c ? (
                      <span title={`Envoyé le ${c.label}`} className="relative inline-block rounded-md bg-tuile-pousse px-2 py-1 font-semibold text-ton-succes">
                        <span aria-hidden="true">✓</span>
                        <span className="sr-only">Envoyé le {c.label}</span>
                      </span>
                    ) : (
                      <span title="Pas encore envoyé" className="relative inline-block rounded-md bg-fond-vide px-2 py-1 text-texte-discret">
                        <span aria-hidden="true">·</span>
                        <span className="sr-only">Pas encore envoyé</span>
                      </span>
                    )}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}

// ── Ce qui va partir : les dates de la règle du job, et l'état des réglages ──
function Upcoming({ page }: { page: PageEmails }) {
  const u = page.upcoming;
  return (
    <section aria-labelledby="emails-avenir-titre" className="flex flex-col gap-3" data-testid="emails-avenir">
      <h3 id="emails-avenir-titre" className={sectionTitleClass}>
        Ce qui va partir <span className="font-semibold text-texte-discret">({u.sessions.length})</span>
      </h3>
      <div className="rounded-2xl border border-encre/10 bg-white p-5" data-testid="emails-reglages">
        {u.type ? (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <h4 className="m-0 text-[15px] font-bold text-encre">Réglages du type « {u.type.name} »</h4>
            {u.type.url && (
              <AppLink url={u.type.url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                Ouvrir le type d'activité
              </AppLink>
            )}
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette formation n'a pas de type d'activité : tous les e-mails automatiques sont activés par défaut.</p>
        )}
        <ul className="m-0 mt-3 flex list-none flex-wrap gap-2 p-0">
          {u.settings.map((s) => (
            <li
              key={s.kind}
              data-testid="reglage"
              data-enabled={s.enabled}
              className={`rounded-full px-3 py-1 text-sm font-semibold ring-1 ring-inset ${s.enabled ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-fond-vide text-texte-discret ring-encre/10"}`}
            >
              {s.label}
              {!s.enabled && s.off && <span className="font-normal">, {s.off}</span>}
            </li>
          ))}
        </ul>
      </div>
      {u.sessions.length > 0 ? (
        <>
          <p className="m-0 text-sm text-texte-discret">{u.hint}</p>
          <div role="region" aria-labelledby="emails-avenir-titre" tabIndex={0} className={`overflow-x-auto rounded-2xl border border-encre/10 bg-white ${focus}`}>
            <table className="min-w-full border-collapse text-[15px]">
              <caption className="sr-only">Ce qui va partir, séance par séance</caption>
              <thead>
                <tr className={headerClass}>
                  <th scope="col" className={cellClass}>
                    Séance
                  </th>
                  <th scope="col" className={`${cellClass} whitespace-nowrap`}>
                    Rappel de séance
                  </th>
                  <th scope="col" className={`${cellClass} whitespace-nowrap`}>
                    Relance de solde
                  </th>
                  <th scope="col" className={`${cellClass} whitespace-nowrap`}>
                    Demande de retour
                  </th>
                </tr>
              </thead>
              <tbody>
                {u.sessions.map((s) => (
                  <tr key={s.id} className="border-b border-encre/7 last:border-0" data-testid="a-venir">
                    <th scope="row" className={`${cellClass} min-w-40 text-left font-bold text-encre`}>
                      {s.label}
                    </th>
                    {s.cells.map((c) => (
                      <td key={c.kind} data-kind={c.kind} className={`${cellClass} whitespace-nowrap tabular-nums ${c.date ? "text-encre" : "text-texte-discret"}`}>
                        {c.label}
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      ) : (
        <p className={emptyClass}>Aucune séance à venir : plus aucun e-mail automatique n'est prévu pour cette formation.</p>
      )}
    </section>
  );
}
