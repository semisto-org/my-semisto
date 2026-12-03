import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import {
  useAddRepo,
  useApproveSkill,
  useDeleteRepo,
  useDeleteSkill,
  useNovaSettings,
  useSaveSkill,
  useToggleSkill,
  type NovaSettings as NovaData,
  type Repo,
  type Skill,
} from "../../api/hubSettings";
import { EditeurRiche } from "../messagerie/EditeurRiche";
import { assainir } from "../messagerie/riche";
import { bouton, CadreReglages, carte, champ, etiquette, focus, lienDiscret, useAdminDuHub } from "./CadreReglages";
import { Announcement, errorReason, useAnnouncement } from "./SimpleSettings";

// Nova dans les Réglages du hub (C7), d'après les écrans v1
// `/hub_settings/nova_skills` et `/hub_settings/nova_skill_repos` :
//   • les savoirs que Nova a PROPOSÉS (à valider, corriger ou refuser) ;
//   • les savoirs du hub (couper sans perdre, modifier) et ceux du réseau,
//     en lecture seule ;
//   • les gabarits de compte rendu (un par défaut, un par type de réunion) ;
//   • les dépôts de savoirs (GitHub), dont le jeton s'écrit et ne se relit pas.
// Un seul formulaire à la fois, dans la page. Admins du hub.

type Announce = (text: string, refused?: boolean) => void;
type Editing = { skill: Skill | null; kind: Skill["kind"]; returnTo: HTMLElement | null } | null;
type OpenForm = (skill: Skill | null, kind: Skill["kind"], returnTo: HTMLElement | null) => void;

const formatDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(`${iso}T12:00:00`));

export function NovaSettings() {
  const admin = useAdminDuHub();
  const query = useNovaSettings(admin === true);
  const [message, announce, alertRef] = useAnnouncement();
  const [editing, setEditing] = useState<Editing>(null);

  const open: OpenForm = (skill, kind, returnTo) => setEditing({ skill, kind, returnTo });
  const close = () => {
    const returnTo = editing?.returnTo;
    setEditing(null);
    window.setTimeout(() => (returnTo && document.body.contains(returnTo) ? returnTo : document.querySelector<HTMLElement>('[data-testid="nova-add-skill"]'))?.focus(), 0);
  };

  return (
    <CadreReglages titre="Nova" ecran="nova" admin={admin} requete={query}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-loam-700">
            Ce que Nova sait du hub « {d.hub.nom} », écrit ici plutôt que dans un dépôt. Chaque savoir actif part avec elle dans chaque conversation.
          </p>
          <Announcement message={message} alertRef={alertRef} />
          {editing ? (
            <SkillForm d={d} editing={editing} announce={announce} close={close} />
          ) : (
            <button type="button" onClick={(e) => open(null, "savoir", e.currentTarget)} className={`${bouton} self-start bg-brand-600 text-white`} data-testid="nova-add-skill">
              Ajouter un savoir
            </button>
          )}
          {d.proposals.length > 0 && <Proposals d={d} announce={announce} open={open} />}
          <Skills d={d} announce={announce} open={open} />
          {d.network_skills.length > 0 && (
            <section aria-labelledby="nova-network-skills" className="flex flex-col gap-2">
              <h2 id="nova-network-skills" className="m-0 text-lg font-bold text-loam-900">
                Savoirs du réseau
              </h2>
              <p className="m-0 text-sm text-loam-600">Écrits pour tout le réseau, hérités par ce hub. Ils se lisent ici et s'éditent dans l'espace réseau.</p>
              <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="nova-network-skills">
                {d.network_skills.map((g) => (
                  <li key={g.id} className="rounded-xl bg-loam-900/5 px-3 py-2 text-loam-800">
                    <span className="break-words">{g.title}</span>
                    {g.usage && <span className="block text-sm text-loam-600">{g.usage}</span>}
                  </li>
                ))}
              </ul>
            </section>
          )}
          <Templates d={d} open={open} />
          <Repos d={d} announce={announce} />
        </>
      )}
    </CadreReglages>
  );
}

