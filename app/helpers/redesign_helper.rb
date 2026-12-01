# Redesign 2026-10-24 (PR 3) — les briques partagées : badge de pôle, pastille
# de statut, groupe d'avatars, onglets de section. Les couleurs viennent des
# tokens posés en PR 1 (`app/assets/tailwind/application.css`), jamais d'un
# hex écrit dans une vue.
module RedesignHelper
  # Pôle → (aplat du carré, encre du texte, teinte du fond). Les encres sont
  # celles qui passent 4,5:1 sur leur teinte.
  POLES = {
    design:  %w[--color-pole-design-fill --color-pole-design-ink --color-pole-design-tint],
    academy: %w[--color-pole-academy --color-pole-academy --color-pole-academy-tint],
    nursery: %w[--color-pole-nursery --color-pole-nursery-ink --color-pole-nursery-tint],
    heroes:  %w[--color-pole-heroes --color-pole-heroes --color-pole-heroes-tint],
    espace:  %w[--color-espace --color-espace --color-espace-tint]
  }.freeze

  def pole_badge_style(pole)
    aplat, encre, teinte = POLES[pole&.to_sym]
    return unless aplat

    { badge: "color: var(#{encre}); background-color: var(#{teinte})", carre: "background-color: var(#{aplat})" }
  end

  # La couleur du soulignement d'un onglet courant : l'encre du pôle, prune sinon.
  def section_tabs_couleur(pole)
    encre = POLES[pole&.to_sym]&.second
    encre ? "var(#{encre})" : "var(--color-brand-600)"
  end

  STATUTS = {
    ok:     "bg-ok-bg text-ok-fg",
    alerte: "bg-alerte-bg text-alerte-fg",
    erreur: "bg-erreur-bg text-erreur-fg",
    info:   "bg-info-bg text-info-fg",
    neutre: "bg-loam-100 text-loam-700"
  }.freeze

  def status_pill_classes(kind) = STATUTS.fetch(kind.to_sym, STATUTS[:neutre])

  # Icônes au trait (style Lucide), 14 px. Une par sens, pour que le statut se
  # lise aussi sans la couleur.
  STATUT_ICONES = {
    ok:       %(<circle cx="12" cy="12" r="9"/><path d="m8.5 12.5 2.5 2.5 4.5-5"/>),
    alerte:   %(<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/><path d="M12 9v4M12 17h.01"/>),
    erreur:   %(<circle cx="12" cy="12" r="9"/><path d="m15 9-6 6M9 9l6 6"/>),
    info:     %(<circle cx="12" cy="12" r="9"/><path d="M12 16v-4M12 8h.01"/>),
    neutre:   %(<circle cx="12" cy="12" r="9"/>),
    horloge:  %(<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>),
    calendrier: %(<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>)
  }.freeze

  def status_pill_icone(nom)
    chemin = STATUT_ICONES.fetch(nom.to_sym, STATUT_ICONES[:neutre])
    tag.svg(chemin.html_safe, class: "h-3.5 w-3.5 flex-none", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
            "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true")
  end

  # « Margot, Patrick, Camille, Michael et 2 autres »
  def avatar_group_label(users, max = 4)
    noms = users.first(max).map { |u| u.respond_to?(:first_name) && u.first_name.present? ? u.first_name : u.display_name }
    reste = users.size - max
    return noms.to_sentence(locale: :fr) unless reste.positive?

    "#{noms.join(", ")} #{t("redesign.avatar_group.et_autres", count: reste)}"
  end
end
