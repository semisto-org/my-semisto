import { useMe } from "../api/me";
import { PoleChip } from "../ui/PoleChip";

// Première page de la v2 : elle prouve la chaîne entière (session, API,
// design system). Les blocs de l'accueil des maquettes arrivent par les PR
// de la couche perso.
export function Accueil() {
  const me = useMe();

  if (me.isPending) return <p className="text-loam-500">Chargement…</p>;
  if (me.isError) return <p role="alert">Impossible de charger ton profil. Réessaie dans un instant.</p>;

  const prenom = me.data.first_name || me.data.name;
  return (
    <section className="max-w-3xl">
      <h1 className="text-4xl font-bold tracking-tight">Bonjour {prenom}</h1>
      <p className="mt-2 text-loam-500">
        {me.data.hubs.length > 1
          ? `Tu fais partie de ${me.data.hubs.length} hubs : ${me.data.hubs.map((h) => h.name).join(", ")}.`
          : `Hub : ${me.data.current_hub.name}.`}
      </p>
      <div className="mt-6 flex flex-wrap gap-2">
        <PoleChip pole="design" />
        <PoleChip pole="academy" />
        <PoleChip pole="nursery" />
        <PoleChip pole="heroes" />
        <PoleChip pole="asso" />
      </div>
    </section>
  );
}
