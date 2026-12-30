import { useEffect, useId, useRef, useState, type RefObject } from "react";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useTogglePoll, usePoll, useDeletePoll, type Choice, type Poll as PollData } from "../../api/polls";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { Dialog } from "../academy/notebook/Dialog";
import { Ariane, State, arianeLink as arianeLinkClass, toApp } from "./Polls";

// Outils d'équipe › Sondages › un sondage, d'après l'écran v1
// `/team-tools/polls/{id}` : son lien ouvert à partager, ses réponses (le
// tableau Doodle pour des dates, question par question sinon) et ses invités,
// avec qui a répondu. À qui le gère (l'auteur, un admin du hub, la
// coordination Academy) : Modifier, Clôturer ou Rouvrir,
// Supprimer après confirmation.

export function Poll() {
  const { id } = useParams();
  const query = usePoll(id);
  const title = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const notFound = !id || !/^\d+$/.test(id) || (query.error instanceof ApiError && query.error.status === 404);

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane outils={d?.liens.outils ?? "/app/tools"}>
        <li>
          <Link to="/tools/polls" className={arianeLinkClass}>
            Sondages
          </Link>
        </li>
        {d && (
          <>
            <li aria-hidden="true">›</li>
            <li className="min-w-0 [overflow-wrap:anywhere]">
              <span aria-current="page">{d.titre}</span>
            </li>
          </>
        )}
      </Ariane>

      {notFound ? (
        <div role="alert" className={`${cardClass} p-6`} data-testid="sondage-introuvable">
          <h1 className="m-0 text-xl font-black text-encre">Sondage introuvable</h1>
          <p className="mb-0 mt-2 text-encre-douce">Il a peut-être été supprimé, ou il appartient à un autre hub.</p>
        </div>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger ce sondage.</p>
          <button
            type="button"
            onClick={() => {
              void query.refetch().then(() => title.current?.focus());
            }}
            className={`${buttonClass} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : d ? (
        <RecordView d={d} titre={title} />
      ) : null}
    </div>
  );
}

function RecordView({ d, titre: title }: { d: PollData; titre: RefObject<HTMLHeadingElement | null> }) {
  const [announcement, setAnnouncement] = useState("");
  // Arrivée depuis le formulaire (« Sondage créé. ») : le bouton qui avait le
  // focus a disparu ; le titre le reprend, le cadre annonce le message.
  const location = useLocation();
  const fromForm = useRef(typeof (location.state as { message?: unknown } | null)?.message === "string");
  useEffect(() => {
    if (fromForm.current) title.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  const meta = [d.sorte_libelle, d.reponses_libelle, d.echeance].filter(Boolean).join(" · ");
  return (
    <>
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0">
          <div className="flex flex-wrap items-center gap-2">
            <h1
              ref={title}
              tabIndex={-1}
              className="m-0 min-w-0 [overflow-wrap:anywhere] text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-encre focus:outline-none"
              data-testid="sondage-titre"
            >
              {d.titre}
            </h1>
            <State ouvert={d.ouvert} libelle={d.etat_libelle} />
          </div>
          <p className="m-0 mt-1 text-sm text-texte-discret" data-testid="sondage-meta">
            {meta}
          </p>
          {d.description && <p className="mb-0 mt-3 max-w-2xl whitespace-pre-line [overflow-wrap:anywhere] text-encre-douce">{d.description}</p>}
        </div>
        {d.gerable && <Actions d={d} onAnnouncement={setAnnouncement} />}
      </header>

      <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only" data-testid="sondage-annonce">
        {announcement}
      </p>

      {d.ouvert && <Answer url={d.lien_public} alreadyAnswered={d.j_ai_repondu} />}

      <Sharing url={d.lien_public} />

      <section aria-labelledby="sondage-reponses" className="flex flex-col gap-3">
        <h2 id="sondage-reponses" className="m-0 text-lg font-black text-encre">
          Les réponses
        </h2>
        {d.dates && <Table dates={d.dates} titre={d.titre} />}
        {d.questions && <Questions questions={d.questions} />}
      </section>

      <section aria-labelledby="sondage-invites" className="flex flex-col gap-2" data-testid="sondage-invites">
        <h2 id="sondage-invites" className="m-0 text-lg font-black text-encre">
          Les membres invités
        </h2>
        {d.invites.length > 0 && (
          <p className="m-0 text-sm text-texte-discret">
            Tant qu'ils n'ont pas répondu, ils voient un rappel sur leur accueil My Semisto. Tout le monde peut répondre par le lien, invité ou non.
          </p>
        )}
        {d.invites.length > 0 ? (
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
            {d.invites.map((m) => (
              <li
                key={m.id}
                className={`inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-sm ring-1 ring-inset ${
                  m.a_repondu ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-white text-encre-douce ring-encre/10"
                }`}
                data-testid="sondage-invite"
                data-answered={m.a_repondu}
              >
                <span aria-hidden="true">{m.a_repondu ? "✓" : "…"}</span>
                <span className="[overflow-wrap:anywhere]">{m.nom}</span>
                <span className="text-xs">{m.a_repondu ? "a répondu" : "en attente"}</span>
              </li>
            ))}
          </ul>
        ) : (
          <p className="m-0 text-sm text-texte-discret">
            Aucun membre invité. Inviter quelqu'un lui pose seulement un rappel sur son accueil My Semisto : tout le monde peut répondre par le lien, invité ou non.
          </p>
        )}
      </section>
    </>
  );
}

function Actions({ d, onAnnouncement }: { d: PollData; onAnnouncement: (text: string) => void }) {
  const toggle = useTogglePoll(d.id);
  const [remove, setDelete] = useState(false);
  const deleteBtn = useRef<HTMLButtonElement>(null);
  const secondary = `${buttonClass} bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
  return (
    <div className="flex flex-col items-start gap-2">
      <div className="flex flex-wrap items-center gap-2">
        <Link to={toApp(d.liens.modifier)} className={secondary} data-testid="sondage-modifier">
          Modifier
        </Link>
        {/* Un seul bouton dont le libellé change : le focus y reste après le geste. */}
        <button
          type="button"
          aria-disabled={toggle.isPending}
          onClick={() => {
            if (toggle.isPending) return;
            onAnnouncement("");
            toggle.mutate(d.ouvert ? "close" : "reopen", { onSuccess: (r) => onAnnouncement(r.message) });
          }}
          className={`${secondary} aria-disabled:opacity-60`}
          data-testid="sondage-basculer"
        >
          {d.ouvert ? "Clôturer" : "Rouvrir"}
        </button>
        <MoreDActions trigger={deleteBtn} onDelete={() => setDelete(true)} />
      </div>
      {toggle.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {error(toggle.error)}
        </p>
      )}
      {remove && (
        <Delete
          d={d}
          onClose={() => {
            setDelete(false);
            window.setTimeout(() => deleteBtn.current?.focus(), 0);
          }}
        />
      )}
    </div>
  );
}

// Supprimer est rare et sans retour : il quitte la rangée de boutons pour un menu ···,
// comme sur les autres outils (GestesDeLOutil). Le focus revient au déclencheur.
function MoreDActions({ trigger, onDelete }: { trigger: RefObject<HTMLButtonElement | null>; onDelete: () => void }) {
  const [open, setOpen] = useState(false);
  const list = useRef<HTMLDivElement>(null);
  const idMenu = useId();
  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!list.current?.contains(target) && !trigger.current?.contains(target)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    list.current?.querySelector<HTMLElement>('[role="menuitem"]')?.focus();
    return () => document.removeEventListener("mousedown", outside);
  }, [open, trigger]);
  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };
  return (
    <div className="relative">
      <button
        ref={trigger}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? idMenu : undefined}
        aria-label="Plus d'actions"
        title="Plus d'actions"
        onClick={() => setOpen((o) => !o)}
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focus}`}
        data-testid="sondage-plus"
      >
        <span aria-hidden="true">···</span>
      </button>
      {open && (
        <div
          ref={list}
          id={idMenu}
          role="menu"
          aria-label="Plus d'actions"
          onKeyDown={(e) => {
            if (e.key === "Escape" || e.key === "Tab") {
              e.preventDefault();
              close();
            }
          }}
          className="absolute right-0 top-full z-20 mt-1 w-56 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
        >
          <button
            type="button"
            role="menuitem"
            aria-haspopup="dialog"
            onClick={() => {
              setOpen(false);
              onDelete();
            }}
            className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] font-semibold text-alerte hover:bg-tuile-rose ${focus}`}
            data-testid="sondage-supprimer"
          >
            Supprimer le sondage
          </button>
        </div>
      )}
    </div>
  );
}

