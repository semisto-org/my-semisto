import { Link } from "react-router";
import { useMe } from "../../api/me";
import {
  useAttachMeetingContact,
  useMeetingContacts,
} from "../../api/meetingContacts";
import type { MeetingPage } from "../../api/meetings";
import { Icon } from "../../ui/Icon";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { sectionTitle as sectionTitleClass, type Feedback } from "./Common";

// « Cités dans cette réunion » (Michael, 2026-12-24, CRM lot 4): the people and
// organisations of Contacts named in the minutes or the points. One click puts
// the meeting on their card, with the sentence. Only for who has the Contacts
// lens; nothing shows when nobody is cited.
export function MeetingContacts({
  m,
  feedback,
}: {
  m: MeetingPage;
  feedback: Feedback;
}) {
  const me = useMe();
  const lens = Boolean(me.data?.grants.includes("contacto"));
  const cited = useMeetingContacts(m.id, lens);
  const attach = useAttachMeetingContact(m.id);
  const list = cited.data ?? [];
  if (!lens || list.length === 0) return null;

  return (
    <section
      aria-labelledby="meeting-contacts"
      className="flex flex-col gap-3 rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce"
      data-testid="meeting-contacts"
    >
      <div className="flex flex-col gap-1">
        <h2 id="meeting-contacts" className={sectionTitleClass}>
          Cités dans cette réunion
        </h2>
        <p className="m-0 text-sm text-encre-douce">
          Des contacts nommés dans le compte rendu ou les points. Rattache la
          réunion à leur fiche, avec la phrase qui les cite.
        </p>
      </div>
      <ul className="m-0 flex list-none flex-col divide-y divide-encre/8 p-0">
        {list.map((c) => (
          <li
            key={c.id}
            className="flex flex-col gap-2 py-3 first:pt-1 last:pb-0 sm:flex-row sm:items-center sm:justify-between sm:gap-4"
          >
            <div className="flex min-w-0 items-start gap-3">
              <span
                aria-hidden="true"
                className="mt-0.5 inline-flex size-8 flex-none items-center justify-center rounded-full bg-tuile-ble text-encre"
              >
                <Icon
                  name={c.kind === "organisation" ? "home" : "contacts"}
                  size={16}
                />
              </span>
              <div className="flex min-w-0 flex-col gap-0.5">
                <Link
                  to={`/contacts/${c.id}`}
                  className={`self-start rounded font-bold text-encre underline-offset-2 hover:underline ${focus}`}
                >
                  {c.name}
                </Link>
                {c.excerpt && (
                  <p className="m-0 text-sm text-encre-douce">
                    « {c.excerpt} »
                  </p>
                )}
              </div>
            </div>
            {c.attached ? (
              <span className="inline-flex flex-none items-center gap-1.5 self-start pl-11 text-sm font-bold text-vert-action sm:self-center sm:pl-0">
                <Icon name="check" size={14} />
                Sur sa fiche
              </span>
            ) : (
              <button
                type="button"
                aria-disabled={attach.isPending || undefined}
                className={`${buttonClass} ml-11 flex-none self-start border border-encre/14 bg-white text-encre hover:border-prune hover:text-prune sm:ml-0 sm:self-center`}
                onClick={() => {
                  if (attach.isPending) return;
                  feedback.clear();
                  attach.mutate(c.id, {
                    onSuccess: () =>
                      feedback.announce(
                        `La réunion est sur la fiche de ${c.name}.`,
                      ),
                    onError: feedback.fail,
                  });
                }}
              >
                Rattacher à sa fiche
              </button>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}
