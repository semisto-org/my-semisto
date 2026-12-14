import { useEffect, useRef, useState } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCatchUp, useEmails, type PageEmails } from "../../api/academyEmails";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, carte, focus } from "./CadreAcademy";
import { EnteteSession, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";

// L'onglet « E-mails » d'une session, d'après l'écran v1 `participant_lists/emails`.
// La question qui amène ici est toujours « je n'ai rien reçu », et elle se répond
// dans cet ordre : les e-mails écrits aux participant·es (et le rattrapage de qui
// s'est inscrit après), le journal de ce qui est parti, la matrice « qui a reçu
// quoi », puis ce qui va partir, séance par séance, avec l'état des réglages du type.

const titreSection = "m-0 text-lg font-extrabold text-encre outline-none";
const cellule = "px-4 py-2.5";
const entete = "border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret";
const vide = "m-0 rounded-xl border border-dashed border-encre/20 px-4 py-6 text-center text-texte-discret";
const secondaire = `${bouton} border border-encre/20 bg-white text-encre`;

export const pastilleStatut: Record<string, string> = {
  sending: "bg-fond-vide text-encre-douce ring-encre/10",
  sent: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  failed: "bg-tuile-rose text-ton-erreur ring-alerte/30",
};

export function Emails() {
  const { id } = useParams();
  const page = useEmails(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="E-mails" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des e-mails…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les e-mails.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="emails" />
          <Contenu page={page.data} />
        </>
      )}
    </div>
  );
}

function Contenu({ page }: { page: PageEmails }) {
  const [annonce, setAnnonce] = useState("");
  return (
    <div className="flex flex-col gap-8">
      <div className="flex flex-col gap-1">
        <h2 className="m-0 text-2xl font-extrabold text-encre">E-mails</h2>
        <p className="m-0 text-texte-discret">Ce qui est parti aux inscrit·es, et ce qui va partir. Tout est envoyé automatiquement, sauf le lien de paiement et les renvois.</p>
      </div>
      <p role="status" className="sr-only" data-testid="emails-annonce">
        {annonce}
      </p>
      <Ecrits page={page} annoncer={setAnnonce} />
      {page.journal.rows.length === 0 ? (
        <section aria-labelledby="emails-auto-titre" className={`${carte} flex flex-col gap-2 p-6`} data-testid="emails-vide">
          <h3 id="emails-auto-titre" className={titreSection}>
            Aucun e-mail envoyé pour cette formation
          </h3>
          <p className="m-0 text-encre-douce">
            La confirmation part à l'inscription, le rappel et la relance de solde sept jours avant chaque séance, la demande de retour le lendemain. Rien n'est encore parti.
          </p>
        </section>
      ) : (
        <>
          <Journal page={page} />
          <Matrice page={page} />
        </>
      )}
      <AVenir page={page} />
    </div>
  );
}

