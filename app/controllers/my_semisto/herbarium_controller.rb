module MySemisto
  # 2026-11-04 — MON HERBIER (refonte « forêt comestible ») : un tampon par
  # activité vécue, et les cercles vides des rendez-vous à venir.
  # Données : `MySemisto::Herbarium`.
  class HerbariumController < BaseController
    before_action :require_asbl_member!

    def show
      return if redirects_to_react

      @herbarium = Herbarium.new(current_member)
    end
  end
end