// « Modifier » : dans la page, ou dans l'ancienne interface quand le corps
// porte une pièce jointe que cet écran ne sait pas garder.
function EditButton({ skill, open }: { skill: Skill; open: OpenForm }) {
  if (skill.v1_edit_url)
    return (
      <a href={skill.v1_edit_url} className={lienDiscret} aria-label={`Modifier « ${skill.title} » dans l'ancienne interface`}>
        Modifier (ancienne interface)
      </a>
    );
  return (
    <button
      type="button"
      onClick={(e) => open(skill, skill.kind, e.currentTarget)}
      className={`${bouton} border border-loam-900/20 text-loam-900`}
      aria-label={`Modifier « ${skill.title} »`}
      data-testid="nova-edit"
    >
      Modifier
    </button>
  );
}

// Une question définitive, dans la page : focus à l'ouverture, Échap annule.
function Confirm({ text, yes, pending, onYes, onNo, testId }: { text: string; yes: string; pending: boolean; onYes: () => void; onNo: () => void; testId: string }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div
      role="group"
      aria-label={text}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onNo();
        }
      }}
      className="rounded-2xl border-2 border-danger-500/40 bg-danger-50 p-4"
      data-testid={testId}
    >
      <p ref={ref} tabIndex={-1} className="m-0 break-words font-bold text-danger-700 focus:outline-none">
        {text}
      </p>
      <div className="mt-3 flex flex-wrap gap-2">
        <button
          type="button"
          aria-disabled={pending}
          onClick={() => {
            if (!pending) onYes();
          }}
          className={`${bouton} bg-danger-700 text-white aria-disabled:opacity-60`}
          data-testid={`${testId}-yes`}
        >
          {yes}
        </button>
        <button type="button" onClick={onNo} className={`${bouton} border border-loam-900/20 text-loam-900`}>
          Annuler
        </button>
      </div>
    </div>
  );
}

function useReturnFocus(): [RefObject<HTMLButtonElement | null>, () => void] {
  const ref = useRef<HTMLButtonElement>(null);
  return [ref, () => window.setTimeout(() => ref.current?.focus(), 0)];
}

function Proposals({ d, announce, open }: { d: NovaData; announce: Announce; open: OpenForm }) {
  return (
    <section aria-labelledby="nova-proposals" className="flex flex-col gap-2">
      <h2 id="nova-proposals" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Proposés par Nova <span className="font-normal text-loam-600">({d.proposals.length})</span>
      </h2>
      <p className="m-0 text-sm text-loam-600">Ce que Nova a jugé bon de retenir pendant vos conversations. Rien n'entre dans sa mémoire avant d'être validé.</p>
      <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="nova-proposals">
        {d.proposals.map((s) => (
          <Proposal key={s.id} skill={s} announce={announce} open={open} />
        ))}
      </ul>
    </section>
  );
}

