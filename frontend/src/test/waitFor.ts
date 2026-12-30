import { screen, waitFor, type ByRoleMatcher, type ByRoleOptions } from "@testing-library/react";
import { expect } from "vitest";

// Attendre le focus sans relire toute la page à chaque essai.
//
// `await waitFor(() => expect(screen.getByRole(…)).toHaveFocus())` recalcule les
// rôles et les noms accessibles de tout l'écran à chaque essai, et chaque essai
// raté (l'élément pas encore là, un tiroir encore ouvert) construit en plus un
// message qui liste tous les rôles de la page : ~130 ms par essai sur un écran
// d'Administratif en local, plus d'une seconde sous la charge de la CI. Les
// attentes atteignaient le seuil de 5 s (« Gouvernance › supprimer un mandat »,
// « Subsides › nouveau subside »).
//
// Ici, chaque essai ne regarde que l'élément focalisé (son rôle, son nom) ;
// quand il convient, une seule requête `getByRole` vérifie que c'est bien lui,
// avec toutes les options de Testing Library.
export async function waitFocus(role: ByRoleMatcher, options: ByRoleOptions = {}) {
  await waitFor(() => {
    const active = document.activeElement;
    expect(active).not.toBe(document.body);
    if (typeof role === "string") expect(active).toHaveRole(role);
    if (options.name !== undefined && typeof options.name !== "function") expect(active).toHaveAccessibleName(options.name);
  });
  expect(screen.getByRole(role, options)).toHaveFocus();
}

// Un tiroir (`<dialog>`) par son nom, en ne regardant que les dialogues.
export async function findDialog(name: string | RegExp): Promise<HTMLElement> {
  let found: HTMLElement | undefined;
  await waitFor(() => {
    found = Array.from(document.querySelectorAll<HTMLElement>("dialog, [role='dialog']")).find((d) => {
      try {
        expect(d).toHaveAccessibleName(name);
        return true;
      } catch {
        return false;
      }
    });
    expect(found).toBeDefined();
  });
  // Le même dialogue pour l'arbre d'accessibilité : un ancêtre caché ou un
  // doublon du même nom font échouer ici.
  expect(screen.getByRole("dialog", { name: name })).toBe(found);
  return found!;
}