function Delete({ d, onClose }: { d: PollData; onClose: () => void }) {
  const remove = useDeletePoll(d.id);
  const navigate = useNavigate();
  return (
    <Dialog titre={d.suppression.titre} onClose={onClose}>
      <p className="m-0 [overflow-wrap:anywhere] text-sm text-encre-douce">{d.suppression.impact}</p>
      {remove.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {error(remove.error)}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          aria-disabled={remove.isPending}
          onClick={() => {
            if (remove.isPending) return;
            remove.mutate(undefined, { onSuccess: (r) => navigate("/tools/polls", { state: { annonce: r.message } }) });
          }}
          className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte aria-disabled:opacity-60`}
          data-testid="sondage-supprimer-confirmer"
        >
          {remove.isPending ? "Suppression…" : "Supprimer"}
        </button>
        <button type="button" onClick={onClose} className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}>
          Annuler
        </button>
      </div>
    </Dialog>
  );
}

const error = (e: unknown) => {
  if (e instanceof ApiError && e.status === 403 && e.code === "poll_managers_only") {
    const message = (e.details as { error?: { message?: string } }).error?.message;
    return message ?? "Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier.";
  }
  if (e instanceof ApiError && e.status === 404) return "Ce sondage n'existe plus. Recharge la page.";
  return "Ça n'a pas abouti. Réessaie.";
};

// Demande de Mohammad (2026-12-15) : répondre ne doit pas se cacher derrière le lien à
// partager. Un grand bouton, en tête de fiche, ouvre la page de réponse, qui reconnaît
// le membre connecté (pas de nom à taper) ; une fois répondu, il sert à corriger.
function Answer({ url, alreadyAnswered }: { url: string; alreadyAnswered: boolean }) {
  return (
    <section aria-labelledby="sondage-repondre" className={`${cardClass} flex flex-wrap items-center justify-between gap-4 p-5`} data-testid="sondage-repondre">
      <div className="min-w-0">
        <h2 id="sondage-repondre" className="m-0 text-lg font-black text-encre">
          {alreadyAnswered ? "Tu as répondu" : "À toi de répondre"}
        </h2>
        <p className="m-0 mt-1 text-sm text-encre-douce">
          {alreadyAnswered ? "Tu peux corriger ta réponse tant que le sondage est ouvert." : "Ton nom est déjà connu : il ne reste qu'à choisir."}
        </p>
      </div>
      <a href={url} className={`${buttonClass} min-h-12 bg-prune px-6 text-base text-white hover:bg-prune-fonce`} data-testid="sondage-bouton-repondre">
        {alreadyAnswered ? "Modifier ma réponse" : "Répondre au sondage"}
      </a>
    </section>
  );
}

// Le lien ouvert : à coller dans un e-mail, un message, une page web.
function Sharing({ url }: { url: string }) {
  const [copied, setCopy] = useState("");
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(url);
      setCopy("Lien copié.");
    } catch {
      setCopy("La copie n'a pas abouti : sélectionne le lien pour le copier.");
    }
  };
  return (
    <section aria-labelledby="sondage-partage" className="flex flex-col gap-2 rounded-2xl bg-tuile-lavande p-4" data-testid="sondage-partage">
      <h2 id="sondage-partage" className="m-0 text-base font-bold text-encre">
        Le lien à partager
      </h2>
      <p className="m-0 text-sm text-encre-douce">E-mail, message, site : tout le monde peut répondre avec son nom, sans compte.</p>
      <div className="flex min-w-0 flex-wrap items-center gap-2">
        <code className="min-w-0 max-w-full break-all rounded-lg bg-white px-2.5 py-1 text-sm text-encre ring-1 ring-inset ring-encre/10" data-testid="sondage-lien">
          {url}
        </code>
        <button type="button" onClick={() => void copy()} className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`} data-testid="sondage-copier">
          Copier le lien
        </button>
        <a href={url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center px-2 text-sm font-semibold text-prune underline ${focus}`}>
          Ouvrir<span className="sr-only"> la page de réponse (nouvel onglet)</span>
        </a>
      </div>
      <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only" data-testid="sondage-copie">
        {copied}
      </p>
    </section>
  );
}

const CHOICE: Record<Choice, { sign: string; libelle: string; classe: string }> = {
  yes: { sign: "✓", libelle: "Oui", classe: "bg-tuile-pousse text-ton-succes" },
  maybe: { sign: "(✓)", libelle: "Peut-être", classe: "bg-tuile-ble text-ton-attention" },
  no: { sign: "✕", libelle: "Non", classe: "text-texte-discret" },
};

// Le tableau Doodle (v1 `polls/_dates_table`) : une ligne par personne, une
// colonne par créneau, le décompte en pied (oui + peut-être) ; les créneaux
// en tête sont surlignés et nommés « En tête ».
function Table({ dates, titre: title }: { dates: NonNullable<PollData["dates"]>; titre: string }) {
  const { colonnes: columns, lignes: rows } = dates;
  const background = (header: boolean) => (header ? "bg-tuile-pousse" : "");
  return (
    <div className="flex flex-col gap-2">
      <div
        role="region"
        aria-label={`Réponses à « ${title} »`}
        tabIndex={0}
        className={`${cardClass} relative max-w-full overflow-x-auto ${focus}`}
        data-testid="sondage-tableau"
      >
        <table className="w-full border-collapse text-sm">
          <caption className="sr-only">Les disponibilités de chaque personne, date par date</caption>
          <thead>
            <tr className="border-b border-encre/10">
              <th scope="col" className="sticky left-0 z-10 bg-white px-3 py-3 text-left text-sm font-semibold text-texte-discret">
                {rows.length === 0 ? "Participant·es" : rows.length === 1 ? "1 participant·e" : `${rows.length} participant·es`}
              </th>
              {columns.map((c) => (
                <th key={c.id} scope="col" className={`min-w-20 px-2 py-3 text-center align-bottom font-normal ${background(c.en_tete)}`} data-testid="sondage-colonne">
                  <span className="block text-xs font-semibold text-texte-discret">{c.jour}</span>
                  <span className="block whitespace-nowrap text-base font-semibold text-encre">{c.date}</span>
                  {c.heures && <span className="block whitespace-nowrap text-xs tabular-nums text-texte-discret">{c.heures}</span>}
                  {c.en_tete && (
                    <span className="mt-1 inline-block rounded-full bg-tuile-pousse px-1.5 py-0.5 text-xs font-semibold text-ton-succes" data-testid="sondage-en-tete">
                      En tête
                    </span>
                  )}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((l) => (
              <tr key={l.id} className="border-b border-encre/5 last:border-0" data-testid="sondage-ligne">
                <th scope="row" className="sticky left-0 z-10 bg-white px-3 py-2 text-left font-medium text-encre">
                  <span className="[overflow-wrap:anywhere]">{l.nom}</span>
                </th>
                {l.choix.map((choice, i) => {
                  const c = CHOICE[choice];
                  return (
                    <td key={columns[i]?.id ?? i} className={`px-2 py-2 text-center ${background(columns[i]?.en_tete ?? false)}`} data-testid="sondage-case" data-picked={choice}>
                      <span className={`inline-flex h-7 min-w-7 items-center justify-center rounded-full px-1 text-xs font-bold ${c.classe}`}>
                        <span aria-hidden="true">{c.sign}</span>
                        <span className="sr-only">{c.libelle}</span>
                      </span>
                    </td>
                  );
                })}
              </tr>
            ))}
            {rows.length === 0 && (
              <tr>
                <td colSpan={columns.length + 1} className="px-3 py-6 text-center text-sm text-texte-discret">
                  Personne n'a encore répondu.
                </td>
              </tr>
            )}
          </tbody>
          <tfoot>
            <tr className="border-t border-encre/14 bg-fond-vide">
              <th scope="row" className="sticky left-0 z-10 bg-fond-vide px-3 py-2 text-left text-sm font-semibold text-encre-douce">
                Total
              </th>
              {columns.map((c) => (
                <td key={c.id} className={`px-2 py-2 text-center tabular-nums ${background(c.en_tete)}`} data-testid="sondage-total">
                  <span className="font-semibold text-ton-succes">
                    {c.oui}
                    <span className="sr-only"> oui</span>
                  </span>
                  {c.peut_etre > 0 && (
                    <span className="text-xs text-ton-attention">
                      {" "}
                      + {c.peut_etre}
                      <span className="sr-only"> peut-être</span>
                    </span>
                  )}
                </td>
              ))}
            </tr>
          </tfoot>
        </table>
      </div>
      <p className="m-0 flex flex-wrap gap-x-4 gap-y-1 text-xs text-texte-discret" data-testid="sondage-legende">
        {(Object.keys(CHOICE) as Choice[]).map((k) => (
          <span key={k}>
            <span aria-hidden="true" className="font-semibold">
              {CHOICE[k].sign}
            </span>{" "}
            {CHOICE[k].libelle}
          </span>
        ))}
        <span>Total : oui + peut-être</span>
      </p>
    </div>
  );
}

// v1 `polls/_questions_answers` : question par question, qui a répondu quoi.
function Questions({ questions }: { questions: NonNullable<PollData["questions"]> }) {
  return (
    <div className="flex flex-col gap-4">
      {questions.map((q) => (
        <section key={q.id} aria-labelledby={`question-${q.id}`} className={`${cardClass} p-4`} data-testid="sondage-question">
          <h3 id={`question-${q.id}`} className="m-0 [overflow-wrap:anywhere] font-bold text-encre">
            {q.libelle}
          </h3>
          {q.reponses.length > 0 ? (
            <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0">
              {q.reponses.map((r) => (
                <li key={r.id} className="rounded-xl bg-fond-vide px-3 py-2" data-testid="sondage-reponse-ecrite">
                  <p className="m-0 [overflow-wrap:anywhere] text-xs font-semibold text-texte-discret">{r.nom}</p>
                  <p className="m-0 mt-0.5 whitespace-pre-line [overflow-wrap:anywhere] text-sm text-encre">{r.texte}</p>
                </li>
              ))}
            </ul>
          ) : (
            <p className="mb-0 mt-2 text-sm text-texte-discret">Pas encore de réponse.</p>
          )}
        </section>
      ))}
    </div>
  );
}