function Proposal({ skill: s, announce, open }: { skill: Skill; announce: Announce; open: OpenForm }) {
  const approve = useApproveSkill();
  const reject = useDeleteSkill();
  const [confirming, setConfirming] = useState(false);
  const [trigger, returnFocus] = useReturnFocus();
  const toList = () => window.setTimeout(() => (document.getElementById("nova-proposals") ?? document.getElementById("nova-skills"))?.focus(), 0);
  return (
    <li className={`${carte} flex flex-col gap-2 border border-brand-200 px-4 py-3`} data-testid="nova-proposal">
      <p className="m-0 break-words font-bold text-loam-900">{s.title}</p>
      <p className="m-0 text-sm text-loam-600">
        Proposé le {formatDay(s.proposed_on)}
        {s.proposed_by ? `, en parlant avec ${s.proposed_by}` : ""}
      </p>
      <div className="break-words text-loam-800" dangerouslySetInnerHTML={{ __html: assainir(s.body_html) }} />
      {confirming ? (
        <Confirm
          text={`Refuser « ${s.title} » ? Il sera supprimé.`}
          yes="Refuser le savoir"
          pending={reject.isPending}
          onYes={() =>
            reject.mutate(s.id, {
              onSuccess: () => {
                announce(`Savoir « ${s.title} » refusé.`);
                toList();
              },
              onError: (x) => {
                setConfirming(false);
                announce(errorReason(x, "Rien n'a changé. Réessaie."), true);
              },
            })
          }
          onNo={() => {
            setConfirming(false);
            returnFocus();
          }}
          testId="nova-reject"
        />
      ) : (
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            aria-disabled={approve.isPending}
            onClick={() => {
              if (approve.isPending) return;
              approve.mutate(s.id, {
                onSuccess: () => {
                  announce(`Savoir « ${s.title} » validé : Nova s'en sert dès le prochain message.`);
                  toList();
                },
                onError: (x) => announce(errorReason(x, "Rien n'a changé. Réessaie."), true),
              });
            }}
            className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}
            aria-label={`Valider « ${s.title} »`}
            data-testid="nova-approve"
          >
            Valider
          </button>
          <EditButton skill={s} open={open} />
          <button ref={trigger} type="button" onClick={() => setConfirming(true)} className={`${bouton} border border-loam-900/20 text-loam-900`} aria-label={`Refuser « ${s.title} »`}>
            Refuser
          </button>
        </div>
      )}
    </li>
  );
}

