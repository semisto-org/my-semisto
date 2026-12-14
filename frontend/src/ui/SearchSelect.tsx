import type { ComponentProps } from "react";
import { ListeCherchable } from "./ListeCherchable";

// `SearchSelect` du guide de style (DESIGN.md, « Inputs ») : toute liste de
// données se choisit en cherchant, jamais par un <select> natif. C'est la liste
// cherchable existante (motif combobox de l'ARIA APG), à la hauteur des champs
// du kit : 44 px sur téléphone, 40 px sur bureau.
export function SearchSelect(props: Omit<ComponentProps<typeof ListeCherchable>, "compact">) {
  return <ListeCherchable {...props} compact />;
}
export type { Option } from "./ListeCherchable";
