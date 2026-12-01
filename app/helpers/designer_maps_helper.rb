# La carte du Semisto Designer telle que la tuile la montre (2026-10-07) : les
# mêmes quatre étapes, la même bande de palette par strate que la liste
# « Mes cartes » du Designer.
module DesignerMapsHelper
  DESIGNER_STAGES = %w[observe map design plant].freeze
  # L'ordre des strates de la bande, de la canopée aux racines.
  DESIGNER_STRATA = %w[canopy sub_canopy shrub herbaceous ground_cover vine root aquatic].freeze

  # Graine, pousse, jeune arbre, arbre : les étapes dessinées comme une plante
  # qui grandit (tracés du Designer, `StagePath`).
  DESIGNER_STAGE_ICONS = {
    "observe" => %(<path d="M13 21c0-3 .2-5 0-7" stroke="currentColor" stroke-width="1.6" fill="none" stroke-linecap="round"/><ellipse cx="13" cy="19.5" rx="4.2" ry="3" fill="currentColor"/>),
    "map" => %(<path d="M13 22v-8" stroke="currentColor" stroke-width="1.6" fill="none" stroke-linecap="round"/><path d="M13 15c-4 0-6-2.5-6-5 3 0 6 1.5 6 5zm0-1c0-3.5 2.5-5.5 6-5.5 0 3-2.5 5.5-6 5.5z" fill="currentColor"/>),
    "design" => %(<path d="M13 23V9" stroke="currentColor" stroke-width="1.7" fill="none" stroke-linecap="round"/><circle cx="13" cy="9" r="5.2" fill="currentColor"/><circle cx="9" cy="13" r="3.2" fill="currentColor"/><circle cx="17" cy="13" r="3.2" fill="currentColor"/>),
    "plant" => %(<path d="M13 24v-8" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round"/><circle cx="13" cy="9" r="6.5" fill="currentColor"/><circle cx="7.5" cy="12.5" r="4.5" fill="currentColor"/><circle cx="18.5" cy="12.5" r="4.5" fill="currentColor"/>)
  }.freeze

  def designer_stage_icon(stage)
    raw %(<svg viewBox="0 0 26 26" class="relative z-10 h-5 w-5" aria-hidden="true">#{DESIGNER_STAGE_ICONS.fetch(stage)}</svg>)
  end

  # La couleur d'une strate : le jeton du design system (`--color-strata-*`),
  # le lichen pour l'aquatique qui n'en a pas.
  def designer_strata_color(strata)
    strata == "aquatic" ? "var(--color-lichen-400)" : "var(--color-strata-#{strata.to_s.tr('_', '-')})"
  end

  # « 1 894 m² » sous l'hectare, « 1,45 ha » au-delà — comme le Designer.
  def designer_area(m2)
    return nil if m2.blank?

    m2 = m2.to_f
    if m2 >= 10_000
      t("designer_map.area_ha", value: number_with_precision(m2 / 10_000, precision: m2 >= 100_000 ? 1 : 2, strip_insignificant_zeros: true))
    else
      t("designer_map.area_m2", value: number_with_delimiter(m2.round))
    end
  end
end
