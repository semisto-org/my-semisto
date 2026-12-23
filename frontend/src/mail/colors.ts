// The colours a mailbox can wear (`Mailbox::COLORS`), taken from the poles'
// palette: a dot in the navigation, a tinted pill on each conversation.
export type MailboxColor = "plum" | "lime" | "red" | "amber" | "blue" | "green";

export const MAILBOX_COLORS: Record<MailboxColor, { label: string; dot: string; pill: string }> = {
  plum: { label: "Prune", dot: "bg-pole-asso-fort", pill: "bg-pole-asso-teinte text-pole-asso-texte" },
  lime: { label: "Vert tendre", dot: "bg-pole-design-fort", pill: "bg-pole-design-teinte text-pole-design-texte" },
  red: { label: "Rouge", dot: "bg-pole-academy-fort", pill: "bg-pole-academy-teinte text-pole-academy-texte" },
  amber: { label: "Orange", dot: "bg-pole-nursery-fort", pill: "bg-pole-nursery-teinte text-pole-nursery-texte" },
  blue: { label: "Bleu", dot: "bg-pole-heroes-fort", pill: "bg-pole-heroes-teinte text-pole-heroes-texte" },
  green: { label: "Vert", dot: "bg-vert-action", pill: "bg-tuile-pousse text-ton-succes" },
};
