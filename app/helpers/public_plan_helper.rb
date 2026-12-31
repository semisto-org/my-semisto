# #1326 (ISC-1387) — les deux calculs de la carte publique qui n'ont pas leur
# place dans une vue. Rien d'autre : la page est un rendu, pas une lentille.
module PublicPlanHelper
  # LES MOIS DE RÉCOLTE, EN NUMÉROS — deux sources, deux formats, et c'est
  # exactement le piège. `PaletteItem#harvest_months` est un tableau d'ENTIERS
  # (colonne `integer[]`), tandis que `Plant::Species#harvest_months` est un
  # jsonb de CLÉS (« jun »). Passer l'un au rendu de l'autre donne une bande
  # vide et une pastille « 0 » — mesuré au banc système le 2026-09-20.
  #
  # Le plan dit ce qu'on a décidé pour CE plant ; le catalogue dit ce que
  # l'espèce fait en général. Le premier gagne quand il est renseigné.
  def public_plan_harvest_months(marker, species)
    of_the_plan = Array(marker&.harvest_months).filter_map { |m| Integer(m, exception: false) }
                                           .select { |m| (1..12).cover?(m) }
    return of_the_plan.uniq.sort if of_the_plan.any?

    Array(species&.harvest_months).filter_map { |token| PlantoRecordHelper::MONTHS[token.to_s.downcase] }.uniq.sort
  end

  # La bande des douze mois, les actifs peints. Chaînes de classes COMPLÈTES :
  # le scanner Tailwind lit ce fichier, jamais d'interpolation.
  def public_plan_month_strip(months)
    return if months.blank?

    tag.div(class: "flex gap-1", role: "img",
            "aria-label": months.map { |m| I18n.t("date.month_names")[m] }.join(", ")) do
      safe_join((1..12).map do |month|
        tag.span(PlantoRecordHelper::MONTH_INITIALS[month - 1],
                 class: "flex h-6 w-6 items-center justify-center rounded text-glyph font-semibold " \
                        "#{months.include?(month) ? 'bg-humus-500 text-white' : 'bg-loam-100 text-loam-300'}")
      end)
    end
  end
end
