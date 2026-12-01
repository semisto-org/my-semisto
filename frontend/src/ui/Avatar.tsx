// Deux initiales tirées du nom complet (comme la v1) : « Léa Martin » → « LM ».
export function initials(name: string | null | undefined): string {
  const words = (name ?? "").trim().split(/\s+/).filter(Boolean);
  if (words.length === 0) return "?";
  const premier = words[0] ?? "";
  const dernier = words.length > 1 ? (words[words.length - 1] ?? "") : "";
  const first = premier[0] ?? "";
  const last = dernier ? (dernier[0] ?? "") : (premier[1] ?? "");
  return (first + last).toUpperCase();
}

export function Avatar({ name, size = 36 }: { name: string; size?: number }) {
  return (
    <span
      className="inline-flex items-center justify-center rounded-full bg-brand-600 font-bold text-white ring-2 ring-white/70"
      style={{ width: size, height: size, fontSize: size * 0.36 }}
      title={name}
    >
      {initials(name)}
    </span>
  );
}