function Skills({ d, announce, open }: { d: NovaData; announce: Announce; open: OpenForm }) {
  const toggle = useToggleSkill();
  return (
    <section aria-labelledby="nova-skills" className="flex flex-col gap-2">
      <h2 id="nova-skills" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Savoirs de ce hub <span className="font-normal text-loam-600">({d.skills.length})</span>
      </h2>
      {d.skills.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">Aucun savoir écrit pour ce hub.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="nova-skills">
          {d.skills.map((s) => (
            <li key={s.id} className={`${carte} flex flex-wrap items-center justify-between gap-3 px-4 py-3`} data-testid="nova-skill">
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words font-bold text-loam-900">
                  {s.title}
                  {!s.enabled && <span className="ml-2 text-sm font-normal text-loam-600">(coupé)</span>}
                </p>
                {s.usage && <p className="m-0 text-sm text-loam-700">{s.usage}</p>}
                <p className="m-0 text-sm text-loam-600">Modifié le {formatDay(s.updated_on)}</p>
              </div>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  aria-disabled={toggle.isPending}
                  onClick={() => {
                    if (toggle.isPending) return;
                    toggle.mutate(s.id, {
                      onSuccess: () => announce(s.enabled ? `« ${s.title} » est coupé : Nova ne s'en sert plus.` : `« ${s.title} » est actif.`),
                      onError: (x) => announce(errorReason(x, "Rien n'a changé. Réessaie."), true),
                    });
                  }}
                  className={`${bouton} border border-loam-900/20 text-loam-900 aria-disabled:opacity-60`}
                  aria-label={`${s.enabled ? "Couper" : "Activer"} « ${s.title} »`}
                  data-testid="nova-toggle"
                >
                  {s.enabled ? "Couper" : "Activer"}
                </button>
                <EditButton skill={s} open={open} />
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Templates({ d, open }: { d: NovaData; open: OpenForm }) {
  return (
    <section aria-labelledby="nova-templates" className="flex flex-col gap-2">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <h2 id="nova-templates" className="m-0 text-lg font-bold text-loam-900">
          Gabarits de compte rendu
        </h2>
        <button type="button" onClick={(e) => open(null, "minutes_template", e.currentTarget)} className={`${bouton} border border-loam-900/20 text-loam-900`} data-testid="nova-add-template">
          Ajouter un gabarit
        </button>
      </div>
      <p className="m-0 text-sm text-loam-600">
        La structure constante des comptes rendus de réunion : sections, ton, ce que tu veux y voir. Le gabarit d'un type de réunion prime sur celui du hub.
      </p>
      {d.templates.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">
          Aucun gabarit : Nova rédige alors au plan par défaut (L'essentiel, Décisions, Par sujet).
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="nova-templates">
          {d.templates.map((s) => (
            <li key={s.id} className={`${carte} flex flex-wrap items-center justify-between gap-3 px-4 py-3`} data-testid="nova-template">
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words font-bold text-loam-900">
                  {s.title}
                  {!s.enabled && <span className="ml-2 text-sm font-normal text-loam-600">(coupé)</span>}
                </p>
                <p className="m-0 text-sm text-loam-700">{s.meeting_type ? `Pour « ${s.meeting_type.name} »` : "Par défaut du hub"}</p>
              </div>
              <EditButton skill={s} open={open} />
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function SkillForm({ d, editing, announce, close }: { d: NovaData; editing: NonNullable<Editing>; announce: Announce; close: () => void }) {
  const s = editing.skill;
  const [title, setTitle] = useState(s?.title ?? "");
  const [kind, setKind] = useState<Skill["kind"]>(s?.kind ?? editing.kind);
  const [meetingType, setMeetingType] = useState<string>(s?.meeting_type ? String(s.meeting_type.id) : "");
  const [usage, setUsage] = useState(s?.usage ?? "");
  const [enabled, setEnabled] = useState(s ? s.enabled : true);
  const body = useRef(s?.body_html ?? "");
  const [confirming, setConfirming] = useState(false);
  const save = useSaveSkill();
  const remove = useDeleteSkill();
  const heading = useRef<HTMLHeadingElement>(null);
  const [error, setError] = useState<{ text: string; n: number } | null>(null);
  const alertRef = useRef<HTMLParagraphElement>(null);
  useEffect(() => heading.current?.focus(), []);
  useEffect(() => {
    if (error) alertRef.current?.focus();
  }, [error]);
  const refuse = (text: string) => setError((prev) => ({ text, n: (prev?.n ?? 0) + 1 }));
  const isTemplate = kind === "minutes_template";

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    if (!title.trim()) return refuse("Donne un titre.");
    save.mutate(
      {
        id: s?.id ?? null,
        fields: {
          title: title.trim(),
          usage: usage.trim(),
          kind,
          meeting_type_id: isTemplate && meetingType ? Number(meetingType) : null,
          body: body.current,
          ...(s?.pending ? {} : { enabled }),
        },
      },
      {
        onSuccess: () => {
          announce(s ? `« ${title.trim()} » enregistré.` : isTemplate ? `Gabarit « ${title.trim()} » ajouté.` : `Savoir « ${title.trim()} » ajouté.`);
          close();
        },
        onError: (x) => refuse(errorReason(x, "Rien n'a été enregistré. Réessaie.")),
      },
    );
  };

  return (
    <form onSubmit={submit} className={`${carte} flex flex-col gap-4 p-5`} aria-labelledby="nova-form-heading" noValidate data-testid="nova-form">
      <h2 id="nova-form-heading" ref={heading} tabIndex={-1} className="m-0 break-words text-lg font-bold text-loam-900 focus:outline-none">
        {s ? `Modifier « ${s.title} »` : isTemplate ? "Nouveau gabarit de compte rendu" : "Nouveau savoir"}
      </h2>
      <div className="flex flex-col gap-1">
        <label htmlFor="nova-title" className={etiquette}>
          Titre
        </label>
        <input id="nova-title" value={title} onChange={(e) => setTitle(e.target.value)} className={champ} data-testid="nova-title" />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor="nova-kind" className={etiquette}>
          À quoi ça sert
        </label>
        <select id="nova-kind" value={kind} onChange={(e) => setKind(e.target.value as Skill["kind"])} className={champ} data-testid="nova-kind">
          <option value="savoir">Un savoir (Nova l'emporte dans chaque conversation)</option>
          <option value="minutes_template">Un gabarit de compte rendu de réunion</option>
        </select>
      </div>
      {isTemplate && (
        <div className="flex flex-col gap-1">
          <label htmlFor="nova-meeting-type" className={etiquette}>
            Type de réunion
          </label>
          <select
            id="nova-meeting-type"
            value={meetingType}
            onChange={(e) => setMeetingType(e.target.value)}
            aria-describedby="nova-meeting-type-help"
            className={champ}
            data-testid="nova-meeting-type"
          >
            <option value="">Par défaut du hub</option>
            {d.meeting_types.map((t) => (
              <option key={t.id} value={t.id}>
                {t.name}
              </option>
            ))}
          </select>
          <p id="nova-meeting-type-help" className="m-0 text-sm text-loam-600">
            Laisse « Par défaut du hub » pour le gabarit de toutes les réunions sans gabarit propre.
          </p>
        </div>
      )}
      <div className="flex flex-col gap-1">
        <label htmlFor="nova-usage" className={etiquette}>
          Quand l'utiliser (facultatif)
        </label>
        <input id="nova-usage" value={usage} onChange={(e) => setUsage(e.target.value)} className={champ} />
      </div>
      <div className="flex flex-col gap-1">
        <span id="nova-body-label" className={etiquette}>
          {isTemplate ? "Le gabarit" : "Le savoir"}
        </span>
        <p id="nova-body-help" className="m-0 text-sm text-loam-600">
          {d.max_body.toLocaleString("fr-BE")} caractères au plus ; au-delà, découpe en plusieurs savoirs.
        </p>
        <div className="rounded-xl border border-loam-900/20 bg-white">
          <EditeurRiche
            id="nova-body"
            label={isTemplate ? "Le gabarit" : "Le savoir"}
            labelledBy="nova-body-label"
            describedBy="nova-body-help"
            initial={s?.body_html ?? ""}
            onChange={(html) => {
              body.current = html;
            }}
          />
        </div>
      </div>
      {!s?.pending && (
        <label className="inline-flex min-h-11 items-center gap-2 self-start text-loam-800">
          <input type="checkbox" checked={enabled} onChange={(e) => setEnabled(e.target.checked)} className={`h-5 w-5 accent-brand-600 ${focus}`} />
          Actif
        </label>
      )}
      {error && (
        <p key={error.n} ref={alertRef} tabIndex={-1} role="alert" className="m-0 font-bold text-danger-700 focus:outline-none" data-testid="nova-error">
          {error.text}
        </p>
      )}
      {confirming && s ? (
        <Confirm
          text={`Retirer « ${s.title} » ? Nova ne le saura plus.`}
          yes="Retirer"
          pending={remove.isPending}
          onYes={() =>
            remove.mutate(s.id, {
              onSuccess: () => {
                announce(`« ${s.title} » retiré.`);
                close();
              },
              onError: (x) => {
                setConfirming(false);
                refuse(errorReason(x, "Rien n'a changé. Réessaie."));
              },
            })
          }
          onNo={() => setConfirming(false)}
          testId="nova-delete"
        />
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button type="submit" aria-disabled={save.isPending} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`} data-testid="nova-save">
            {save.isPending ? "Enregistrement…" : s ? "Enregistrer" : "Ajouter"}
          </button>
          <button type="button" onClick={close} className={`${bouton} border border-loam-900/20 text-loam-900`}>
            Annuler
          </button>
          {s && (
            <button type="button" onClick={() => setConfirming(true)} className={`${bouton} ml-auto text-danger-700`} data-testid="nova-delete-open">
              Retirer
            </button>
          )}
        </div>
      )}
    </form>
  );
}

function Repos({ d, announce }: { d: NovaData; announce: Announce }) {
  const [url, setUrl] = useState("");
  const [token, setToken] = useState("");
  const add = useAddRepo();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!/^https:\/\/\S+$/.test(url.trim())) return announce("Indique l'adresse https du dépôt.", true);
    add.mutate(
      { repo_url: url.trim(), access_token: token },
      {
        onSuccess: () => {
          announce("Dépôt ajouté.");
          setUrl("");
          setToken("");
        },
        onError: (x) => announce(errorReason(x, "Le dépôt n'a pas été ajouté. Réessaie."), true),
      },
    );
  };
  return (
    <section aria-labelledby="nova-repos" className="flex flex-col gap-3">
      <h2 id="nova-repos" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Dépôts de savoirs
      </h2>
      <p className="m-0 text-sm text-loam-600">
        Les dépôts GitHub d'où Nova charge ses savoirs (dossier <code>skills</code>), pour le hub « {d.hub.nom} ».
      </p>
      {d.network_repos.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-1 p-0" aria-label="Dépôts du réseau">
          {d.network_repos.map((r) => (
            <li key={r.id} className="break-all rounded-xl bg-loam-900/5 px-3 py-2 text-loam-800">
              {r.url} <span className="text-sm text-loam-600">(réseau)</span>
            </li>
          ))}
        </ul>
      )}
      {d.repos.length === 0 ? (
        <p className="m-0 text-loam-700">Aucun dépôt pour ce hub : Nova fonctionne avec ses savoirs écrits ici.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Dépôts de ce hub" data-testid="nova-repos">
          {d.repos.map((r) => (
            <RepoRow key={r.id} repo={r} announce={announce} />
          ))}
        </ul>
      )}
      <form onSubmit={submit} className={`${carte} flex flex-col gap-3 p-4 sm:flex-row sm:items-end`} aria-label="Ajouter un dépôt" noValidate>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <label htmlFor="repo-url" className={etiquette}>
            Adresse du dépôt
          </label>
          <input id="repo-url" type="url" value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://github.com/organisation/nova-skills" className={champ} data-testid="repo-url" />
        </div>
        <div className="flex min-w-0 flex-col gap-1 sm:w-56">
          <label htmlFor="repo-token" className={etiquette}>
            Jeton (dépôt privé)
          </label>
          <input id="repo-token" type="password" autoComplete="off" value={token} onChange={(e) => setToken(e.target.value)} className={champ} />
        </div>
        <button type="submit" aria-disabled={add.isPending} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`} data-testid="repo-add">
          Ajouter
        </button>
      </form>
    </section>
  );
}

function RepoRow({ repo: r, announce }: { repo: Repo; announce: Announce }) {
  const remove = useDeleteRepo();
  const [confirming, setConfirming] = useState(false);
  const [trigger, returnFocus] = useReturnFocus();
  return (
    <li className={`${carte} flex flex-col gap-2 px-4 py-3`}>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="m-0 min-w-0 flex-1 break-all text-loam-800">
          {r.url}
          {!r.enabled && <span className="ml-2 text-sm text-loam-600">(désactivé)</span>}
          {r.has_token && <span className="ml-2 text-sm text-loam-600">(avec jeton)</span>}
        </p>
        {!confirming && (
          <button ref={trigger} type="button" onClick={() => setConfirming(true)} className={`${bouton} border border-loam-900/20 text-loam-900`} aria-label={`Retirer le dépôt ${r.url}`}>
            Retirer
          </button>
        )}
      </div>
      {confirming && (
        <Confirm
          text={`Retirer le dépôt ${r.url} ? Nova n'y chargera plus de savoirs.`}
          yes="Retirer le dépôt"
          pending={remove.isPending}
          onYes={() =>
            remove.mutate(r.id, {
              onSuccess: () => {
                announce("Dépôt retiré.");
                window.setTimeout(() => document.getElementById("nova-repos")?.focus(), 0);
              },
              onError: (x) => {
                setConfirming(false);
                announce(errorReason(x, "Rien n'a changé. Réessaie."), true);
              },
            })
          }
          onNo={() => {
            setConfirming(false);
            returnFocus();
          }}
          testId="repo-delete"
        />
      )}
    </li>
  );
}
