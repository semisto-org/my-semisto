module MySemisto
  # ISC-263 — l'Accueil du portail. Depuis 2026-11-04, l'accueil vivant :
  # la scène, ce qui t'attend, le bocal de Semos, les mercis, les nouvelles du
  # mois et les nouveaux visages (`MySemisto::Home`). Les activités viennent
  # des activités accessibles du membre (tous hubs), résolues au niveau modèle.
  class DashboardController < BaseController
    # VAGUE DEVIS — l'accueil parle Academy, pépinière et wallet : pour un
    # porteur de jardin qui n'est pas membre, il ne dirait rien de ce qu'il vient
    # chercher. Il atterrit directement sur son jardin.
    before_action :redirect_holder_home, only: :show

    def show
      return if redirects_to_react

      activities = MySemisto::AccessibleActivities.for(current_member).all
      # 2026-11-04 — l'accueil vivant (refonte « forêt comestible ») : la scène
      # suit l'heure, les billets, les strates, les mercis, les nouveaux visages.
      # En développement et en test, `?moment=nuit` montre un autre ciel.
      @moment = (params[:moment].to_s.to_sym.presence_in(MySemisto::Home::MOMENTS) if Rails.env.local?) ||
                MySemisto::Home.moment
      @home = MySemisto::Home.new(current_member, activities: activities)
      # Étape 4b — les nouvelles du mois, écrites dans le fil du QG.
      @news = MySemisto::MonthlyNews.for_record(current_member)
      # 2026-11-04 — Food Forest Heroes : la quête du Welcome Day, jusqu'au badge.
      @welcome_quest = current_member.asbl_member? && !impersonating?
      # P.2 — commande pépinière active surfacée en carte d'accueil (§3).
      # 2026-10-28 : plus tant que la pépinière est gelée (`Nursery::FreezeSwitch`).
      @active_nursery_order = helpers.active_nursery_order(current_member) unless Nursery::FreezeSwitch.active?
      # Academy (2026-10-22) — les sondages où il est invité, pas encore répondus.
      @polls = Poll.awaiting(current_member).to_a
      # 2026-10-28 — un membre absent de l'annuaire est invité à s'y ajouter.
      # Pas pendant une prise d'identité : l'admin n'a pas à décider pour lui.
      @directory_invite = !impersonating? && current_member.directory_invite?
    end

    private

    def redirect_holder_home
      # L'impersonation admin garde l'accueil : c'est un outil d'administration,
      # il montre le portail tel qu'il est, pas une version raccourcie.
      return if impersonating? || current_member&.asbl_member?
      return unless current_member&.design_holder?
      redirect_to my_semisto_path("/designs")
    end
  end
end