// ── Les e-mails écrits aux participant·es, et le rattrapage ────────────────
function Ecrits({ page, annoncer }: { page: PageEmails; annoncer: (t: string) => void }) {
  const rattrapage = useCatchUp(page.id);
  const [enCours, setEnCours] = useState<{ id: number; dismiss: boolean } | null>(null);
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const [viser, setViser] = useState<{ cible: "titre" | "alerte"; n: number } | null>(null);
  useEffect(() => {
    if (viser) (viser.cible === "titre" ? titre.current : alerte.current)?.focus();
  }, [viser]);
  const focusSur = (cible: "titre" | "alerte") => setViser((v) => ({ cible, n: (v?.n ?? 0) + 1 }));

  const geste = (registrationId: number, nom: string, dismiss: boolean) => {
    if (rattrapage.isPending) return;
    annoncer("");
    setEnCours({ id: registrationId, dismiss });
    rattrapage.mutate(
      { registrationId, dismiss },
      {
        onSuccess: (r) => {
          setErreur(null);
          annoncer(
            dismiss
              ? "C'est noté : on ne le lui proposera plus."
              : r.sent_count === 0
                ? `Rien à renvoyer à ${nom}.`
                : r.sent_count === 1
                  ? `E-mail renvoyé à ${nom}.`
                  : `${r.sent_count} e-mails renvoyés à ${nom}.`,
          );
          focusSur("titre");
        },
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : null;
          setErreur((x) => ({
            texte:
              code === "send_failed"
                ? "Le rattrapage n'est pas parti. Réessaie dans un instant."
                : code === "read_only_project"
                  ? "Tu ne fais que lire cette session : le rattrapage ne part pas d'ici."
                  : "Le geste n'a pas abouti. Réessaie dans un instant.",
            n: (x?.n ?? 0) + 1,
          }));
          focusSur("alerte");
        },
        onSettled: () => setEnCours(null),
      },
    );
  };

  return (
    <section aria-labelledby="emails-ecrits-titre" className="flex flex-col gap-3" data-testid="emails-ecrits">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h3 id="emails-ecrits-titre" ref={titre} tabIndex={-1} className={titreSection}>
          E-mails écrits aux participant·es <span className="font-semibold text-texte-discret">({page.messages.length})</span>
        </h3>
        {page.write_url && (
          <Lien url={page.write_url} className={`${bouton} bg-encre text-white`}>
            Écrire aux participant·es
          </Lien>
        )}
      </div>

      {erreur && (
        <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {erreur.texte}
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
                      aria-disabled={rattrapage.isPending || undefined}
                      aria-label={`${c.send_label} : ${c.name}`}
                      onClick={() => geste(c.registration_id, c.name, false)}
                      className={secondaire}
                    >
                      {enCours?.id === c.registration_id && !enCours.dismiss ? "Envoi…" : c.send_label}
                    </button>
                    <button
                      type="button"
                      aria-disabled={rattrapage.isPending || undefined}
                      aria-label={`Ignorer le rattrapage de ${c.name}`}
                      onClick={() => geste(c.registration_id, c.name, true)}
                      className={`${bouton} text-encre-douce hover:bg-survol-liste`}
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
              <Lien url={m.url} className={`flex min-h-11 flex-wrap items-center justify-between gap-3 px-4 py-3 text-encre no-underline hover:bg-survol-liste ${focus}`}>
                <span className="min-w-0">
                  <span className="block font-bold [overflow-wrap:anywhere]">{m.subject}</span>
                  <span className="block text-sm text-texte-discret">{m.meta}</span>
                </span>
                <span className={`shrink-0 rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset ${pastilleStatut[m.status]}`}>{m.status_label}</span>
              </Lien>
            </li>
          ))}
        </ul>
      ) : (
        <p className={vide}>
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
  const premierFiltre = useRef<HTMLSelectElement>(null);
  const [viserFiltre, setViserFiltre] = useState(0);
  useEffect(() => {
    if (viserFiltre) premierFiltre.current?.focus();
  }, [viserFiltre]);
  const kinds = new Set(page.journal.kinds.map((k) => k.value));
  const ids = new Set(page.journal.participants.map((p) => String(p.id)));
  // Une valeur inconnue ne filtre rien plutôt que de vider l'écran sans dire pourquoi.
  const kind = kinds.has(params.get("kind") ?? "") ? (params.get("kind") as string) : "";
  const personne = ids.has(params.get("participant") ?? "") ? (params.get("participant") as string) : "";
  const filtre = Boolean(kind || personne);
  const lignes = page.journal.rows.filter((r) => (!kind || r.kind === kind) && (!personne || String(r.registration_id) === personne));
  const poser = (cle: string, valeur: string) =>
    setParams(
      (p) => {
        const n = new URLSearchParams(p);
        if (valeur) n.set(cle, valeur);
        else n.delete(cle);
        return n;
      },
      { replace: true },
    );

  return (
    <section aria-labelledby="emails-journal-titre" className="flex flex-col gap-3" data-testid="emails-journal">
      <h3 id="emails-journal-titre" className={titreSection}>
        Journal des envois <span className="font-semibold text-texte-discret">({page.journal.rows.length})</span>
      </h3>
      <div className="flex flex-wrap items-end gap-3">
        <label className="flex min-w-0 flex-col gap-1">
          <span className="text-sm font-bold text-encre-douce">E-mail</span>
          <select ref={premierFiltre} value={kind} onChange={(e) => poser("kind", e.target.value)} className={`min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] ${focus}`}>
            <option value="">Tous les e-mails</option>
            {page.journal.kinds.map((k) => (
              <option key={k.value} value={k.value}>
                {k.label}
              </option>
            ))}
          </select>
        </label>
        <div className="flex min-w-0 flex-col gap-1">
          <ListeCherchable
            etiquette="Participant·e"
            options={[{ valeur: "", libelle: "Tout le monde" }, ...page.journal.participants.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
            valeur={personne}
            onChoisir={(v) => poser("participant", v)}
            testId="filtre-participant"
          />
        </div>
        {filtre && (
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
              setViserFiltre((x) => x + 1);
            }}
            className={secondaire}
          >
            Tout voir
          </button>
        )}
      </div>
      {/* Toujours monté : après « Tout voir », le décompte revenu se dit aussi. */}
      <p role="status" className="m-0 text-sm text-texte-discret" data-testid="journal-affiches">
        {lignes.length === 0 ? (filtre ? "Aucun envoi ne correspond à ce filtre." : "") : lignes.length === 1 ? "1 envoi affiché" : `${lignes.length} envois affichés`}
      </p>
      {lignes.length > 0 && (
        <div role="region" aria-labelledby="emails-journal-titre" tabIndex={0} className={`overflow-x-auto rounded-2xl border border-encre/10 bg-white ${focus}`}>
          <table className="min-w-full border-collapse text-[15px]">
            <caption className="sr-only">Journal des envois, du plus récent au plus ancien</caption>
            <thead>
              <tr className={entete}>
                <th scope="col" className={`${cellule} whitespace-nowrap`}>
                  Date
                </th>
                <th scope="col" className={cellule}>
                  Participant·e
                </th>
                <th scope="col" className={cellule}>
                  E-mail
                </th>
                <th scope="col" className={cellule}>
                  Séance
                </th>
                <th scope="col" className={cellule}>
                  Origine
                </th>
              </tr>
            </thead>
            <tbody>
              {lignes.map((r) => (
                <tr key={r.id} className="border-b border-encre/7 last:border-0" data-testid="envoi">
                  <td className={`${cellule} whitespace-nowrap tabular-nums text-texte-discret`}>{r.sent_at_label ?? "Sans date"}</td>
                  <th scope="row" className={`${cellule} text-left font-normal`}>
                    <Lien url={r.url} className={`inline-flex min-h-11 items-center whitespace-nowrap font-bold text-encre underline-offset-2 hover:underline ${focus}`}>
                      {r.name}
                    </Lien>
                  </th>
                  <td className={`${cellule} text-encre`}>{r.kind_label}</td>
                  <td className={`${cellule} text-texte-discret`}>{r.seance ?? "Aucune"}</td>
                  <td className={`${cellule} whitespace-nowrap`}>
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
function Matrice({ page }: { page: PageEmails }) {
  if (page.matrix.rows.length === 0) return null;
  return (
    <section aria-labelledby="emails-matrice-titre" className="flex flex-col gap-3" data-testid="emails-matrice">
      <div className="flex flex-col gap-1">
        <h3 id="emails-matrice-titre" className={titreSection}>
          Qui a reçu quoi <span className="font-semibold text-texte-discret">({page.matrix.rows.length})</span>
        </h3>
        <p className="m-0 text-sm text-texte-discret">Une coche par e-mail reçu, avec sa date. Les envois à la main comptent comme les autres. Le filtre du journal ne s'applique pas ici.</p>
      </div>
      <div role="region" aria-labelledby="emails-matrice-titre" tabIndex={0} className={`overflow-x-auto rounded-2xl border border-encre/10 bg-white ${focus}`}>
        <table className="min-w-full border-collapse text-[15px]">
          <caption className="sr-only">Qui a reçu quoi : une ligne par personne, une colonne par e-mail</caption>
          <thead>
            <tr className={entete}>
              <th scope="col" className={`${cellule} sticky left-0 z-10 bg-fond-vide`}>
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
                <th scope="row" className={`${cellule} sticky left-0 z-10 bg-white text-left font-normal`}>
                  <Lien url={r.url} className={`inline-flex min-h-11 items-center whitespace-nowrap font-bold text-encre underline-offset-2 hover:underline ${focus}`}>
                    {r.name}
                  </Lien>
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
function AVenir({ page }: { page: PageEmails }) {
  const u = page.upcoming;
  return (
    <section aria-labelledby="emails-avenir-titre" className="flex flex-col gap-3" data-testid="emails-avenir">
      <h3 id="emails-avenir-titre" className={titreSection}>
        Ce qui va partir <span className="font-semibold text-texte-discret">({u.sessions.length})</span>
      </h3>
      <div className="rounded-2xl border border-encre/10 bg-white p-5" data-testid="emails-reglages">
        {u.type ? (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <h4 className="m-0 text-[15px] font-bold text-encre">Réglages du type « {u.type.name} »</h4>
            {u.type.url && (
              <Lien url={u.type.url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                Ouvrir le type d'activité
              </Lien>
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
                <tr className={entete}>
                  <th scope="col" className={cellule}>
                    Séance
                  </th>
                  <th scope="col" className={`${cellule} whitespace-nowrap`}>
                    Rappel de séance
                  </th>
                  <th scope="col" className={`${cellule} whitespace-nowrap`}>
                    Relance de solde
                  </th>
                  <th scope="col" className={`${cellule} whitespace-nowrap`}>
                    Demande de retour
                  </th>
                </tr>
              </thead>
              <tbody>
                {u.sessions.map((s) => (
                  <tr key={s.id} className="border-b border-encre/7 last:border-0" data-testid="a-venir">
                    <th scope="row" className={`${cellule} min-w-40 text-left font-bold text-encre`}>
                      {s.label}
                    </th>
                    {s.cells.map((c) => (
                      <td key={c.kind} data-kind={c.kind} className={`${cellule} whitespace-nowrap tabular-nums ${c.date ? "text-encre" : "text-texte-discret"}`}>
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
        <p className={vide}>Aucune séance à venir : plus aucun e-mail automatique n'est prévu pour cette formation.</p>
      )}
    </section>
  );
}
