import { useEffect, useId, useMemo, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link } from "react-router";
import { refusalMessage, refusalOf } from "../../api/administration";
import { promoteContacts, usePromotion } from "../../api/administrationMembers";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { field as fieldClass, labelClass } from "./ExpenseForm";
import { day } from "./SharedRecords";

// v2 (A17) : promouvoir des contacts du hub en membres adhérents (v1
// `members/from_contacts`), un par un ou en masse. Chacun reçoit une adhésion
// d'adhérent avec une cotisation offerte (0 €) jusqu'à la date que dit l'API, et
// l'e-mail de bienvenue si on le laisse coché. Réservé aux admins du hub : les
// adresses des contacts ne s'affichent qu'à eux. La liste se cherche (nom ou
// e-mail) ; « Tout sélectionner » prend les contacts affichés.

const normalize = (t: string) =>
  t
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase();

const contacts = (n: number) => (n === 0 ? "aucun contact" : n === 1 ? "1 contact" : `${n} contacts`);

export function Promote() {
  const lens = useAdministrationLens();
  const query = usePromotion(lens === true);
  return (
    <AdministrationFrame
      titre="Promouvoir des contacts"
      screen="members"
      lentille={lens}
      query={query}
      subtitle={(p) => (p.contacts ? `Contacts du hub avec un e-mail, pas encore membres · ${contacts(p.contacts.length)}` : "Contacts du hub")}
    >
      {(p) => (
        <div className="flex min-w-0 flex-col gap-4">
          <Link to="/administration/members" className={`inline-flex min-h-11 items-center self-start font-bold text-prune underline ${focus}`}>
            Retour aux membres
          </Link>
          {p.contacts === null ? (
            <div className={`${cardClass} p-6`} data-testid="reserve">
              <h2 className="m-0 text-xl font-black text-encre">Réservé aux admins du hub</h2>
              <p className="mb-0 mt-2 text-encre-douce">Promouvoir des contacts ouvre des adhésions et peut leur écrire : demande-le à un·e admin du hub.</p>
            </div>
          ) : (
            <Selection contacts={p.contacts} untilTo={p.offerte_jusqu_au} />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

function Selection({ contacts: all, untilTo }: { contacts: { id: number; nom: string; email: string }[]; untilTo: string }) {
  const client = useQueryClient();
  const searchId = useId();
  const errorId = useId();
  const [search, setSearch] = useState("");
  const [chosen, setChosen] = useState<Set<number>>(new Set());
  const [welcome, setWelcome] = useState(true);
  const [sending, setSending] = useState(false);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  const [nbDone, setNbDone] = useState(0);
  const alert = useRef<HTMLParagraphElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);
  useEffect(() => {
    if (nbDone) title.current?.focus();
  }, [nbDone]);

  // Un contact promu quitte la liste : il ne reste choisi que ce qui est là.
  const ids = useMemo(() => new Set(all.map((c) => c.id)), [all]);
  const selection = [...chosen].filter((id) => ids.has(id));
  const q = normalize(search.trim());
  const visible = q ? all.filter((c) => normalize(`${c.nom} ${c.email}`).includes(q)) : all;
  const allChosenVisible = visible.length > 0 && visible.every((c) => chosen.has(c.id));

  const toggle = (id: number) =>
    setChosen((s) => {
      const n = new Set(s);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });
  const toggleVisible = () =>
    setChosen((s) => {
      const n = new Set(s);
      for (const c of visible) {
        if (allChosenVisible) n.delete(c.id);
        else n.add(c.id);
      }
      return n;
    });

  const promote = async () => {
    if (sending) return;
    if (selection.length === 0) {
      setAnnouncement("");
      setError("Choisis au moins un contact à promouvoir.");
      setNbRefusal((n) => n + 1);
      return;
    }
    setSending(true);
    setError(null);
    // Vidée avant l'envoi : une seconde promotion du même nombre se réannonce.
    setAnnouncement("");
    try {
      const n = await promoteContacts(selection, welcome);
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "promotion"] }),
        client.invalidateQueries({ queryKey: ["administratif", "membres"] }),
        client.invalidateQueries({ queryKey: ["administratif", "accueil"] }),
      ]);
      setChosen(new Set());
      setAnnouncement(n === 1 ? "1 contact promu en membre adhérent." : `${n} contacts promus en membres adhérents.`);
      setNbDone((x) => x + 1);
    } catch (e) {
      setAnnouncement("");
      setError(refusalMessage(refusalOf(e), "La promotion n'a pas abouti. Réessaie."));
      setNbRefusal((x) => x + 1);
    } finally {
      setSending(false);
    }
  };

  return (
    <section aria-labelledby={`${searchId}-titre`} className={`${cardClass} flex min-w-0 flex-col gap-4 p-5`}>
      <h2 id={`${searchId}-titre`} ref={title} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        Contacts à promouvoir
      </h2>
      <p role="status" className="m-0 text-sm text-ton-succes empty:hidden">
        {announcement}
        {announcement && " "}
        {announcement && (
          <Link to="/administration/members" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Voir les membres
          </Link>
        )}
      </p>
      {error && (
        <p id={errorId} ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {error}
        </p>
      )}
      {all.length === 0 ? (
        <div data-testid="aucun-contact">
          <h3 className="m-0 text-lg font-black text-encre">Aucun contact à promouvoir</h3>
          <p className="mb-0 mt-1 text-encre-douce">Tous les contacts du hub qui ont un e-mail sont déjà membres.</p>
        </div>
      ) : (
        <form
          noValidate
          className="flex min-w-0 flex-col gap-4"
          onSubmit={(e) => {
            e.preventDefault();
            void promote();
          }}
        >
          <label htmlFor={searchId} className={labelClass}>
            Chercher un contact (nom ou e-mail)
            <input id={searchId} type="search" value={search} onChange={(e) => setSearch(e.target.value)} className={`${fieldClass} border-filet-champ`} />
          </label>
          <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={error ? errorId : undefined}>
            <legend className="sr-only">Contacts</legend>
            <label className={`flex min-h-11 items-center gap-3 rounded-xl px-2 text-sm font-bold text-encre hover:bg-survol-liste ${focus}`}>
              <input type="checkbox" checked={allChosenVisible} onChange={toggleVisible} disabled={visible.length === 0} className="h-5 w-5 flex-none" />
              {q ? `Tout sélectionner parmi les contacts affichés (${visible.length})` : `Tout sélectionner (${visible.length})`}
            </label>
            {visible.length === 0 ? (
              <p className="m-0 px-2 text-sm text-encre-douce">Aucun contact ne correspond à cette recherche.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0" data-testid="contacts">
                {visible.map((c) => (
                  <li key={c.id}>
                    <label className="flex min-h-11 min-w-0 items-center gap-3 px-2 py-1.5 hover:bg-survol-liste">
                      <input type="checkbox" checked={chosen.has(c.id)} onChange={() => toggle(c.id)} className="h-5 w-5 flex-none" />
                      <span className="flex min-w-0 flex-col">
                        <span className="break-words font-bold text-encre">{c.nom}</span>
                        <span className="break-all text-sm text-texte-discret">{c.email}</span>
                      </span>
                    </label>
                  </li>
                ))}
              </ul>
            )}
          </fieldset>
          <label className="flex min-h-11 items-center gap-3 px-2 text-sm text-encre">
            <input type="checkbox" checked={welcome} onChange={(e) => setWelcome(e.target.checked)} className="h-5 w-5 flex-none" />
            Envoyer l'e-mail de bienvenue
          </label>
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {sending ? "Promotion…" : "Promouvoir en membres adhérents"}
            </button>
            <span className="text-sm tabular-nums text-encre-douce" aria-live="polite" data-testid="compte">
              {selection.length === 0 ? "Aucun contact sélectionné" : selection.length === 1 ? "1 contact sélectionné" : `${selection.length} contacts sélectionnés`}
            </span>
          </div>
          <p className="m-0 text-xs text-texte-discret">
            Chaque contact promu devient membre adhérent, avec une cotisation offerte (0 €) valable jusqu'au {day(untilTo)}.
          </p>
        </form>
      )}
    </section>
  );
}
